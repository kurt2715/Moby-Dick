#!/bin/bash
set -euo pipefail
source env.sh
out=build/pixelV1
adb -d shell dumpsys window policy | grep 'showing=false' >/dev/null
bash android/tests/device/prepare.sh seed
python3 android/tests/device/launch.py > "$out/launch.json"
bash android/tests/device/probe.sh > "$out/instrument.log"
python3 android/tests/device/check.py
