#!/bin/zsh
# Builds Sip.app into ./build. Pass --install to copy it to /Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=build/Sip.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Sip "$APP/Contents/MacOS/Sip"
cp Support/Info.plist "$APP/Contents/Info.plist"
# Ad-hoc sign so macOS can remember the Location permission for this bundle ID.
codesign --force --sign - --identifier com.anenth.sip "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Sip 2>/dev/null || true
  rm -rf /Applications/Sip.app
  cp -R "$APP" /Applications/
  open /Applications/Sip.app
  echo "Installed to /Applications/Sip.app"
fi
