#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
for arch in arm64 x86_64; do
    swift build --package-path gui -c release --build-system native \
        --triple "$arch-apple-macosx14.0" --product WineLauncher
done
