#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=/tmp/dmtest/e2e_realhost_result.json
pkill -f "DarkMatter.app/Contents/MacOS/DarkMatter" 2>/dev/null || true
sleep 0.5
rm -rf "$HOME/Library/Application Support/DarkMatter"
mkdir -p /tmp/dmtest
python3 scripts/make_realhost_e2e.py
rm -f "$OUT" "$OUT.log"
nohup env DM_E2E_SCRIPT=/tmp/dmtest/e2e_realhost.js DM_E2E_OUT="$OUT" ./build/DarkMatter.app/Contents/MacOS/DarkMatter > /tmp/dmtest/app_realhost.log 2>&1 &
for i in $(seq 1 480); do
  if [ -f "$OUT" ]; then break; fi
  sleep 0.25
done
echo "===== RESULT ====="
cat "$OUT" 2>/dev/null || echo "NO RESULT"
echo
echo "===== LOG ====="
tail -40 "$OUT.log" 2>/dev/null || true
