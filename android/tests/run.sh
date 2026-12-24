#!/bin/bash
set -eu
source env.sh
classpath="build/app.jar:.tools/whale/zxing.jar:.tools/gradle-8.11.1/lib/kotlin-stdlib-2.0.20.jar:$ANDROID_HOME/platforms/android-35/android.jar"
java -cp "$classpath" android/tests/ScanChecks.java
apksigner verify "${1:-build/Whale-lab.apk}"
json=.tools/whale/test-json.jar
[[ -f $json ]] || curl -fsSL https://repo.maven.apache.org/maven2/org/json/json/20240303/json-20240303.jar -o "$json"
echo "3cf6cd6892e32e2b4c1c39e0f52f5248a2f5b37646fdfbb79a66b46b618414ed  $json" | shasum -a 256 -c -
java -cp "$json:$classpath" android/tests/GoogleChecks.java
