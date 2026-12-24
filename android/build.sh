#!/bin/bash
set -eu
source env.sh
mkdir -p build .tools/whale
zx=.tools/whale/zxing.jar
[[ -f $zx ]] || curl -fsSL https://repo.maven.apache.org/maven2/com/google/zxing/core/3.5.3/core-3.5.3.jar -o "$zx"
echo "8d8064c1636fdaef7189dd9055c7d59950a8940a12f2293956446ec3c109fd82  $zx" | shasum -a 256 -c -
lib=.tools/gradle-8.11.1/lib
std=$lib/kotlin-stdlib-2.0.20.jar
api=$ANDROID_HOME/platforms/android-35/android.jar
java -cp "$lib/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-reflect -no-stdlib -cp "$api:$std:$zx" android/*.kt -d build/app.jar
d8 --release --min-api 28 --lib "$api" --output build build/app.jar "$std" "$zx"
aapt2 compile --dir android/res -o build/icons.zip
assets=$(mktemp -d)
trap 'rm -rf "$assets"' EXIT
cp shared/library.sql "$assets/"
config="$HOME/Library/Application Support/MobyDick/Migration/google-service.json"
if [[ "${WHALE_PUBLIC:-0}" != 1 && -f "$config" && "${WHALE_OFFLINE_ONLY:-0}" != 1 ]]; then
 python3 - "$config" "$assets/deployment.txt" <<'PYCONFIG'
import sys,json,re,pathlib
value=json.loads(pathlib.Path(sys.argv[1]).read_text())["deploymentId"]
if not re.fullmatch('[a-zA-Z0-9_-]{10,256}',value): raise ValueError("Invalid deployment")
pathlib.Path(sys.argv[2]).write_text(value)
PYCONFIG
fi
# Only isolated offline fixture builds may enable run-as for test seeding.
debug_flag=""
if [[ "${WHALE_PUBLIC:-0}" != 1 && "${WHALE_OFFLINE_ONLY:-0}" == 1 ]]; then debug_flag=--debug-mode; fi
aapt2 link $debug_flag build/icons.zip -I "$api" --manifest android/AndroidManifest.xml -A "$assets" -o build/raw.apk
(cd build && zip -q raw.apk classes.dex)
zipalign -f 4 build/raw.apk build/aligned.apk
key=.tools/debug.keystore
apk=build/Whale-lab.apk
if [[ "${WHALE_PUBLIC:-0}" == 1 ]]; then
 [[ -f "$key" ]] || { echo "缺少原签名密钥，禁止生成替代密钥" >&2; exit 1; }
 apk=build/Moby-Dick-Android.apk
fi
if [[ ! -f $key ]]; then
 keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias lab -dname CN=Lab -keyalg RSA -validity 3650
fi
apksigner sign --ks "$key" --ks-pass pass:android --out "$apk" build/aligned.apk
apksigner verify "$apk"
