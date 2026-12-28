#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=/tmp/dmtest/e2e_restore_result.json
pkill -TERM -f "DarkMatter.app/Contents/MacOS/DarkMatter" 2>/dev/null || true
sleep 1.2
rm -f "$OUT" "$OUT.log"
nohup env DM_E2E_SCRIPT="$PWD/scripts/e2e_restore.js" DM_E2E_OUT="$OUT" DM_E2E_QUIT=1 ./build/DarkMatter.app/Contents/MacOS/DarkMatter > /tmp/dmtest/app_restore.log 2>&1 &
for i in $(seq 1 320); do
  if [ -f "$OUT" ]; then break; fi
  sleep 0.25
done
echo "===== RESULT ====="
cat "$OUT" 2>/dev/null || echo "NO RESULT"
echo
echo "===== LOG ====="
tail -30 "$OUT.log" 2>/dev/null || true
