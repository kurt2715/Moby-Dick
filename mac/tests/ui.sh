#!/bin/bash
set -eu
dest=build/mac-ui
mkdir -p "$dest"
bash mac/build.sh
if [ ! -d "$dest/generated" ] && ! python3 -c 'import PIL' 2>/dev/null; then
  python3 -m venv "$dest/venv"
  "$dest/venv/bin/python" -m pip install pillow
  "$dest/venv/bin/python" tests/library_bench.py "$dest/generated"
fi
python3 mac/tests/native.py "$@"
