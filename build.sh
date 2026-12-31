#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="build/Remember Chit.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp License.txt ReadMe.txt "$app/Contents/Resources/"
swiftc -module-cache-path "$PWD/build/Modules" main.swift -o "$app/Contents/MacOS/ChituRecall"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [ "${1:-}" = "--test" ]; then "$app/Contents/MacOS/ChituRecall" --test; fi
