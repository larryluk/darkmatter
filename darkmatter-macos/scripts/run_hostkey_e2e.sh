#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
pkill -f "DarkMatter.app/Contents/MacOS/DarkMatter" 2>/dev/null || true
sleep 0.8
rm -rf "$HOME/Library/Application Support/DarkMatter"
pkill -f "node Tests/fixtures/ssh_server.js" 2>/dev/null || true
sleep 0.4
(HOST_KEY_FILE=/tmp/dmtest/hostkey_a PORT=2222 NODE_PATH=/tmp/dmsshtest/node_modules nohup node Tests/fixtures/ssh_server.js > /tmp/dmtest/ssh.log 2>&1 &)
sleep 1.2
run_app() {
  local script="$1"
  local out="$2"
  rm -f "$out" "$out.log"
  nohup env DM_E2E_SCRIPT="$script" DM_E2E_OUT="$out" DM_E2E_QUIT=1 ./build/DarkMatter.app/Contents/MacOS/DarkMatter > /tmp/dmtest/app_hostkey.log 2>&1 &
  for i in $(seq 1 240); do
    if [ -f "$out" ]; then break; fi
    sleep 0.25
  done
  echo "--- $script"
  cat "$out" 2>/dev/null || echo "NO RESULT"
  echo
}
run_app "$PWD/scripts/e2e_mock_a.js" /tmp/dmtest/e2e_mock_a_result.json
sleep 0.8
pkill -f "node Tests/fixtures/ssh_server.js" 2>/dev/null || true
sleep 0.4
(HOST_KEY_FILE=/tmp/dmtest/hostkey_b PORT=2222 NODE_PATH=/tmp/dmsshtest/node_modules nohup node Tests/fixtures/ssh_server.js > /tmp/dmtest/ssh.log 2>&1 &)
sleep 1.2
run_app "$PWD/scripts/e2e_mock_b.js" /tmp/dmtest/e2e_mock_b_result.json
echo "--- LOG B"
tail -20 /tmp/dmtest/e2e_mock_b_result.json.log 2>/dev/null || true
