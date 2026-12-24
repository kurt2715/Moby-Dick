#!/bin/bash
# Use the exact release bytecode in an isolated, offline installation.
set -eu
source env.sh
d(){ adb -d "$@"; }
p=local.mobydick.validationv1
out=build/pixelV1
mkdir -p "$out/assets" "$out/probe"
base=build/Moby-Dick-Android.apk
[[ -f "$base" ]] || { echo 'Run WHALE_PUBLIC=1 bash android/build.sh first';exit 1; }
! unzip -l "$base" | grep -q deployment.txt || exit 1
cp shared/library.sql "$out/assets"
unzip -p "$base" classes.dex >"$out/classes.dex"
cmp "$out/classes.dex" build/classes.dex
key="$out/test.keystore"
if [[ ! -f "$key" ]];then
 keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias test -dname CN=Isolated -keyalg RSA -validity 365
fi
api=$ANDROID_HOME/platforms/android-35/android.jar
sed -e "s/package=\"local.mobydick.app\"/package=\"$p\"/" -e 's/android:name=".Shelf"/android:name="local.mobydick.app.Shelf"/' -e 's/label="白鲸"/label="白鲸验收"/' android/AndroidManifest.xml >"$out/AndroidManifest.xml"
for apk in seed measure;do
 flag=''
 [[ "$apk" == seed ]] && flag=--debug-mode
 aapt2 link $flag build/icons.zip -I "$api" --manifest "$out/AndroidManifest.xml" -A "$out/assets" -o "$out/raw.apk"
 (cd "$out" && zip -q raw.apk classes.dex)
 zipalign -f 4 "$out/raw.apk" "$out/aligned.apk"
 apksigner sign --ks "$key" --ks-pass pass:android --out "$out/$apk.apk" "$out/aligned.apk"
done
cmp <(unzip -p "$out/measure.apk" classes.dex) "$out/classes.dex"
! aapt dump badging "$out/measure.apk" | grep -q 'application-debuggable' || exit 1
if [[ "${1:-}" == seed ]];then
 fixture="${WHALE_FIXTURE:-build/mac-ui/generated}"
 [[ $(sqlite3 -readonly "$fixture/library.sqlite" "select count(*)=10000 and min(id glob 'fixture-[0-9][0-9][0-9][0-9][0-9]') from books") == 1 ]]
 [[ $(find "$fixture/Covers" -type f -name 'fixture-?????.jpg' | wc -l) -eq 10000 ]]
 d install --no-incremental -r "$out/seed.apk"
 d shell am force-stop "$p"
 for suffix in wal shm journal; do
  file="databases/library.sqlite-$suffix"
  if d shell run-as "$p" test -f "$file";then d shell run-as "$p" unlink "$file";fi
 done
 d shell run-as "$p" mkdir -p databases
 d push "$fixture/library.sqlite" /data/local/tmp/whale-validation.sqlite
 d shell run-as "$p" cp /data/local/tmp/whale-validation.sqlite databases/library.sqlite
 cmp "$fixture/library.sqlite" <(d exec-out run-as "$p" cat databases/library.sqlite)
 d shell unlink /data/local/tmp/whale-validation.sqlite
 (cd "$fixture" && printf "%s\n" Covers/fixture-?????.jpg | COPYFILE_DISABLE=1 tar -cf - -T -) | d shell -T "run-as $p tar -xf - -C databases"
 [[ $(d shell run-as "$p" ls databases/Covers|grep -c '^fixture-') == 10000 ]]
fi
d install --no-incremental -r "$out/measure.apk"
shasum -a 256 "$base" "$out/measure.apk" "$out/classes.dex" >"$out/sha256.txt"
