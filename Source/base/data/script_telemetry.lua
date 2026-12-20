-- T-180 CSP Physics Script - Telemetry Module
-- Authored by ohyeah2389

local data = ac.connect({
    ac.StructItem.key(ac.getCarID(car.index) .. "_t180_telem_" .. car.index),
    turbineRPM = ac.StructItem.float(),
    turbineThrottle = ac.StructItem.float(),
    turbineAfterburner = ac.StructItem.float(),
    turbineFuelPump = ac.StructItem.float(),
    turbineThermalDerate = ac.StructItem.float(),
    turbineCoreThrust = ac.StructItem.float(),
    turbineAfterburnerThrust = ac.StructItem.float(),
    systemTotalThrust = ac.StructItem.float(),
    driftAngle = ac.StructItem.float(),
    syntheticDownforce = ac.StructItem.float(),
    controlPedal = ac.StructItem.float(),
    jackChargeFL = ac.StructItem.float(),
    jackChargeFR = ac.StructItem.float(),
    jackChargeRL = ac.StructItem.float(),
    jackChargeRR = ac.StructItem.float(),
    jackForceFL = ac.StructItem.float(),
    jackForceFR = ac.StructItem.float(),
    jackForceRL = ac.StructItem.float(),
    jackForceRR = ac.StructItem.float(),
    jackPosFL = ac.StructItem.float(),
    jackPosFR = ac.StructItem.float(),
    jackPosRL = ac.StructItem.float(),
    jackPosRR = ac.StructItem.float(),
}, true, ac.SharedNamespace.Shared)

local noJacks = {}

local function jack(j)
    if not j then return 0, 0, 0 end
    return j.chargeState or 0, j.appliedForce or 0, (j.physicsObject and j.physicsObject.position) or 0
end

local Telem = {}

function Telem.publish(rpm, throttle, afterburner, fuelPump, derate, coreThrust, afterburnerThrust, systemTotalThrust, driftAngle, syntheticDownforce, controlPedal, jacks)
    data.turbineRPM = rpm
    data.turbineThrottle = throttle
    data.turbineAfterburner = afterburner
    data.turbineFuelPump = fuelPump
    data.turbineThermalDerate = derate
    data.turbineCoreThrust = coreThrust
    data.turbineAfterburnerThrust = afterburnerThrust
    data.systemTotalThrust = systemTotalThrust
    data.driftAngle = driftAngle
    data.syntheticDownforce = syntheticDownforce
    data.controlPedal = controlPedal

    jacks = jacks or noJacks
    data.jackChargeFL, data.jackForceFL, data.jackPosFL = jack(jacks.frontLeft)
    data.jackChargeFR, data.jackForceFR, data.jackPosFR = jack(jacks.frontRight)
    data.jackChargeRL, data.jackForceRL, data.jackPosRL = jack(jacks.rearLeft)
    data.jackChargeRR, data.jackForceRR, data.jackPosRR = jack(jacks.rearRight)
end

return Telem
