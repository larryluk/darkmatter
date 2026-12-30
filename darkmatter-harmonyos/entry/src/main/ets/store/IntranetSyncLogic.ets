// 内网「同步网页服务」的纯逻辑：扫描中/完成后的首页横幅文案与错误文案。
// 文案与 macOS / Windows / Android 逐字一致；本文件不依赖 ArkUI 与 AppStore，可脱离运行时单独验证。

export const INTRANET_SYNC_MSG_NO_TRUSTED_HOSTS: string = '没有已信任指纹的主机，请先连接一次主机确认指纹';
export const INTRANET_SYNC_MSG_NO_SUBNETS: string = '未找到可扫描的内网网段';
export const INTRANET_SYNC_MSG_NO_MATCH: string = '未发现与已保存主机指纹一致的内网设备';
export const INTRANET_SYNC_MSG_SCANNING: string = '正在扫描内网网段，请稍候…';
export const INTRANET_SYNC_MSG_FAILED: string = '同步失败，请重试';
export const INTRANET_SYNC_MSG_NO_RESULT: string = '还没有同步结果';

/**
 * 同步结束后的首页横幅文案（与 macOS / Windows / Android 的 syncBannerText 逐字一致）：
 * 无匹配 / 有匹配无可访问服务 / 发现并新增或更新 / 均已在列表中。
 */
export function intranetSyncBannerText(matched: number, added: number, updated: number, discovered: number): string {
  if (matched <= 0) {
    return INTRANET_SYNC_MSG_NO_MATCH;
  }
  let suffix = '';
  if (added > 0 && updated > 0) {
    suffix = '（新增 ' + added + ' · 更新 ' + updated + '）';
  } else if (added > 0) {
    suffix = '（新增 ' + added + '）';
  } else if (updated > 0) {
    suffix = '（更新 ' + updated + '）';
  }
  if (suffix.length > 0) {
    return '发现 ' + (discovered > 0 ? discovered : added + updated) + ' 个网页服务' + suffix;
  }
  if (discovered > 0) {
    return '发现 ' + discovered + ' 个网页服务，均已在列表中';
  }
  return '已匹配 ' + matched + ' 台主机，未发现可访问的网页服务';
}

/**
 * 同步结果面板的副标题（与 macOS / Windows 的同步结果摘要逐字一致）。
 */
export function intranetSyncSummary(matched: number, added: number, updated: number): string {
  return '发现 ' + matched + ' 台匹配主机 · 新增 ' + added + ' 个网页服务 · 更新 ' + updated + ' 个';
}

/**
 * 匹配主机行副标题：「ip · 服务名1、服务名2」，无服务名时只显示 ip。
 * 行首已显示 ip，服务回退展示名「ip:port」时改写成「port 端口」，避免 ip 重复
 * （与 macOS intraSyncMatchSubtitle / Windows syncMatchSubtitle / Android matchSubtitle 同规则）。
 */
export function intranetSyncMatchSubtitle(ip: string, names: string[]): string {
  const host: string = (ip ?? '').trim();
  const part: string = host.length > 0 ? host + ':' : '';
  const shown: string[] = [];
  for (let i = 0; i < names.length; i++) {
    let n: string = (names[i] ?? '').trim();
    if (n.length === 0) {
      continue;
    }
    if (part.length > 0 && n.startsWith(part)) {
      const rest: string = n.substring(part.length);
      if (rest.length > 0 && /^[0-9]+$/.test(rest)) {
        n = rest + ' 端口';
      }
    }
    shown.push(n);
  }
  if (host.length === 0) {
    return shown.join('、');
  }
  return shown.length > 0 ? host + ' · ' + shown.join('、') : host;
}

/**
 * 同步结果面板在无匹配主机行时的空态文案（与 macOS / Windows / Android 一致）：
 * 扫描中 → 「正在扫描内网网段，请稍候…」；失败 → 错误信息（无信息回退「同步失败，请重试」）；
 * 未发起过同步 → 「还没有同步结果」；已完成但无匹配 → 「未发现与已保存主机指纹一致的内网设备」。
 */
export function intranetSyncResultEmptyText(state: string, error: string, running: boolean): string {
  if (running || state === 'running') {
    return INTRANET_SYNC_MSG_SCANNING;
  }
  const msg: string = error.trim();
  if (msg.length > 0) {
    return msg;
  }
  if (state === 'error') {
    return INTRANET_SYNC_MSG_FAILED;
  }
  if (state !== 'done') {
    return INTRANET_SYNC_MSG_NO_RESULT;
  }
  return INTRANET_SYNC_MSG_NO_MATCH;
}
