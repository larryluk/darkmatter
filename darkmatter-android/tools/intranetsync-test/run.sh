#!/bin/bash
# 内网「同步网页服务」纯逻辑（IntranetSyncLogic）的 JVM 验证脚本。
# 前置：先在 darkmatter-android 下完成一次 assembleRelease（产出编译后的 IntranetSyncLogic.class）。
# 用法：bash tools/intranetsync-test/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

JAVA_HOME="${JAVA_HOME:-/usr/local/opt/openjdk@21}"
GRADLE_HOME="${GRADLE_USER_HOME:-$HOME/.gradle}"
CLASSES="app/build/intermediates/built_in_kotlinc/release/compileReleaseKotlin/classes"
if [ ! -d "$CLASSES" ]; then
  CLASSES="$(find app/build -type d -path '*compileReleaseKotlin/classes' | head -1)"
fi
STDLIB="$(find "$GRADLE_HOME/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib" -name 'kotlin-stdlib-*.jar' | head -1)"

if [ ! -d "$CLASSES" ]; then echo "missing $CLASSES; run ./gradlew assembleRelease first" >&2; exit 2; fi
if [ ! -f "$STDLIB" ]; then echo "missing kotlin-stdlib jar under $GRADLE_HOME (set GRADLE_USER_HOME=...)" >&2; exit 2; fi
OUT="build/tmp/intranetsync-test/out"
mkdir -p "$OUT"
CP="$CLASSES:$STDLIB"
"$JAVA_HOME/bin/javac" -cp "$CP" -d "$OUT" tools/intranetsync-test/IntranetSyncLogicTest.java
"$JAVA_HOME/bin/java" -cp "$OUT:$CP" IntranetSyncLogicTest
