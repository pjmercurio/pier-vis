#!/bin/zsh
# Retrain the Pier Cam visibility model.
#   tools/train_visibility.sh [folder]   (default: ~/Downloads/pier training)
# Images are labelled by the leading number in their file name, in feet
# ("15 (3).png" = 15 ft). Observations logged with the app's slider are added
# automatically. Rebuild the app afterwards (./build_app.sh or Xcode).
set -euo pipefail
cd "$(dirname "$0")/.."
FOLDER="${1:-$HOME/Downloads/pier training}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Gather images: the labelled folder plus any logged app observations.
mkdir -p "$WORK/images"
for f in "$FOLDER"/*.(png|jpg|jpeg)(N); do ln -s "$f" "$WORK/images/${f:t}"; done
OBS="$HOME/Library/Application Support/PierVis/visibility"
if [[ -f "$OBS/observations.jsonl" ]]; then
  python3 - "$OBS" "$WORK/images" <<'PY'
import json, os, sys
obs, out = sys.argv[1], sys.argv[2]
for i, line in enumerate(open(os.path.join(obs, "observations.jsonl"))):
    o = json.loads(line)
    src = os.path.join(obs, o["frame"])
    if os.path.exists(src):
        ft = round(o["observedMeters"] * 3.28084)
        os.symlink(src, os.path.join(out, f"{ft} (logged {i}).jpg"))
PY
fi

swiftc -O -parse-as-library $(find PierViz -name "*.swift" ! -name PierVizMain.swift) tools/VisibilityFeatures.swift \
  -o "$WORK/visibility-features"
"$WORK/visibility-features" "$WORK/images" > "$WORK/features.jsonl"
python3 tools/fit_visibility.py "$WORK/features.jsonl" PierViz/PierCam/VisibilityModelWeights.swift 10
