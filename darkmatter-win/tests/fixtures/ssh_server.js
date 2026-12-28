'use strict';
// Mock SSH server for DarkMatter Windows tests / E2E.
// Env: BIND_HOST (default 127.0.0.1, use 0.0.0.0 for VM->host), PORT (2222),
//      HOST_KEY_FILE (required, private host key PEM), PASSWORD (secret),
//      USERNAME (tester - password auth), KEY_USER (keyuser - publickey auth).
const fs = require('fs');
const net = require('net');
let Server;
try { Server = require('ssh2').Server; }
catch (e) { console.error('请先运行 npm install 安装 ssh2 (tests/fixtures/package.json)'); process.exit(1); }

const bindHost = process.env.BIND_HOST || '127.0.0.1';
const port = parseInt(process.env.PORT || '2222', 10);
const hostKeyFile = process.env.HOST_KEY_FILE;
const password = process.env.PASSWORD || 'secret';
const username = process.env.USERNAME || 'tester';
const keyUser = process.env.KEY_USER || 'keyuser';
if (!hostKeyFile) { console.error('HOST_KEY_FILE required'); process.exit(1); }

const server = new Server({ hostKeys: [fs.readFileSync(hostKeyFile)] }, (client) => {
  client.on('authentication', (ctx) => {
    if (ctx.method === 'password') {
      if (ctx.username === username && ctx.password === password) ctx.accept();
      else ctx.reject();
      return;
    }
    if (ctx.method === 'publickey') {
      // Any public key offered by the test accounts is accepted.
      if (ctx.username === keyUser || ctx.username === username) ctx.accept();
      else ctx.reject();
      return;
    }
    ctx.reject(['password', 'publickey']);
  });
  client.on('ready', () => {
    client.on('session', (accept) => {
      const session = accept();
      session.on('exec', (acceptExec, rejectExec, info) => {
        const stream = acceptExec();
        stream.write('ok\n');
        stream.exit(0);
        stream.end();
      });
      session.on('shell', (acceptShell) => { const s = acceptShell(); s.end(); });
      session.on('pty', (acceptPty) => { if (acceptPty) acceptPty(); });
    });
    client.on('tcpip', (acceptTcp, rejectTcp, info) => {
      const stream = acceptTcp();
      const targetPort = Number(info.destPort);
      const targetHost = (info.destIP && info.destIP !== '0.0.0.0') ? info.destIP : '127.0.0.1';
      const sock = net.connect({ host: targetHost, port: targetPort }, () => {
        stream.pipe(sock).pipe(stream);
      });
      sock.on('error', () => { try { stream.close(); } catch (e) {} });
      stream.on('close', () => { try { sock.destroy(); } catch (e) {} });
    });
  });
  client.on('error', (err) => { console.error('client error ' + err.message); });
});
server.on('error', (err) => { console.error('server error ' + err.message); process.exit(1); });
server.listen(port, bindHost, () => { console.log('READY ssh ' + bindHost + ':' + port); });
process.on('SIGTERM', () => { try { server.close(); } catch (e) {} process.exit(0); });
process.on('SIGINT', () => { try { server.close(); } catch (e) {} process.exit(0); });
