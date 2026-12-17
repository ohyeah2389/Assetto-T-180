-- T-180 Cockpit Display Script - Mach 4
-- Authored by ohyeah2389

local physics = ac.getCarPhysics(car.index) or {}

local colors = {
    display = rgbm(0, 0, 0, 0.75),
    background = rgbm(0.34, 0.46, 0.36, 1),
    black = rgbm(0, 0, 0, 1),
    backlight = rgbm(1, 0.2, 0, 1)
}

local display = class("Mach4_Display")

local vec2Zero = vec2(0, 0)
local displayRes = vec2(960, 760) * 0.2
local font = ui.DWriteFont("other_f.ttf")
local fontGear = ui.DWriteFont("arial")

local rpmBlocksPosStart = vec2(0.05, 0.07) * displayRes
local rpmBlocksSize = vec2(0.1, 0.05) * displayRes

local bootTimer = 5

local pages = {
    splash = function ()
        ui.drawImage("mach_4_splash.png", vec2(0.1, 0.1) * displayRes, vec2(0.9, 0.85) * displayRes, colors.display, nil, nil, ui.ImageFit.Fit)
        ui.dwriteDrawTextClipped("ECU REV 1.2\nJET FADEC REV 2.4\nDISPLAY REV 2.6", displayRes.x * 0.075, vec2(0.05, 0.1) * displayRes, vec2(0.9, 0.965) * displayRes, ui.Alignment.Start, ui.Alignment.End, false, colors.display)
    end,
    main = function ()
        local rpmBlocks = math.round(math.saturate(math.remap(car.rpm, 7500, 9000, 0, 1)) * 6) - 1
        for i = 0, rpmBlocks, 1 do
            ui.drawRectFilled(rpmBlocksPosStart + vec2(i * 0.11, 0) * displayRes, rpmBlocksPosStart + rpmBlocksSize + vec2(i * 0.11, 0) * displayRes, colors.display)
        end
        ui.pushDWriteFont(fontGear)
        ui.dwriteDrawTextClipped(tostring(car.gear == -1 and "R" or car.gear == 0 and "N" or car.gear), displayRes.x * 0.3, vec2(0.71, 0) * displayRes, vec2(1, 0.42) * displayRes, ui.Alignment.Center, ui.Alignment.Center, false, colors.display)
        ui.popDWriteFont()
        ui.dwriteDrawText("ENG RPM", displayRes.x * 0.08, vec2(0.05, 0.12) * displayRes, colors.display)
        ui.dwriteDrawText("JET RPM", displayRes.x * 0.08, vec2(0.05, 0.3) * displayRes, colors.display)
        ui.dwriteDrawText("FRAME", displayRes.x * 0.08, vec2(0.05, 0.87) * displayRes, colors.display)
        ui.dwriteDrawText("CORE", displayRes.x * 0.08, vec2(0.725, 0.87) * displayRes, colors.display)
        ui.dwriteDrawText("GEAR", displayRes.x * 0.08, vec2(0.72, 0.365) * displayRes, colors.display)
        ui.dwriteDrawTextClipped("TIRE\nTEMPS", displayRes.x * 0.08, vec2(0.35, 0.525) * displayRes, vec2(0.65, 0.725) * displayRes, ui.Alignment.Center, ui.Alignment.Center, false, colors.display)

        local turbineRPM = physics.scriptControllerInputs[10]
        local coreTemp = physics.scriptControllerInputs[21]
        local frameTemp = physics.scriptControllerInputs[22]

        ui.dwriteDrawText(tostring(math.round(car.rpm)), displayRes.x * 0.12, vec2(0.1, 0.19) * displayRes, colors.display)
        ui.dwriteDrawText(tostring(math.round(turbineRPM)), displayRes.x * 0.12, vec2(0.1, 0.365) * displayRes, colors.display)
        ui.dwriteDrawTextClipped(tostring(math.round(frameTemp)) .. "K", displayRes.x * 0.12, vec2(0.05, 0.6) * displayRes, vec2(0.5, 0.9) * displayRes, ui.Alignment.Start, ui.Alignment.End, false, colors.display)
        ui.dwriteDrawTextClipped(tostring(math.round(coreTemp)) .. "K", displayRes.x * 0.12, vec2(0.5, 0.6) * displayRes, vec2(0.95, 0.9) * displayRes, ui.Alignment.End, ui.Alignment.End, false, colors.display)

        ui.dwriteDrawTextClipped(tostring(math.round(car.wheels[0].tyreCoreTemperature)) .. "°C", displayRes.x * 0.1, vec2(0.05, 0.5) * displayRes, vec2(0.95, 0.62) * displayRes, ui.Alignment.Start, ui.Alignment.End, false, colors.display)
        ui.dwriteDrawTextClipped(tostring(math.round(car.wheels[1].tyreCoreTemperature)) .. "°C", displayRes.x * 0.1, vec2(0.05, 0.5) * displayRes, vec2(0.95, 0.62) * displayRes, ui.Alignment.End, ui.Alignment.End, false, colors.display)
        ui.dwriteDrawTextClipped(tostring(math.round(car.wheels[2].tyreCoreTemperature)) .. "°C", displayRes.x * 0.1, vec2(0.05, 0.5) * displayRes, vec2(0.95, 0.76) * displayRes, ui.Alignment.Start, ui.Alignment.End, false, colors.display)
        ui.dwriteDrawTextClipped(tostring(math.round(car.wheels[3].tyreCoreTemperature)) .. "°C", displayRes.x * 0.1, vec2(0.05, 0.5) * displayRes, vec2(0.95, 0.76) * displayRes, ui.Alignment.End, ui.Alignment.End, false, colors.display)
    end
}

local inBackground = false

local function drawScreen()
    if inBackground then
        ui.drawRectFilled(vec2Zero, displayRes, colors.background)
    end
    if bootTimer > 0 then
        pages.splash()
    else
        pages.main()
    end
end

function display:initialize()
    self.screens = {
        {
            mesh = ac.findMeshes("Screen"),
            canvasBack = ui.ExtraCanvas(displayRes, 3),
            canvas = ui.ExtraCanvas(displayRes, 3),
            drawFn = drawScreen
        }
    }
    self.updateTimer = 0
end

function display:update(dt)
    self.updateTimer = self.updateTimer + dt
    if self.updateTimer > 1/20 then
        self.updateTimer = 0
        ui.pushDWriteFont(font)
        for _, screen in ipairs(self.screens) do
            screen.canvasBack:clear(colors.backlight)
            screen.canvasBack:update(screen.drawFn)
            inBackground = true
            screen.canvas:clear(colors.black)
            screen.canvas:update(screen.drawFn)
            inBackground = false
            screen.mesh:setMaterialTexture('txDiffuse', screen.canvas)
            screen.mesh:setMaterialTexture('txEmissive', screen.canvasBack)
            screen.mesh:setMaterialProperty('ksEmissive', rgb(1, 1, 1) * (car.headlightsActive and 4 or 0))
        end
        ui.popDWriteFont()
    end

    if bootTimer > 0 then
        bootTimer = bootTimer - dt
    end
end

function display:reset() end

return display