#!/bin/bash
set -eu
dest=build/mac-ui
mkdir -p "$dest"
app="$dest/WhaleUITest.app/Contents"
mkdir -p "$app"/{MacOS,Resources}
cp shared/library.sql mac/Whale.icns android/res/drawable-nodpi/douban.png "$app/Resources/"
echo '<plist version="1.0"><dict><key>CFBundleIconFile</key><string>Whale.icns</string><key>CFBundleExecutable</key><string>WhaleUITest</string><key>CFBundleIdentifier</key><string>local.mobydick.uitest</string><key>CFBundleName</key><string>白鲸验收</string><key>CFBundleShortVersionString</key><string>0.6.9-rc1</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>' > "$app/Info.plist"
swiftc -whole-module-optimization -O -parse-as-library -D UI_ACCEPTANCE mac/*.swift mac/tests/Acceptance.swift -o "$app/MacOS/WhaleUITest"
codesign --force --sign - "$app/.."
if [ ! -d "$dest/generated" ] && ! python3 -c 'import PIL' 2>/dev/null; then
  python3 -m venv "$dest/venv"
  "$dest/venv/bin/python" -m pip install pillow
  "$dest/venv/bin/python" tests/library_bench.py "$dest/generated"
fi
python3 mac/tests/native.py "$@"
