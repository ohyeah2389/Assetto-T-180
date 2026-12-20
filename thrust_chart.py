#!/usr/bin/env python3
"""Compare wheel thrust, jet thrust, aero drag, and turbine heat vs speed."""

from __future__ import annotations

import json
import math
import os
import sys
from pathlib import Path

from builder import CaseConfigParser

ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / "Source"
BASE_DATA = SOURCE / "base" / "data"
SKIP = {"base", "ohyeah2389_t180_fumee", "ohyeah2389_t180_talon"}
DT = 1.0 / 333.0
RHO = 1.225
AMBIENT_C = 20.0
SPEED_STEP = 2.0
MAX_SETTLE = 2500

CSP_STUB = r"""
local vec3_mt = {}
vec3_mt.__index = vec3_mt
function vec3_mt.__mul(a, b)
    if type(a) == "number" then return vec3(a * b.x, a * b.y, a * b.z) end
    return vec3(a.x * b, a.y * b, a.z * b)
end
function vec3_mt.__add(a, b)
    return vec3(a.x + b.x, a.y + b.y, a.z + b.z)
end
function vec3(x, y, z)
    return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vec3_mt)
end

function class(_name)
    local cls = {}
    cls.__index = cls
    setmetatable(cls, {
        __call = function(_, ...)
            local obj = setmetatable({}, cls)
            if obj.initialize then obj:initialize(...) end
            return obj
        end
    })
    return cls
end

function math.clamp(x, mn, mx)
    if x < mn then return mn end
    if x > mx then return mx end
    return x
end
function math.saturate(x) return math.clamp(x, 0, 1) end
function math.saturateN(x) return math.clamp(x, 0, 1) end
function math.sign(x)
    if x > 0 then return 1 end
    if x < 0 then return -1 end
    return 0
end
function math.remap(value, oldA, oldB, newA, newB)
    return newA + (value - oldA) / (oldB - oldA) * (newB - newA)
end
function math.lerp(a, b, t)
    return a + (b - a) * t
end
function math.atan2(y, x)
    return math.atan(y, x)
end
function math.applyLag(value, target, lag, dt)
    if lag <= 0 then return target end
    return value + (target - value) * (1 - lag ^ (dt * 60))
end
"""


def ini_val(raw: str) -> str:
    return raw.split(";")[0].strip()


def ini_float(raw: str, default: float = 0.0) -> float:
    try:
        return float(ini_val(raw))
    except (TypeError, ValueError):
        return default


def read_ini(path: Path) -> CaseConfigParser:
    parser = CaseConfigParser(interpolation=None, inline_comment_prefixes=(";",), comment_prefixes=(";", "#"))
    parser.optionxform = lambda s: s  # type: ignore[method-assign]
    if path.exists():
        parser.read(path, encoding="utf-8")
    return parser


def merge_addon(base: CaseConfigParser, addon_path: Path) -> CaseConfigParser:
    addon = read_ini(addon_path)
    for section in addon.sections():
        items = list(addon.items(section))
        if len(items) == 1 and items[0][0].upper() == "DELETE" and items[0][1] == "1":
            if base.has_section(section):
                base.remove_section(section)
            continue
        if not base.has_section(section):
            base.add_section(section)
        for key, value in items:
            base.set(section, key, value)
    return base


def merged_ini(name: str, car_data: Path) -> CaseConfigParser:
    parser = read_ini(BASE_DATA / name)
    full = car_data / name
    addon = car_data / name.replace(".ini", ".addon.ini")
    if full.exists():
        parser = read_ini(full)
    if addon.exists():
        parser = merge_addon(parser, addon)
    return parser


def resolve_data_file(car_data: Path, name: str) -> Path:
    override = car_data / name
    return override if override.exists() else BASE_DATA / name


def parse_lut(path: Path) -> list[tuple[float, float]]:
    pts: list[tuple[float, float]] = []
    if not path.exists():
        return pts
    for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = line.split(";")[0].strip()
        if not line:
            continue
        parts = line.replace("|", " ").split()
        if len(parts) >= 2:
            pts.append((float(parts[0]), float(parts[1])))
    pts.sort()
    return pts


def lut_at(pts: list[tuple[float, float]], x: float) -> float:
    if not pts:
        return 0.0
    if x <= pts[0][0]:
        return pts[0][1]
    if x >= pts[-1][0]:
        return pts[-1][1]
    for i in range(1, len(pts)):
        x1, y1 = pts[i]
        if x <= x1:
            x0, y0 = pts[i - 1]
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return pts[-1][1]


def get(parser: CaseConfigParser, section: str, key: str, default: str = "0") -> str:
    if parser.has_option(section, key):
        return parser.get(section, key)
    return default


def car_title(car_dir: Path) -> str:
    ui = car_dir / "ui" / "ui_car.json"
    if ui.exists():
        try:
            return json.loads(ui.read_text(encoding="utf-8")).get("name", car_dir.name)
        except json.JSONDecodeError:
            pass
    return car_dir.name


def aero_drag_n(aero: CaseConfigParser, car_data: Path, speed_kmh: float) -> float:
    v = speed_kmh / 3.6
    q = 0.5 * RHO * v * v
    total = 0.0
    for section in aero.sections():
        if not (section.startswith("WING_") or section.startswith("FIN_")):
            continue
        lut_name = ini_val(get(aero, section, "LUT_AOA_CD", ""))
        if not lut_name:
            continue
        cd = lut_at(parse_lut(resolve_data_file(car_data, lut_name)), ini_float(get(aero, section, "ANGLE", "0")))
        area = ini_float(get(aero, section, "CHORD", "0")) * ini_float(get(aero, section, "SPAN", "0"))
        total += q * area * ini_float(get(aero, section, "CD_GAIN", "1")) * cd
    return total


def native_boost(engine: CaseConfigParser, rpm: float) -> float:
    total = 0.0
    i = 0
    while engine.has_section(f"TURBO_{i}"):
        sec = f"TURBO_{i}"
        max_boost = ini_float(get(engine, sec, "MAX_BOOST", "0"))
        wastegate = ini_float(get(engine, sec, "WASTEGATE", "0"))
        ref = ini_float(get(engine, sec, "REFERENCE_RPM", "1")) or 1.0
        gamma = ini_float(get(engine, sec, "GAMMA", "1"))
        boost = max_boost * (max(rpm, 0.0) / ref) ** gamma
        if wastegate > 0:
            boost = min(boost, wastegate)
        total += min(max(boost, 0.0), max_boost)
        i += 1
    return total


def rpm_at(speed_kmh: float, gear: float, final: float, radius: float) -> float:
    v = speed_kmh / 3.6
    if v <= 0 or radius <= 0 or gear == 0:
        return 0.0
    return (v / radius) * gear * final * 60.0 / (2.0 * math.pi)


def pick_gear(speed_kmh: float, gears: list[float], final: float, radius: float, up: float, down: float) -> tuple[float, float]:
    idx = 0
    while idx < len(gears) - 1 and rpm_at(speed_kmh, gears[idx], final, radius) >= up:
        idx += 1
    while idx > 0 and rpm_at(speed_kmh, gears[idx], final, radius) < down:
        idx -= 1
    gear = gears[idx]
    return gear, rpm_at(speed_kmh, gear, final, radius)


def upshift_speeds(gears: list[float], final: float, radius: float, up: float) -> list[float]:
    if up <= 0 or radius <= 0 or final == 0:
        return []
    return [(up / 60.0) * 2.0 * math.pi * radius / (gear * final) * 3.6 for gear in gears[:-1]]


def wheel_force(torque_nm: float, boost: float, gear: float, final: float, radius: float, rpm: float, limiter: float) -> float:
    if rpm > limiter > 0 or radius <= 0:
        return 0.0
    return torque_nm * (1.0 + boost) * gear * final / radius


def make_lua(car_data: Path):
    try:
        from lupa import LuaRuntime
    except ImportError:
        sys.stderr.write("Install lupa and plotly: pip install lupa plotly\n")
        sys.exit(1)

    lua = LuaRuntime(unpack_returned_tuples=False)
    lua.execute(CSP_STUB)
    g = lua.globals()
    g.DEBUG = True
    g.Data = lua.table(speedKmh=0, localVelocity=lua.eval("vec3(0, 0, 0)"))
    g.Sim = lua.table(ambientTemperature=AMBIENT_C)
    capture = {"force_z": 0.0, "boost": 0.0, "heat": {}}

    def add_force(_pos, _pos_local, force, _force_local):
        capture["force_z"] += float(force.z)

    def override_boost(_index, new_boost, _instruments=None):
        if new_boost is not None:
            capture["boost"] = float(new_boost)

    def ac_debug(key, value, *_rest):
        capture["heat"][str(key)] = float(value)

    g.ac = lua.table()
    g.ac.addForce = add_force
    g.ac.overrideTurboBoost = override_boost
    g.ac.debug = ac_debug

    car_lua = (car_data / "?.lua").as_posix()
    base_lua = (BASE_DATA / "?.lua").as_posix()
    lua.execute(f"package.path = [[{car_lua};{base_lua};]] .. package.path")

    def lua_require(name: str):
        return lua.eval(f"(require({name!r}))")

    return lua, capture, lua_require


def heat_pair(capture: dict) -> tuple[float, float]:
    heating = cooling = f_heat = f_cool = 0.0
    for key, value in capture["heat"].items():
        if key.endswith("coreHeating"):
            heating = value
        elif key.endswith("coreCooling"):
            cooling = value
        elif key.endswith("frameHeating"):
            f_heat = value
        elif key.endswith("frameCooling"):
            f_cool = value
    return heating - cooling, f_heat - f_cool


def settle_jet(engine, lua, capture, speed_kmh: float, throttle: float, burner: float) -> tuple[float, float, float, float]:
    amb_k = AMBIENT_C + 273.15
    engine.reset(engine)
    engine.fuelPumpEnabled = True
    engine.targetThrottle = throttle
    engine.targetThrottleAfterburner = burner
    lua.globals().Data.speedKmh = speed_kmh
    lua.globals().Data.localVelocity.z = speed_kmh / 3.6
    prev = None
    for _ in range(MAX_SETTLE):
        capture["force_z"] = 0.0
        capture["heat"] = {}
        engine.update(engine, DT)
        engine.heatCore = amb_k
        engine.heatFrame = amb_k
        omega = float(engine.shaft.angularSpeed)
        if prev is not None and abs(omega - prev) < 0.02:
            break
        prev = omega
    core_net, frame_net = heat_pair(capture)
    return capture["force_z"], capture["boost"], core_net, frame_net


def load_car_physics(car_dir: Path) -> dict:
    car_data = car_dir / "data"
    engine_ini = merged_ini("engine.ini", car_data)
    drive = merged_ini("drivetrain.ini", car_data)
    tyres = merged_ini("tyres.ini", car_data)
    aero = merged_ini("aero.ini", car_data)
    power = parse_lut(resolve_data_file(car_data, "power.lut"))

    limiter = ini_float(get(engine_ini, "ENGINE_DATA", "LIMITER", "0"))
    count = int(ini_float(get(drive, "GEARS", "COUNT", "6")))
    gears = [ini_float(get(drive, "GEARS", f"GEAR_{i}", "1")) for i in range(1, count + 1)]
    final = ini_float(get(drive, "GEARS", "FINAL", "1"))
    radius = ini_float(get(tyres, "FRONT", "RADIUS", "0.395")) or 0.395
    up = ini_float(get(drive, "AUTO_SHIFTER", "UP", str(limiter)))
    down = ini_float(get(drive, "AUTO_SHIFTER", "DOWN", "0"))
    v_cap = (limiter / 60.0) * 2.0 * math.pi * radius / (gears[-1] * final) * 3.6 if limiter and gears else 0.0

    lua, capture, lua_require = make_lua(car_data)
    config = lua_require("car_config")
    jet_on = bool(config.turbojet.present)
    engine = None
    if jet_on:
        config.turbojet.throttleLag = 0
        config.turbojet.throttleLagAfterburner = 0
        engine = lua_require("script_turbojet")(lua.table(id="single"))
        natural_throttle = max(float(config.turbojet.minThrottle), 0.4)
    else:
        natural_throttle = 0.0

    speeds = []
    speed = 0.0
    while speed <= v_cap + 0.01:
        speeds.append(speed)
        speed += SPEED_STEP
    if not speeds or speeds[-1] < v_cap:
        speeds.append(v_cap)

    traces = {k: [] for k in (
        "speed", "wheel_ab", "wheel_nat", "jet_ab", "jet_nat", "drag", "heat_core", "heat_frame"
    )}
    for spd in speeds:
        gear, rpm = pick_gear(spd, gears, final, radius, up, down)
        tq = lut_at(power, rpm)
        drag = aero_drag_n(aero, car_data, spd)
        if engine is not None:
            jet_ab, boost_ab, heat_c, heat_f = settle_jet(engine, lua, capture, spd, 1.0, 1.0)
            jet_nat, boost_nat, _, _ = settle_jet(engine, lua, capture, spd, natural_throttle, 0.0)
            traces["heat_core"].append(heat_c)
            traces["heat_frame"].append(heat_f)
        else:
            jet_ab = jet_nat = 0.0
            boost_ab = boost_nat = native_boost(engine_ini, rpm)
            traces["heat_core"].append(0.0)
            traces["heat_frame"].append(0.0)
        traces["speed"].append(spd)
        traces["wheel_ab"].append(wheel_force(tq, boost_ab, gear, final, radius, rpm, limiter))
        traces["wheel_nat"].append(wheel_force(tq, boost_nat, gear, final, radius, rpm, limiter))
        traces["jet_ab"].append(jet_ab)
        traces["jet_nat"].append(jet_nat)
        traces["drag"].append(drag)

    return {
        "title": car_title(car_dir),
        "folder": car_dir.name,
        "jet": jet_on,
        "traces": traces,
        "upshifts": upshift_speeds(gears, final, radius, up),
    }


HTML_TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<title>T-180 thrust / drag / heat</title>
<script src="https://cdn.plot.ly/plotly-3.0.1.min.js"></script>
<style>
  body { font-family: sans-serif; margin: 16px; background: #111; color: #ddd; }
  .bar { display: flex; gap: 16px; align-items: center; flex-wrap: wrap; margin-bottom: 8px; }
  label { font-size: 14px; }
  select { min-width: 220px; padding: 4px 8px; background: #222; color: #eee; border: 1px solid #555; }
  #chart { width: 100%; height: 72vh; min-height: 520px; }
</style>
</head>
<body>
<div class="bar">
  <label>Reference <select id="ref"></select></label>
  <label>Overlay <select id="cmp"></select></label>
</div>
<div id="chart"></div>
<script>
const cars = __DATA__;
const defs = [
  {key: "wheel_ab", name: "Wheel thrust (full AB)", color: "#d62728", axis: "y", jet: true},
  {key: "wheel_nat", name: "Wheel thrust (natural jet)", color: "#ff7f0e", axis: "y", jet: false},
  {key: "jet_ab", name: "Jet thrust (full AB)", color: "#1f77b4", axis: "y", jet: true},
  {key: "jet_nat", name: "Jet thrust (natural)", color: "#17becf", axis: "y", jet: true},
  {key: "drag", name: "Aero drag", color: "#9e9e9e", axis: "y", jet: false},
  {key: "power", name: "Net power", color: "#ffffff", axis: "y3", jet: false},
  {key: "heat_core", name: "Core net heat", color: "#b57edc", axis: "y2", jet: true},
  {key: "heat_frame", name: "Frame net heat", color: "#c17f59", axis: "y2", jet: true},
];
const HP = 745.7;
const refSel = document.getElementById("ref");
const cmpSel = document.getElementById("cmp");
cars.forEach((c, i) => {
  refSel.add(new Option(c.title, i));
  cmpSel.add(new Option(c.title, i));
});
cmpSel.add(new Option("(none)", ""), 0);
refSel.selectedIndex = 0;
cmpSel.value = cars.length > 1 ? "1" : "";

function seriesY(car, d) {
  if (d.key !== "power") return car.traces[d.key];
  return car.traces.speed.map((kmh, i) =>
    (car.traces.wheel_ab[i] + car.traces.jet_ab[i] - car.traces.drag[i]) * (kmh / 3.6) / HP
  );
}

function tracesFor(car, overlay) {
  const out = [];
  for (const d of defs) {
    if (d.jet && !car.jet) continue;
    const name = (car.jet || d.key !== "wheel_nat") ? d.name : "Wheel thrust";
    out.push({
      x: car.traces.speed,
      y: seriesY(car, d),
      name: car.title + " · " + name,
      mode: "lines",
      line: {color: d.color, dash: overlay ? "dash" : "solid", width: d.key === "power" ? 3 : overlay ? 2 : 2.5},
      yaxis: d.axis,
      hovertemplate: "%{x:.0f} km/h, %{y:.1f}<extra>" + car.title + " · " + name + "</extra>",
    });
  }
  return out;
}

function shiftMarks(car, overlay) {
  const color = overlay ? "rgba(255,196,80,0.55)" : "rgba(220,220,220,0.45)";
  const dash = overlay ? "dash" : "dot";
  const shapes = [];
  const annotations = [];
  (car.upshifts || []).forEach((v, i) => {
    shapes.push({
      type: "line", x0: v, x1: v, y0: 0, y1: 1, yref: "paper",
      line: {color, width: 1, dash},
    });
    annotations.push({
      x: v, y: 1, yref: "paper", text: (i + 2) + (overlay ? "′" : ""),
      showarrow: false, yanchor: "bottom", font: {size: 11, color},
    });
  });
  return {shapes, annotations};
}

function extrema(data, axis) {
  let lo = 0, hi = 0;
  for (const t of data) {
    if ((t.yaxis || "y") !== axis) continue;
    for (const v of t.y) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
  }
  return [lo * 1.05, hi * 1.05];
}

function expand(lo, hi, z) {
  lo = Math.min(lo, 0); hi = Math.max(hi, 0);
  if (z <= 1e-9) return [lo, hi || 1];
  const pos = Math.max(hi, 0);
  const neg = Math.max(-lo, 0);
  return [-Math.max(neg, pos * z / (1 - z)), Math.max(pos, neg * (1 - z) / z)];
}

function alignZero(ranges) {
  const z = Math.max(0, ...ranges.map(([lo, hi]) => {
    lo = Math.min(lo, 0); hi = Math.max(hi, 0);
    return hi - lo > 0 ? -lo / (hi - lo) : 0;
  }));
  return ranges.map(([lo, hi]) => expand(lo, hi, z));
}

function redraw() {
  const ref = cars[+refSel.value];
  const data = tracesFor(ref, false);
  let marks = shiftMarks(ref, false);
  if (cmpSel.value !== "" && cmpSel.value !== refSel.value) {
    const cmp = cars[+cmpSel.value];
    data.push(...tracesFor(cmp, true));
    const extra = shiftMarks(cmp, true);
    marks = {shapes: marks.shapes.concat(extra.shapes), annotations: marks.annotations.concat(extra.annotations)};
  }
  const [force, heat, power] = alignZero([extrema(data, "y"), extrema(data, "y2"), extrema(data, "y3")]);
  Plotly.react("chart", data, {
    paper_bgcolor: "#111", plot_bgcolor: "#1a1a1a",
    font: {color: "#ddd"},
    xaxis: {title: "Speed (km/h)", gridcolor: "#333", zerolinecolor: "#444", domain: [0, 0.88]},
    yaxis: {title: "Force (N)", range: force, gridcolor: "#333", zerolinecolor: "#888", zerolinewidth: 1},
    yaxis2: {title: "Heat (K/s)", overlaying: "y", side: "right", range: heat, showgrid: false, zeroline: false},
    yaxis3: {
      title: {text: "hp", font: {color: "#fff"}}, overlaying: "y", side: "right",
      range: power, showgrid: false, zeroline: false, anchor: "free", position: 0.88,
      tickfont: {color: "#fff"},
    },
    legend: {orientation: "h", y: 1.08, x: 0, font: {size: 12}},
    margin: {t: 56, r: 88, b: 48, l: 64},
    hovermode: "x unified",
    shapes: marks.shapes,
    annotations: marks.annotations,
  }, {responsive: true});
}
refSel.onchange = cmpSel.onchange = redraw;
redraw();
window.addEventListener("resize", () => Plotly.Plots.resize("chart"));
</script>
</body>
</html>
"""


def plot(cars: list[dict], out_path: Path) -> None:
    payload = [
        {
            "title": car["title"],
            "folder": car["folder"],
            "jet": car["jet"],
            "traces": {key: [round(v, 3) for v in vals] for key, vals in car["traces"].items()},
            "upshifts": [round(v, 2) for v in car["upshifts"]],
        }
        for car in cars
    ]
    out_path.write_text(HTML_TEMPLATE.replace("__DATA__", json.dumps(payload)), encoding="utf-8")


def main() -> None:
    if not BASE_DATA.is_dir():
        sys.stderr.write(f"Missing base data: {BASE_DATA}\n")
        sys.exit(1)
    cars = []
    for entry in sorted(os.scandir(SOURCE), key=lambda e: e.name.lower()):
        if not entry.is_dir() or entry.name.lower() in SKIP or entry.name in SKIP:
            continue
        print(f"Sweeping {entry.name}...")
        cars.append(load_car_physics(Path(entry.path)))
    if not cars:
        sys.stderr.write("No cars found under Source/.\n")
        sys.exit(1)
    out = ROOT / "thrust_charts.html"
    plot(cars, out)
    print(f"Wrote {out} ({len(cars)} cars)")


if __name__ == "__main__":
    main()
