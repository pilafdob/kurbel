#!/bin/zsh
# Builds, signs and installs the menu bar app to ~/Applications, then restarts it. Connected agents reconnect by themselves.
# Signing with the same certificate each time is what lets macOS keep the permissions it was given.
# Run it through: lockf -k /tmp/creator-bridge-app.lock scripts/app.sh
set -euo pipefail
cd "$(dirname "$0")/.."
if (( $# > 1 )) || [[ -n "${1:-}" && "$1" != "--stage-only" ]]; then
    echo "usage: scripts/app.sh [--stage-only]" >&2
    exit 2
fi
field() { /usr/libexec/PlistBuddy -c "Print :$1" App/Info.plist }
name=$(field CFBundleName); id=$(field CFBundleIdentifier); command=${name:l}
for product in BridgeApp creator-bridge; do
    swift build -c release --scratch-path .build-app --product $product 2>&1 | { grep -E "error:|Build complete" || true }
done

app=".build-app/$name.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp App/Info.plist "$app/Contents/"
cp .build-app/release/BridgeApp "$app/Contents/MacOS/$name"
# The app draws its own icon, from the same geometry as the menu bar icon.
rm -rf .build-app/AppIcon.iconset
.build-app/release/BridgeApp --write-icon .build-app/AppIcon.iconset
iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" .build-app/AppIcon.iconset
mkdir "$app/Contents/Resources/Skill"; cp -R plugin .claude-plugin "$app/Contents/Resources/Skill/"; find "$app/Contents/Resources/Skill" -name .DS_Store -delete
cp .build-app/release/creator-bridge "$app/Contents/Helpers/$command"
identity=${KURBEL_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}
[[ -n $identity ]] || { echo "No Apple Development certificate found."; exit 1 }
codesign --force --options runtime --timestamp=none --identifier "$id.tool" --sign "$identity" "$app/Contents/Helpers/$command"
codesign --force --options runtime --timestamp=none --entitlements App/App.entitlements --sign "$identity" "$app"
codesign --verify --strict --deep "$app"

if [[ "${1:-}" == "--stage-only" ]]; then
    echo "signed $app without restarting the installed app"
    exit 0
fi

python3 -B scripts/install_staged.py
