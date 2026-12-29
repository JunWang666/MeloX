#!/usr/bin/env python3
"""Render MeloX Now Playing UI across devices and window sizes (including iPhone Duo).

Builds MeloX for iOS Simulator (unless --skip-build), launches preview scenarios
with deterministic mock songs/bilingual lyrics/history queue, captures PNG
screenshots via `xcrun simctl io screenshot`, validates them, and generates an
HTML gallery at `<out>/index.html`.

When only the iOS 27.1 iPhone Duo runtime is installed on this host, iPhone and
iPadOS window sizes are automatically rendered inside an exact-point-size
simulated window frame on iPhone Duo (scaling only for display fit while
preserving exact SwiftUI viewport geometry).

Usage:
    python3 Tools/Tests/test_player_ui_layouts.py
    python3 Tools/Tests/test_player_ui_layouts.py --skip-build
    python3 Tools/Tests/test_player_ui_layouts.py --only duo
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass, asdict
from html import escape
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import time
from typing import Optional


ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.gouzuang.meloX"
PROJECT = ROOT / "MeloX.xcodeproj"
SCHEME = "MeloX"
DEFAULT_OUT = ROOT / "build" / "player-ui-snapshots"


@dataclass
class DeviceSpec:
    key: str
    display_name: str
    sim_name: str
    device_type: str
    fallback_device_types: tuple[str, ...] = ()


@dataclass
class Scenario:
    id: str
    group: str
    label: str
    page: str
    preferred_device_key: str = "iphone-duo"
    window_size: Optional[str] = None
    simulated_chrome: bool = False
    fullscreen_lyrics: bool = False
    folia_expanded: bool = False
    settle_seconds: float = 2.6


DEVICES = [
    DeviceSpec(
        key="iphone-duo",
        display_name="iPhone Duo",
        sim_name="iPhone Duo",
        device_type="com.apple.CoreSimulator.SimDeviceType.iPhone-Duo",
    ),
    DeviceSpec(
        key="iphone-17-pro",
        display_name="iPhone 17 Pro",
        sim_name="MeloX UI Test iPhone 17 Pro",
        device_type="com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro",
        fallback_device_types=(
            "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro",
            "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro",
        ),
    ),
    DeviceSpec(
        key="ipad-air-11",
        display_name="iPad Air 11-inch (M2)",
        sim_name="MeloX UI Test iPad Air 11",
        device_type="com.apple.CoreSimulator.SimDeviceType.iPad-Air-11-inch-M2",
        fallback_device_types=(
            "com.apple.CoreSimulator.SimDeviceType.iPad-Air-11-inch-M4",
            "com.apple.CoreSimulator.SimDeviceType.iPad-Air-11-inch-M3",
        ),
    ),
]


SCENARIOS = [
    # iPhone Duo (native outer display)
    Scenario("duo-native-artwork", "iPhone Duo (Native)", "Native · Artwork", "artwork", "iphone-duo", settle_seconds=3.0),
    Scenario("duo-native-lyrics", "iPhone Duo (Native)", "Native · Lyrics", "lyrics", "iphone-duo", settle_seconds=3.0),
    Scenario("duo-native-queue", "iPhone Duo (Native)", "Native · Queue", "queue", "iphone-duo", settle_seconds=3.0),
    Scenario("duo-native-folia", "iPhone Duo (Native)", "Native · Folia Collapsed", "lyrics", "iphone-duo", fullscreen_lyrics=True, settle_seconds=3.2),
    Scenario("duo-native-folia-expanded", "iPhone Duo (Native)", "Native · Folia Expanded", "lyrics", "iphone-duo", fullscreen_lyrics=True, folia_expanded=True, settle_seconds=3.2),
    # iPhone portrait (393x852 simulated if no native iPhone runtime)
    Scenario("iphone-artwork", "iPhone 17 Pro (393×852)", "Artwork", "artwork", "iphone-17-pro", window_size="393x852"),
    Scenario("iphone-lyrics", "iPhone 17 Pro (393×852)", "Lyrics", "lyrics", "iphone-17-pro", window_size="393x852"),
    Scenario("iphone-queue", "iPhone 17 Pro (393×852)", "Queue", "queue", "iphone-17-pro", window_size="393x852"),
    Scenario("iphone-folia", "iPhone 17 Pro (393×852)", "Folia Collapsed", "lyrics", "iphone-17-pro", window_size="393x852", fullscreen_lyrics=True, settle_seconds=3.0),
    # iPad Air 11-inch Stage Manager window sizes
    Scenario("ipad-320x420-artwork", "iPadOS Window Sizes", "320×420 · Artwork", "artwork", "ipad-air-11", window_size="320x420", simulated_chrome=True),
    Scenario("ipad-320x420-lyrics", "iPadOS Window Sizes", "320×420 · Lyrics", "lyrics", "ipad-air-11", window_size="320x420", simulated_chrome=True),
    Scenario("ipad-320x420-queue", "iPadOS Window Sizes", "320×420 · Queue", "queue", "ipad-air-11", window_size="320x420", simulated_chrome=True),
    Scenario("ipad-349x514-artwork", "iPadOS Window Sizes", "349×514 · Artwork", "artwork", "ipad-air-11", window_size="349x514", simulated_chrome=True),
    Scenario("ipad-349x514-lyrics", "iPadOS Window Sizes", "349×514 · Lyrics", "lyrics", "ipad-air-11", window_size="349x514", simulated_chrome=True),
    Scenario("ipad-349x514-queue", "iPadOS Window Sizes", "349×514 · Queue", "queue", "ipad-air-11", window_size="349x514", simulated_chrome=True),
    Scenario("ipad-361x455-queue", "iPadOS Window Sizes", "361×455 · Queue", "queue", "ipad-air-11", window_size="361x455", simulated_chrome=True),
    Scenario("ipad-402x533-artwork", "iPadOS Window Sizes", "402×533 · Artwork", "artwork", "ipad-air-11", window_size="402x533", simulated_chrome=True),
    Scenario("ipad-560x380-artwork", "iPadOS Window Sizes", "560×380 · Compact Landscape Artwork", "artwork", "ipad-air-11", window_size="560x380", simulated_chrome=True),
    Scenario("ipad-560x380-lyrics", "iPadOS Window Sizes", "560×380 · Compact Landscape Lyrics", "lyrics", "ipad-air-11", window_size="560x380", simulated_chrome=True),
    Scenario("ipad-720x520-lyrics", "iPadOS Window Sizes", "720×520 · Min Split Lyrics", "lyrics", "ipad-air-11", window_size="720x520", simulated_chrome=True),
    Scenario("ipad-720x520-queue", "iPadOS Window Sizes", "720×520 · Min Split Queue", "queue", "ipad-air-11", window_size="720x520", simulated_chrome=True),
    Scenario("ipad-1194x834-lyrics", "iPadOS Fullscreen (1194×834)", "Split · Lyrics", "lyrics", "ipad-air-11", window_size="1194x834", simulated_chrome=True),
    Scenario("ipad-1194x834-queue", "iPadOS Fullscreen (1194×834)", "Split · Queue", "queue", "ipad-air-11", window_size="1194x834", simulated_chrome=True),
    Scenario("ipad-360x480-folia", "iPadOS Fullscreen Lyrics", "360×480 · Folia Collapsed", "lyrics", "ipad-air-11", window_size="360x480", simulated_chrome=True, fullscreen_lyrics=True, settle_seconds=3.0),
    Scenario("ipad-360x480-folia-expanded", "iPadOS Fullscreen Lyrics", "360×480 · Folia Expanded", "lyrics", "ipad-air-11", window_size="360x480", simulated_chrome=True, fullscreen_lyrics=True, folia_expanded=True, settle_seconds=3.0),
    Scenario("ipad-1194x834-folia", "iPadOS Fullscreen Lyrics", "1194×834 · Folia Collapsed", "lyrics", "ipad-air-11", window_size="1194x834", simulated_chrome=True, fullscreen_lyrics=True, settle_seconds=3.0),
]


def run(cmd: list[str], *, check: bool = True, capture: bool = False, env: Optional[dict] = None) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, check=check, capture_output=capture, text=True, env=env)


def find_built_app() -> Path:
    derived_root = Path.home() / "Library" / "Developer" / "Xcode" / "DerivedData"
    candidates = sorted(
        derived_root.glob("MeloX-*/Build/Products/Debug-iphonesimulator/MeloX.app"),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
    if not candidates:
        raise FileNotFoundError("Could not find built Debug-iphonesimulator/MeloX.app in DerivedData")
    return candidates[0]


def build_simulator_app() -> Path:
    print("Building MeloX for iOS Simulator...")
    run([
        "xcodebuild",
        "-project", str(PROJECT),
        "-scheme", SCHEME,
        "-destination", "generic/platform=iOS Simulator",
        "-onlyUsePackageVersionsFromResolvedFile",
        "-disableAutomaticPackageResolution",
        "CODE_SIGNING_ALLOWED=NO",
        "build",
    ])
    return find_built_app()


def try_resolve_simulator(spec: DeviceSpec) -> Optional[tuple[str, bool, str]]:
    data_devices = json.loads(run(["xcrun", "simctl", "list", "devices", "-j"], capture=True).stdout)
    all_devices = [d for devs in data_devices["devices"].values() for d in devs if d.get("isAvailable")]

    for d in all_devices:
        if d.get("name") == spec.sim_name or d.get("deviceTypeIdentifier") == spec.device_type:
            return d["udid"], d.get("state") == "Booted", d.get("name", spec.display_name)

    data_runtimes = json.loads(run(["xcrun", "simctl", "list", "runtimes", "-j"], capture=True).stdout)
    ios_runtimes = [r for r in data_runtimes["runtimes"] if r.get("isAvailable") and "iOS" in r.get("name", "")]
    ios_runtimes.sort(key=lambda r: r.get("version", ""), reverse=True)

    allowed_types = (spec.device_type,) + spec.fallback_device_types
    for rt in ios_runtimes:
        supported = {dt["identifier"] for dt in rt.get("supportedDeviceTypes", [])}
        for dtype in allowed_types:
            if dtype in supported:
                proc = run(["xcrun", "simctl", "create", spec.sim_name, dtype, rt["identifier"]], check=False, capture=True)
                if proc.returncode == 0:
                    udid = proc.stdout.strip()
                    print(f"Created simulator {spec.sim_name} ({udid})")
                    return udid, False, spec.sim_name
    return None


def boot_simulator(udid: str) -> None:
    run(["xcrun", "simctl", "boot", udid], check=False, capture=True)
    run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=False, capture=True)
    run(["xcrun", "simctl", "ui", udid, "appearance", "dark"], check=False, capture=True)


def list_primary_display_uuids(udid: str) -> list[str]:
    proc = run(["xcrun", "simctl", "io", udid, "enumerate"], check=False, capture=True)
    if proc.returncode != 0:
        return []
    blocks = proc.stdout.split("Port:")
    found: list[tuple[int, str]] = []
    for block in blocks:
        if "Class: Display" not in block or "Display class: 0" not in block:
            continue
        m_uuid = re.search(r"UUID:\s*([0-9A-Fa-f-]+)", block)
        m_w = re.search(r"Default width:\s*(\d+)", block)
        if m_uuid:
            width = int(m_w.group(1)) if m_w else 0
            found.append((width, m_uuid.group(1)))
    # Prefer smaller (outer active cover display on iPhone Duo) first, fallback to larger.
    found.sort(key=lambda pair: pair[0])
    return [uuid for _, uuid in found]


def find_active_display(udid: str) -> Optional[str]:
    candidates = list_primary_display_uuids(udid)
    if len(candidates) <= 1:
        return candidates[0] if candidates else None
    with tempfile.TemporaryDirectory() as tmp:
        best_uuid = candidates[0]
        best_size = -1
        for uuid in candidates:
            probe = Path(tmp) / f"{uuid}.png"
            proc = run(["xcrun", "simctl", "io", udid, "screenshot", f"--display={uuid}", "--type=png", str(probe)], check=False, capture=True)
            if proc.returncode == 0 and probe.exists():
                sz = probe.stat().st_size
                if sz > best_size:
                    best_size = sz
                    best_uuid = uuid
        return best_uuid


def png_dimensions(path: Path) -> tuple[int, int]:
    raw = path.read_bytes()
    if len(raw) < 24 or raw[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path} is not a valid PNG file")
    width, height = struct.unpack(">II", raw[16:24])
    return width, height


def launch_and_capture(udid: str, display_uuid: Optional[str], scenario: Scenario, use_native_device: bool, out_dir: Path) -> dict:
    run(["xcrun", "simctl", "terminate", udid, BUNDLE_ID], check=False, capture=True)

    env = os.environ.copy()
    env["SIMCTL_CHILD_MELOX_UI_PREVIEW"] = "1"
    env["SIMCTL_CHILD_MELOX_UI_PAGE"] = scenario.page
    if scenario.window_size and (not use_native_device or scenario.simulated_chrome):
        env["SIMCTL_CHILD_MELOX_UI_WINDOW_SIZE"] = scenario.window_size
    if scenario.simulated_chrome:
        env["SIMCTL_CHILD_MELOX_UI_SIMULATED_CHROME"] = "1"
    if scenario.fullscreen_lyrics:
        env["SIMCTL_CHILD_MELOX_UI_FULLSCREEN_LYRICS"] = "1"
    if scenario.folia_expanded:
        env["SIMCTL_CHILD_MELOX_UI_FOLIA_EXPANDED"] = "1"

    run(["xcrun", "simctl", "launch", udid, BUNDLE_ID], env=env, capture=True)
    time.sleep(scenario.settle_seconds)

    out_path = out_dir / f"{scenario.id}.png"
    cmd = ["xcrun", "simctl", "io", udid, "screenshot", "--type=png"]
    if display_uuid:
        cmd.append(f"--display={display_uuid}")
    cmd.append(str(out_path))
    run(cmd)

    width, height = png_dimensions(out_path)
    size_bytes = out_path.stat().st_size
    if size_bytes < 5_000:
        raise RuntimeError(f"Screenshot too small ({size_bytes} bytes): {out_path}")

    print(f"  ✓ {scenario.id}: {width}×{height} ({size_bytes // 1024} KB)")
    return {
        **asdict(scenario),
        "rendered_on_native_device": use_native_device,
        "file": out_path.name,
        "width": width,
        "height": height,
        "bytes": size_bytes,
    }


def write_gallery(out_dir: Path, results: list[dict]) -> None:
    grouped: dict[str, list[dict]] = {}
    for item in results:
        grouped.setdefault(item["group"], []).append(item)

    sections = []
    for title, items in grouped.items():
        cards = []
        for it in items:
            cards.append(
                f"""
                <figure class="card">
                    <a href="{escape(it['file'])}" target="_blank">
                        <img src="{escape(it['file'])}" alt="{escape(it['label'])}" loading="lazy">
                    </a>
                    <figcaption>
                        <strong>{escape(it['label'])}</strong>
                        <span>{it['width']}×{it['height']} px · {it['bytes'] // 1024} KB</span>
                    </figcaption>
                </figure>
                """
            )
        sections.append(f"<section><h2>{escape(title)}</h2><div class='grid'>{''.join(cards)}</div></section>")

    html = f"""<!doctype html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<title>MeloX Player UI Layout Matrix</title>
<style>
  :root {{ color-scheme: dark; }}
  body {{ margin: 0; padding: 28px; background: #0d0f14; color: #f4f5f7; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; }}
  h1 {{ margin: 0 0 6px; font-size: 24px; }}
  p.sub {{ margin: 0 0 28px; color: #9aa3b2; font-size: 14px; }}
  h2 {{ margin: 28px 0 14px; font-size: 18px; border-bottom: 1px solid #262a35; padding-bottom: 6px; }}
  .grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 16px; }}
  .card {{ margin: 0; background: #161922; border: 1px solid #252a36; border-radius: 14px; overflow: hidden; }}
  .card img {{ width: 100%; height: 340px; object-fit: contain; background: #090b0f; display: block; }}
  figcaption {{ padding: 10px 12px; display: flex; flex-direction: column; gap: 2px; }}
  figcaption strong {{ font-size: 13px; }}
  figcaption span {{ font-size: 11px; color: #8c95a6; }}
</style>
</head>
<body>
  <h1>MeloX Player UI Layout Matrix</h1>
  <p class="sub">Rendered {len(results)} scenarios across {len(grouped)} groups (including iPhone Duo).</p>
  {''.join(sections)}
</body>
</html>
"""
    (out_dir / "index.html").write_text(html, encoding="utf-8")
    (out_dir / "summary.json").write_text(json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--only", type=str, default="", help="Only run scenarios whose id/label contains this substring")
    args = parser.parse_args()

    out_dir: Path = args.out
    out_dir.mkdir(parents=True, exist_ok=True)

    selected = SCENARIOS
    if args.only:
        needle = args.only.lower()
        selected = [s for s in selected if needle in s.id.lower() or needle in s.label.lower() or needle in s.group.lower()]
    if not selected:
        print("No scenarios matched filters.", file=sys.stderr)
        return 1

    app_path = find_built_app() if args.skip_build else build_simulator_app()
    print(f"Using app: {app_path}")

    device_map = {d.key: d for d in DEVICES}
    fallback_host = try_resolve_simulator(device_map["iphone-duo"])
    if not fallback_host:
        print("Error: No compatible simulator device found.", file=sys.stderr)
        return 1

    # Assign each scenario to its native simulator if available, else iPhone Duo host.
    assignments: dict[str, list[tuple[Scenario, bool]]] = {}
    resolved_cache: dict[str, Optional[tuple[str, bool, str]]] = {"iphone-duo": fallback_host}
    for s in selected:
        if s.preferred_device_key not in resolved_cache:
            resolved_cache[s.preferred_device_key] = try_resolve_simulator(device_map[s.preferred_device_key])
        target = resolved_cache[s.preferred_device_key]
        if target is not None:
            assignments.setdefault(target[0], []).append((s, True))
        else:
            assignments.setdefault(fallback_host[0], []).append((s, False))

    boot_state_by_udid = {v[0]: (v[1], v[2]) for v in resolved_cache.values() if v is not None}
    results: list[dict] = []

    for udid, items in assignments.items():
        was_booted, name = boot_state_by_udid[udid]
        print(f"\n=== Simulator: {name} ({udid}) — {len(items)} scenarios ===")
        try:
            boot_simulator(udid)
            run(["xcrun", "simctl", "install", udid, str(app_path)])
            # Warm launch once so we can reliably detect the active display on multi-display simulators (iPhone Duo).
            run(["xcrun", "simctl", "launch", udid, BUNDLE_ID], env={**os.environ, "SIMCTL_CHILD_MELOX_UI_PREVIEW": "1", "SIMCTL_CHILD_MELOX_UI_PAGE": "artwork"}, capture=True)
            time.sleep(2.5)
            display_uuid = find_active_display(udid)
            if display_uuid:
                print(f"  Active display UUID: {display_uuid}")

            for scenario, is_native in items:
                results.append(launch_and_capture(udid, display_uuid, scenario, is_native, out_dir))
        finally:
            run(["xcrun", "simctl", "terminate", udid, BUNDLE_ID], check=False, capture=True)
            if not was_booted:
                run(["xcrun", "simctl", "shutdown", udid], check=False, capture=True)

    write_gallery(out_dir, results)
    print(f"\nDone! {len(results)} screenshots saved to {out_dir}")
    print(f"Gallery: {out_dir / 'index.html'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
