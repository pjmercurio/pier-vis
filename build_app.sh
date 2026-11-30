#!/bin/zsh
# Builds PierVis.app from the Xcode project (same as Product ▸ Build in Xcode, Release).
#   ./build_app.sh            -> ./build/PierVis.app
#   ./build_app.sh --install  -> also copies it to /Applications and launches it
set -euo pipefail
cd "$(dirname "$0")"

# Use Xcode even if the command line tools are the selected developer directory.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == *CommandLineTools* && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

xcodebuild -project PierViz.xcodeproj -scheme PierViz -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData -quiet build

APP="build/PierVis.app"
rm -rf "$APP"
cp -R build/DerivedData/Build/Products/Release/PierVis.app "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x PierViz 2>/dev/null || true
  pkill -x PierVis 2>/dev/null || true
  rm -rf /Applications/PierViz.app /Applications/PierVis.app
  cp -R "$APP" /Applications/
  open /Applications/PierVis.app
  echo "Installed to /Applications/PierVis.app"
fi
