import json
import os
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
pem_path = os.environ.get('DM_REALHOST_PEM', os.path.expanduser('~/.ssh/dm-test-key.pem'))
host = os.environ.get('DM_REALHOST_HOST', '').strip()
if not os.path.isfile(pem_path):
    print('missing PEM file: %s (set DM_REALHOST_PEM to your RSA test key path)' % pem_path, file=sys.stderr)
    sys.exit(2)
if not host:
    print('missing test host: set DM_REALHOST_HOST to the host to test against', file=sys.stderr)
    sys.exit(2)
pem = open(pem_path, encoding='utf-8').read()
tpl_path = os.path.join(root, 'scripts', 'e2e_realhost.template.js')
tpl = open(tpl_path, encoding='utf-8').read()
os.makedirs('/tmp/dmtest', exist_ok=True)
out = '/tmp/dmtest/e2e_realhost.js'
content = tpl.replace('__PEM_JSON__', json.dumps(pem)).replace('__HOST_JSON__', json.dumps(host))
open(out, 'w', encoding='utf-8').write(content)
print(out)
