import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Tunnel, IntranetService, INTRANET_TAB_PREFIX } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { TunnelEngine } from '../services/TunnelEngine';
import { Net } from '../services/Net';
import { WebRuntime } from '../services/WebRuntime';
import { WebTabs } from '../services/WebTabs';
import { Theme } from '../services/Theme';
import { Icon } from '../components/Icon';
import { IconButton } from '../components/Common';

const DOMAIN = 0x0000;

@Component
export struct WebTabView {
  @Prop tunnelId: string = '';
  @StorageLink('appVersion') @Watch('onVersion') version: number = 0;
  @State loadUrl: string = '';
  @State loading: boolean = false;
  @State progress: number = 0;
  @State webError: string = '';
  @State webErrorDetail: string = '';
  @State canBack: boolean = false;
  @State canFwd: boolean = false;
  @State pageTitle: string = '';
  @State pageUrl: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();
  private wasUp: boolean = false;
  private wasActive: boolean = false;
  private snapTimer: number = -1;
  private everLoaded: boolean = false;
  private healTimer: number = -1;
  private pendingHeal: boolean = false;
  private crashAt: number = 0;
  private crashCount: number = 0;
  private dlDelegate: webview.WebDownloadDelegate | null = null;
  private dlNames: Map<string, string> = new Map<string, string>();
  private dlUrls: Map<string, string> = new Map<string, string>();
  private lastDlUrl: string = '';
  private lastDlAt: number = 0;

  aboutToAppear(): void {
    const t = this.tunnel();
    this.wasUp = t !== null && t.status === 'up';
    this.wasActive = AppStore.webActiveTab === this.tunnelId;
    this.loadUrl = this.baseUrl();
    WebRuntime.register(this.controller);
  }

  aboutToDisappear(): void {
    if (this.snapTimer >= 0) {
      clearTimeout(this.snapTimer);
      this.snapTimer = -1;
    }
    if (this.healTimer >= 0) {
      clearTimeout(this.healTimer);
      this.healTimer = -1;
    }
    WebRuntime.unregister(this.controller);
  }

  onVersion(): void {
    if (this.intranetEntry() !== null) {
      const active = AppStore.webActiveTab === this.tunnelId;
      if (active && !this.wasActive) {
        this.wasActive = true;
        this.updateNav();
        this.scheduleSnapshot(700);
      } else if (!active) {
        this.wasActive = false;
      }
      this.handleNavRequest(active);
      return;
    }
    const t = this.tunnel();
    if (t === null) {
      return;
    }
    const up = t.status === 'up';
    if (up && !this.wasUp) {
      this.wasUp = true;
      // Reconnected: keep the live WebView (SPA state, scroll, form input).
      // Only reload when the main frame actually failed to load.
      if (this.pendingHeal) {
        this.healPage();
      } else if (this.webError.length > 0) {
        this.reload();
      }
    } else if (!up) {
      this.wasUp = false;
    }
    const active = AppStore.webActiveTab === this.tunnelId;
    if (active && !this.wasActive) {
      this.wasActive = true;
      this.updateNav();
      this.scheduleSnapshot(700);
    } else if (!active) {
      this.wasActive = false;
    }
    this.handleNavRequest(active);
  }

  private handleNavRequest(active: boolean): void {
    if (active && AppStore.webNavReq !== '') {
      const req = AppStore.webNavReq;
      AppStore.webNavReq = '';
      if (req === 'back') {
        this.goBack();
      } else if (req === 'fwd') {
        this.goForward();
      }
    }
  }

  private tunnel(): Tunnel | null {
    if (this.version < 0) {
      return null;
    }
    return AppStore.tunnel(this.tunnelId);
  }

  private isIntranetTab(): boolean {
    return this.tunnelId.indexOf(INTRANET_TAB_PREFIX) === 0;
  }

  private intranetEntry(): IntranetService | null {
    if (this.version < 0 || !this.isIntranetTab()) {
      return null;
    }
    return AppStore.intranetById(this.tunnelId.substring(INTRANET_TAB_PREFIX.length));
  }

  private baseUrl(): string {
    const s = this.intranetEntry();
    if (s !== null) {
      return s.scheme + '://' + s.host + ':' + s.port + '/';
    }
    const t = this.tunnel();
    if (t === null) {
      return 'about:blank';
    }
    const scheme = t.web !== null ? t.web.scheme : 'http';
    return scheme + '://127.0.0.1:' + t.lp + '/';
  }

  private shellTitle(): string {
    if (this.pageTitle.length > 0) {
      return this.pageTitle;
    }
    return AppStore.webTabTitle(this.tunnelId);
  }

  private shellUrl(): string {
    if (this.pageUrl.length > 0) {
      return this.pageUrl;
    }
    return this.baseUrl();
  }

  private shellDotColor(): ResourceColor {
    if (this.intranetEntry() !== null) {
      return Theme.color('ok_dot');
    }
    const t = this.tunnel();
    return Theme.color(t !== null && t.status === 'down' ? 'warn_dot' : 'ok_dot');
  }

  private clearError(): void {
    this.webError = '';
    this.webErrorDetail = '';
  }

  private reload(): void {
    const s = this.intranetEntry();
    if (s !== null) {
      this.clearError();
      this.loading = true;
      this.progress = 5;
      this.pendingHeal = false;
      this.crashCount = 0;
      try {
        this.controller.refresh();
      } catch (e) {
        try {
          this.controller.loadUrl(this.baseUrl());
        } catch (e2) {
        }
      }
      return;
    }
    const t = this.tunnel();
    if (t === null || t.status !== 'up') {
      return;
    }
    this.clearError();
    this.loading = true;
    this.progress = 5;
    this.pendingHeal = false;
    this.crashCount = 0;
    try {
      this.controller.refresh();
    } catch (e) {
      try {
        this.controller.loadUrl(this.baseUrl());
      } catch (e2) {
      }
    }
  }

  private retry(t: Tunnel): void {
    if (t.status === 'off') {
      TunnelEngine.startTunnel(t.id).then((ok: boolean) => {
        if (ok) {
          AppStore.toast('隧道已启动');
        }
      }).catch((e: Object) => {
        const err = e as Error;
        AppStore.toast(err.message ? err.message : '隧道启动失败');
      });
      return;
    }
    TunnelEngine.reconnectNow(t.id);
  }

  private friendlyError(info: string): string {
    if (info.indexOf('ERR_CONNECTION_REFUSED') >= 0) {
      return '无法连接本地端口（连接被拒绝）';
    }
    if (info.indexOf('ERR_CONNECTION_RESET') >= 0) {
      return '连接被重置';
    }
    if (info.indexOf('ERR_CONNECTION_TIMED_OUT') >= 0 || info.indexOf('ERR_TIMED_OUT') >= 0) {
      return '连接超时';
    }
    if (info.indexOf('ERR_NAME_NOT_RESOLVED') >= 0) {
      return '无法解析地址';
    }
    if (info.indexOf('ERR_INTERNET_DISCONNECTED') >= 0) {
      return '网络已断开';
    }
    return info.length > 0 ? info : '无法加载页面';
  }

  // --- Render process self-heal -------------------------------------------

  private handleRenderExit(reason: number): void {
    const now = Date.now();
    if (now - this.crashAt > 30000) {
      this.crashCount = 0;
    }
    this.crashAt = now;
    this.crashCount++;
    hilog.warn(DOMAIN, 'wormhole', 'web render exited: tab=%{public}s reason=%{public}d attempt=%{public}d',
      this.tunnelId, reason, this.crashCount);
    // The Web component is blank after the render process exits; reload it.
    if (this.crashCount > 3) {
      this.loading = false;
      this.webError = '页面渲染进程反复崩溃';
      this.webErrorDetail = 'render exit reason=' + reason;
      AppStore.bump();
      return;
    }
    this.loading = true;
    if (this.healTimer >= 0) {
      clearTimeout(this.healTimer);
    }
    this.healTimer = setTimeout(() => {
      this.healTimer = -1;
      this.healPage();
    }, 300);
  }

  private healPage(): void {
    if (this.intranetEntry() !== null) {
      this.pendingHeal = false;
      this.clearError();
      this.loading = true;
      this.progress = 5;
      try {
        this.controller.loadUrl(this.baseUrl());
      } catch (e) {
        this.loading = false;
        this.webError = '页面无法恢复';
        this.webErrorDetail = '';
      }
      AppStore.bump();
      return;
    }
    const t = this.tunnel();
    if (t === null || t.status !== 'up') {
      this.pendingHeal = true;
      this.loading = false;
      AppStore.bump();
      return;
    }
    this.pendingHeal = false;
    this.clearError();
    this.loading = true;
    this.progress = 5;
    try {
      this.controller.loadUrl(this.baseUrl());
    } catch (e) {
      try {
        this.controller.refresh();
      } catch (e2) {
        this.loading = false;
        this.webError = '页面无法恢复';
        this.webErrorDetail = '';
      }
    }
    AppStore.bump();
  }

  // --- Downloads ----------------------------------------------------------

  private downloadDir(): string {
    return AppStore.filesDir + '/downloads';
  }

  private ensureDownloadDir(): string {
    const dir = this.downloadDir();
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
    } catch (e) {
    }
    return dir;
  }

  private safeFileName(raw: string, fallback: string): string {
    let s = raw;
    const q = s.indexOf('?');
    if (q >= 0) {
      s = s.substring(0, q);
    }
    const h = s.indexOf('#');
    if (h >= 0) {
      s = s.substring(0, h);
    }
    let out = '';
    for (let i = 0; i < s.length; i++) {
      const ch = s.charAt(i);
      if (ch === '/' || ch === '\\' || ch === ':' || ch === '*' || ch === '?' || ch === '"' ||
        ch === '<' || ch === '>' || ch === '|' || ch.charCodeAt(0) < 32) {
        out += '_';
      } else {
        out += ch;
      }
    }
    out = out.trim();
    if (out.length === 0 || out === '.' || out === '..') {
      return fallback;
    }
    if (out.length > 120) {
      out = out.substring(out.length - 120);
    }
    return out;
  }

  private fileNameFromUrl(url: string): string {
    let s = url;
    const q = s.indexOf('?');
    if (q >= 0) {
      s = s.substring(0, q);
    }
    const h = s.indexOf('#');
    if (h >= 0) {
      s = s.substring(0, h);
    }
    const slash = s.lastIndexOf('/');
    if (slash >= 0 && slash < s.length - 1) {
      return this.safeFileName(s.substring(slash + 1), 'download.bin');
    }
    return 'download.bin';
  }

  private uniqueDownloadPath(dir: string, name: string): string {
    const first = dir + '/' + name;
    try {
      if (!fs.accessSync(first)) {
        return first;
      }
    } catch (e) {
      return first;
    }
    const dot = name.lastIndexOf('.');
    const base = dot > 0 ? name.substring(0, dot) : name;
    const ext = dot > 0 ? name.substring(dot) : '';
    for (let i = 1; i <= 99; i++) {
      const candidate = dir + '/' + base + '(' + i + ')' + ext;
      try {
        if (!fs.accessSync(candidate)) {
          return candidate;
        }
      } catch (e) {
        return candidate;
      }
    }
    return dir + '/' + Date.now() + '-' + name;
  }

  private ensureDownloadDelegate(): void {
    if (this.dlDelegate === null) {
      const d = new webview.WebDownloadDelegate();
      d.onBeforeDownload((item: webview.WebDownloadItem) => {
        this.onBeforeDownload(item);
      });
      d.onDownloadFinish((item: webview.WebDownloadItem) => {
        this.onDownloadFinish(item);
      });
      d.onDownloadFailed((item: webview.WebDownloadItem) => {
        this.onDownloadFailed(item);
      });
      this.dlDelegate = d;
    }
    try {
      this.controller.setDownloadDelegate(this.dlDelegate);
    } catch (e) {
    }
  }

  private startDownload(url: string): void {
    if (url.length === 0) {
      return;
    }
    const now = Date.now();
    if (url === this.lastDlUrl && now - this.lastDlAt < 3000) {
      return;
    }
    this.lastDlUrl = url;
    this.lastDlAt = now;
    this.ensureDownloadDelegate();
    try {
      // ArkWeb downloads through the kernel's own session, so the tunnel
      // login cookie and UA are sent automatically.
      this.controller.startDownload(url);
    } catch (e) {
      AppStore.toast('下载失败，改用系统浏览器');
      Net.openExternal(url);
    }
  }

  private onBeforeDownload(item: webview.WebDownloadItem): void {
    let name = '';
    try {
      name = item.getSuggestedFileName();
    } catch (e) {
    }
    if (name.length === 0) {
      let url = '';
      try {
        url = item.getUrl();
      } catch (e) {
      }
      name = this.fileNameFromUrl(url);
    } else {
      name = this.safeFileName(name, 'download.bin');
    }
    let guid = '';
    try {
      guid = item.getGuid();
    } catch (e) {
    }
    if (guid.length > 0) {
      this.dlNames.set(guid, name);
      try {
        const url = item.getUrl();
        if (url.length > 0) {
          this.dlUrls.set(guid, url);
        }
      } catch (e) {
      }
    }
    const path = this.uniqueDownloadPath(this.ensureDownloadDir(), name);
    try {
      item.start(path);
      AppStore.toast('开始下载：' + name);
    } catch (e) {
      AppStore.toast('下载失败：' + name);
    }
  }

  private onDownloadFinish(item: webview.WebDownloadItem): void {
    let guid = '';
    try {
      guid = item.getGuid();
    } catch (e) {
    }
    let name = this.dlNames.get(guid);
    if (name === undefined || name.length === 0) {
      try {
        name = item.getSuggestedFileName();
      } catch (e) {
      }
    }
    const doneName = (name !== undefined && name.length > 0) ? name : '文件';
    this.dlNames.delete(guid);
    this.dlUrls.delete(guid);
    AppStore.toast('下载完成：' + doneName);
  }

  private onDownloadFailed(item: webview.WebDownloadItem): void {
    let guid = '';
    try {
      guid = item.getGuid();
    } catch (e) {
    }
    let name = this.dlNames.get(guid);
    if (name === undefined || name.length === 0) {
      try {
        name = item.getSuggestedFileName();
      } catch (e) {
      }
    }
    const failName = (name !== undefined && name.length > 0) ? name : '文件';
    let url = this.dlUrls.get(guid);
    if (url === undefined || url.length === 0) {
      try {
        url = item.getUrl();
      } catch (e) {
      }
    }
    this.dlNames.delete(guid);
    this.dlUrls.delete(guid);
    if (url !== undefined && url.length > 0) {
      AppStore.toast('下载失败：' + failName + '，改用系统浏览器');
      Net.openExternal(url);
    } else {
      AppStore.toast('下载失败：' + failName);
    }
  }

  private updateNav(): void {
    try {
      this.canBack = this.controller.accessBackward();
      this.canFwd = this.controller.accessForward();
    } catch (e) {
      this.canBack = false;
      this.canFwd = false;
    }
    if (AppStore.webActiveTab === this.tunnelId) {
      AppStore.webCanBack = this.canBack;
      AppStore.webCanFwd = this.canFwd;
    }
  }

  private goBack(): void {
    if (!this.canBack) {
      return;
    }
    try {
      this.controller.backward();
    } catch (e) {
    }
    this.updateNav();
  }

  private goForward(): void {
    if (!this.canFwd) {
      return;
    }
    try {
      this.controller.forward();
    } catch (e) {
    }
    this.updateNav();
  }

  private openExt(): void {
    let url = this.baseUrl();
    try {
      const cur = this.controller.getUrl();
      if (cur && cur.length > 0) {
        url = cur;
      }
    } catch (e) {
    }
    Net.openExternal(url);
    AppStore.toast('已在系统浏览器中打开');
  }

  private syncMeta(): void {
    let title = '';
    let url = '';
    try {
      title = this.controller.getTitle();
    } catch (e) {
    }
    try {
      url = this.controller.getUrl();
    } catch (e) {
    }
    if (title.length > 0) {
      this.pageTitle = title;
      WebTabs.setTitle(this.tunnelId, title);
    }
    if (url.length > 0) {
      this.pageUrl = url;
      WebTabs.setUrl(this.tunnelId, url);
    }
  }

  private scheduleSnapshot(delay: number): void {
    if (this.snapTimer >= 0) {
      clearTimeout(this.snapTimer);
    }
    this.snapTimer = setTimeout(() => {
      this.snapTimer = -1;
      this.capture();
    }, delay);
  }

  private capture(): void {
    if (this.intranetEntry() === null) {
      const t = this.tunnel();
      if (t === null || t.status !== 'up' || this.loading || this.webError.length > 0) {
        return;
      }
    } else if (this.loading || this.webError.length > 0) {
      return;
    }
    try {
      const snap = this.getUIContext().getComponentSnapshot();
      snap.get('web_' + this.tunnelId, { scale: 0.3 }).then((pm: image.PixelMap) => {
        if (pm !== undefined) {
          WebTabs.setSnapshot(this.tunnelId, pm);
          AppStore.bump();
        }
      }).catch((e: BusinessError) => {
      });
    } catch (e) {
    }
  }

  private barWidth(): string {
    let p = this.progress;
    if (p < 0) {
      p = 0;
    }
    if (p > 100) {
      p = 100;
    }
    return p + '%';
  }

  @Builder
  Shell() {
    Row({ space: 2 }) {
      IconButton({
        icon: 'back',
        label: this.canBack ? '网页后退' : '返回主页',
        onTap: () => {
          if (this.canBack) {
            this.goBack();
          } else {
            AppStore.closeWebWorkspace();
          }
        }
      })
      Column() {
        Text(this.shellTitle())
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 6 }) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(this.shellDotColor())
          Text(this.shellUrl())
            .fontSize(12)
            .fontColor($r('app.color.text_2'))
            .fontFamily('monospace')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
        }
        .alignItems(VerticalAlign.Center)
        .margin({ top: 1 })
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 6 })
      IconButton({ icon: 'refresh', label: '刷新页面', onTap: () => { this.reload(); } })
      IconButton({ icon: 'more', label: '更多操作', onTap: () => {
        AppStore.selectTunnel(this.tunnelId);
        AppStore.openSheet('wmore');
      } })
    }
    .width('100%')
    .height(52)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 0, right: 6, top: 0, bottom: 0 })
    .backgroundColor($r('app.color.surface'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  @Builder
  ErrorOverlay() {
    Column() {
      Icon({ name: 'warn', px: 40, color: 'warn' })
      Text('页面加载失败')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .margin({ top: 14, bottom: 6 })
      Text(this.webError)
        .fontSize(13.5)
        .lineHeight(21)
        .fontColor($r('app.color.text_2'))
        .textAlign(TextAlign.Center)
      if (this.webErrorDetail.length > 0) {
        Text(this.webErrorDetail)
          .fontSize(11.5)
          .fontFamily('monospace')
          .fontColor($r('app.color.text_3'))
          .textAlign(TextAlign.Center)
          .margin({ top: 6 })
          .maxLines(3)
      }
      Row({ space: 10 }) {
        Button('重试', { type: ButtonType.Capsule })
          .height(42)
          .padding({ left: 26, right: 26, top: 0, bottom: 0 })
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .backgroundColor($r('app.color.accent_solid'))
          .onClick(() => { this.reload(); })
        Button('在系统浏览器打开', { type: ButtonType.Capsule })
          .height(42)
          .padding({ left: 20, right: 20, top: 0, bottom: 0 })
          .fontSize(15)
          .fontColor($r('app.color.text'))
          .backgroundColor($r('app.color.surface_2'))
          .onClick(() => { this.openExt(); })
      }
      .margin({ top: 20 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 32, right: 32, bottom: 40 })
    .backgroundColor($r('app.color.surface'))
  }

  @Builder
  OffOverlay() {
    Column() {
      Icon({ name: 'warn', px: 40, color: 'warn' })
      Text(this.tunnel()!.status === 'off' ? '隧道已停止' : '隧道已断开')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .margin({ top: 14, bottom: 6 })
      Text(this.tunnel()!.status === 'off' ? '启动隧道后自动加载页面。' :
        '正在自动重连（第 ' + this.tunnel()!.retries + ' 次），恢复后自动加载页面。')
        .fontSize(13.5)
        .lineHeight(21.5)
        .fontColor($r('app.color.text_2'))
        .textAlign(TextAlign.Center)
        .margin({ bottom: 22 })
      Button(this.tunnel()!.status === 'off' ? '启动隧道' : '立即重试', { type: ButtonType.Capsule })
        .height(46)
        .width(200)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .backgroundColor($r('app.color.accent_solid'))
        .onClick(() => { this.retry(this.tunnel()!); })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 32, right: 32, top: 0, bottom: 48 })
    .backgroundColor($r('app.color.surface'))
  }

  @Builder
  DownBanner() {
    Row({ space: 8 }) {
      Icon({ name: 'warn', px: 16, color: 'warn' })
      Text(this.tunnel()!.retryEnabled ? ('隧道重连中（第 ' + this.tunnel()!.retries + ' 次），页面可继续使用') : '隧道已断开，页面可继续使用')
        .fontSize(12.5)
        .fontColor($r('app.color.text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text('立即重试')
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.accent'))
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .onClick(() => { this.retry(this.tunnel()!); })
    }
    .width('100%')
    .padding({ left: 12, right: 8, top: 6, bottom: 6 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor($r('app.color.warn_soft'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  build() {
    Column() {
      this.Shell()
      Column() {
        if (this.loading) {
          Stack({ alignContent: Alignment.Start }) {
            Row().width('100%').height(2).backgroundColor($r('app.color.surface_3'))
            Row()
              .width(this.barWidth())
              .height(2)
              .backgroundColor($r('app.color.accent'))
          }
          .width('100%')
          .height(2)
        }
        Stack({ alignContent: Alignment.Top }) {
          Web({ src: this.loadUrl, controller: this.controller })
            .id('web_' + this.tunnelId)
            .width('100%')
            .height('100%')
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .fileAccess(false)
            .backgroundColor($r('app.color.surface'))
            .onPageBegin(() => {
              this.loading = true;
              this.progress = 5;
              this.clearError();
              this.updateNav();
            })
            .onPageEnd(() => {
              this.loading = false;
              this.progress = 100;
              this.crashCount = 0;
              if (this.webError.length === 0) {
                this.everLoaded = true;
              }
              this.updateNav();
              this.syncMeta();
              this.scheduleSnapshot(600);
              AppStore.bump();
            })
            .onTitleReceive((e) => {
              if (e.title.length > 0 && e.title !== this.pageTitle) {
                this.pageTitle = e.title;
                WebTabs.setTitle(this.tunnelId, e.title);
                AppStore.bump();
              }
            })
            .onProgressChange((e) => {
              this.progress = e.newProgress;
              if (e.newProgress >= 100) {
                this.updateNav();
              }
            })
            .onErrorReceive((e) => {
              if (!e.request.isMainFrame()) {
                return;
              }
              const info = e.error.getErrorInfo();
              this.webError = this.friendlyError(info);
              this.webErrorDetail = info;
              this.loading = false;
              this.updateNav();
            })
            .onHttpErrorReceive((e) => {
              if (!e.request.isMainFrame()) {
                return;
              }
              const code = e.response.getResponseCode();
              if (code >= 500) {
                this.webError = '服务器返回 HTTP ' + code;
                this.webErrorDetail = '';
                this.loading = false;
              }
            })
            .onRenderExited((e) => {
              this.handleRenderExit(e.renderExitReason);
            })
            .onDownloadStart((e) => {
              this.startDownload(e.url);
            })
          if (this.intranetEntry() !== null) {
            if (this.webError.length > 0) {
              this.ErrorOverlay()
            }
          } else if (this.tunnel() === null) {
            Row()
          } else if (this.tunnel()!.status !== 'up') {
            if (this.tunnel()!.status === 'down' && this.everLoaded && this.webError.length === 0) {
              this.DownBanner()
            } else {
              this.OffOverlay()
            }
          } else if (this.webError.length > 0) {
            this.ErrorOverlay()
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}

@Component
export struct WebWorkspace {
  @StorageLink('appVersion') @Watch('onVersion') version: number = 0;
  private tabScroller: Scroller = new Scroller();

  onVersion(): void {
    const list = this.tabs();
    if (list.length > 1) {
      const idx = list.indexOf(AppStore.webActiveTab);
      if (idx >= 0) {
        try {
          this.tabScroller.scrollToIndex(idx, true, ScrollAlign.CENTER);
        } catch (e) {
        }
      }
    }
  }

  private tabs(): string[] {
    if (this.version < 0) {
      return [];
    }
    return AppStore.webTabs;
  }

  private tabTitle(id: string): string {
    if (this.version < 0) {
      return '';
    }
    return AppStore.webTabTitle(id);
  }

  private tabDot(id: string): ResourceColor {
    if (AppStore.isIntranetTab(id)) {
      return Theme.color('ok_dot');
    }
    const t = AppStore.tunnel(id);
    if (t === null) {
      return Theme.color('text_3');
    }
    if (t.status === 'up') {
      return Theme.color('ok_dot');
    }
    if (t.status === 'down') {
      return Theme.color('warn_dot');
    }
    return Theme.color('text_3');
  }

  private isActive(id: string): boolean {
    return this.version >= 0 && AppStore.webActiveTab === id;
  }

  @Builder
  TabChip(id: string) {
    Row({ space: 6 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.tabDot(id))
      Text(this.tabTitle(id))
        .fontSize(13)
        .fontWeight(this.isActive(id) ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.isActive(id) ? $r('app.color.text') : $r('app.color.text_2'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 112 })
      Stack() {
        Icon({ name: 'close', px: 12, color: 'text_3' })
          .accessibilityLevel('no')
      }
      .width(22)
      .height(22)
      .borderRadius(11)
      .responseRegion({ x: -11, y: -11, width: 44, height: 44 })
      .accessibilityText('关闭标签 ' + this.tabTitle(id))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => { AppStore.closeWebTab(id); })
    }
    .height(32)
    .padding({ left: 10, right: 6 })
    .borderRadius(10)
    .backgroundColor(this.isActive(id) ? $r('app.color.surface_2') : Color.Transparent)
    .border({ width: 1, color: this.isActive(id) ? $r('app.color.line_2') : Color.Transparent })
    .alignItems(VerticalAlign.Center)
    .accessibilityText(this.tabTitle(id) + (this.isActive(id) ? '，当前标签' : ''))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onClick(() => { AppStore.setWebActive(id); })
  }

  @Builder
  TabBar() {
    Row({ space: 2 }) {
      List({ scroller: this.tabScroller, space: 6 }) {
        ForEach(this.tabs(), (id: string) => {
          ListItem() {
            this.TabChip(id)
          }
        }, (id: string) => 'tab_' + id + '_' + this.version)
      }
      .listDirection(Axis.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
      .height(40)
      .padding({ left: 8, right: 2 })
      IconButton({ icon: 'plus', label: '打开网页服务', onTap: () => { AppStore.openSheet('webservices'); } })
    }
    .width('100%')
    .height(44)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 0, right: 4, top: 0, bottom: 0 })
    .backgroundColor($r('app.color.surface'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  build() {
    Column() {
      if (this.tabs().length > 1) {
        this.TabBar()
      }
      Stack() {
        ForEach(this.tabs(), (id: string) => {
          WebTabView({ tunnelId: id })
            .visibility(this.isActive(id) ? Visibility.Visible : Visibility.None)
        }, (id: string) => 'wt_' + id)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
    .visibility(this.version >= 0 && AppStore.webOpen ? Visibility.Visible : Visibility.None)
  }
}
