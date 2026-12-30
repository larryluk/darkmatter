import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

interface AttemptResult {
  ok: boolean;
  kind: string; // 'ok' | 'connect' | 'timeout' | 'notweb'
  title: string;
}

export interface ProbeOutcome {
  ok: boolean;
  scheme: string;
  title: string;
  error: string;
}

export class IntranetProbe {
  // Direct HTTP(S) probe to host:port (never through SSH or a local forward).
  static async probe(host: string, port: number): Promise<ProbeOutcome> {
    const httpAttempt = await IntranetProbe.attempt(host, port, 'http', 6000);
    if (httpAttempt.ok) {
      return { ok: true, scheme: 'http', title: httpAttempt.title, error: '' };
    }
    const httpsAttempt = await IntranetProbe.attempt(host, port, 'https', 8000);
    if (httpsAttempt.ok) {
      return { ok: true, scheme: 'https', title: httpsAttempt.title, error: '' };
    }
    let error = '无法连接该地址，请检查 IP 和端口';
    if (httpAttempt.kind === 'notweb' || httpsAttempt.kind === 'notweb') {
      error = '该地址不是网页服务，无法创建';
    } else if (httpAttempt.kind === 'timeout' || httpsAttempt.kind === 'timeout') {
      error = '探测超时，请检查 IP 和端口';
    }
    return { ok: false, scheme: '', title: '', error: error };
  }

  private static async attempt(host: string, port: number, scheme: string, readTimeout: number): Promise<AttemptResult> {
    const url = scheme + '://' + host + ':' + port + '/';
    const headers: Record<string, string> = {
      'Host': host,
      'User-Agent': 'DarkMatter/1.2.2',
      'Connection': 'close'
    };
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      header: headers,
      connectTimeout: 5000,
      readTimeout: readTimeout,
      usingCache: false,
      usingProxy: false,
      expectDataType: http.HttpDataType.STRING,
      // Ignore certificate validation (self-signed intranet sites still count as web services).
      remoteValidation: 'skip'
    };
    const req = http.createHttp();
    try {
      const resp = await req.request(url, options);
      if (resp.responseCode > 0) {
        let body = '';
        if (resp.resultType === http.HttpDataType.STRING && typeof resp.result === 'string') {
          body = resp.result as string;
        } else if (typeof resp.result === 'string') {
          body = resp.result as string;
        }
        return { ok: true, kind: 'ok', title: IntranetProbe.extractTitle(body) };
      }
      return { ok: false, kind: 'notweb', title: '' };
    } catch (err) {
      return { ok: false, kind: IntranetProbe.classify(err as Object), title: '' };
    } finally {
      try {
        req.destroy();
      } catch (e) {
      }
    }
  }

  private static classify(err: Object): string {
    let code = -1;
    if (err !== undefined && err !== null) {
      const be = err as BusinessError;
      if (typeof be.code === 'number') {
        code = be.code;
      }
    }
    if (code === 2300028) {
      return 'timeout';
    }
    if (code === 2300008 || code === 2300001) {
      return 'notweb';
    }
    if (code === 2300006 || code === 2300007 || code === 2300003 || code === 2300005) {
      return 'connect';
    }
    let msg = '';
    if (err !== undefined && err !== null) {
      const e = err as Error;
      if (e.message) {
        msg = e.message.toLowerCase();
      }
    }
    if (msg.indexOf('timeout') >= 0 || msg.indexOf('timed out') >= 0) {
      return 'timeout';
    }
    if (msg.indexOf('invalid server response') >= 0 || msg.indexOf('protocol') >= 0) {
      return 'notweb';
    }
    return 'connect';
  }

  private static decodeEntities(s: string): string {
    let out = s.split('&amp;').join('&');
    out = out.split('&lt;').join('<');
    out = out.split('&gt;').join('>');
    out = out.split('&quot;').join('"');
    out = out.split('&#39;').join("'");
    out = out.split('&apos;').join("'");
    out = out.split('&nbsp;').join(' ');
    return out;
  }

  private static extractTitle(body: string): string {
    if (body.length === 0) {
      return '网页服务';
    }
    const lower = body.toLowerCase();
    const start = lower.indexOf('<title');
    if (start < 0) {
      return '网页服务';
    }
    const openEnd = lower.indexOf('>', start);
    if (openEnd < 0) {
      return '网页服务';
    }
    const closeStart = lower.indexOf('</title', openEnd + 1);
    if (closeStart < 0) {
      return '网页服务';
    }
    const raw = body.substring(openEnd + 1, closeStart);
    if (raw.trim().length === 0) {
      return '网页服务';
    }
    const decoded = IntranetProbe.decodeEntities(raw);
    let out = '';
    let lastSpace = false;
    for (let i = 0; i < decoded.length; i++) {
      const ch = decoded.charAt(i);
      if (ch === ' ' || ch === '\n' || ch === '\r' || ch === '\t' || ch === '\u00a0') {
        if (!lastSpace && out.length > 0) {
          out += ' ';
        }
        lastSpace = true;
      } else {
        out += ch;
        lastSpace = false;
      }
    }
    out = out.trim();
    if (out.length > 120) {
      out = out.substring(0, 120);
    }
    return out.length > 0 ? out : '网页服务';
  }
}
