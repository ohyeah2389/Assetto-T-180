-- T-180 CSP Physics Script - Opponent Physics Module
-- Authored by ohyeah2389

local config = require("car_config")
local gravAccel = 9.81
local gravityVector = vec3(0, -gravAccel, 0)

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

-- misc
local topSpeedKmh = 1000
local mu = 14.0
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
        base = 70,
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
        local gene = math.seededRandom(name .. car.index) * 2 - 1 + skill * (g.skill or 0) + aggression * (g.aggression or 0)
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

local function engineRPM(speed, gear)
    local d = gearbox()
    local wheel = speed / d.radius
    local function at(g) return math.abs(wheel) * d.ratios[g] * d.final * 60 / (2 * math.pi) end
    local rpm = at(gear)
    if rpm > d.up and gear < #d.ratios then
        gear, rpm = gear + 1, at(gear + 1)
    elseif rpm < d.down and gear > 1 then
        gear, rpm = gear - 1, at(gear - 1)
    end
    return math.clamp(math.max(rpm, d.idle), 0, d.limit > 0 and d.limit or rpm), gear
end

local function safeUnitVector(v)
    local len = v:length()
    if len < 1e-6 then return nil end
    return v * (1 / len)
end

local function tireSuspension(normal)
    local lift = 0.5
    for i = 0, 3 do
        local w = Data.wheels[i]
        local dist = physics.raycastTrack(w.position + normal * lift, normal * -1, lift + 2)
        if dist >= 0 then
            local force = (0.4 - (dist - lift)) * tireVerticalRate - w.velocity:dot(normal) * tireVerticalDamp
            ac.addHubForce2(i, w.position, normal * math.max(force, 0))
        end
    end
end

local function cornerSpeed(curvature)
    return math.min(topSpeedKmh / 3.6, math.sqrt(cornerAccel / math.max(math.abs(curvature), 1e-6)))
end

local function wheelHit(origin, hint)
    local lift = 0.5
    local hitPos = vec3()
    local hitNor = vec3()
    if physics.raycastTrack((origin + hint * lift), (hint * -1), (lift + 5), hitPos, hitNor) < 0 then return nil end
    local hitNorSafe = safeUnitVector(hitNor)
    if not hitNorSafe then return nil end
    if hitNorSafe:dot(hint) < 0 then hitNorSafe = hitNorSafe * -1 end
    if hitNorSafe:dot(hint) < 0.7 then return nil end
    return vec3(hitPos.x, hitPos.y, hitPos.z), hitNorSafe
end

local function planeNormal(pts, hint)
    if #pts < 3 then return nil end
    local x, y, z = 0, 0, 0
    for i = 1, #pts do
        local a = pts[i]
        local b = pts[i % #pts + 1]
        x = x + (a.y - b.y) * (a.z + b.z)
        y = y + (a.z - b.z) * (a.x + b.x)
        z = z + (a.x - b.x) * (a.y + b.y)
    end
    local n = safeUnitVector(vec3(x, y, z))
    if n and n:dot(hint) < 0 then n = n * -1 end
    if not n or n:dot(hint) < 0.35 then return nil end
    return n
end

local box
local function inertia(mass)
    box = box or ac.INIConfig.carData(car.index, "car.ini"):get("BASIC", "INERTIA", vec3(1.5, 0.8, 3.8))
    local k = mass / 12
    return vec3(k * (box.y ^ 2 + box.z ^ 2), k * (box.x ^ 2 + box.z ^ 2), k * (box.x ^ 2 + box.y ^ 2))
end

--MARK: Opponent

local Opponent = class("Opponent")

function Opponent:initialize()
    self.normal = nil
    self.progress = nil
    self.frame = nil
    self.accelLong, self.accelLat = 0, 0
    self.driftAngle = 0
    self.gear = 1
    self.wheelSpeed = nil
    self.onTrack = false
    self.command = {
        gas = 0,
        brake = 0,
        steer = 0,
        throttle = 0,
        afterburner = 0
    }
end

function Opponent:track()
    local length = math.max(sim.trackLengthM or 1, 1)
    local p = self.progress
    if p then
        local here = ac.trackProgressToWorldCoordinate(p % 1)
        local offset = car.position - here
        local t = safeUnitVector(ac.trackProgressToWorldCoordinate(p + 6 / length) - here)
        if t and offset:length() < 40 then
            self.progress = ((p + offset:dot(t) / length) % 1)
            return self.progress
        end
    end
    self.progress = car.splinePosition or 0
    return self.progress
end

function Opponent:ahead(meters)
    return ((self.progress + meters / math.max(sim.trackLengthM or 1, 1)) % 1)
end

function Opponent:sample(progress, hint, rayAt)
    local length = math.max(sim.trackLengthM or 1, 1)
    local here = ac.trackProgressToWorldCoordinate(progress)
    local step = 75
    local behind = ac.trackProgressToWorldCoordinate(progress - step / length)
    local ahead = ac.trackProgressToWorldCoordinate(progress + step / length)
    local k = ((safeUnitVector(ahead - here) or vec3()) - (safeUnitVector(here - behind) or vec3())):length() / step
    step = math.clamp(0.15 / math.max(k, 1e-6), 5, 50)
    behind = ac.trackProgressToWorldCoordinate(progress - step / length)
    ahead = ac.trackProgressToWorldCoordinate(progress + step / length)
    local tangent = safeUnitVector(ahead - behind) or vec3(0, 0, 1)
    local normal = safeUnitVector(hint - tangent * hint:dot(tangent)) or vec3(0, 1, 0)

    local height = -1
    local hit = false
    if rayAt then
        local origin = rayAt == "car" and car.position or here
        local s0 = safeUnitVector(normal:cross(tangent, vec3())) or vec3(1, 0, 0)
        local pts, sum, nsum = {}, vec3(0, 0, 0), vec3(0, 0, 0)
        for _, c in ipairs({{ 1, 1 }, { 1, -1 }, { -1, -1 }, { -1, 1 }}) do
            local point, hitNormal = wheelHit(origin + tangent * (c[1] * 1.7) + s0 * (c[2] * 0.9), normal)
            if point then
                pts[#pts + 1] = point
                sum = sum + point
                nsum = nsum + hitNormal
            end
        end
        local n = planeNormal(pts, normal) or (#pts > 0 and safeUnitVector(nsum) or nil)
        if n then
            normal = n
            height = (origin - sum * (1 / #pts)):dot(n)
            hit = true
        end
    end

    local side = safeUnitVector(normal:cross(tangent, vec3())) or vec3(1, 0, 0)
    tangent = safeUnitVector(side:cross(normal, vec3())) or tangent
    local bend = ((safeUnitVector(ahead - here) or tangent) - (safeUnitVector(here - behind) or tangent)) * (1 / step)
    local widths = ac.getTrackAISplineSides(progress)
    local leftW = math.abs(widths.x)
    local rightW = math.abs(widths.y)

    return {
        tangent = tangent,
        normal = normal,
        side = side,
        center = here + side * ((rightW - leftW) * 0.5),
        half = math.max((leftW + rightW) * 0.5, 1),
        curvatureLat = bend:dot(side),
        curvatureVertical = bend:dot(normal),
        height = height,
        hit = hit,
    }
end

function Opponent:update(dt)
    ac.awakeCarPhysics()

    -- disable system pre-race
    if (dt <= 0) or (not sim.isSessionStarted) or (not ac.hasTrackSpline()) then
        self.frame, self.onTrack = nil, true
        self.command = { gas = 0, brake = 1, steer = 0, throttle = 0, afterburner = 0 }
        ac.overrideCarState("brake", 1)
        return self.command
    end

    -- passivate brakes, tires
    ac.overrideBrakesTorque(ac.Wheel.All, 0, 0, 0)
    ac.overrideSpecificValue(ac.CarPhysicsValueID.ForcelessTyres, true, ac.Wheel.All)

    -- prepare working frame
    local frame = self:sample(self:track(), self.normal or car.up, "car")
    self.frame = frame
    self.normal = frame.normal
    self.onTrack = frame.hit and frame.height < 2

    local velLong = car.velocity:dot(frame.tangent)
    local velSide = car.velocity:dot(frame.side)
    local speed = math.sqrt(velLong * velLong + velSide * velSide)

    -- find fastest current speed from which the track ahead can be driven safely
    local reach = math.clamp(speed * speed / (2 * maxBrake), 20, 350)
    local allowed, walk = cornerSpeed(frame.curvatureLat), frame.normal
    for d = reach / 16, reach, reach / 16 do
        local s = self:sample(self:ahead(d), walk)
        walk = s.normal
        allowed = math.min(allowed, math.sqrt(cornerSpeed(s.curvatureLat) ^ 2 + 2 * maxBrake * d))
    end

    -- find curvature of road along the preview window
    local previewD = math.max(speed * previewSeconds, 8)
    local curvature = 0
    local walk2 = frame.normal
    local preview = frame
    for i = 1, 4 do
        preview = self:sample(self:ahead(previewD * (i - 0.5) / 4), walk2, "road")
        walk2 = preview.normal
        curvature = curvature + preview.curvatureLat / 4
    end
    local turn = curvature * previewD
    local spread = math.clamp(1 - math.abs(curvature) * wanderRadius, 0, 1)
    local line = math.perlin(vec2(self.progress * sim.trackLengthM / wanderLength, car.index * 17.3)) * wanderWidth * frame.half * spread
    local e = (car.position - frame.center):dot(frame.side)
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
    self.command = {
        gas = gas,
        brake = math.max(-self.accelLong, 0) / maxBrake,
        steer = math.clamp(self.accelLat / (mu * gravAccel), -1, 1),
        throttle = minThrottle + (1 - minThrottle) * gas,
        afterburner = (sim.isSessionStarted and not sim.isSessionFinished and math.abs(self.driftAngle) > math.rad(burnerDegrees)) and 1 or 0,
    }

    -- set visual states
    local carSpeed = car.velocity:length()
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
    ac.overrideCarState("brake", self.command.brake)
    ac.overrideCarState("steer", self.command.steer)

    if DEBUG then
        local center = frame.center
        ac.drawDebugLine(center - frame.side * frame.half, center + frame.side * frame.half, rgbm(1, 0.8, 0, 1))
        ac.drawDebugLine(center, center + frame.normal * 3, rgbm(0.2, 0.7, 1, 1))
        ac.drawDebugLine(center, preview.center, rgbm(0.6, 0.2, 1, 1))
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

    return self.command
end

function Opponent:applyForces(dt, downforceWorld, thrustWorld)
    local frame = self.frame
    if not frame or dt <= 0 then return end

    local mass = (car.mass and car.mass > 1) and car.mass or 850
    local normal, side, tangent = frame.normal, frame.side, frame.tangent
    tireSuspension(normal)
    local vel = car.velocity
    local velLong, velLat, velVert = vel:dot(tangent), vel:dot(side), vel:dot(normal)

    -- translation control
    if frame.hit then
        local h = frame.height - rideHeight
        local wn = 2 * math.pi * rideHz

        -- spring-damper as a vertical velocity target
        local vNTarget = -h * wn / (2 * rideDampRatio)
        local aN = math.max(velLong, 0) ^ 2 * frame.curvatureVertical + (vNTarget - velVert) * 2 * rideDampRatio * wn

        local want = (tangent * self.accelLong + side * self.accelLat + normal * aN) * mass
        local servo = want - gravityVector * mass - (downforceWorld or vec3(0, 0, 0)) - (thrustWorld or vec3(0, 0, 0))

        local forceNormal = math.clamp(servo:dot(normal), 0, mass * rideStabilization)

        local contact = math.clamp(1 - (h - 0.15) / 0.35, 0, 1)
        local grip = mu * math.max(forceNormal, mass * gravAccel) * contact

        local forceLat = math.clamp(servo:dot(side), -grip, grip)
        local forceLong = math.clamp(servo:dot(tangent), -mass * maxBrake, mass * maxAccel) * contact

        -- apply translative forces
        ac.addForce(vec3(0, 0, 0), true, normal * forceNormal + side * forceLat + tangent * forceLong, false)

        if DEBUG then
            ac.debug("opponent.forceNormal", forceNormal, 0, 80000, 0)
            ac.debug("opponent.forceLat", forceLat, -40000, 40000, 0)
            ac.debug("opponent.forceLong", forceLong, -40000, 40000, 0)
            ac.debug("opponent.contact", contact, 0, 1, 2)
        end
    end

    -- attitude control
    local tilt = car.up:cross(normal, vec3())
    local cosTilt = car.up:dot(normal)
    local axis = safeUnitVector(tilt) or (cosTilt < 0 and side or nil)
    local err = axis and axis * math.atan2(tilt:length(), cosTilt) or vec3(0, 0, 0)
    local follow = math.clamp(math.sqrt(velLong * velLong + velLat * velLat) / 8, 0, 1)
    local lookH = math.atan2(car.look:dot(side), car.look:dot(tangent))
    local angle = follow * (math.atan2(velLat, velLong) + self.driftAngle) - lookH
    err = err + normal * math.atan2(math.sin(angle), math.cos(angle))

    local wa = 2 * math.pi * attitudeHz
    local wWorld = car.angularVelocity
    local wPath = (side * -frame.curvatureVertical + normal * frame.curvatureLat) * math.max(velLong, 0)
    local alpha = (wPath + err * (wa / (2 * attitudeDampRatio)) - wWorld) * (2 * attitudeDampRatio * wa)
    local aMag = alpha:length()
    if aMag > attitudeLimit then alpha = alpha * (attitudeLimit / aMag) end

    local I = inertia(mass)

    -- apply attitude torques
    ac.addTorque(car.side * (I.x * alpha:dot(car.side)) + car.up * (I.y * alpha:dot(car.up)) + car.look * (I.z * alpha:dot(car.look)), false)

    -- stabilize tire temps against all the excessive sliding
    ac.shiftPatchTemperatures(ac.Wheel.All, 80, 1.0)

    -- kill tire smoke from excessive sliding
    ac.overrideTyreSmoke(ac.Wheel.All, 0, 0, 0)
end

function Opponent:reset()
    self:initialize()
end

return Opponent
