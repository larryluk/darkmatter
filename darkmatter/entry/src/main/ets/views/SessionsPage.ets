import { Host } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { TunnelEngine, HostTraffic } from '../services/TunnelEngine';
import { Icon } from '../components/Icon';
import { HintText, TopBar, WideHead } from '../components/Common';
import { Theme } from '../services/Theme';

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

function fmtDuration(ms: number): string {
  if (ms < 0) {
    ms = 0;
  }
  const total = Math.floor(ms / 1000);
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  if (h > 0) {
    return h + ' 小时 ' + pad2(m) + ' 分 ' + pad2(s) + ' 秒';
  }
  if (m > 0) {
    return m + ' 分 ' + pad2(s) + ' 秒';
  }
  return s + ' 秒';
}

function fmtBytes(n: number): string {
  if (n < 1024) {
    return '' + n + ' B';
  }
  if (n < 1024 * 1024) {
    return (n / 1024).toFixed(1) + ' KB';
  }
  if (n < 1024 * 1024 * 1024) {
    return (n / (1024 * 1024)).toFixed(1) + ' MB';
  }
  return (n / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
}

@Component
export struct SessionsPage {
  @StorageLink('appVersion') version: number = 0;
  @StorageLink('tickVersion') tickVer: number = 0;

  private hostIds(): string[] {
    if (this.version < 0 || this.tickVer < 0) {
      return [];
    }
    return TunnelEngine.liveControlHosts();
  }

  private countText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + this.hostIds().length + ' 个活动会话';
  }

  private durationText(h: Host): string {
    const started = TunnelEngine.controlStartedAt(h.id);
    if (started <= 0) {
      return '—';
    }
    return fmtDuration(Date.now() - started);
  }

  private trafficText(h: Host): string {
    const tr: HostTraffic = TunnelEngine.hostTraffic(h.id);
    if (!tr.available) {
      return '↑ — / ↓ —';
    }
    return '↑ ' + fmtBytes(tr.sent) + ' / ↓ ' + fmtBytes(tr.read);
  }

  private addrText(h: Host): string {
    return h.user + '@' + h.addr + ':' + h.port;
  }

  private disconnect(h: Host): void {
    TunnelEngine.disconnectHost(h.id);
  }

  @Builder
  SessionRow(h: Host) {
    Row({ space: 12 }) {
      Stack() {
        Icon({ name: 'server', px: 20, color: 'text_2' })
      }
      .width(42)
      .height(42)
      .borderRadius(12)
      .backgroundColor($r('app.color.surface_2'))
      Column({ space: 3 }) {
        Row({ space: 8 }) {
          Text(h.name)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          Row({ space: 2 }) {
            Text('运行中 ' + TunnelEngine.runningCount(h.id) + ' 条隧道')
              .fontSize(11.5)
              .fontColor($r('app.color.ok'))
          }
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(9)
          .backgroundColor(Theme.color('ok_soft'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text(this.addrText(h))
          .fontSize(12.5)
          .fontColor($r('app.color.text_2'))
          .fontFamily('monospace')
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 14 }) {
          Text('时长 ' + this.durationText(h))
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
            .maxLines(1)
          Text(this.trafficText(h))
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
            .maxLines(1)
            .flexShrink(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Button('断开会话', { type: ButtonType.Capsule })
        .height(34)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.color('danger'))
        .backgroundColor(Theme.color('danger_soft'))
        .padding({ left: 12, right: 12, top: 0, bottom: 0 })
        .onClick(() => { this.disconnect(h); })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor($r('app.color.surface'))
    .borderRadius(14)
    .border({ width: 1, color: $r('app.color.line') })
  }

  @Builder
  EmptySessions() {
    Column({ space: 8 }) {
      Icon({ name: 'pulse', px: 30, color: 'text_3' })
      Text('没有活动会话')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
      Text('启动任意主机的隧道后，这里会显示对应的 SSH 控制会话')
        .fontSize(12.5)
        .lineHeight(19)
        .fontColor($r('app.color.text_3'))
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 48, bottom: 48 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  ListBody(topMargin: number) {
    Column({ space: 10 }) {
      if (this.hostIds().length === 0) {
        this.EmptySessions()
      } else {
        ForEach(this.hostIds(), (id: string) => {
          if (AppStore.host(id) !== null) {
            this.SessionRow(AppStore.host(id)!)
          }
        }, (id: string) => id + '_' + this.version + '_' + this.tickVer)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({
          title: '活动会话',
          sub: this.countText(),
          withBack: true,
          onBack: () => { AppStore.back(); }
        })
        Scroll() {
          Column({ space: 12 }) {
            this.ListBody(0)
            HintText({
              text: '会话时长与流量每秒刷新；断开后会停止该主机的隧道并关闭 SSH 会话，主机与映射配置保留。'
            })
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 8, bottom: 24 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      } else {
        TopBar({ title: '活动会话', leftIcon: 'back', onLeft: () => { AppStore.back(); } })
        Scroll() {
          Column({ space: 12 }) {
            Text(this.countText())
              .fontSize(12.5)
              .fontColor($r('app.color.text_3'))
              .width('100%')
            this.ListBody(0)
            HintText({
              text: '会话时长与流量每秒刷新；断开后会停止该主机的隧道并关闭 SSH 会话，主机与映射配置保留。'
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: 24 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
