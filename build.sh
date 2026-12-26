#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bundle=build/ContextRing.app
mkdir -p "$bundle/Contents/MacOS"
cp Resources/Info.plist "$bundle/Contents/"
export MACOSX_DEPLOYMENT_TARGET=13.0
xcrun swiftc -O -module-cache-path build/cache Sources/main.swift -o "$bundle/Contents/MacOS/ContextRing"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
"$bundle/Contents/MacOS/ContextRing" --check
