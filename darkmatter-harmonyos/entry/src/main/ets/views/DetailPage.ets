import { Host, Tunnel, TunnelEvent, HB_SECONDS, backoffFor, effectiveRemoteHost } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { TunnelEngine } from '../services/TunnelEngine';
import { Net } from '../services/Net';
import { KeyService } from '../services/KeyService';
import { Icon } from '../components/Icon';
import { EMPTY_TUNNEL, IconButton, KvRow, SectionTitle, TopBar, WSwitch, WideHead } from '../components/Common';
import { Theme } from '../services/Theme';

@Component
export struct DetailPage {
  @StorageLink('appVersion') version: number = 0;
  @StorageLink('tickVersion') tickVer: number = 0;
  @State sshOpen: boolean = false;

  private tunnel(): Tunnel | null {
    if (this.version < 0 || this.tickVer < 0) {
      return null;
    }
    return AppStore.tunnel(AppStore.currentTunnelId);
  }

  private cur(): Tunnel {
    return this.tunnel() ?? EMPTY_TUNNEL;
  }

  private displayName(): string {
    return AppStore.tunnelDisplayName(this.cur());
  }

  private host(): Host | null {
    if (this.version < 0 || this.tickVer < 0) {
      return null;
    }
    const t = AppStore.tunnel(AppStore.currentTunnelId);
    return t === null ? null : AppStore.host(t.hostId);
  }

  private stateText(t: Tunnel): string {
    if (t.status === 'down') {
      return t.retryEnabled ? '重连中 · 第 ' + t.retries + ' 次' : '已断开';
    }
    if (t.status === 'off') {
      return '已停止';
    }
    return '已连接';
  }

  private stateColor(t: Tunnel): string {
    if (t.status === 'down') {
      return Theme.color('warn');
    }
    if (t.status === 'off') {
      return Theme.color('text_2');
    }
    return Theme.color('ok');
  }

  private dotColor(t: Tunnel): string {
    if (t.status === 'down') {
      return Theme.color('warn_dot');
    }
    if (t.status === 'off') {
      return Theme.color('text_3');
    }
    return Theme.color('ok_dot');
  }

  private fmtDur(s: number): string {
    if (s < 60) {
      return Math.floor(s / 60) + ' 分 ' + (s % 60) + ' 秒';
    }
    const m = Math.floor(s / 60);
    return Math.floor(m / 60) + ' 小时 ' + (m % 60) + ' 分';
  }

  private runtime(t: Tunnel): string {
    if (t.status === 'down') {
      return 'SSH 连接已断开';
    }
    if (t.status === 'off') {
      return '等待启动';
    }
    return '已运行 ' + this.fmtDur(t.uptime);
  }

  private ringPct(t: Tunnel): number {
    if (t.status === 'down') {
      if (!t.retryEnabled) {
        return 0;
      }
      const span = backoffFor(t.retries);
      let p = 1 - t.retryIn / span;
      if (p < 0) { p = 0; }
      if (p > 1) { p = 1; }
      return Math.round(p * 100);
    }
    if (t.status === 'off') {
      return 0;
    }
    return Math.round((t.hb / this.hbSec()) * 100);
  }

  private hbSec(): number {
    if (this.version < 0 || this.tickVer < 0) {
      return HB_SECONDS;
    }
    const n = AppStore.settings.hbSeconds;
    return n > 0 ? n : HB_SECONDS;
  }

  private ringLeft(t: Tunnel): string {
    if (t.status === 'down') {
      return t.retryEnabled ? t.retryIn + 's' : '—';
    }
    if (t.status === 'off') {
      return '—';
    }
    return (this.hbSec() - t.hb) + 's';
  }

  private hbLine1(t: Tunnel): string {
    if (t.status === 'down' || t.status === 'off') {
      return '连接恢复后继续发送';
    }
    if (t.probe === 'pending') {
      return '正在探测服务类型';
    }
    if (t.web !== null) {
      return '上次心跳 ' + t.ms + ' ms · 网页服务';
    }
    return '上次心跳 ' + t.ms + ' ms · 非网页服务';
  }

  private hbLine2(t: Tunnel): string {
    if (t.status === 'down' || t.status === 'off') {
      return '心跳时顺带探测服务类型';
    }
    if (t.probe === 'pending') {
      return '启动后立即探测是否为网页服务';
    }
    if (t.web !== null) {
      return 'HTTP ' + t.web.status + ' · ' + t.web.title;
    }
    return 'TCP 端口开放，心跳时顺带探测';
  }

  private beatNow(t: Tunnel): void {
    if (t.status !== 'up') {
      return;
    }
    TunnelEngine.reconnectNow(t.id);
  }

  private primaryAction(t: Tunnel): void {
    if (t.status === 'up') {
      TunnelEngine.stopTunnel(t.id);
      AppStore.toast('隧道已停止');
      return;
    }
    if (t.status === 'down') {
      TunnelEngine.reconnectNow(t.id);
      return;
    }
    TunnelEngine.startTunnel(t.id).then((ok: boolean) => {
      if (ok) {
        AppStore.toast('隧道已启动');
      }
    }).catch((e: Object) => {
      const err = e as Error;
      AppStore.toast(err.message ? err.message : '隧道启动失败');
    });
  }

  private primaryLabel(t: Tunnel): string {
    if (t.status === 'up') {
      return '停止隧道';
    }
    if (t.status === 'down') {
      return '立即重连';
    }
    return '启动隧道';
  }

  private sshKeyText(): string {
    const h = this.host();
    if (h === null) {
      return '';
    }
    const k = h.hostKey ?? '';
    return k !== '' ? 'SHA256:' + k : '尚未信任此主机（首次连接时确认指纹）';
  }

  private canOpenWeb(t: Tunnel): boolean {
    if (this.version < 0) {
      return false;
    }
    return t.status === 'up' && t.web !== null;
  }

  private copyAddr(addr: string, label: string): void {
    KeyService.copyText(addr).then((ok: boolean) => {
      AppStore.toast(ok ? '已复制' + label : '复制失败');
    });
  }

  private openWeb(t: Tunnel): void {
    AppStore.openWebTab(t.id);
  }

  @Builder
  ActionRow(isDanger: boolean) {
    Row({ space: 10 }) {
      Icon({
        name: isDanger ? 'trash' : (this.tunnel()!.status === 'up' ? 'stop' : 'play'),
        px: 20,
        color: isDanger ? 'danger' : 'text_2'
      })
      Text(isDanger ? '删除映射' : (this.tunnel()!.status === 'up' ? '停止隧道' : (this.tunnel()!.status === 'down' ? '立即重连' : '启动隧道')))
        .fontSize(15)
        .fontColor(isDanger ? Theme.color('danger') : Theme.color('text'))
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 16, right: 16, top: 0, bottom: 0 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      const t = this.tunnel();
      if (t === null) {
        return;
      }
      if (isDanger) {
        AppStore.openSheet('deltunnel');
      } else {
        this.primaryAction(t);
      }
    })
  }

  @Builder
  HeroBody() {
    if (this.displayName().length > 0) {
      Text(this.displayName())
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ bottom: 6 })
    }
    Row({ space: 6 }) {
      Row().width(7).height(7).borderRadius(4).backgroundColor(this.dotColor(this.cur()))
      Text(this.stateText(this.cur()))
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.stateColor(this.cur()))
    }
    .alignItems(VerticalAlign.Center)
    Row({ space: 8 }) {
      Text('远程 :' + this.cur().rp)
        .fontSize(19)
        .fontWeight(FontWeight.Medium)
        .fontFamily('monospace')
        .letterSpacing(-0.3)
        .fontColor($r('app.color.text'))
      Icon({ name: 'arrow', px: 16, color: 'text_3' })
      Text('本地 :' + this.cur().lp)
        .fontSize(19)
        .fontWeight(FontWeight.Medium)
        .fontFamily('monospace')
        .letterSpacing(-0.3)
        .fontColor($r('app.color.text'))
    }
    .alignItems(VerticalAlign.Center)
    .margin({ top: 8 })
    Text(AppStore.hostName(this.cur().hostId) + (effectiveRemoteHost(this.cur().rhost) !== '127.0.0.1' ? ' · ' + effectiveRemoteHost(this.cur().rhost) : '') + ' · ' + this.runtime(this.cur()))
      .fontSize(13)
      .fontColor($r('app.color.text_2'))
      .margin({ top: 4 })
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  RenameRow() {
    Row({ space: 10 }) {
      Icon({ name: 'doc', px: 17, color: 'text_2' })
      Text('修改隧道名')
        .fontSize(14)
        .fontColor($r('app.color.text'))
      Blank()
      Text(this.cur().name.length > 0 ? this.cur().name : '未命名')
        .fontSize(12.5)
        .fontColor($r('app.color.text_3'))
        .maxLines(1)
        .constraintSize({ maxWidth: 180 })
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Icon({ name: 'chevr', px: 16, color: 'text_3' })
        .accessibilityLevel('no')
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: 16, right: 16, top: 0, bottom: 0 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      const t = this.tunnel();
      if (t === null) {
        return;
      }
      AppStore.renameDraft = t.name;
      AppStore.openSheet('renametunnel');
    })
    .accessibilityText('修改隧道名')
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }

  @Builder
  HeartbeatBody() {
    Stack() {
      if (this.cur().status === 'up') {
        Progress({ value: this.ringPct(this.cur()), total: 100, type: ProgressType.Ring })
          .width(64)
          .height(64)
          .color(Theme.color('accent'))
          .backgroundColor(Theme.color('surface_3'))
          .style({ strokeWidth: 3 })
          .accessibilityLevel('no')
        Text(this.ringLeft(this.cur()))
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontFamily('monospace')
          .fontColor($r('app.color.text'))
      } else {
        Stack() {
          Icon({ name: 'pulse', px: 24, color: 'text_3' })
        }
        .width(64)
        .height(64)
        .borderRadius(32)
        .backgroundColor($r('app.color.surface_2'))
        .border({ width: 3, color: $r('app.color.surface_3') })
      }
    }
    .width(64)
    .height(64)
    .accessibilityText(this.cur().status === 'up' ? '距离下次心跳 ' + this.ringLeft(this.cur()) : '心跳已暂停')
    Column() {
      Text('每 ' + this.hbSec() + ' 秒发送一次心跳')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
      Text(this.hbLine1(this.cur()))
        .fontSize(12.5)
        .lineHeight(18)
        .fontColor($r('app.color.text_2'))
        .margin({ top: 3 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.hbLine2(this.cur()))
        .fontSize(12.5)
        .lineHeight(18)
        .fontColor($r('app.color.text_2'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  RetryBody() {
    Row() {
      Column() {
        Text('断开后自动重连')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
        Text('已自动重连 ' + this.cur().retries + ' 次 · 间隔 2 / 4 / 8 秒')
          .fontSize(12.5)
          .fontColor($r('app.color.text_3'))
          .margin({ top: 2 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => { TunnelEngine.toggleRetry(this.cur().id, !this.cur().retryEnabled); })
      WSwitch({
        checked: this.cur().retryEnabled,
        label: '断开后自动重连',
        onToggle: (v: boolean) => { TunnelEngine.toggleRetry(this.cur().id, v); }
      })
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .alignItems(VerticalAlign.Center)
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    Row({ space: 10 }) {
      Icon({ name: 'pulse', px: 20, color: this.cur().status === 'up' ? 'text_2' : 'text_3' })
      Text('立即发送心跳').fontSize(15).fontColor(this.cur().status === 'up' ? $r('app.color.text') : $r('app.color.text_3'))
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 16, right: 16, top: 0, bottom: 0 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { top: 1 }, color: $r('app.color.line') })
    .enabled(this.cur().status === 'up')
    .onClick(() => { this.beatNow(this.cur()); })
    .accessibilityText(this.cur().status === 'up' ? '立即发送心跳' : '立即发送心跳，隧道运行中可用')
    if (this.cur().status !== 'up') {
      Text('隧道运行中才能发送心跳')
        .fontSize(12)
        .fontColor($r('app.color.text_3'))
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })
    }
  }

  @Builder
  KvRows(t: Tunnel, stacked: boolean) {
    KvRow({
      label: '本地',
      value: '127.0.0.1:' + t.lp,
      icon: 'copy',
      stacked: stacked,
      onTap: () => { this.copyAddr('127.0.0.1:' + t.lp, '本地地址'); }
    })
    if (t.lan) {
      KvRow({
        label: '局域网',
        value: Net.displayIp() + ':' + t.lp,
        topBorder: true,
        icon: 'copy',
        stacked: stacked,
        onTap: () => { this.copyAddr(Net.displayIp() + ':' + t.lp, '局域网地址'); }
      })
    }
    KvRow({
      label: '远程',
      value: effectiveRemoteHost(t.rhost) + ':' + t.rp,
      topBorder: true,
      stacked: stacked
    })
    if (this.host() !== null) {
      KvRow({
        label: 'SSH',
        value: this.host()!.user + '@' + this.host()!.addr,
        suffix: ':' + this.host()!.port,
        topBorder: true,
        icon: 'chevr',
        stacked: stacked,
        onTap: () => { this.sshOpen = !this.sshOpen; }
      })
      if (this.sshOpen) {
        Column({ space: 4 }) {
          Text('主机密钥指纹')
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
            .width('100%')
          Text(this.sshKeyText())
            .fontSize(12.5)
            .fontFamily('monospace')
            .fontColor((this.host()!.hostKey ?? '') !== '' ? $r('app.color.text') : $r('app.color.text_2'))
            .width('100%')
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 12 })
        .border({ width: { top: 1 }, color: $r('app.color.line') })
        .alignItems(HorizontalAlign.Start)
      }
    }
  }

  private events(t: Tunnel): TunnelEvent[] {
    if (this.version < 0 || this.tickVer < 0) {
      return [];
    }
    return TunnelEngine.eventsFor(t.id);
  }

  @Builder
  EventsCard() {
    Column() {
      if (this.events(this.cur()).length === 0) {
        Text('暂无事件')
          .fontSize(13.5)
          .fontColor($r('app.color.text_3'))
          .width('100%')
          .padding({ left: 14, right: 16, top: 14, bottom: 14 })
      } else {
        ForEach(this.events(this.cur()), (ev: TunnelEvent, i: number) => {
          Row({ space: 10 }) {
            Text(ev.time)
              .fontSize(12)
              .fontColor($r('app.color.text_3'))
              .fontFamily('monospace')
              .width(64)
              .flexShrink(0)
              .maxLines(1)
            Text(ev.text)
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor($r('app.color.text'))
              .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Top)
          .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
        }, (ev: TunnelEvent, i: number) => i + '_' + ev.time + '_' + ev.text + '_' + this.tickVer)
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })
  }

  @Builder
  ActionCard() {
    Column() {
      Column() {
        this.RenameRow()
      }
      .width('100%')
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })
      this.ActionRow(false)
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({
          title: '隧道详情',
          withBack: true,
          onBack: () => { AppStore.back(); }
        }) {
          IconButton({ icon: 'more', label: '更多操作', onTap: () => { AppStore.openSheet('tmore'); } })
        }
        if (this.tunnel() === null) {
          Column() {
            Text('映射不存在').fontSize(15).fontColor($r('app.color.text_2'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Row({ space: 24 }) {
              Column() {
                Column() {
                  this.HeroBody()
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: 18, right: 18, top: 16, bottom: 18 })
                .backgroundColor($r('app.color.surface'))
                .borderRadius(16)
                .border({ width: 1, color: $r('app.color.line') })
                .margin({ bottom: 16 })

                Row({ space: 14 }) {
                  this.HeartbeatBody()
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .padding({ left: 18, right: 18, top: 16, bottom: 16 })
                .backgroundColor($r('app.color.surface'))
                .borderRadius(16)
                .border({ width: 1, color: $r('app.color.line') })
                .margin({ bottom: 16 })

                Column() {
                  this.RetryBody()
                }
                .width('100%')
                .backgroundColor($r('app.color.surface'))
                .borderRadius(16)
                .border({ width: 1, color: $r('app.color.line') })
                .clip(true)
                .margin({ bottom: 16 })

                if (this.canOpenWeb(this.tunnel()!)) {
                  Row({ space: 8 }) {
                    Icon({ name: 'globe', px: 19, color: 'white' })
                    Text('在应用内打开 ' + (this.displayName().length > 0 ? this.displayName() : '网页服务'))
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .height(46)
                  .padding({ left: 24, right: 24, top: 0, bottom: 0 })
                  .borderRadius(23)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .backgroundColor($r('app.color.accent_solid'))
                  .onClick(() => { this.openWeb(this.tunnel()!); })
                }
              }
              .layoutWeight(115)
              .alignItems(HorizontalAlign.Start)

              Column() {
                SectionTitle({ text: '映射', topMargin: 2 })
                Column() {
                  this.KvRows(this.tunnel()!, true)
                }
                .width('100%')
                .backgroundColor($r('app.color.surface'))
                .borderRadius(16)
                .border({ width: 1, color: $r('app.color.line') })
                .clip(true)
                .margin({ bottom: 16 })
                SectionTitle({ text: '操作', topMargin: 20 })
                this.ActionCard()
                SectionTitle({ text: '事件记录', topMargin: 20 })
                this.EventsCard()
              }
              .layoutWeight(85)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({ left: 24, right: 24, top: 4, bottom: 24 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
        }
      } else {
        TopBar({ title: '隧道详情', leftIcon: 'back', onLeft: () => { AppStore.back(); } }) {
          IconButton({ icon: 'more', label: '更多操作', onTap: () => { AppStore.openSheet('tmore'); } })
        }
        if (this.tunnel() === null) {
          Column() {
            Text('映射不存在').fontSize(15).fontColor($r('app.color.text_2'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Column() {
              Column() {
                this.HeroBody()
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 4, right: 4, top: 8, bottom: 18 })

              Row({ space: 14 }) {
                this.HeartbeatBody()
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .backgroundColor($r('app.color.surface'))
              .borderRadius(16)
              .border({ width: 1, color: $r('app.color.line') })
              .margin({ bottom: 16 })

              Column() {
                this.RetryBody()
              }
              .width('100%')
              .backgroundColor($r('app.color.surface'))
              .borderRadius(16)
              .border({ width: 1, color: $r('app.color.line') })
              .clip(true)
              .margin({ bottom: 4 })

              Column() {
                this.RenameRow()
              }
              .width('100%')
              .backgroundColor($r('app.color.surface'))
              .borderRadius(16)
              .border({ width: 1, color: $r('app.color.line') })
              .clip(true)
              .margin({ bottom: 16 })

              SectionTitle({ text: '映射' })
                Column() {
                  this.KvRows(this.tunnel()!, false)
                }
              .width('100%')
              .backgroundColor($r('app.color.surface'))
              .borderRadius(16)
              .border({ width: 1, color: $r('app.color.line') })
              .clip(true)
              .margin({ bottom: 16 })

              SectionTitle({ text: '事件记录' })
              this.EventsCard()
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 4, bottom: 24 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          Row() {
            Button(this.primaryLabel(this.cur()), { type: ButtonType.Capsule })
              .width('100%')
              .height(46)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor($r('app.color.accent_solid'))
              .onClick(() => { this.primaryAction(this.cur()); })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 16 })
          .backgroundColor($r('app.color.bg'))
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
