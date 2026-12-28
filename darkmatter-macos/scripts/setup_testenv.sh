#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d Tests/fixtures/node_modules/ssh2 ]; then
  (cd Tests/fixtures && npm install ssh2 --no-audit --no-fund)
fi
mkdir -p /tmp/dmtest
if [ ! -f /tmp/dmtest/hostkey_a ]; then
  ssh-keygen -q -t ed25519 -N '' -f /tmp/dmtest/hostkey_a -C ''
fi
if [ ! -f /tmp/dmtest/hostkey_b ]; then
  ssh-keygen -q -t ed25519 -N '' -f /tmp/dmtest/hostkey_b -C ''
fi
pkill -f "node Tests/fixtures/ssh_server.js" 2>/dev/null || true
pkill -f "node Tests/fixtures/test_servers.js" 2>/dev/null || true
sleep 0.3
(HOST_KEY_FILE=/tmp/dmtest/hostkey_a PORT=2222 nohup node Tests/fixtures/ssh_server.js > /tmp/dmtest/ssh.log 2>&1 &)
(WEB_PORT=18080 RAW_PORT=13300 nohup node Tests/fixtures/test_servers.js > /tmp/dmtest/servers.log 2>&1 &)
sleep 1.2
cat /tmp/dmtest/ssh.log /tmp/dmtest/servers.log
echo "测试环境已启动：SSH 127.0.0.1:2222 (tester/secret，keyuser 任意密钥)，网页 18080，原始 TCP 13300"
