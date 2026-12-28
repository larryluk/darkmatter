import { webview } from '@kit.ArkWeb';
import { Tunnel } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { TunnelEngine } from '../services/TunnelEngine';
import { Net } from '../services/Net';
import { Icon } from '../components/Icon';
import { IconButton } from '../components/Common';
import { Theme } from '../services/Theme';

@Component
export struct WebPage {
  @StorageLink('appVersion') @Watch('onVersion') version: number = 0;
  @State loadUrl: string = '';
  @State loading: boolean = false;
  @State progress: number = 0;
  @State webError: string = '';
  @State webErrorDetail: string = '';
  @State canBack: boolean = false;
  @State canFwd: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();
  private lastUrl: string = '';

  aboutToAppear(): void {
    this.syncUrl();
  }

  onVersion(): void {
    this.syncUrl();
  }

  private current(): Tunnel | null {
    if (this.version < 0) {
      return null;
    }
    return AppStore.tunnel(AppStore.currentWebTunnelId);
  }

  private shellTitle(): string {
    const t = this.current();
    return t !== null && t.web !== null ? t.web.title : '网页服务';
  }

  private shellUrl(): string {
    const t = this.current();
    return t === null ? '' : this.webUrl(t);
  }

  private shellDotColor(): ResourceColor {
    const t = this.current();
    return Theme.color(t !== null && t.status === 'down' ? 'warn_dot' : 'ok_dot');
  }

  private webUrl(t: Tunnel): string {
    const scheme = t.web !== null ? t.web.scheme : 'http';
    return scheme + '://127.0.0.1:' + t.lp + '/';
  }

  private syncUrl(): void {
    const t = this.current();
    if (t === null) {
      return;
    }
    const url = this.webUrl(t);
    if (url !== this.lastUrl) {
      this.lastUrl = url;
      this.loadUrl = url;
      this.webError = '';
      this.webErrorDetail = '';
      this.progress = 0;
      this.canBack = false;
      this.canFwd = false;
    }
  }

  private clearError(): void {
    this.webError = '';
    this.webErrorDetail = '';
  }

  private reload(): void {
    const t = this.current();
    if (t === null || t.status !== 'up') {
      return;
    }
    this.clearError();
    this.loading = true;
    this.progress = 5;
    try {
      this.controller.refresh();
    } catch (e) {
      this.loadUrl = this.webUrl(t);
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

  private updateNav(): void {
    try {
      this.canBack = this.controller.accessBackward();
      this.canFwd = this.controller.accessForward();
    } catch (e) {
      this.canBack = false;
      this.canFwd = false;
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
    const t = this.current();
    if (t === null) {
      return;
    }
    let url = this.webUrl(t);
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
      IconButton({ icon: 'back', onTap: () => { AppStore.back(); } })
      Column() {
        Text(this.shellTitle())
          .fontSize(15)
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
      .padding({ left: 6, right: 6 })
      IconButton({ icon: 'refresh', onTap: () => { this.reload(); } })
      IconButton({ icon: 'more', onTap: () => { AppStore.openSheet('wmore'); } })
    }
    .width('100%')
    .height(AppStore.wide ? 56 : 52)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 6, right: AppStore.wide ? 12 : 6, top: 0, bottom: 0 })
    .backgroundColor($r('app.color.surface'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  @Builder
  NavBar() {
    Row({ space: 2 }) {
      IconButton({
        icon: 'back',
        iconSize: 20,
        iconColor: this.canBack ? 'text' : 'text_3',
        onTap: () => { this.goBack(); }
      })
      IconButton({
        icon: 'chevr',
        iconSize: 20,
        iconColor: this.canFwd ? 'text' : 'text_3',
        onTap: () => { this.goForward(); }
      })
      Blank()
      Row({ space: 5 }) {
        Icon({ name: 'ext', px: 16, color: 'text_2' })
        Text('浏览器打开').fontSize(13).fontColor($r('app.color.text_2'))
      }
      .height(36)
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => { this.openExt(); })
    }
    .width('100%')
    .height(AppStore.wide ? 52 : 48)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 6, right: AppStore.wide ? 12 : 6, top: 0, bottom: 0 })
    .backgroundColor($r('app.color.surface'))
    .border({ width: { top: 1 }, color: $r('app.color.line') })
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
        Button('在浏览器打开', { type: ButtonType.Capsule })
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

  build() {
    Column() {
      if (this.current() === null) {
        Row({ space: 2 }) {
          IconButton({ icon: 'back', onTap: () => { AppStore.back(); } })
          Text('网页服务').fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).layoutWeight(1)
        }
        .width('100%')
        .height(52)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 6, right: 6 })
        Column() {
          Text('映射不存在').fontSize(15).fontColor($r('app.color.text_2'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        this.Shell()
        if (this.current()!.status !== 'up') {
          Column() {
            Icon({ name: 'warn', px: 40, color: 'warn' })
            Text(this.current()!.status === 'off' ? '隧道已停止' : '隧道已断开')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .margin({ top: 14, bottom: 6 })
            Text(this.current()!.status === 'off' ? '启动隧道后自动加载页面。' :
              '正在自动重连（第 ' + this.current()!.retries + ' 次），恢复后自动加载页面。')
              .fontSize(13.5)
              .lineHeight(21.5)
              .fontColor($r('app.color.text_2'))
              .textAlign(TextAlign.Center)
              .margin({ bottom: 22 })
            Button(this.current()!.status === 'off' ? '启动隧道' : '立即重试', { type: ButtonType.Capsule })
              .height(46)
              .width(200)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor($r('app.color.accent_solid'))
              .onClick(() => { this.retry(this.current()!); })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .padding({ left: 32, right: 32, top: 0, bottom: 48 })
        } else {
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
            Stack() {
              Web({ src: this.loadUrl, controller: this.controller })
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
                  this.updateNav();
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
              if (this.webError.length > 0) {
                this.ErrorOverlay()
              }
            }
            .width('100%')
            .layoutWeight(1)
            this.NavBar()
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
