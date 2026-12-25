#!/bin/zsh
# Builds "Machari Broadcast.app" (release) next to this script.
# The executable inside, the bundle ID and the MCP binary keep their CueVideo names on purpose.
set -e
cd "$(dirname "$0")"
MODE=${1:-release}
swift build -c $MODE
BIN="$(swift build -c $MODE --show-bin-path)/CueVideo"
APP="Machari Broadcast.app"
zsh Tools/build-encoder.sh "$(dirname "$BIN")/machari-encoder"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CueVideo"
mkdir -p "$APP/Contents/Resources/Production"
cp Tools/Production/{server.py,desk.html,recorder.py,recorder.example.json} "$APP/Contents/Resources/Production/"
if [[ -x "$(dirname "$BIN")/machari-encoder" ]]; then cp "$(dirname "$BIN")/machari-encoder" "$APP/Contents/MacOS/"; fi
cp "$(dirname "$BIN")/cuevideo-mcp" "$APP/Contents/MacOS/cuevideo-mcp"
cp Resources/Figtree-VariableFont_wght.ttf "$APP/Contents/Resources/"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Machari Broadcast</string>
  <key>CFBundleDisplayName</key><string>Machari Broadcast</string>
  <key>CFBundleIdentifier</key><string>com.churchfront.cuevideo</string>
  <key>CFBundleExecutable</key><string>CueVideo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.3</string>
  <key>CFBundleVersion</key><string>4</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSCameraUsageDescription</key><string>Afficher la webcam ou la carte vidéo sélectionnée dans la régie Machari Broadcast.</string>
  <key>NSMicrophoneUsageDescription</key><string>Machari Broadcast utilise les entrées audio que vous connectez au mixeur.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Machari Broadcast controls your ATEM switcher and PTZ cameras and shows NDI and RTSP video from your cameras and network.</string>
  <key>NSBonjourServices</key><array><string>_machari._tcp</string><string>_ndi._tcp</string><string>_blackmagic._tcp</string><string>_http._tcp</string></array>
</dict>
</plist>
PLIST
if [[ -n "${MACHARI_GOOGLE_CLIENT_ID:-}" || -n "${MACHARI_GOOGLE_CLIENT_SECRET:-}" ]]; then
    python3 - "$APP/Contents/Resources/GoogleDesktop.plist" <<'PYTHON'
import os, plistlib, re, sys
identifier = os.environ.get("MACHARI_GOOGLE_CLIENT_ID", "").strip()
secret = os.environ.get("MACHARI_GOOGLE_CLIENT_SECRET", "").strip()
if not re.fullmatch(r"[0-9]+-[A-Za-z0-9_-]+[.]apps[.]googleusercontent[.]com", identifier) or not secret:
    sys.exit("Configuration OAuth de bureau incomplète")
with open(sys.argv[1], "wb") as resource:
    plistlib.dump(dict(client_id=identifier, client_secret=secret), resource)
PYTHON
elif [[ -f "$HOME/Library/Application Support/Machari Broadcast/GoogleDesktop.plist" ]]; then
    install -m 600 "$HOME/Library/Application Support/Machari Broadcast/GoogleDesktop.plist" "$APP/Contents/Resources/GoogleDesktop.plist"
fi
cp -R Sources/MachariSuite/Assets "$APP/Contents/Resources/"
codesign --force --deep --sign - "$APP"
LIVE="Machari Live Text.app"
mkdir -p "$LIVE/Contents/MacOS" "$LIVE/Contents/Resources"
cp "$(dirname "$BIN")/MachariLiveText" "$LIVE/Contents/MacOS/"
cp -R Sources/MachariSuite/Assets "$LIVE/Contents/Resources/"
python3 - "$LIVE/Contents/Info.plist" <<'PYTHON'
import sys,plistlib
with open(sys.argv[1],"wb") as target:
    plistlib.dump(dict(CFBundleName="Machari Live Text",CFBundleDisplayName="Machari Live Text",
                      CFBundleIdentifier="com.machari.live-text",CFBundleExecutable="MachariLiveText",
                      CFBundlePackageType="APPL",CFBundleShortVersionString="1.0",CFBundleVersion="1",
                      NSBonjourServices=["_machari._tcp"],NSLocalNetworkUsageDescription="Découvrir les régies Machari sur ce réseau.",LSMinimumSystemVersion="14.0",NSHighResolutionCapable=True),target)
PYTHON
codesign --force --deep --sign - "$LIVE"
# Tell Finder and the Dock the bundle changed, so they drop the icon they remembered.
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" 2>/dev/null || true
echo "Built $(pwd)/$APP"
