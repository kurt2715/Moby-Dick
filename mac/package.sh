#!/bin/bash
set -euo pipefail
python3 tests/mac_gate.py
app=build/白鲸.app
codesign --verify --deep --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
out="build/Moby-Dick-$version-macOS.dmg"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/白鲸.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "白鲸 $version" -srcfolder "$stage" -format UDZO -ov "$out"
hdiutil verify "$out"
