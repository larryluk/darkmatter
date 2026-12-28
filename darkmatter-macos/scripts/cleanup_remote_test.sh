#!/bin/bash
set -euo pipefail

# 停用并删除测试用 systemd 单元
systemctl disable --now dm-test-redis.service dm-test-web.service 2>/dev/null || true
rm -f /etc/systemd/system/dm-test-redis.service /etc/systemd/system/dm-test-web.service
systemctl daemon-reload
systemctl reset-failed 2>/dev/null || true

# 删除测试用网页目录与上传脚本
rm -rf /opt/dm-test-web
rm -f /root/dm-setup.sh

# 删除 MySQL 测试库、测试账号（不影响现有库与账号）
mysql --defaults-file=/etc/mysql/debian.cnf <<'SQL'
DROP DATABASE IF EXISTS dm_test;
DROP USER IF EXISTS 'dm_test'@'localhost';
DROP USER IF EXISTS 'dm_test'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL

echo '===== VERIFY ====='
echo -n 'dm-test units: '
systemctl list-unit-files 2>/dev/null | grep -c 'dm-test' || true
echo -n 'dm-test files: '
ls -d /opt/dm-test-web /root/dm-setup.sh 2>/dev/null | wc -l
echo 'dm_test databases/users:'
mysql --defaults-file=/etc/mysql/debian.cnf -e "SHOW DATABASES LIKE 'dm_test'; SELECT user,host FROM mysql.user WHERE user='dm_test';" 2>/dev/null || true
echo -n 'port 16379/18080 listeners: '
ss -ltn 2>/dev/null | grep -Ec ':(16379|18080)\b' || true
echo -n 'existing redis-server: '
systemctl is-active redis-server 2>/dev/null || true
echo -n 'existing mysql: '
systemctl is-active mysql 2>/dev/null || true
echo -n 'existing redis 6379: '
redis-cli -p 6379 ping 2>/dev/null || true
