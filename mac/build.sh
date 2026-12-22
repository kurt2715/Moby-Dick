#!/bin/bash
set -eu
app=build/白鲸.app/Contents
mkdir -p "$app"/{MacOS,Resources}
cp shared/*.sql "$app/Resources/"
echo '<plist version="1.0"><dict><key>CFBundleExecutable</key><string>Whale</string><key>CFBundleIdentifier</key><string>local.mobydick.lab</string><key>CFBundleName</key><string>白鲸</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>' > "$app/Info.plist"
swiftc -parse-as-library -O mac/*.swift -o "$app/MacOS/Whale"
