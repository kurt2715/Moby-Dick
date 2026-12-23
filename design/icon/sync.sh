#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
src=design/icon/MobyDick-v6.png
mkdir -p build/Whale.iconset android/res/mipmap-xxxhdpi
for n in 16 32 128 256 512; do
 sips -Z "$n" "$src" --out "build/Whale.iconset/icon_${n}x$n.png" >/dev/null
 sips -Z "$((2*n))" "$src" --out "build/Whale.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns build/Whale.iconset -o mac/Whale.icns
sips -Z 154 -p 192 192 --padColor 022442 "$src" --out android/res/mipmap-xxxhdpi/whale.png >/dev/null
node <<'JS'
const fs=require('fs'), path='design/index.html'
const html=fs.readFileSync(path,'utf8')
const icon=fs.readFileSync('android/res/mipmap-xxxhdpi/whale.png').toString('base64')
const updated=html.replace(/(<link rel="icon"[^>]+base64,)[^"]+/,(_,prefix)=>prefix+icon)
if(!updated.includes(icon))throw Error('Missing icon')
fs.writeFileSync(path,updated)
JS
