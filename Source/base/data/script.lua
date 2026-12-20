-- T-180 CSP Physics Script - Main Module
-- Authored by ohyeah2389

DEBUG = ac.getCarName(car.index) == "T-180 Chassis DEV"
DEBUG_PERFTRACKER = false

Data = ac.accessCarPhysics() or {}
Physics = ac.getCarPhysics(car.index) or {}
Sim = ac.getSim() or {}

local config = require('car_config')
local state = require('script_state')
local controls = require('script_controls')
local helpers = require('script_helpers')
local Telemetry = require('script_telemetry')
local JumpJacks = require('script_jumpjack')
local CustomDrivetrain = require('script_customDrivetrain')
local PerfTracker = require('script_perfTracker')
local Opponent = require('script_opponent')

local wheelSteerControllerSetup = ac.getScriptSetupValue("STEER_CONTROLLER_MODEL") or refnumber(0)
local wheelSteerControllerLoaders = {
    function() return require('script_wheelsteerctrlr')() end,
    function() return require('script_wheelsteerctrlr_v2')() end,
    function() return require('script_wheelsteerctrlr_active')() end,
}
local wheelSteerControllers = {}

local function getWheelSteerController()
    local i = wheelSteerControllerSetup.value
    if not wheelSteerControllerLoaders[i] then return nil end
    wheelSteerControllers[i] = wheelSteerControllers[i] or wheelSteerControllerLoaders[i]()
    return wheelSteerControllers[i]
end

local ActiveSuspension = nil
if not config.misc.traditionalSteering then
    ActiveSuspension = require('script_activesusp')
end

local aiDriver = Opponent({})

local linkageRatioSetup = ac.getScriptSetupValue("LINKAGE_RATIO") or refnumber(0)
local steeringRangeSetup = ac.getScriptSetupValue("STEERING_RANGE") or refnumber(180)
local cornerAfterburnerLevel = ac.getScriptSetupValue("CORNER_AFTERBURNER_LEVEL") or refnumber(10)
local cornerTurbineOnClutch = ac.getScriptSetupValue("CORNER_TURBINE_ON_CLUTCH") or refnumber(1)

-- Configure jump jacks
local jumpJackSystem = JumpJacks({
    jacks = {
        frontLeft = {
            length = 1.2,
            baseForce = 60000,
            position = vec3(-0.8, 0.18, 0.77)
        },
        frontRight = {
            length = 1.2,
            baseForce = 60000,
            position = vec3(0.8, 0.18, 0.77)
        },
        rearLeft = {
            length = 1.2,
            baseForce = 60000,
            position = vec3(-0.8, 0.18, -0.77)
        },
        rearRight = {
            length = 1.2,
            baseForce = 60000,
            position = vec3(0.8, 0.18, -0.77)
        }
    }
})


local activeSusp = ActiveSuspension and ActiveSuspension() or nil

-- Load and init turbojet engine(s)
local TurbojetEngine = require('script_turbojet')
local turbojetCenter = nil
local turbojetLeft = nil
local turbojetRight = nil

if config.turbojet.present then
    if config.turbojet.type == "single" then
        turbojetCenter = TurbojetEngine({ id = 'single' })
    elseif config.turbojet.type == "dual" then
        turbojetLeft = TurbojetEngine({
            id = 'left',
            thrustApplicationPoint = config.turbojet.leftEngineThrustApplicationPoint
        })
        turbojetRight = TurbojetEngine({
            id = 'right',
            thrustApplicationPoint = config.turbojet.rightEngineThrustApplicationPoint
        })
    end
end

-- Load and init turboshaft engine(s)
local TurboshaftEngine = require('script_turboshaft')
local turboshaftFront = nil
local turboshaftRear = nil
local drivetrainFront = nil
local drivetrainRear = nil

if config.turboshaft.present then
    turboshaftFront = TurboshaftEngine('front')
    turboshaftRear = TurboshaftEngine('rear')
    drivetrainFront = CustomDrivetrain({
        drivenWheels = { ac.Wheel.FrontLeft, ac.Wheel.FrontRight },
        id = "front",
        clutchEngageRate = 3,
        finalDriveRatio = 4
    })
    drivetrainRear = CustomDrivetrain({
        drivenWheels = { ac.Wheel.RearLeft, ac.Wheel.RearRight },
        id = "rear",
        clutchEngageRate = 2,
        finalDriveRatio = 3
    })
end

-- Load and init turbothruster
local Turbothruster = require('script_turbothruster')
local turbothrusterCenter = nil

if config.turbothruster and config.turbothruster.present then
    turbothrusterCenter = Turbothruster({ id = 'single' })
end


-- Initialize perfTracker, passing turbine references
local turbineInstances = {}
if config.turbojet.present then
    if config.turbojet.type == "single" then
        turbineInstances.center = turbojetCenter
    elseif config.turbojet.type == "dual" then
        turbineInstances.left = turbojetLeft
        turbineInstances.right = turbojetRight
    end
elseif config.turboshaft.present then
    turbineInstances.front = turboshaftFront
    turbineInstances.rear = turboshaftRear
elseif config.turbothruster and config.turbothruster.present then
    turbineInstances.center = turbothrusterCenter
end

local perfTracker = DEBUG_PERFTRACKER and PerfTracker(turbineInstances)

-- Run every time the car resets (reset to pits, teleport, etc.)
---@diagnostic disable-next-line: duplicate-set-field
function script.reset()
    local steerCtrlr = getWheelSteerController()
    if steerCtrlr then steerCtrlr:reset() end

    jumpJackSystem:reset()

    if perfTracker then perfTracker:reset() end

    if config.turbojet.present then
        if config.turbojet.type == "single" and turbojetCenter then
            turbojetCenter:reset()
        elseif config.turbojet.type == "dual" and turbojetLeft and turbojetRight then
            turbojetLeft:reset()
            turbojetRight:reset()
        end
    end

    if config.turboshaft.present and turboshaftFront then
        turboshaftFront:reset()
        if turboshaftRear then turboshaftRear:reset() end
    end

    if turbothrusterCenter then turbothrusterCenter:reset() end

    if activeSusp then
        activeSusp:reset()
    end

    aiDriver:reset()
end

local aeroOrigin = vec3()
local aeroDir = vec3()
local downforceWorld = vec3()
local downforceLocal = vec3(0, 0, 0)
local forceOrigin = vec3(0, 0, 0)
local rollOriginL = vec3(-10, 0, 0)
local rollOriginR = vec3(10, 0, 0)
local rollForceL = vec3(0, 0, 0)
local rollForceR = vec3(0, 0, 0)
local thrustAngleCos = math.cos(math.rad(config.turbojet.thrustAngle or 0))

local function wheelLongForce(w, fx, fy, fz)
    local lx, ly, lz = w.look.x, w.look.y, w.look.z
    local sx, sy, sz = w.side.x, w.side.y, w.side.z
    return (lx * fx + ly * fy + lz * fz) * w.fx + (sx * fx + sy * fy + sz * fz) * w.fy
end

local function longitudinalWheelForce(forward)
    local fx, fy, fz = forward.x, forward.y, forward.z
    local wheels = Data.wheels
    return wheelLongForce(wheels[0], fx, fy, fz)
        + wheelLongForce(wheels[1], fx, fy, fz)
        + wheelLongForce(wheels[2], fx, fy, fz)
        + wheelLongForce(wheels[3], fx, fy, fz)
end

-- Run a manual reset on script start before registering the loop to clear out all systems and to check their resets work
script.reset()

-- Run by game every physics tick (333 Hz)
---@diagnostic disable-next-line: duplicate-set-field
function script.update(dt)
    local controlPedal = 1 - (Data.clutch or 0)
    local aiCommand = nil

    if car.isAIControlled then -- If car is AI-controlled (not the player car) then...
        aiCommand = aiDriver:update(dt) -- ...run the AI control system
    else -- Car must be the player's, so...
        -- Prime controls table with current inputs
        controls.update()

        -- Run jump jack system
        jumpJackSystem:update({
            frontLeft = state.jumpJackSystem.jackFL.active,
            frontRight = state.jumpJackSystem.jackFR.active,
            rearLeft = state.jumpJackSystem.jackRL.active,
            rearRight = state.jumpJackSystem.jackRR.active
        }, dt)

        -- Run selected wheel steering controller code, its FFB algo, and update its setup values if we're in the pits
        local steerCtrlr = getWheelSteerController()
        if steerCtrlr then
            if Sim.isInMainMenu then steerCtrlr:updateSetupValues() end
            steerCtrlr:update(dt)
            local ffb = steerCtrlr.ffb(steerCtrlr, dt)
            if ffb and ffb == ffb then -- Check if value exists and is not NaN
                ac.setSteeringFFB(ffb)
            end
        end
    end

    -- If we're off the ground (no wheels have load), then decrease the main throttle, otherwise car will pitch down too much in flight
    local wheelsOnGroundMultiplier = math.remap(math.saturateN(Data.wheels[0].load + Data.wheels[1].load + Data.wheels[2].load + Data.wheels[3].load), 0, 1, 0.5, 1)
    if aiCommand then
        wheelsOnGroundMultiplier = aiDriver.onRibbon and 1 or 0.5
    end

    -- Run turbojet system if we have one
    if config.turbojet.present then
        if config.turbojet.type == "single" and turbojetCenter then
            local fuel = turbojetCenter.fuelPumpEnabled and 1 or 0
            if aiCommand then
                turbojetCenter.targetThrottle = aiCommand.throttle * wheelsOnGroundMultiplier * fuel
                turbojetCenter.targetThrottleAfterburner = (aiCommand.afterburner or 0) * fuel
            else
                -- Determine throttle
                local driftAngle = math.atan2(Data.localVelocity.x, Data.localVelocity.z) * helpers.mapRange(Data.speedKmh, 2, 20, 0.1, 1, true)
                local baseThrottle = helpers.mapRange(Data.gas * helpers.mapRange(math.abs(driftAngle), math.rad(config.turbojet.helperStartAngle), math.rad(config.turbojet.helperEndAngle), 0, 1, true), 0, 1, config.turbojet.minThrottle, 1, true)
                local clutchDepressed = (1 - Data.clutch) > 0.01 and not (car.isInPit or Sim.isInMainMenu)
                local clutchFactor = (clutchDepressed and (1 - Data.clutch) or 0) ^ 0.2
                local gasFactor = Data.gas * 0.4
                if cornerTurbineOnClutch.value ~= 0 then
                    baseThrottle = math.max(baseThrottle, clutchFactor)
                end
                baseThrottle = math.min(math.max(baseThrottle, gasFactor), 1) * fuel

                -- Set throttles
                if controls.turbine.burner:down() and turbojetCenter.fuelPumpEnabled then
                    turbojetCenter.targetThrottle = 1
                    if turbojetCenter.throttle > 0.9 then
                        turbojetCenter.targetThrottleAfterburner = 1
                    else
                        turbojetCenter.targetThrottleAfterburner = 0
                    end
                else
                    local clutchAfterburner = (cornerTurbineOnClutch.value ~= 0 and clutchFactor > 0.95) and (cornerAfterburnerLevel.value / 10) or 0
                    turbojetCenter.targetThrottleAfterburner = clutchAfterburner * fuel
                    turbojetCenter.targetThrottle = baseThrottle * wheelsOnGroundMultiplier
                end
            end

            -- Update turbine
            turbojetCenter.fuelPumpEnabled = state.turbine.fuelPumpEnabled
            turbojetCenter:update(dt)

            -- Set controller channels
            Data.controllerInputs[8] = helpers.mapRange(turbojetCenter.throttle, config.turbojet.minThrottle, 1, 0, 1, true)                     -- throttle
            Data.controllerInputs[9] = helpers.mapRange(turbojetCenter.thrust, 1000, 8000, 0, 1, true)                                           -- thrust
            Data.controllerInputs[10] = turbojetCenter.shaft.angularSpeed * 60 / (2 * math.pi)                                                   -- rpm
            Data.controllerInputs[11] = turbojetCenter.fuelPumpEnabled and 1 or 0                                                                -- fuel pump enabled
            Data.controllerInputs[12] = helpers.mapRange(turbojetCenter.thrustAfterburner, 0, 2000, 0, 1, true)                                  -- burner throttle
            Data.controllerInputs[18] = helpers.mapRange(math.max(turbojetCenter.heatFrame, turbojetCenter.heatCore / 2), 700, 1000, 0, 1, true) -- damage

            -- Set heat controller channels
            Data.controllerInputs[21] = turbojetCenter.heatCore
            Data.controllerInputs[22] = turbojetCenter.heatFrame
        elseif config.turbojet.type == "dual" and turbojetLeft and turbojetRight then
            -- Set throttles
            local gas = aiCommand and aiCommand.gas or Data.gas
            local steer = aiCommand and aiCommand.steer or Data.steer
            turbojetLeft.targetThrottle = math.clamp(gas + helpers.mapRange(steer, 0, 0.4, 0, 0.5, true) - helpers.mapRange(steer, -0.4, 0, 0.25, 0, true), config.turbojet.minThrottle, 1)
            turbojetRight.targetThrottle = math.clamp(gas + helpers.mapRange(steer, -0.4, 0, 0.5, 0, true) - helpers.mapRange(steer, 0, 0.4, 0, 0.25, true), config.turbojet.minThrottle, 1)
            if aiCommand then
                turbojetLeft.targetThrottle = turbojetLeft.targetThrottle * wheelsOnGroundMultiplier
                turbojetRight.targetThrottle = turbojetRight.targetThrottle * wheelsOnGroundMultiplier
                turbojetLeft.targetThrottleAfterburner = aiCommand.afterburner or 0
                turbojetRight.targetThrottleAfterburner = aiCommand.afterburner or 0
            else
                turbojetLeft.targetThrottleAfterburner = helpers.mapRange(turbojetLeft.targetThrottle, 0.5, 1.0, 0.0, 1.0, true)
                turbojetRight.targetThrottleAfterburner = helpers.mapRange(turbojetRight.targetThrottle, 0.5, 1.0, 0.0, 1.0, true)
            end

            -- Update turbines
            turbojetLeft.fuelPumpEnabled = state.turbine.fuelPumpEnabled
            turbojetRight.fuelPumpEnabled = state.turbine.fuelPumpEnabled
            turbojetLeft:update(dt)
            turbojetRight:update(dt)

            -- Clear their temperature (for now)
            turbojetLeft.heatFrame = 0
            turbojetLeft.heatCore = 0
            turbojetRight.heatFrame = 0
            turbojetRight.heatCore = 0

            -- Set controller channels
            Data.controllerInputs[8] = helpers.mapRange(turbojetLeft.throttle, config.turbojet.minThrottle, 1, 0, 1, true)   -- throttle
            Data.controllerInputs[9] = helpers.mapRange(turbojetLeft.thrust, 1000, 8000, 0, 1, true)                         -- thrust
            Data.controllerInputs[10] = turbojetLeft.shaft.angularSpeed * 60 / (2 * math.pi)                                 -- rpm
            Data.controllerInputs[11] = turbojetLeft.fuelPumpEnabled and 1 or 0                                              -- fuel pump enabled
            Data.controllerInputs[12] = helpers.mapRange(turbojetLeft.thrustAfterburner, 0, 2000, 0, 1, true)                -- burner throttle
            Data.controllerInputs[13] = helpers.mapRange(turbojetRight.throttle, config.turbojet.minThrottle, 1, 0, 1, true) -- secondary throttle
            Data.controllerInputs[14] = helpers.mapRange(turbojetRight.thrust, 1000, 8000, 0, 1, true)                       -- secondary thrust
            Data.controllerInputs[15] = turbojetRight.shaft.angularSpeed * 60 / (2 * math.pi)                                -- secondary rpm
            Data.controllerInputs[16] = turbojetRight.fuelPumpEnabled and 1 or 0                                             -- secondary fuel pump enabled
            Data.controllerInputs[17] = helpers.mapRange(turbojetRight.thrustAfterburner, 0, 2000, 0, 1, true)               -- secondary burner throttle

            -- Set controller channels for damage
            Data.controllerInputs[18] = helpers.mapRange(math.max(turbojetLeft.heatFrame, turbojetLeft.heatCore / 2), 700, 1000, 0, 1, true)   -- damage
            Data.controllerInputs[19] = helpers.mapRange(math.max(turbojetRight.heatFrame, turbojetRight.heatCore / 2), 700, 1000, 0, 1, true) -- secondary damage

            -- Set heat controller channels
            Data.controllerInputs[21] = math.max(turbojetLeft.heatCore, turbojetRight.heatCore)
            Data.controllerInputs[22] = math.max(turbojetLeft.heatFrame, turbojetRight.heatFrame)

            -- Common updates
            ac.overrideTurboBoost(0, 0, 0)
            ac.overrideEngineTorque(0)
            ac.overrideCarState('limiter', 38000 / 4)
            ac.setEngineRPM(0)
            Data.requestedGearIndex = 1
        end
    end

    -- Run turboshaft system if we have one
    if config.turboshaft.present then
        if config.turboshaft.type == "dual" and turboshaftFront and turboshaftRear and drivetrainFront and drivetrainRear then
            -- Update drivetrains first to calculate slip
            local slipFront = (Data.wheels[ac.Wheel.FrontLeft].ndSlip + Data.wheels[ac.Wheel.FrontRight].ndSlip) / 2
            local slipRear = (Data.wheels[ac.Wheel.RearLeft].ndSlip + Data.wheels[ac.Wheel.RearRight].ndSlip) / 2

            local overLimitFront = math.max(0, slipFront - 1) * 0.02
            local overLimitRear = math.max(0, slipRear - 1) * 0.02

            if DEBUG then
                ac.debug("slipFront", slipFront)
                ac.debug("slipRear", slipRear)
                ac.debug("overLimitFront", overLimitFront)
                ac.debug("overLimitRear", overLimitRear)
            end

            -- Set turbine throttles
            if aiCommand then
                turboshaftFront.throttle = (aiCommand.throttle or 0) * wheelsOnGroundMultiplier
                turboshaftRear.throttle = (aiCommand.throttle or 0) * wheelsOnGroundMultiplier
            else
                turboshaftFront.throttle = math.clamp(Data.gas + (ac.isControllerGearUpPressed() and 0.75 or 0) - overLimitFront, 0, 1)
                turboshaftRear.throttle = math.clamp(Data.gas + (ac.isControllerGearDownPressed() and 0.75 or 0) - overLimitRear, 0, 1)
            end

            -- Update turbines and get damage values
            local frontDamage = turboshaftFront:update(dt)
            local rearDamage = turboshaftRear:update(dt)

            -- Update controller channels for front turbine
            Data.controllerInputs[13] = turboshaftFront.throttle
            Data.controllerInputs[14] = turboshaftFront.fuelSystem.actualFuelFlow / turboshaftFront.fadec.maxFuelFlow
            Data.controllerInputs[15] = ((turboshaftFront.gasTurbine.angularSpeed * 60 / (2 * math.pi)) or 0) * (10000 / 45000)
            Data.controllerInputs[16] = turboshaftFront.fuelSystem.pumpEnabled and 1 or 0
            Data.controllerInputs[17] = turboshaftFront.afterburner.throttleAfterburner
            Data.controllerInputs[18] = frontDamage

            -- Update controller channels for rear turbine
            Data.controllerInputs[8] = turboshaftRear.throttle
            Data.controllerInputs[9] = turboshaftRear.fuelSystem.actualFuelFlow / turboshaftRear.fadec.maxFuelFlow
            Data.controllerInputs[10] = ((turboshaftRear.gasTurbine.angularSpeed * 60 / (2 * math.pi)) or 0) * (10000 / 45000)
            Data.controllerInputs[11] = turboshaftRear.fuelSystem.pumpEnabled and 1 or 0
            Data.controllerInputs[12] = turboshaftRear.afterburner.throttleAfterburner
            Data.controllerInputs[19] = rearDamage

            -- Set heat controller channels
            Data.controllerInputs[21] = turboshaftRear.sensors.turbineInletTemp
            Data.controllerInputs[22] = turboshaftRear.gasTurbine.angularSpeed

            -- Collect warnings and cautions
            local allWarnings = {}
            local allCautions = {}
            for _, warning in ipairs(turboshaftFront.warnings) do
                table.insert(allWarnings, "FRONT: " .. warning)
            end
            for _, caution in ipairs(turboshaftFront.cautions) do
                table.insert(allCautions, "FRONT: " .. caution)
            end
            for _, warning in ipairs(turboshaftRear.warnings) do
                table.insert(allWarnings, "REAR: " .. warning)
            end
            for _, caution in ipairs(turboshaftRear.cautions) do
                table.insert(allCautions, "REAR: " .. caution)
            end

            -- Display warnings and cautions
            if #allWarnings > 0 then
                ac.setMessage("MASTER WARNING", table.concat(allWarnings, ", "))
            elseif #allCautions > 0 then
                ac.setMessage("MASTER CAUTION", table.concat(allCautions, ", "))
            end

            -- Common updates
            ac.overrideTurboBoost(0, 0, 0)
            ac.overrideEngineTorque(0)
            ac.overrideCarState('limiter', 38000 / 4)
            ac.setEngineRPM(0)
            Data.requestedGearIndex = 1

            -- Update drivetrains with turbine output
            local frontFeedback = drivetrainFront:update(turboshaftFront.outputRPM, turboshaftFront.outputTorque, math.clamp(turboshaftFront.throttle - Data.brake, 0, 1), dt)
            local rearFeedback = drivetrainRear:update(turboshaftRear.outputRPM, turboshaftRear.outputTorque, math.clamp(turboshaftRear.throttle - Data.brake, 0, 1), dt)
            turboshaftFront.feedbackTorque = frontFeedback
            turboshaftRear.feedbackTorque = rearFeedback
        elseif turboshaftFront and drivetrainRear then
            turboshaftFront.throttle = aiCommand and ((aiCommand.throttle or 0) * wheelsOnGroundMultiplier) or Data.gas
            turboshaftFront:update(dt)

            -- Update controller channels
            Data.controllerInputs[8] = turboshaftFront.throttle
            Data.controllerInputs[9] = helpers.mapRange(turboshaftFront.outputTorque, 0, 2000, 0, 1, true)
            Data.controllerInputs[10] = turboshaftFront.outputRPM / 2.5
            Data.controllerInputs[11] = turboshaftFront.afterburner.throttleAfterburner
            Data.controllerInputs[12] = turboshaftFront.throttleAfterburner

            -- Common updates
            ac.overrideTurboBoost(0, 0, 0)
            ac.overrideEngineTorque(0)
            ac.overrideCarState('limiter', 38000 / 4)
            ac.setEngineRPM(turboshaftFront.outputRPM * 0.4)

            -- Update drivetrains with turbine output
            local drivetrainFeedback = drivetrainRear:update(turboshaftFront.outputRPM, turboshaftFront.outputTorque, Data.clutch, dt)
            turboshaftFront.feedbackTorque = drivetrainFeedback
        end
    end

    -- Run turbothruster system if we have one
    if turbothrusterCenter then turbothrusterCenter:update(dt) end

    -- If we're drifting backwards, don't allow clutch input
    if state.control.driftInversion then Data.clutch = 0 end

    -- If the rear-mechanical-steer linkage ratio setup option exists, transmit it over its controller channel
    if linkageRatioSetup then Data.controllerInputs[20] = linkageRatioSetup.value end

    -- If we have the active suspension module, run its code
    if activeSusp then activeSusp:update(dt) end

    -- If we have the performance tracker, run its code
    if perfTracker then perfTracker:update(dt) end

    -- Synthetic downforce code:

    -- Find the car's ride height
    local up = Data.up
    local pos = Data.position
    aeroOrigin.x = pos.x + up.x * 0.4
    aeroOrigin.y = pos.y + up.y * 0.4
    aeroOrigin.z = pos.z + up.z * 0.4
    aeroDir.x, aeroDir.y, aeroDir.z = -up.x, -up.y, -up.z
    local rideHeightSensor = physics.raycastTrack(aeroOrigin, aeroDir, 2.0)

    -- Determine if the car is close enough to the ground for the downforce to take effect, else fade it out
    local suctionMult = math.clamp(math.remap(rideHeightSensor, 0.5, 2.0, 1, 0), 0, 1) * (rideHeightSensor == -1 and 0 or 1)

    -- Decrease downforce if the ride height is TOO low (stalling, combats "clipping")
    local suctionStalling = math.clamp(math.remap(rideHeightSensor, 0.4, 0.5, 0, 1), -1, 1) * (rideHeightSensor == -1 and 0 or 1)
    if aiCommand then suctionStalling = math.max(suctionStalling, 0) end

    -- Starting level of downforce
    local aeroForceBase = -150

    -- Find the speed of the car in its XZ plane
    local velocityMagnitude = math.sqrt(Data.localVelocity.x * Data.localVelocity.x + Data.localVelocity.z * Data.localVelocity.z)

    -- Find the direction of the car in its XZ plane
    local forwardAngle = math.atan2(Data.localVelocity.x, Data.localVelocity.z)

    -- Set how much force remains at 90 degrees (0.0 = full dropoff, 1.0 = no dropoff)
    local directionalDropoff = 1.0

    -- Fade out the downforce with a cosine curve
    local cosineDropoff = math.lerp(directionalDropoff, 1.0, math.abs(math.cos(forwardAngle)))

    -- Final downforce magnitude product
    local aeroForce = aeroForceBase * velocityMagnitude * cosineDropoff * suctionMult * suctionStalling

    -- Apply the downforce to the car
    local carUp = car.up
    downforceWorld.x = carUp.x * aeroForce
    downforceWorld.y = carUp.y * aeroForce
    downforceWorld.z = carUp.z * aeroForce
    downforceLocal.y = aeroForce
    ac.addForce(forceOrigin, true, downforceLocal, true)

    if aiCommand then
        aiDriver:applyForces(dt, downforceWorld)
    end

    local jet = turbojetCenter or turbojetLeft
    local coreThrust = (jet and jet.thrust or 0) + (turbojetRight and turbojetRight.thrust or 0)
    local afterburnerThrust = (jet and jet.thrustAfterburner or 0) + (turbojetRight and turbojetRight.thrustAfterburner or 0)
    local wheelForce = longitudinalWheelForce(Data.look)
    Telemetry.publish(
        jet and jet.shaft.angularSpeed * 60 / (2 * math.pi) or 0,
        jet and jet.throttle or 0,
        jet and jet.throttleAfterburner or 0,
        (jet and jet.fuelPumpEnabled) and 1 or 0,
        math.min(jet and jet.thermalDerate or 1, turbojetRight and turbojetRight.thermalDerate or 1),
        coreThrust,
        afterburnerThrust,
        (coreThrust + afterburnerThrust) * thrustAngleCos + wheelForce,
        math.deg(forwardAngle),
        -aeroForce,
        controlPedal,
        jumpJackSystem.jacks
    )

    -- Roll control code:

    -- Calculate control force magnitude from normalized steering angle (same normalization as wheelSteerCtrlr)
    local rollForce = math.clamp(Data.steer / (90 * steeringRangeSetup.value / 180), -1, 1) * 100 * (1 - suctionMult)

    -- Apply left side force
    rollForceL.y = -rollForce
    ac.addForce(rollOriginL, true, rollForceL, true)

    -- Apply right side force
    rollForceR.y = rollForce
    ac.addForce(rollOriginR, true, rollForceR, true)


    if DEBUG then
        ac.debug("aero.suctionStalling", suctionStalling, 0, 1, 3)
        ac.debug("aero.aeroForce", -aeroForce, 0, 20000, 3)
        ac.debug("aero.suctionMult", suctionMult, 0, 1, 3)
        ac.debug("aero.rideHeightSensor", rideHeightSensor, 0, 2, 3)
    end
end
