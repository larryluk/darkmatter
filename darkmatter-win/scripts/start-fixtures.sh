#!/usr/bin/env bash
# Start host-side Node fixtures (mock SSH + HTTP/TCP) bound on all interfaces so the Windows VM can reach them.
# Usage: scripts/start-fixtures.sh [start|stop|status]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FIX="$ROOT/tests/fixtures"
NODE_MODULES="$FIX/node_modules"
RUN_DIR="${DM_FIX_RUN_DIR:-/tmp/dm-fixtures}"
HOST_KEY_FILE="${DM_TEST_HOST_KEY:-/tmp/dmtest/hostkey_a}"

node_bin() { if command -v node >/dev/null 2>&1; then command -v node; elif [ -x "$HOME/.nvm/versions/node/v24.16.0/bin/node" ]; then echo "$HOME/.nvm/versions/node/v24.16.0/bin/node"; else echo node; fi; }
NODE="$(node_bin)"

stop_all() {
  for f in "$RUN_DIR/ssh.pid" "$RUN_DIR/web.pid"; do
    [ -f "$f" ] || continue
    local pid; pid="$(cat "$f" 2>/dev/null || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then kill "$pid" 2>/dev/null || true; fi
    rm -f "$f"
  done
}

status_all() {
  for n in ssh web; do
    local f="$RUN_DIR/$n.pid"
    if [ -f "$f" ] && kill -0 "$(cat "$f")" 2>/dev/null; then echo "$n running pid $(cat "$f")"; else echo "$n not running"; fi
  done
  echo '--- ports ---'
  lsof -nP -iTCP:2222 -iTCP:18080 -iTCP:13300 -sTCP:LISTEN 2>/dev/null | tail -n +2 || true
}

start_all() {
  mkdir -p "$RUN_DIR" "$(dirname "$HOST_KEY_FILE")"
  stop_all
  if [ ! -d "$NODE_MODULES/ssh2" ]; then
    echo "installing fixtures deps..."
    (cd "$FIX" && npm install --no-audit --no-fund >/dev/null)
  fi
  if [ ! -f "$HOST_KEY_FILE" ]; then
    ssh-keygen -t ed25519 -N '' -f "$HOST_KEY_FILE" -q
  fi
  ( BIND_HOST=0.0.0.0 PORT=2222 HOST_KEY_FILE="$HOST_KEY_FILE" NODE_PATH="$NODE_MODULES" nohup "$NODE" "$FIX/ssh_server.js" > "$RUN_DIR/ssh.log" 2>&1 & echo $! > "$RUN_DIR/ssh.pid" )
  ( BIND_HOST=0.0.0.0 WEB_PORT=18080 RAW_PORT=13300 NODE_PATH="$NODE_MODULES" nohup "$NODE" "$FIX/test_servers.js" > "$RUN_DIR/web.log" 2>&1 & echo $! > "$RUN_DIR/web.pid" )
  sleep 1
  echo '--- ssh.log ---'; cat "$RUN_DIR/ssh.log" 2>/dev/null || true
  echo '--- web.log ---'; cat "$RUN_DIR/web.log" 2>/dev/null || true
  echo '--- host addresses ---'
  for ip in $(ifconfig 2>/dev/null | awk '/inet /{print $2}' | grep -v '^127\.' | sort -u); do echo "$ip"; done
}

case "${1:-start}" in
  start) start_all ;;
  stop) stop_all ;;
  status) status_all ;;
  *) echo "usage: $0 start|stop|status"; exit 1 ;;
esac
