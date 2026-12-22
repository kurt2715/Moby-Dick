#!/bin/bash
set -eu
source env.sh
mkdir -p build
lib=.tools/gradle-8.11.1/lib
std=$lib/kotlin-stdlib-2.0.20.jar
api=$ANDROID_HOME/platforms/android-35/android.jar
java -cp "$lib/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-reflect -no-stdlib -cp "$api:$std" android/Shelf.kt -d build/app.jar
d8 --release --min-api 28 --lib "$api" --output build build/app.jar "$std"
aapt2 link -I "$api" --manifest android/AndroidManifest.xml -A shared -o build/raw.apk
(cd build && zip -q raw.apk classes.dex)
zipalign -f 4 build/raw.apk build/aligned.apk
key=.tools/debug.keystore
if [[ ! -f $key ]]; then
 keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias lab -dname CN=Lab -keyalg RSA -validity 3650
fi
apksigner sign --ks "$key" --ks-pass pass:android --out build/Whale-lab.apk build/aligned.apk
apksigner verify build/Whale-lab.apk
