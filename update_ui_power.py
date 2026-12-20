#!/usr/bin/env python3
"""Update ui_car.json torque/power curves and peak specs from engine data."""

from __future__ import annotations

import json
import math
import os
import re
import sys
from pathlib import Path

from thrust_chart import (
    BASE_DATA,
    SKIP,
    SOURCE,
    get,
    ini_float,
    lut_at,
    make_lua,
    merged_ini,
    native_boost,
    parse_lut,
    resolve_data_file,
    settle_jet,
)

HP_W = 745.7
BOOST_SPEED_MAX = 1400.0
BOOST_SPEED_STEP = 25.0


def hp_from(torque_nm: float, rpm: float) -> float:
    if rpm <= 0.0:
        return 0.0
    return torque_nm * rpm * 2.0 * math.pi / 60.0 / HP_W


def curve_rpms(lut: list[tuple[float, float]], limiter: float) -> list[float]:
    rpms = {0.0}
    if limiter > 0.0:
        rpms.add(limiter)
    for rpm, _torque in lut:
        if limiter <= 0.0 or rpm <= limiter:
            rpms.add(rpm)
    return sorted(rpms)


def jet_peak_boost(car_data: Path) -> float | None:
    lua, capture, lua_require = make_lua(car_data)
    config = lua_require("car_config")
    if not bool(config.turbojet.present):
        return None
    config.turbojet.throttleLag = 0
    config.turbojet.throttleLagAfterburner = 0
    engine = lua_require("script_turbojet")(lua.table(id="single"))
    peak = 0.0
    speed = 0.0
    while speed <= BOOST_SPEED_MAX + 0.01:
        _thrust, boost, _core, _frame = settle_jet(engine, lua, capture, speed, 1.0, 1.0)
        peak = max(peak, boost)
        speed += BOOST_SPEED_STEP
    return peak


def parse_weight_kg(raw: str) -> float:
    match = re.search(r"[-+]?\d*\.?\d+", raw or "")
    return float(match.group(0)) if match else 0.0


def spec_unit(raw: str, default: str) -> str:
    parts = (raw or "").split()
    return parts[-1] if len(parts) >= 2 else default


def build_curves(car_dir: Path) -> tuple[list[list[float]], list[list[float]], float, float]:
    car_data = car_dir / "data"
    engine = merged_ini("engine.ini", car_data)
    lut = parse_lut(resolve_data_file(car_data, "power.lut"))
    limiter = ini_float(get(engine, "ENGINE_DATA", "LIMITER", "0"))
    jet_boost = jet_peak_boost(car_data)

    torque_curve: list[list[float]] = []
    power_curve: list[list[float]] = []
    for rpm in curve_rpms(lut, limiter):
        boost = jet_boost if jet_boost is not None else native_boost(engine, rpm)
        torque = round(lut_at(lut, rpm) * (1.0 + boost), 1)
        power = round(hp_from(torque, rpm), 1)
        torque_curve.append([rpm, torque])
        power_curve.append([rpm, power])
    peak_tq = max((pt[1] for pt in torque_curve), default=0.0)
    peak_hp = max((pt[1] for pt in power_curve), default=0.0)
    return torque_curve, power_curve, peak_tq, peak_hp


def update_ui(car_dir: Path) -> str | None:
    ui_path = car_dir / "ui" / "ui_car.json"
    if not ui_path.exists():
        return None
    torque_curve, power_curve, peak_tq, peak_hp = build_curves(car_dir)
    data = json.loads(ui_path.read_text(encoding="utf-8"))
    specs = data.setdefault("specs", {})
    weight = parse_weight_kg(str(specs.get("weight", "0")))
    specs["bhp"] = f"{round(peak_hp)} {spec_unit(str(specs.get('bhp', '')), 'bhp')}"
    specs["torque"] = f"{round(peak_tq)} {spec_unit(str(specs.get('torque', '')), 'Nm')}"
    if weight > 0.0 and peak_hp > 0.0:
        specs["pwratio"] = f"{weight / peak_hp:.2f} kg/hp"
    data["torqueCurve"] = torque_curve
    data["powerCurve"] = power_curve
    ui_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return f"{car_dir.name}: {specs['bhp']}, {specs['torque']}, {specs.get('pwratio', '')}"


def main() -> None:
    if not BASE_DATA.is_dir():
        sys.stderr.write(f"Missing base data: {BASE_DATA}\n")
        sys.exit(1)
    updated = 0
    for entry in sorted(os.scandir(SOURCE), key=lambda e: e.name.lower()):
        if not entry.is_dir() or entry.name.lower() in SKIP or entry.name in SKIP:
            continue
        result = update_ui(Path(entry.path))
        if result is None:
            print(f"Skipping {entry.name}: no ui_car.json")
            continue
        print(result)
        updated += 1
    if not updated:
        sys.stderr.write("No ui_car.json files updated.\n")
        sys.exit(1)


if __name__ == "__main__":
    main()
