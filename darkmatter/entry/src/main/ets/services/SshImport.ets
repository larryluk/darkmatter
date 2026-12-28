// Pure parser for pasted `ssh -L ...` commands. No UI / no persistence.

export interface SshImportResult {
  ok: boolean;
  error: string;
  notices: string[];
  lport: number;
  rport: number;
  rhost: string; // '' when localhost / 127.0.0.1
  lan: boolean;
  targetHost: string;
  targetUser: string;
  targetPort: number; // 0 when not specified
  targetToken: string; // the raw destination token
}

const EXAMPLE: string = '请输入 ssh 命令，例如：ssh -L 3306:127.0.0.1:3306 user@host';

function isSpace(c: number): boolean {
  return c === 32 || c === 9 || c === 10 || c === 13;
}

function tokenize(input: string): string[] {
  const out: string[] = [];
  let cur: string = '';
  for (let i = 0; i < input.length; i++) {
    if (isSpace(input.charCodeAt(i))) {
      if (cur.length > 0) {
        out.push(cur);
        cur = '';
      }
    } else {
      cur += input.charAt(i);
    }
  }
  if (cur.length > 0) {
    out.push(cur);
  }
  return out;
}

function parsePort(s: string): number {
  if (s.length === 0 || s.length > 5) {
    return -1;
  }
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c < 48 || c > 57) {
      return -1;
    }
  }
  const n = Number(s);
  if (!Number.isInteger(n) || n < 1 || n > 65535) {
    return -1;
  }
  return n;
}

function baseName(tok: string): string {
  const idx = tok.lastIndexOf('/');
  return idx >= 0 ? tok.substring(idx + 1) : tok;
}

function isOption(tok: string): boolean {
  return tok.length > 1 && tok.charAt(0) === '-';
}

export function parseSshCommand(input: string): SshImportResult {
  const res: SshImportResult = {
    ok: false,
    error: '',
    notices: [],
    lport: 0,
    rport: 0,
    rhost: '',
    lan: false,
    targetHost: '',
    targetUser: '',
    targetPort: 0,
    targetToken: ''
  };
  const tokens: string[] = tokenize(input);
  if (tokens.length === 0 || baseName(tokens[0]) !== 'ssh') {
    res.error = EXAMPLE;
    return res;
  }
  let lValue: string = '';
  let lCount: number = 0;
  let userOpt: string = '';
  let portOpt: number = 0;
  const targets: string[] = [];
  let endOpts: boolean = false;
  let i: number = 1;
  while (i < tokens.length) {
    const tok = tokens[i];
    if (!endOpts && tok === '--') {
      endOpts = true;
      i++;
      continue;
    }
    if (!endOpts && isOption(tok)) {
      const two: string = tok.length >= 2 ? tok.substring(0, 2) : tok;
      if (two === '-R' || two === '-D') {
        res.error = '仅支持本地转发 -L';
        return res;
      }
      if (tok === '-L') {
        if (i + 1 >= tokens.length) {
          res.error = '选项 -L 缺少参数';
          return res;
        }
        lCount++;
        if (lCount === 1) {
          lValue = tokens[i + 1];
        }
        i += 2;
        continue;
      }
      if (two === '-L' && tok.length > 2) {
        lCount++;
        if (lCount === 1) {
          lValue = tok.substring(2);
        }
        i++;
        continue;
      }
      if (tok === '-p') {
        if (i + 1 < tokens.length) {
          const p = parsePort(tokens[i + 1]);
          if (p < 0) {
            res.error = '端口需为 1 到 65535 的整数';
            return res;
          }
          portOpt = p;
        }
        i += 2;
        continue;
      }
      if (tok === '-l') {
        if (i + 1 < tokens.length) {
          userOpt = tokens[i + 1];
        }
        i += 2;
        continue;
      }
      if (tok === '-i' || tok === '-o') {
        i += 2;
        continue;
      }
      // No-argument switches (-N -f -C -q -v -T -4 -6) and any other flag: ignored.
      i++;
      continue;
    }
    targets.push(tok);
    i++;
  }
  if (lValue.length === 0) {
    res.error = '命令中没有 -L 本地转发参数';
    return res;
  }
  if (lCount > 1) {
    res.notices.push('检测到多个 -L，已使用第一条');
  }
  const segs: string[] = lValue.split(':');
  let bind: string = '';
  let lportStr: string = '';
  let rhost: string = '';
  let rportStr: string = '';
  if (segs.length === 4) {
    bind = segs[0];
    lportStr = segs[1];
    rhost = segs[2];
    rportStr = segs[3];
  } else if (segs.length === 3) {
    lportStr = segs[0];
    rhost = segs[1];
    rportStr = segs[2];
  } else {
    res.error = '无效的 -L 参数：' + lValue;
    return res;
  }
  const lport = parsePort(lportStr);
  const rport = parsePort(rportStr);
  if (lport < 0 || rport < 0) {
    res.error = '端口需为 1 到 65535 的整数';
    return res;
  }
  if (rhost.length === 0) {
    res.error = '无效的 -L 参数：缺少远程主机';
    return res;
  }
  res.lport = lport;
  res.rport = rport;
  res.lan = bind === '0.0.0.0' || bind === '::' || bind === '*';
  const lowerHost = rhost.toLowerCase();
  res.rhost = (lowerHost === 'localhost' || lowerHost === '127.0.0.1') ? '' : rhost;
  if (targets.length > 0) {
    const raw = targets[0];
    res.targetToken = raw;
    let t = raw;
    let user = '';
    const at = t.indexOf('@');
    if (at >= 0) {
      user = t.substring(0, at);
      t = t.substring(at + 1);
    }
    let hostPart = t;
    let port = 0;
    const colon = t.lastIndexOf(':');
    if (colon >= 0) {
      hostPart = t.substring(0, colon);
      const p = parsePort(t.substring(colon + 1));
      if (p > 0) {
        port = p;
      }
    }
    res.targetHost = hostPart;
    res.targetUser = user.length > 0 ? user : userOpt;
    res.targetPort = port > 0 ? port : portOpt;
  }
  res.ok = true;
  return res;
}
