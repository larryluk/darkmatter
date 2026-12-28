#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SCRIPT="${1:-$PWD/scripts/e2e_main.js}"
OUT="${2:-/tmp/dmtest/e2e_result.json}"
pkill -f "DarkMatter.app/Contents/MacOS/DarkMatter" 2>/dev/null || true
sleep 0.5
rm -rf "$HOME/Library/Application Support/DarkMatter"
rm -f "$OUT" "$OUT.log"
DM_E2E_SCRIPT="$SCRIPT" DM_E2E_OUT="$OUT" DM_E2E_QUIT=1 ./build/DarkMatter.app/Contents/MacOS/DarkMatter > /tmp/dmtest/app.log 2>&1 &
for i in $(seq 1 240); do
  if [ -f "$OUT" ]; then break; fi
  sleep 0.25
done
echo "===== RESULT ====="
cat "$OUT" 2>/dev/null || echo "NO RESULT"
echo
echo "===== LOG ====="
tail -40 "$OUT.log" 2>/dev/null || true
