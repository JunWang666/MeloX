#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-all}"
SKIP_BUILD=0

for arg in "$@"; do
  if [[ "$arg" == "--skip-build" ]]; then
    SKIP_BUILD=1
  fi
done

run_renderer() {
  local out_dir="$ROOT/build/ui-snapshots/image-renderer"
  mkdir -p "$out_dir"
  local bin="/tmp/melox_image_renderer_checks"

  echo "==> [Scheme 2] Compiling pure Swift ImageRenderer checks (no simulator)..."
  swiftc -o "$bin" \
    "$ROOT/Tests/UI/SwiftUIImageRendererChecks.swift" \
    "$ROOT/MeloXShared/Karaoke/KaraokeVocalConfiguration.swift" \
    "$ROOT/MeloXShared/Karaoke/KaraokeSingComponents.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Models/FoliaAnimationIntensity.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Models/FoliaBackgroundStyle.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Models/FoliaDeterministicRandom.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Models/FoliaLyricDocument.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Models/FoliaMode.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Theme/FoliaThemePalette.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaVisualizerInput.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaFumeVisualizer.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaLuminousVisualizer.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaMindscapeVisualizer.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaTiltVisualizer.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaPartitaVisualizer.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaSonnetVisualizer.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Visualizers/FoliaTemperaVisualizer.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Stage/FoliaSubtitleOverlayView.swift" \
    "$ROOT/MeloXShared/FoliaLyrics/Stage/FoliaTrackTransitionView.swift"

  "$bin" "$out_dir"
  rm -f "$bin"
}

find_simulator_udid() {
  python3 - <<'PY'
import json, subprocess, sys
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
preferred = ["iPad Air 11-inch (M4)", "iPad Pro 11-inch (M5)", "iPhone 18 Pro", "iPhone 17", "iPhone Duo"]
candidates = []
for rt, devs in data.get("devices", {}).items():
    if "iOS" not in rt:
        continue
    for d in devs:
        if d.get("isAvailable"):
            candidates.append(d)
if not candidates:
    sys.exit(1)
# Prefer already-booted iOS simulator first.
for d in candidates:
    if d.get("state") == "Booted":
        print(d["udid"])
        sys.exit(0)
for name in preferred:
    for d in candidates:
        if d.get("name") == name:
            print(d["udid"])
            sys.exit(0)
print(candidates[0]["udid"])
PY
}

run_batch() {
  local out_dir="$ROOT/build/ui-snapshots/batch"
  rm -rf "$out_dir"
  mkdir -p "$out_dir"

  if [[ "$SKIP_BUILD" -eq 0 ]]; then
    echo "==> [Scheme 3] Building MeloX for iOS Simulator..."
    xcodebuild \
      -project "$ROOT/MeloX.xcodeproj" \
      -scheme MeloX \
      -destination 'generic/platform=iOS Simulator' \
      -onlyUsePackageVersionsFromResolvedFile \
      -disableAutomaticPackageResolution \
      CODE_SIGNING_ALLOWED=NO \
      build
  fi

  local app_path
  app_path="$(find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 5 -path '*/Build/Products/Debug-iphonesimulator/MeloX.app' 2>/dev/null | head -n 1)"
  if [[ -z "$app_path" ]]; then
    echo "Error: Debug-iphonesimulator/MeloX.app not found in DerivedData." >&2
    exit 1
  fi

  local udid
  udid="$(find_simulator_udid)"
  echo "==> [Scheme 3] Using simulator $udid"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl terminate "$udid" com.gouzuang.meloX 2>/dev/null || true
  xcrun simctl install "$udid" "$app_path"

  echo "==> [Scheme 3] Launching single-pass UIHostingController snapshot batch..."
  SIMCTL_CHILD_MELOX_UI_PREVIEW=1 \
  SIMCTL_CHILD_MELOX_UI_BATCH_SNAPSHOT=1 \
  SIMCTL_CHILD_MELOX_UI_SNAPSHOT_OUT="$out_dir" \
    xcrun simctl launch "$udid" com.gouzuang.meloX >/dev/null

  local done_file="$out_dir/DONE.json"
  local waited=0
  while [[ ! -f "$done_file" && "$waited" -lt 120 ]]; do
    sleep 1
    waited=$((waited + 1))
  done

  xcrun simctl terminate "$udid" com.gouzuang.meloX 2>/dev/null || true

  if [[ ! -f "$done_file" ]]; then
    echo "Error: Timed out waiting for $done_file" >&2
    exit 1
  fi

  cat "$done_file"
  echo
  echo "Gallery: $out_dir/index.html"
}

run_native_sim() {
  echo "==> [Native Sim] Running Tools/Tests/test_player_ui_layouts.py..."
  if [[ "$SKIP_BUILD" -eq 1 ]]; then
    python3 "$ROOT/Tools/Tests/test_player_ui_layouts.py" --skip-build
  else
    python3 "$ROOT/Tools/Tests/test_player_ui_layouts.py"
  fi
}

case "$MODE" in
  renderer)
    run_renderer
    ;;
  batch)
    run_batch
    ;;
  native-sim)
    run_native_sim
    ;;
  all)
    run_renderer
    run_batch
    ;;
  *)
    echo "Usage: $0 [renderer|batch|native-sim|all] [--skip-build]" >&2
    exit 1
    ;;
esac
