#!/bin/bash
set -euo pipefail

# ---- MySQL: 独立测试库与账号（使用现有 mysqld） ----
mysql --defaults-file=/etc/mysql/debian.cnf <<'SQL'
CREATE DATABASE IF NOT EXISTS dm_test CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'dm_test'@'localhost' IDENTIFIED BY 'dm_test_db_pass';
ALTER USER 'dm_test'@'localhost' IDENTIFIED BY 'dm_test_db_pass';
CREATE USER IF NOT EXISTS 'dm_test'@'127.0.0.1' IDENTIFIED BY 'dm_test_db_pass';
ALTER USER 'dm_test'@'127.0.0.1' IDENTIFIED BY 'dm_test_db_pass';
GRANT ALL PRIVILEGES ON dm_test.* TO 'dm_test'@'localhost';
GRANT ALL PRIVILEGES ON dm_test.* TO 'dm_test'@'127.0.0.1';
FLUSH PRIVILEGES;
USE dm_test;
CREATE TABLE IF NOT EXISTS items (
  id INT PRIMARY KEY AUTO_INCREMENT,
  name VARCHAR(64) NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO items (name) SELECT '暗物质测试数据' FROM DUAL WHERE NOT EXISTS (SELECT 1 FROM items);
SQL

# ---- Redis: 独立测试实例 127.0.0.1:16379（不影响现有 6379 实例） ----
cat > /etc/systemd/system/dm-test-redis.service <<'UNIT'
[Unit]
Description=DarkMatter test Redis (127.0.0.1:16379)
After=network.target

[Service]
Type=simple
User=redis
Group=redis
ExecStart=/usr/bin/redis-server --port 16379 --bind 127.0.0.1 --protected-mode yes --requirepass dm_test_redis_pass --save "" --appendonly no --daemonize no --dir /tmp --maxmemory 64mb --maxmemory-policy allkeys-lru
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT

# ---- 简单网页测试服务 127.0.0.1:18080 ----
mkdir -p /opt/dm-test-web
cat > /opt/dm-test-web/index.html <<'HTML'
<!doctype html>
<html lang="zh-CN">
<head><meta charset="utf-8"><title>暗物质测试网页</title></head>
<body>
  <h1>暗物质测试网页服务</h1>
  <p>通过 SSH 隧道访问成功。此页面由 dm-test-web 服务提供。</p>
  <p><a href="/page2.html">进入第二页</a></p>
</body>
</html>
HTML
cat > /opt/dm-test-web/page2.html <<'HTML'
<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>测试第二页</title></head>
<body><h1>第二页</h1><p>用于测试应用内/系统浏览器浏览。</p></body></html>
HTML
chmod -R a+rX /opt/dm-test-web
cat > /etc/systemd/system/dm-test-web.service <<'UNIT'
[Unit]
Description=DarkMatter test web service (127.0.0.1:18080)
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
ExecStart=/usr/bin/python3 -m http.server 18080 --bind 127.0.0.1 --directory /opt/dm-test-web
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now dm-test-redis.service dm-test-web.service
sleep 1

echo '===== VERIFY ====='
echo -n 'redis 16379: '
redis-cli -p 16379 -a dm_test_redis_pass --no-auth-warning ping
echo 'mysql 3306 (dm_test):'
mysql -h 127.0.0.1 -P 3306 -udm_test -pdm_test_db_pass -D dm_test -e 'select id,name from items;' 2>/dev/null
echo -n 'web 18080: '
curl -s --max-time 3 http://127.0.0.1:18080/ | grep -o '<title>[^<]*' | head -1
echo 'listen ports:'
ss -ltnp | grep -E ':(16379|18080|3306|6379)\b' | awk '{print $4, $6}'
