#!/bin/sh
# Build from source into a new directory without importing an older app or cache.
set -eu
out=${1:?Usage: packaging/repack.sh new-output-directory}
mkdir "$out"
out=$(cd "$out" && pwd -P)
cd "$(dirname "$0")/.."
./packaging/build-gui.sh
app="$out/stage/BottleDock.app"
contents="$app/Contents"
res="$contents/Resources"
bin="$contents/MacOS"
mkdir -p "$bin" "$res/engine"
ln -s /Applications "$out/stage/Applications"
cp packaging/Info.plist "$contents/"
plutil -lint "$contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")
cp engine/runner "$res/engine/runner"
lipo -create gui/.build/arm64-apple-macosx/release/WineLauncher \
    gui/.build/x86_64-apple-macosx/release/WineLauncher -output "$bin/WineLauncherGUI"
strip -S -x "$bin/WineLauncherGUI"
clang -O2 -Wall -Werror -fobjc-arc -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
    -framework Foundation packaging/WineLauncher.m -o "$bin/BottleDock"

icons="$out/BottleDock.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" assets/BottleDock.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    double=$((size*2))
    sips -z "$double" "$double" assets/BottleDock.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$res/BottleDock.icns"

python3 packaging/runtime.py "$contents"
for binary in "$contents"/Frameworks/* "$contents/Helpers/python3" "$bin/WineLauncherGUI"; do
    codesign --force --sign - "$binary"
done
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
cmp engine/runner "$res/engine/runner"
"$contents/Helpers/python3" "$res/engine/runner" list --json
dmg="$out/BottleDock-$version.dmg"
hdiutil create -volname BottleDock -srcfolder "$out/stage" -format UDZO "$dmg"
hdiutil verify "$dmg"
shasum -a 256 "$dmg"
