'use strict';
// Mock HTTP web service + raw TCP services for DarkMatter Windows tests / E2E.
// Env: BIND_HOST (default 127.0.0.1, use 0.0.0.0 for VM->host),
//      WEB_PORT (18080), WEB_TITLE (FileBrowser),
//      RAW_PORT (13300) + RAW_PORTS (comma list, default '13300,13302,13305').
const http = require('http');
const net = require('net');

const bindHost = process.env.BIND_HOST || '127.0.0.1';
const webPort = parseInt(process.env.WEB_PORT || '18080', 10);
const webTitle = process.env.WEB_TITLE || 'FileBrowser';
const rawPorts = (process.env.RAW_PORTS || ((process.env.RAW_PORT || '13300') + ',13302,13305'))
  .split(',')
  .map(function (s) { return parseInt(s.trim(), 10); })
  .filter(function (n) { return n > 0 && n <= 65535; });

const web = http.createServer((req, res) => {
  if (req.url === '/error') {
    res.writeHead(500, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end('<html><head><title>Server Error</title></head><body>boom</body></html>');
    return;
  }
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  res.end('<html><head><title>' + webTitle + '</title></head><body><h1>' + webTitle + ' 测试服务</h1><a href="/page2">next</a></body></html>');
});
web.on('error', (err) => { console.error('web error ' + err.message); process.exit(1); });
web.listen(webPort, bindHost, () => {
  console.log('READY web ' + bindHost + ':' + webPort + ' title=' + webTitle);
});

const rawServers = [];
rawPorts.forEach(function (rawPort) {
  const raw = net.createServer((sock) => {
    sock.on('error', () => {});
    sock.end('HELLO FROM RAW SERVICE ' + rawPort + '\n');
  });
  raw.on('error', (err) => { console.error('raw ' + rawPort + ' error ' + err.message); process.exit(1); });
  raw.listen(rawPort, bindHost, () => { console.log('READY raw ' + bindHost + ':' + rawPort); });
  rawServers.push(raw);
});

function shutdown() {
  try { web.close(); rawServers.forEach(function (r) { r.close(); }); } catch (e) {}
  process.exit(0);
}
process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
