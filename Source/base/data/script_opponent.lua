-- T-180 CSP Physics Script - Opponent Physics Module
-- Authored by ohyeah2389

local config = require("car_config")
local gravAccel = 9.81

-- vertical controls
local rideHeight = 0.05
local rideHz = 15.0
local rideDampRatio = 1.0
local rideStabilization = 0 -- m/s^2

-- rotational controls
local attitudeHz = 2.0
local attitudeDampRatio = 1.0
local attitudeLimit = 400 -- rad/s^2

-- tire suspension
local tireVerticalRate = 200000 -- N/m
local tireVerticalDamp = 2000 -- N per m/s
local tireLift = 0.5

-- misc
local topSpeedKmh = 1000
local mu = 20.0
local rpmLag = 0.05 -- s

-- edge avoidance
local trackEdgeWidth = 2.0
local trackEdgeRate = 10

-- drift controls
local driftDegreesPerG = 5.0
local driftRate = 4

-- wander controls
local wanderLength = 200 -- m between noise peaks
local wanderRadius = 100 -- m max corner radius to not wander

local genome = {
    maxAccel = {
        base = 18,
        spread = 3,
        skill = 0.5,
    },
    maxBrake = {
        base = 27.5,
        spread = 5,
        skill = 0.5,
    },
    cornerAccel = {
        base = 65,
        spread = 7.5,
        skill = 0.5,
        aggression = 0.3,
    },
    speedRate = {
        base = 2.5,
        spread = 0.5,
        aggression = 0.5,
    },
    centerRate = {
        base = 1.0,
        spread = 0.2,
        skill = 0.5,
    },
    previewSeconds = {
        base = 0.25,
        spread = 0.05,
        skill = 0.3,
    },
    burnerDegrees = {
        base = 40,
        spread = 10,
        aggression = -0.5,
    },
    wanderWidth = {
        base = 0.4,
        spread = 0.2,
        skill = -0.2,
    },
}

-- generates variating traits for each driver, biased based on skill and aggro level
local function express(genes)
    local skill = car.aiLevel >= 0 and car.aiLevel * 2 - 1 or 0
    local aggression = car.aiAggression >= 0 and car.aiAggression / 0.95 * 2 - 1 or 0
    local traits = {}
    for name, g in pairs(genes) do
        local seed = car.index
        for i = 1, #name do seed = (seed * 31 + name:byte(i)) % 2^31 end
        local gene = math.seededRandom(seed) * 2 - 1 + skill * (g.skill or 0) + aggression * (g.aggression or 0)
        traits[name] = g.base + g.spread * math.clamp(gene, -1, 1)
    end
    return traits
end

local traits = express(genome)
local maxAccel = traits.maxAccel
local maxBrake = traits.maxBrake
local cornerAccel = traits.cornerAccel
local speedRate = traits.speedRate
local centerRate = traits.centerRate
local previewSeconds = traits.previewSeconds
local burnerDegrees = traits.burnerDegrees
local wanderWidth = traits.wanderWidth

--MARK: Helpers

local box
local function gearbox()
    if box then return box end
    local drive = ac.INIConfig.carData(car.index, "drivetrain.ini")
    local ratios, count = {}, drive:get("GEARS", "COUNT", 6)
    for i = 1, count do ratios[i] = drive:get("GEARS", "GEAR_" .. i, 1) end
    box = {
        ratios = ratios,
        final = drive:get("GEARS", "FINAL", 1),
        up = drive:get("AUTO_SHIFTER", "UP", 19500),
        down = drive:get("AUTO_SHIFTER", "DOWN", 13000),
        idle = ac.INIConfig.carData(car.index, "engine.ini"):get("ENGINE_DATA", "MINIMUM", 2400),
        limit = ac.INIConfig.carData(car.index, "engine.ini"):get("ENGINE_DATA", "LIMITER", 20000),
        radius = ac.INIConfig.carData(car.index, "tyres.ini"):get("FRONT", "RADIUS", 0.395),
    }
    return box
end

local function gearRPM(d, wheel, gear)
    return math.abs(wheel) * d.ratios[gear] * d.final * 60 / (2 * math.pi)
end

local function engineRPM(speed, gear)
    local d = gearbox()
    local wheel = speed / d.radius
    local rpm = gearRPM(d, wheel, gear)
    if rpm > d.up and gear < #d.ratios then
        gear = gear + 1
        rpm = gearRPM(d, wheel, gear)
    elseif rpm < d.down and gear > 1 then
        gear = gear - 1
        rpm = gearRPM(d, wheel, gear)
    end
    return math.clamp(math.max(rpm, d.idle), 0, d.limit > 0 and d.limit or rpm), gear
end

local function dot(a, b)
    return a.x * b.x + a.y * b.y + a.z * b.z
end

local function normalize(out, v)
    local x, y, z = v.x, v.y, v.z
    local len = math.sqrt(x * x + y * y + z * z)
    if len < 1e-6 then return false end
    local s = 1 / len
    out.x, out.y, out.z = x * s, y * s, z * s
    return true
end

local function cross(out, a, b)
    local ax, ay, az = a.x, a.y, a.z
    local bx, by, bz = b.x, b.y, b.z
    out.x = ay * bz - az * by
    out.y = az * bx - ax * bz
    out.z = ax * by - ay * bx
end

local here, behind, ahead = vec3(), vec3(), vec3()
local hintHold, walkNormal = vec3(), vec3()
local tmpA, tmpB, tmpC = vec3(), vec3(), vec3()
local side0, probeOrigin = vec3(), vec3()
local hitOrigin, hitDir, hitPos, hitNor = vec3(), vec3(), vec3(), vec3()
local tireOrigin, tireDir, tireForce = vec3(), vec3(), vec3()
local forceOrigin, forceVec, torqueVec = vec3(0, 0, 0), vec3(), vec3()
local tilt, err, wPath, alpha = vec3(), vec3(), vec3(), vec3()
local inertiaVec = vec3()
local wanderSample = vec2(0, 0)
local hitPts = { vec3(), vec3(), vec3(), vec3() }
local hitNrms = { vec3(), vec3(), vec3(), vec3() }
local cornerAlong = { 1.7, 1.7, -1.7, -1.7 }
local cornerAcross = { 0.9, -0.9, -0.9, 0.9 }

local inertiaSize
local function writeInertia(mass, out)
    if not inertiaSize then
        local raw = ac.INIConfig.carData(car.index, "car.ini"):get("BASIC", "INERTIA", vec3(1.5, 0.8, 3.8))
        inertiaSize = { x = raw.x, y = raw.y, z = raw.z }
    end
    local k = mass / 12
    local x, y, z = inertiaSize.x, inertiaSize.y, inertiaSize.z
    out.x = k * (y * y + z * z)
    out.y = k * (x * x + z * z)
    out.z = k * (x * x + y * y)
end

local function readSpline(out, progress)
    local p = ac.trackProgressToWorldCoordinate(progress)
    out.x, out.y, out.z = p.x, p.y, p.z
end

local function wheelHit(origin, hint, outPoint, outNormal)
    hitOrigin.x = origin.x + hint.x * tireLift
    hitOrigin.y = origin.y + hint.y * tireLift
    hitOrigin.z = origin.z + hint.z * tireLift
    hitDir.x, hitDir.y, hitDir.z = -hint.x, -hint.y, -hint.z
    if physics.raycastTrack(hitOrigin, hitDir, tireLift + 5, hitPos, hitNor) < 0 then return false end
    if not normalize(outNormal, hitNor) then return false end
    local align = dot(outNormal, hint)
    if align < 0 then
        outNormal.x, outNormal.y, outNormal.z = -outNormal.x, -outNormal.y, -outNormal.z
        align = -align
    end
    if align < 0.7 then return false end
    outPoint.x, outPoint.y, outPoint.z = hitPos.x, hitPos.y, hitPos.z
    return true
end

local function planeNormal(nHits, hint, out)
    if nHits < 3 then return false end
    local x, y, z = 0, 0, 0
    for i = 1, nHits do
        local a = hitPts[i]
        local b = hitPts[(i % nHits) + 1]
        x = x + (a.y - b.y) * (a.z + b.z)
        y = y + (a.z - b.z) * (a.x + b.x)
        z = z + (a.x - b.x) * (a.y + b.y)
    end
    tmpB.x, tmpB.y, tmpB.z = x, y, z
    if not normalize(out, tmpB) then return false end
    local align = dot(out, hint)
    if align < 0 then
        out.x, out.y, out.z = -out.x, -out.y, -out.z
        align = -align
    end
    return align >= 0.35
end

local function surveySurface(origin, out)
    cross(tmpA, out.normal, out.tangent)
    if not normalize(side0, tmpA) then
        side0.x, side0.y, side0.z = 1, 0, 0
    end

    local nHits = 0
    local sumx, sumy, sumz = 0, 0, 0
    local nsx, nsy, nsz = 0, 0, 0
    local ox, oy, oz = origin.x, origin.y, origin.z
    local tx, ty, tz = out.tangent.x, out.tangent.y, out.tangent.z
    local sx, sy, sz = side0.x, side0.y, side0.z
    local hint = out.normal

    for i = 1, 4 do
        local along, across = cornerAlong[i], cornerAcross[i]
        probeOrigin.x = ox + tx * along + sx * across
        probeOrigin.y = oy + ty * along + sy * across
        probeOrigin.z = oz + tz * along + sz * across
        local slot = nHits + 1
        if wheelHit(probeOrigin, hint, hitPts[slot], hitNrms[slot]) then
            nHits = slot
            local p, nr = hitPts[slot], hitNrms[slot]
            sumx, sumy, sumz = sumx + p.x, sumy + p.y, sumz + p.z
            nsx, nsy, nsz = nsx + nr.x, nsy + nr.y, nsz + nr.z
        end
    end

    local found = planeNormal(nHits, hint, tmpC)
    if not found and nHits > 0 then
        tmpB.x, tmpB.y, tmpB.z = nsx, nsy, nsz
        found = normalize(tmpC, tmpB)
    end
    if not found then return end

    out.normal.x, out.normal.y, out.normal.z = tmpC.x, tmpC.y, tmpC.z
    local inv = 1 / nHits
    out.height = (ox - sumx * inv) * tmpC.x + (oy - sumy * inv) * tmpC.y + (oz - sumz * inv) * tmpC.z
    out.hit = true
end

local function tireLoad(index, normal)
    local w = Data.wheels[index]
    local p, v = w.position, w.velocity
    tireOrigin.x = p.x + normal.x * tireLift
    tireOrigin.y = p.y + normal.y * tireLift
    tireOrigin.z = p.z + normal.z * tireLift
    local dist = physics.raycastTrack(tireOrigin, tireDir, tireLift + 2)
    if dist < 0 then return false end
    local vn = v.x * normal.x + v.y * normal.y + v.z * normal.z
    local force = (0.4 - (dist - tireLift)) * tireVerticalRate - vn * tireVerticalDamp
    if force < 0 then force = 0 end
    tireForce.x, tireForce.y, tireForce.z = normal.x * force, normal.y * force, normal.z * force
    return true
end

local function applyTire(index, normal)
    if not tireLoad(index, normal) then return end
    ac.addHubForce2(index, Data.wheels[index].position, tireForce)
end

local function tireSuspension(normal)
    tireDir.x, tireDir.y, tireDir.z = -normal.x, -normal.y, -normal.z
    applyTire(0, normal)
    applyTire(1, normal)
    applyTire(2, normal)
    applyTire(3, normal)
end

local function cornerSpeed(curvature)
    return math.min(topSpeedKmh / 3.6, math.sqrt(cornerAccel / math.max(math.abs(curvature), 1e-6)))
end

local function newFrame()
    return {
        tangent = vec3(),
        normal = vec3(),
        side = vec3(),
        center = vec3(),
        half = 1,
        curvatureLat = 0,
        curvatureVertical = 0,
        height = -1,
        hit = false,
    }
end

local scanFrame = newFrame()

local function unitOrZero(x, y, z)
    local len = math.sqrt(x * x + y * y + z * z)
    if len < 1e-6 then return 0, 0, 0 end
    local s = 1 / len
    return x * s, y * s, z * s
end

local function fillFrame(progress, hint, out, rays, onRoad, widths)
    local length = math.max(sim.trackLengthM or 1, 1)
    hintHold.x, hintHold.y, hintHold.z = hint.x, hint.y, hint.z
    readSpline(here, progress)
    local step = 75
    readSpline(behind, progress - step / length)
    readSpline(ahead, progress + step / length)
    local ax, ay, az = unitOrZero(ahead.x - here.x, ahead.y - here.y, ahead.z - here.z)
    local bx, by, bz = unitOrZero(here.x - behind.x, here.y - behind.y, here.z - behind.z)
    local dx, dy, dz = ax - bx, ay - by, az - bz
    local k = math.sqrt(dx * dx + dy * dy + dz * dz) / step
    step = math.clamp(0.15 / math.max(k, 1e-6), 5, 50)
    readSpline(behind, progress - step / length)
    readSpline(ahead, progress + step / length)

    tmpA.x, tmpA.y, tmpA.z = ahead.x - behind.x, ahead.y - behind.y, ahead.z - behind.z
    if not normalize(out.tangent, tmpA) then
        out.tangent.x, out.tangent.y, out.tangent.z = 0, 0, 1
    end

    local hd = dot(hintHold, out.tangent)
    tmpA.x = hintHold.x - out.tangent.x * hd
    tmpA.y = hintHold.y - out.tangent.y * hd
    tmpA.z = hintHold.z - out.tangent.z * hd
    if not normalize(out.normal, tmpA) then
        out.normal.x, out.normal.y, out.normal.z = 0, 1, 0
    end

    out.height, out.hit = -1, false
    if rays then surveySurface(onRoad and here or car.position, out) end

    cross(tmpA, out.normal, out.tangent)
    if not normalize(out.side, tmpA) then
        out.side.x, out.side.y, out.side.z = 1, 0, 0
    end
    cross(tmpA, out.side, out.normal)
    if normalize(tmpB, tmpA) then
        out.tangent.x, out.tangent.y, out.tangent.z = tmpB.x, tmpB.y, tmpB.z
    end

    tmpA.x, tmpA.y, tmpA.z = ahead.x - here.x, ahead.y - here.y, ahead.z - here.z
    if not normalize(tmpA, tmpA) then
        tmpA.x, tmpA.y, tmpA.z = out.tangent.x, out.tangent.y, out.tangent.z
    end
    tmpB.x, tmpB.y, tmpB.z = here.x - behind.x, here.y - behind.y, here.z - behind.z
    if not normalize(tmpB, tmpB) then
        tmpB.x, tmpB.y, tmpB.z = out.tangent.x, out.tangent.y, out.tangent.z
    end
    local invStep = 1 / step
    local bx = (tmpA.x - tmpB.x) * invStep
    local by = (tmpA.y - tmpB.y) * invStep
    local bz = (tmpA.z - tmpB.z) * invStep
    out.curvatureLat = bx * out.side.x + by * out.side.y + bz * out.side.z
    out.curvatureVertical = bx * out.normal.x + by * out.normal.y + bz * out.normal.z

    if widths then
        local sides = ac.getTrackAISplineSides(progress)
        local leftW, rightW = math.abs(sides.x), math.abs(sides.y)
        local lateral = (rightW - leftW) * 0.5
        out.center.x = here.x + out.side.x * lateral
        out.center.y = here.y + out.side.y * lateral
        out.center.z = here.z + out.side.z * lateral
        out.half = math.max((leftW + rightW) * 0.5, 1)
    end
end

local function progressAhead(progress, meters)
    return (progress + meters / math.max(sim.trackLengthM or 1, 1)) % 1
end

local function syncProgress(self)
    local length = math.max(sim.trackLengthM or 1, 1)
    local p = self.progress
    if p then
        readSpline(here, p % 1)
        local pos = car.position
        local ox, oy, oz = pos.x - here.x, pos.y - here.y, pos.z - here.z
        readSpline(ahead, p + 6 / length)
        tmpA.x, tmpA.y, tmpA.z = ahead.x - here.x, ahead.y - here.y, ahead.z - here.z
        if normalize(tmpA, tmpA) and (ox * ox + oy * oy + oz * oz) < 1600 then
            self.progress = (p + (ox * tmpA.x + oy * tmpA.y + oz * tmpA.z) / length) % 1
            return self.progress
        end
    end
    self.progress = car.splinePosition or 0
    return self.progress
end

local function brakingSpeed(progress, reach, allowed, hint)
    walkNormal.x, walkNormal.y, walkNormal.z = hint.x, hint.y, hint.z
    for d = reach / 16, reach, reach / 16 do
        fillFrame(progressAhead(progress, d), walkNormal, scanFrame, false, false, false)
        walkNormal.x, walkNormal.y, walkNormal.z = scanFrame.normal.x, scanFrame.normal.y, scanFrame.normal.z
        local cap = math.sqrt(cornerSpeed(scanFrame.curvatureLat) ^ 2 + 2 * maxBrake * d)
        if cap < allowed then allowed = cap end
    end
    return allowed
end

local function previewCurvature(progress, previewD, hint)
    walkNormal.x, walkNormal.y, walkNormal.z = hint.x, hint.y, hint.z
    local sum = 0
    for i = 1, 4 do
        fillFrame(progressAhead(progress, previewD * (i - 0.5) / 4), walkNormal, scanFrame, true, true, DEBUG)
        walkNormal.x, walkNormal.y, walkNormal.z = scanFrame.normal.x, scanFrame.normal.y, scanFrame.normal.z
        sum = sum + scanFrame.curvatureLat
    end
    return sum / 4
end

--MARK: Opponent

local Opponent = class("Opponent")

function Opponent:initialize()
    self.frameData = self.frameData or newFrame()
    self.normal = nil
    self.progress = nil
    self.frame = nil
    self.accelLong, self.accelLat = 0, 0
    self.driftAngle = 0
    self.gear = 1
    self.wheelSpeed = nil
    self.onTrack = false
    local cmd = self.command
    if not cmd then
        self.command = { gas = 0, brake = 0, steer = 0, throttle = 0, afterburner = 0 }
    else
        cmd.gas, cmd.brake, cmd.steer, cmd.throttle, cmd.afterburner = 0, 0, 0, 0, 0
    end
end

function Opponent:update(dt)
    ac.awakeCarPhysics()

    -- disable system pre-race
    local cmd = self.command
    if (dt <= 0) or (not sim.isSessionStarted) or (not ac.hasTrackSpline()) then
        self.frame, self.onTrack = nil, true
        cmd.gas, cmd.brake, cmd.steer, cmd.throttle, cmd.afterburner = 0, 1, 0, 0, 0
        ac.overrideCarState("brake", 1)
        return cmd
    end

    -- passivate brakes, tires
    ac.overrideBrakesTorque(ac.Wheel.All, 0, 0, 0)
    ac.overrideSpecificValue(ac.CarPhysicsValueID.ForcelessTyres, true, ac.Wheel.All)

    -- prepare working frame
    local frame = self.frameData
    local progress = syncProgress(self)
    fillFrame(progress, self.normal or car.up, frame, true, false, true)
    self.frame = frame
    self.normal = frame.normal
    self.onTrack = frame.hit and frame.height < 2

    local vel = car.velocity
    local tangent, side = frame.tangent, frame.side
    local velLong = vel.x * tangent.x + vel.y * tangent.y + vel.z * tangent.z
    local velSide = vel.x * side.x + vel.y * side.y + vel.z * side.z
    local speed = math.sqrt(velLong * velLong + velSide * velSide)

    -- find fastest current speed from which the track ahead can be driven safely
    local reach = math.clamp(speed * speed / (2 * maxBrake), 20, 350)
    local allowed = brakingSpeed(progress, reach, cornerSpeed(frame.curvatureLat), frame.normal)

    -- find curvature of road along the preview window
    local previewD = math.max(speed * previewSeconds, 8)
    local curvature = previewCurvature(progress, previewD, frame.normal)
    local turn = curvature * previewD
    local spread = math.clamp(1 - math.abs(curvature) * wanderRadius, 0, 1)
    wanderSample.x = self.progress * sim.trackLengthM / wanderLength
    wanderSample.y = car.index * 17.3
    local line = math.perlin(wanderSample) * wanderWidth * frame.half * spread
    local pos, center = car.position, frame.center
    local e = (pos.x - center.x) * side.x + (pos.y - center.y) * side.y + (pos.z - center.z) * side.z
    local wall = math.max(math.abs(e) - trackEdgeWidth * frame.half, 0) * math.sign(e)
    local vSTarget = -(centerRate * (e - line) + trackEdgeRate * wall)
    self.accelLat = math.clamp(speed * speed * turn / previewD + (vSTarget - velSide) / previewSeconds, -80, 80) * math.clamp(speed / 6, 0, 1)
    self.accelLong = math.clamp((allowed - velLong) * speedRate, -maxBrake, maxAccel)

    -- limit speed after session finish
    if sim.isSessionFinished and self.accelLong > 0 then self.accelLong = self.accelLong * 0.1 end

    -- find and set the appropriate drift angle for the current accelerative conditions
    local driftTarget = self.onTrack and math.clamp(math.rad(driftDegreesPerG) * self.accelLat / gravAccel, -1.2, 1.2) or 0
    self.driftAngle = self.driftAngle + (driftTarget - self.driftAngle) * (1 - math.exp(-dt * driftRate))

    local gas = math.max(self.accelLong, 0) / maxAccel
    local minThrottle = config.turbojet and config.turbojet.minThrottle or 0
    cmd.gas = gas
    cmd.brake = math.max(-self.accelLong, 0) / maxBrake
    cmd.steer = math.clamp(self.accelLat / (mu * gravAccel), -1, 1)
    cmd.throttle = minThrottle + (1 - minThrottle) * gas
    cmd.afterburner = (sim.isSessionStarted and not sim.isSessionFinished and math.abs(self.driftAngle) > math.rad(burnerDegrees)) and 1 or 0

    -- set visual states
    local carSpeed = math.sqrt(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z)
    local follow = 1 - math.exp(-dt / rpmLag)
    self.wheelSpeed = (self.wheelSpeed or carSpeed) + (carSpeed - (self.wheelSpeed or carSpeed)) * follow
    local rpm
    rpm, self.gear = engineRPM(self.wheelSpeed, self.gear)
    ac.setEngineRPM(rpm)
    ac.overrideSpecificValue(ac.CarPhysicsValueID.DrivetrainEngagedGear, 1)
    ac.overrideSpecificValue(ac.CarPhysicsValueID.DrivetrainClutchOverride, 0)
    ac.setGearLabel(tostring(self.gear), true)
    ac.overrideGasInput(gas)
    ac.overrideCarState("gas", gas)
    ac.overrideCarState("brake", cmd.brake)
    ac.overrideCarState("steer", cmd.steer * -180)

    if DEBUG then
        local center = frame.center
        ac.drawDebugLine(center - frame.side * frame.half, center + frame.side * frame.half, rgbm(1, 0.8, 0, 1))
        ac.drawDebugLine(center, center + frame.normal * 3, rgbm(0.2, 0.7, 1, 1))
        ac.drawDebugLine(center, scanFrame.center, rgbm(0.6, 0.2, 1, 1))
        ac.debug("opponent.onTrack", self.onTrack)
        ac.debug("opponent.height", frame.height, 0, 2, 3)
        ac.debug("opponent.speed", velLong * 3.6, 0, 900, 0)
        ac.debug("opponent.gear", self.gear)
        ac.debug("opponent.rpm", rpm, 0, 20000, 0)
        ac.debug("opponent.allowed", allowed * 3.6, 0, 900, 0)
        ac.debug("opponent.accelLong", self.accelLong, -40, 40, 2)
        ac.debug("opponent.accelLat", self.accelLat, -40, 40, 2)
        ac.debug("opponent.offset", e, -10, 10, 2)
        ac.debug("opponent.driftDeg", math.deg(self.driftAngle), -70, 70, 2)
    end

    return cmd
end

local function solveMotion(self, frame, mass, downforceWorld)
    local normal, side, tangent = frame.normal, frame.side, frame.tangent
    local vel = car.velocity
    local velLong = vel.x * tangent.x + vel.y * tangent.y + vel.z * tangent.z
    local velLat = vel.x * side.x + vel.y * side.y + vel.z * side.z
    local velVert = vel.x * normal.x + vel.y * normal.y + vel.z * normal.z

    -- translation control
    if frame.hit then
        local h = frame.height - rideHeight
        local wn = 2 * math.pi * rideHz

        -- spring-damper as a vertical velocity target
        local vNTarget = -h * wn / (2 * rideDampRatio)
        local aN = math.max(velLong, 0) ^ 2 * frame.curvatureVertical + (vNTarget - velVert) * 2 * rideDampRatio * wn

        local wx = (tangent.x * self.accelLong + side.x * self.accelLat + normal.x * aN) * mass
        local wy = (tangent.y * self.accelLong + side.y * self.accelLat + normal.y * aN) * mass
        local wz = (tangent.z * self.accelLong + side.z * self.accelLat + normal.z * aN) * mass
        local dfx = downforceWorld and downforceWorld.x or 0
        local dfy = downforceWorld and downforceWorld.y or 0
        local dfz = downforceWorld and downforceWorld.z or 0
        local sx = wx - dfx
        local sy = wy + gravAccel * mass - dfy
        local sz = wz - dfz

        local forceNormal = math.clamp(sx * normal.x + sy * normal.y + sz * normal.z, 0, mass * rideStabilization)
        local contact = math.clamp(1 - (h - 0.15) / 0.35, 0, 1)
        local grip = mu * math.max(forceNormal, mass * gravAccel) * contact
        local forceLat = math.clamp(sx * side.x + sy * side.y + sz * side.z, -grip, grip)
        local forceLong = math.clamp(sx * tangent.x + sy * tangent.y + sz * tangent.z, -mass * maxBrake, mass * maxAccel) * contact

        forceVec.x = normal.x * forceNormal + side.x * forceLat + tangent.x * forceLong
        forceVec.y = normal.y * forceNormal + side.y * forceLat + tangent.y * forceLong
        forceVec.z = normal.z * forceNormal + side.z * forceLat + tangent.z * forceLong

        if DEBUG then
            ac.debug("opponent.forceNormal", forceNormal, 0, 80000, 0)
            ac.debug("opponent.forceLat", forceLat, -40000, 40000, 0)
            ac.debug("opponent.forceLong", forceLong, -40000, 40000, 0)
            ac.debug("opponent.contact", contact, 0, 1, 2)
        end
    end

    -- attitude control
    cross(tilt, car.up, normal)
    local cosTilt = dot(car.up, normal)
    local tiltLen = math.sqrt(tilt.x * tilt.x + tilt.y * tilt.y + tilt.z * tilt.z)
    local tiltAngle = math.atan2(tiltLen, cosTilt)
    if normalize(tilt, tilt) then
        err.x, err.y, err.z = tilt.x * tiltAngle, tilt.y * tiltAngle, tilt.z * tiltAngle
    elseif cosTilt < 0 then
        err.x, err.y, err.z = side.x * tiltAngle, side.y * tiltAngle, side.z * tiltAngle
    else
        err.x, err.y, err.z = 0, 0, 0
    end

    local follow = math.clamp(math.sqrt(velLong * velLong + velLat * velLat) / 8, 0, 1)
    local lookH = math.atan2(dot(car.look, side), dot(car.look, tangent))
    local angle = follow * (math.atan2(velLat, velLong) + self.driftAngle) - lookH
    local yaw = math.atan2(math.sin(angle), math.cos(angle))
    err.x = err.x + normal.x * yaw
    err.y = err.y + normal.y * yaw
    err.z = err.z + normal.z * yaw

    local wa = 2 * math.pi * attitudeHz
    local errGain = wa / (2 * attitudeDampRatio)
    local alphaGain = 2 * attitudeDampRatio * wa
    local along = math.max(velLong, 0)
    local cv, cl = -frame.curvatureVertical, frame.curvatureLat
    wPath.x = (side.x * cv + normal.x * cl) * along
    wPath.y = (side.y * cv + normal.y * cl) * along
    wPath.z = (side.z * cv + normal.z * cl) * along
    local w = car.angularVelocity
    alpha.x = (wPath.x + err.x * errGain - w.x) * alphaGain
    alpha.y = (wPath.y + err.y * errGain - w.y) * alphaGain
    alpha.z = (wPath.z + err.z * errGain - w.z) * alphaGain
    local aMag = math.sqrt(alpha.x * alpha.x + alpha.y * alpha.y + alpha.z * alpha.z)
    if aMag > attitudeLimit then
        local s = attitudeLimit / aMag
        alpha.x, alpha.y, alpha.z = alpha.x * s, alpha.y * s, alpha.z * s
    end

    writeInertia(mass, inertiaVec)
    local csx, csy, csz = car.side.x, car.side.y, car.side.z
    local cux, cuy, cuz = car.up.x, car.up.y, car.up.z
    local clx, cly, clz = car.look.x, car.look.y, car.look.z
    local ix = inertiaVec.x * (alpha.x * csx + alpha.y * csy + alpha.z * csz)
    local iy = inertiaVec.y * (alpha.x * cux + alpha.y * cuy + alpha.z * cuz)
    local iz = inertiaVec.z * (alpha.x * clx + alpha.y * cly + alpha.z * clz)
    torqueVec.x = csx * ix + cux * iy + clx * iz
    torqueVec.y = csy * ix + cuy * iy + cly * iz
    torqueVec.z = csz * ix + cuz * iy + clz * iz
end

function Opponent:applyForces(dt, downforceWorld)
    local frame = self.frame
    if not frame or dt <= 0 then return end

    local mass = (car.mass and car.mass > 1) and car.mass or 850
    tireSuspension(frame.normal)
    solveMotion(self, frame, mass, downforceWorld)
    if frame.hit then
        -- apply translative forces
        ac.addForce(forceOrigin, true, forceVec, false)
    end
    -- apply attitude torques
    ac.addTorque(torqueVec, false)

    -- stabilize tire temps against all the excessive sliding
    ac.shiftPatchTemperatures(ac.Wheel.All, 80, 1.0)

    -- kill tire smoke from excessive sliding
    ac.overrideTyreSmoke(ac.Wheel.All, 0, 0, 0)
end

function Opponent:reset()
    self:initialize()
end

return Opponent
