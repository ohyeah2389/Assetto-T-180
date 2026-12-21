#!/usr/bin/env python3
"""Bake VAO patches for built cars and copy them into Source."""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "Build"
SOURCE = ROOT / "Source"
BAKERY = Path(r"g:\SteamLibrary\steamapps\common\assettocorsa\bakeryoptix.exe")
PATCH_NAME = "main_geometry.vao-patch"
SKIP = {"base"}
STAGE = ROOT / ".vao_bake" / "content"
IGNORE_BUILD = shutil.ignore_patterns("skins", "sfx", "ui", "*.vao-patch", "data.acd")


def car_jobs(only: str | None) -> list[tuple[str, Path, Path]]:
    jobs = []
    for entry in sorted(BUILD.iterdir()):
        if not entry.is_dir() or entry.name in SKIP:
            continue
        if only and entry.name != only:
            continue
        kn5 = entry / f"{entry.name}.kn5"
        source = SOURCE / entry.name
        if not kn5.is_file():
            continue
        if not source.is_dir():
            sys.exit(f"No Source folder for {entry.name}")
        jobs.append((entry.name, entry, source))
    if only and not jobs:
        sys.exit(f"Car not found in Build: {only}")
    if not jobs:
        sys.exit(f"No car KN5s found in {BUILD}")
    return jobs


def remove_junction(link: Path) -> None:
    if link.exists():
        os.rmdir(link)


def make_junction(link: Path, target: Path) -> None:
    remove_junction(link)
    subprocess.run(
        ["cmd", "/c", "mklink", "/J", str(link), str(target)],
        check=True,
        capture_output=True,
        text=True,
    )


def copy_data(name: str, dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    for src in (SOURCE / "base" / "data", SOURCE / name / "data"):
        if src.is_dir():
            shutil.copytree(src, dest, dirs_exist_ok=True)
    lods = dest / "lods.ini"
    if lods.is_file():
        text = lods.read_text(encoding="utf-8", errors="replace")
        lods.write_text(
            "".join(
                f"FILE={name}.kn5\n" if line.strip().startswith("FILE=") else line
                for line in text.splitlines(keepends=True)
            ),
            encoding="utf-8",
        )


def stage_car(name: str, build_dir: Path) -> Path:
    staged = STAGE / "cars" / name
    if staged.exists():
        shutil.rmtree(staged)
    shutil.copytree(build_dir, staged, ignore=IGNORE_BUILD)
    copy_data(name, staged / "data")
    return staged


def find_patch(staged: Path, name: str) -> Path:
    for candidate in (staged / PATCH_NAME, staged / f"{name}.vao-patch"):
        if candidate.is_file():
            return candidate
    sys.exit(f"No VAO patch produced for {name}")


def cleanup() -> None:
    remove_junction(STAGE / "driver")
    bake_root = ROOT / ".vao_bake"
    if bake_root.exists():
        shutil.rmtree(bake_root)


def bake_car(bakery: Path, name: str, build_dir: Path, source: Path) -> None:
    staged = stage_car(name, build_dir)
    kn5 = staged / f"{name}.kn5"

    print(f"Baking {name}…", flush=True)
    result = subprocess.run([str(bakery), str(kn5)], cwd=str(bakery.parent))
    if result.returncode != 0:
        sys.exit(f"bakeryoptix failed for {name} (exit {result.returncode})")

    patch = find_patch(staged, name)
    for dest_dir in (build_dir, source):
        shutil.copy2(patch, dest_dir / PATCH_NAME)
        wrong = dest_dir / f"{name}.vao-patch"
        if wrong.exists():
            wrong.unlink()
    print(f"Copied {PATCH_NAME} to {source.relative_to(ROOT)}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Bake car VAO patches and copy them into Source")
    parser.add_argument("--only", metavar="CAR_NAME", help="Bake only this Build car folder")
    parser.add_argument("--bakery", type=Path, default=BAKERY, help="Path to bakeryoptix.exe")
    args = parser.parse_args()

    bakery = args.bakery
    if not bakery.is_file():
        sys.exit(f"bakeryoptix.exe not found: {bakery}")

    driver_dir = bakery.parent / "content" / "driver"
    if not driver_dir.is_dir():
        sys.exit(f"AC driver folder not found: {driver_dir}")

    jobs = car_jobs(args.only)
    cleanup()
    (STAGE / "cars").mkdir(parents=True, exist_ok=True)
    make_junction(STAGE / "driver", driver_dir)
    try:
        for name, build_dir, source in jobs:
            bake_car(bakery, name, build_dir, source)
    finally:
        cleanup()

    print(f"Done: {len(jobs)} car(s)")


if __name__ == "__main__":
    main()
