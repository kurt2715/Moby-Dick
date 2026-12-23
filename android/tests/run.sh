#!/bin/bash
set -eu
source env.sh
classpath="build/app.jar:.tools/whale/zxing.jar:.tools/gradle-8.11.1/lib/kotlin-stdlib-2.0.20.jar:$ANDROID_HOME/platforms/android-35/android.jar"
java -cp "$classpath" android/tests/ScanChecks.java
apksigner verify build/Whale-lab.apk
