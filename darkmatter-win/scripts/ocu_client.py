#!/usr/bin/env python3
"""Tiny MCP stdio-over-TCP client for the Windows VM Open Computer Use bridge (127.0.0.1:8765).
Usage: ocu_client.py call <tool> [json-args] [--save-image PATH] [--timeout SEC]
       ocu_client.py list-tools
       ocu_client.py raw <json-rpc-line>
The bridge is expected on 127.0.0.1:8765 (start an SSH tunnel separately if needed).
"""
import json, os, socket, sys, time

def send(sock, obj):
    sock.sendall((json.dumps(obj, ensure_ascii=False) + '\n').encode('utf-8'))

def recv_msg(sock, buf, timeout):
    sock.settimeout(timeout)
    while True:
        idx = buf.find(b'\n')
        if idx >= 0:
            line = buf[:idx]
            return line, buf[idx+1:]
        chunk = sock.recv(65536)
        if not chunk:
            raise EOFError('bridge closed')
        buf += chunk

def main():
    if len(sys.argv) < 2:
        print(__doc__); return 1
    cmd = sys.argv[1]
    port = int(os.environ.get('OCU_REMOTE_PORT', '8765'))
    sock = socket.create_connection(('127.0.0.1', port), timeout=10)
    buf = b''
    def request(obj, timeout=60, expect_id=None):
        nonlocal buf
        send(sock, obj)
        deadline = time.time() + timeout
        if expect_id is None:
            expect_id = obj.get('id')
        while time.time() < deadline:
            line, buf = recv_msg(sock, buf, max(1, deadline - time.time()))
            if not line.strip():
                continue
            try:
                msg = json.loads(line.decode('utf-8', 'replace'))
            except Exception:
                continue
            if expect_id is not None and msg.get('id') != expect_id:
                continue
            return msg
        raise TimeoutError('no response')
    request({'jsonrpc':'2.0','id':1,'method':'initialize','params':{'protocolVersion':'2025-06-18','capabilities':{},'clientInfo':{'name':'dm-ocu','version':'1.0'}}}, timeout=20)
    send(sock, {'jsonrpc':'2.0','method':'notifications/initialized'})
    if cmd == 'list-tools':
        r = request({'jsonrpc':'2.0','id':2,'method':'tools/list','params':{}}, timeout=20)
        print(json.dumps(r.get('result', r), ensure_ascii=False, indent=2))
        return 0
    if cmd == 'seq':
        import re, base64
        items = json.loads(sys.argv[2])
        last_text = ''
        for i, item in enumerate(items):
            if item.get('sleep_ms'):
                time.sleep(float(item['sleep_ms']) / 1000.0)
            tool = item.get('tool')
            if not tool:
                continue
            args = dict(item.get('args') or {})
            if item.get('findIndex'):
                needle = item['findIndex']
                found = None
                for line in last_text.splitlines():
                    if needle in line:
                        m = re.match(r'\s*(\d+)\s', line)
                        if m:
                            found = m.group(1); break
                if not found:
                    print('[seq] findIndex failed for ' + needle); return 2
                args['element_index'] = found
            r = request({'jsonrpc':'2.0','id':10+i,'method':'tools/call','params':{'name': tool, 'arguments': args}}, timeout=float(item.get('timeout', 90)))
            result = r.get('result', r)
            texts = []
            if isinstance(result, dict) and 'content' in result:
                images = []
                for c in result['content']:
                    if c.get('type') == 'text':
                        texts.append(c.get('text',''))
                    elif c.get('type') == 'image':
                        images.append(c.get('data',''))
                out = '\n'.join(texts)
                last_text = out
                if item.get('image') and images:
                    with open(item['image'], 'wb') as f:
                        f.write(base64.b64decode(images[0]))
                    out += '\n[saved image: ' + item['image'] + ']'
            else:
                out = json.dumps(result, ensure_ascii=False)
            if item.get('print', True):
                limit = item.get('text_limit', 1200)
                print('=== ' + str(i) + ' ' + str(tool) + ' ===')
                print(out[:limit])
            if isinstance(result, dict) and result.get('isError'):
                print('[seq] tool error at ' + str(i)); return 2
        return 0
    if cmd == 'call':
        tool = sys.argv[2]
        args = {}
        save_image = None
        timeout = 90
        i = 3
        while i < len(sys.argv):
            a = sys.argv[i]
            if a == '--save-image':
                save_image = sys.argv[i+1]; i += 2; continue
            if a == '--timeout':
                timeout = float(sys.argv[i+1]); i += 2; continue
            args = json.loads(a); i += 1
        r = request({'jsonrpc':'2.0','id':3,'method':'tools/call','params':{'name': tool, 'arguments': args}}, timeout=timeout)
        result = r.get('result', r)
        if isinstance(result, dict) and 'content' in result:
            texts = []
            for idx, c in enumerate(result['content']):
                if c.get('type') == 'text':
                    texts.append(c.get('text',''))
                elif c.get('type') == 'image' and save_image:
                    import base64
                    data = c.get('data','')
                    images_seen = [x for x in result['content'][:idx] if x.get('type') == 'image']
                    if len(images_seen) == 0:
                        path = save_image
                    else:
                        base, dot, ext = save_image.rpartition('.')
                        path = (base if dot else save_image) + '_' + str(len(images_seen) + 1) + (('.' + ext) if dot else '')
                    with open(path, 'wb') as f:
                        f.write(base64.b64decode(data))
                    texts.append('[saved image: ' + path + ']')
            out = '\n'.join(texts) if texts else json.dumps(result, ensure_ascii=False)
            print(out)
            return 0 if not result.get('isError') else 2
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    print('unknown command'); return 1

if __name__ == '__main__':
    sys.exit(main())
