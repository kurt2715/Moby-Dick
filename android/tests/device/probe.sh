#!/bin/bash
set -eu
source env.sh
out=build/pixelV1
d="$out/probe"
mkdir -p "$d/classes"
api=$ANDROID_HOME/platforms/android-35/android.jar
cat >"$d/AndroidManifest.xml" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="local.mobydick.probe">
<uses-sdk android:minSdkVersion="30" android:targetSdkVersion="35"/>
<application android:hasCode="true"/>
<instrumentation android:name=".Probe" android:targetPackage="local.mobydick.validationv1"/>
</manifest>
XML
javac --release 11 -cp "$api" -d "$d/classes" android/tests/device/Probe.java
d8 --min-api 30 --lib "$api" --output "$d" "$d"/classes/local/mobydick/probe/*.class
aapt2 link -I "$api" --manifest "$d/AndroidManifest.xml" -o "$d/raw.apk"
(cd "$d" && zip -q raw.apk classes.dex)
zipalign -f 4 "$d/raw.apk" "$d/aligned.apk"
apksigner sign --ks "$out/test.keystore" --ks-pass pass:android --out "$d/test.apk" "$d/aligned.apk"
adb -d install --no-incremental -r "$d/test.apk"
adb -d shell pm set-permission-flags local.mobydick.validationv1 android.permission.CAMERA user-fixed
adb -d shell dumpsys window policy|grep -q 'showing=false'
adb -d shell am instrument -w local.mobydick.probe/.Probe
