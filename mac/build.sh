#!/bin/bash
set -eu
app=build/白鲸.app/Contents
mkdir -p "$app"/{MacOS,Resources}
rm -f "$app/Resources"/{schema,bench,search,seed}.sql
cp shared/library.sql "$app/Resources/"
cp mac/Whale.icns "$app/Resources/"
echo '<plist version="1.0"><dict><key>CFBundleIconFile</key><string>Whale.icns</string><key>CFBundleExecutable</key><string>Whale</string><key>CFBundleIdentifier</key><string>local.mobydick.app</string><key>CFBundleName</key><string>白鲸</string><key>CFBundleShortVersionString</key><string>0.6.7-rc1</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>' > "$app/Info.plist"
swiftc -whole-module-optimization -parse-as-library -O mac/*.swift -o "$app/MacOS/Whale"
codesign --force --sign - "$app/.."
