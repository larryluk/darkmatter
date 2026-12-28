#!/bin/bash
# 更新逻辑（版本比较 / update.json 解析）的 JVM 验证脚本。
# 前置：先在 darkmatter-android 下完成一次 assembleRelease（产出编译后的 UpdateLogic.class）。
# 用法：bash tools/updatelogic-test/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

JAVA_HOME="${JAVA_HOME:-/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home}"
GRADLE_HOME="${GRADLE_USER_HOME:-$HOME/.gradle}"
CLASSES="app/build/intermediates/built_in_kotlinc/release/compileReleaseKotlin/classes"
STDLIB="$(find "$GRADLE_HOME/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib" -name 'kotlin-stdlib-*.jar' | head -1)"
JSON_JAR="${JSON_JAR:-/Applications/DevEco-Studio.app/Contents/plugins/deveco-code-plugin/lib/json-20250107.jar}"

if [ ! -d "$CLASSES" ]; then echo "missing $CLASSES; run ./gradlew assembleRelease first" >&2; exit 2; fi
if [ ! -f "$JSON_JAR" ]; then echo "missing org.json jar at $JSON_JAR (set JSON_JAR=...)" >&2; exit 2; fi
OUT="build/tmp/updatelogic-test/out"
mkdir -p "$OUT"
CP="$CLASSES:$STDLIB:$JSON_JAR"
"$JAVA_HOME/bin/javac" -cp "$CP" -d "$OUT" tools/updatelogic-test/UpdateLogicTest.java
"$JAVA_HOME/bin/java" -cp "$OUT:$CP" UpdateLogicTest
