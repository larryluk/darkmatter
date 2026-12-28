'use strict';
const http = require('http');
const net = require('net');

const webPort = parseInt(process.env.WEB_PORT || '18080', 10);
const rawPort = parseInt(process.env.RAW_PORT || '13300', 10);

const web = http.createServer((req, res) => {
  if (req.url === '/error') {
    res.writeHead(500, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end('<html><head><title>Server Error</title></head><body>boom</body></html>');
    return;
  }
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  res.end('<html><head><title>FileBrowser</title></head><body><h1>FileBrowser 测试服务</h1><a href="/page2">next</a></body></html>');
});
web.listen(webPort, '127.0.0.1', () => {
  console.log('READY web=' + webPort);
});

const raw = net.createServer((sock) => {
  sock.on('error', () => {});
  sock.end('HELLO FROM RAW SERVICE\n');
});
raw.listen(rawPort, '127.0.0.1', () => {
  console.log('READY raw=' + rawPort);
});

process.on('SIGTERM', () => { try { web.close(); raw.close(); } catch (e) {} process.exit(0); });
