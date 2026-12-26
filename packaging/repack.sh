#!/bin/sh
# Rebuild the launcher and GUI using the signed app's engine and Python runtime.
set -eu
src=${1:?Usage: repack.sh WineLauncher.app new-output-directory}
out=${2:?Missing output directory}
here=$(cd "$(dirname "$0")" && pwd)
app="$out/stage/WineLauncher.app"
codesign --verify --deep --strict "$src"
test -x "$src/Contents/MacOS/WineLauncherGUI"
test -x "$src/Contents/Helpers/python3"
test -f "$src/Contents/Resources/engine/runner"
mkdir "$out"
mkdir "$out/stage"
ditto "$src" "$app"
ln -s /Applications "$out/stage/Applications"
for arch in arm64 x86_64; do
    swiftc -O -swift-version 6 -parse-as-library -target "$arch-apple-macosx14.0" \
        -module-cache-path "$out/cache" -module-name WineLauncher \
        "$here"/../gui/Sources/WineLauncher/*.swift -o "$out/gui-$arch"
done
lipo -create "$out/gui-arm64" "$out/gui-x86_64" -output "$out/WineLauncherGUI"
codesign --force --sign - "$out/WineLauncherGUI"
mv "$out/WineLauncherGUI" "$app/Contents/MacOS/WineLauncherGUI"
clang -Wall -Werror -fobjc-arc -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
    -framework Foundation "$here/WineLauncher.m" -o "$out/WineLauncher"
mv "$out/WineLauncher" "$app/Contents/MacOS/WineLauncher"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
cmp "$src/Contents/Resources/engine/runner" "$app/Contents/Resources/engine/runner"
hdiutil create -volname WineLauncher -srcfolder "$out/stage" -format UDZO "$out/WineLauncher.dmg"
hdiutil verify "$out/WineLauncher.dmg"
