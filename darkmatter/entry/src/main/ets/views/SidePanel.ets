import { Host, INTRANET_HOST_ID } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { Icon } from '../components/Icon';
import { IconButton } from '../components/Common';
import { Theme } from '../services/Theme';
import { TunnelEngine } from '../services/TunnelEngine';

@Component
export struct SidePanel {
  @StorageLink('appVersion') version: number = 0;
  @StorageLink('tickVersion') tickVer: number = 0;

  private hostCountText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + AppStore.hosts.length + ' 台主机 · ' + this.runningCount() + ' 运行';
  }

  private runningCount(): number {
    if (this.version < 0) {
      return 0;
    }
    let n = 0;
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].status === 'up') {
        n++;
      }
    }
    return n;
  }

  private hostRunning(h: Host): boolean {
    if (this.version < 0) {
      return false;
    }
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.hostId === h.id && t.status === 'up') {
        return true;
      }
    }
    return false;
  }

  private tunnelCountText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + AppStore.totalTunnelCount();
  }

  private sessionsText(): string {
    if (this.version < 0 || this.tickVer < 0) {
      return '';
    }
    return '' + TunnelEngine.liveControlHosts().length;
  }

  private sessionsActive(): boolean {
    if (this.version < 0) {
      return false;
    }
    return AppStore.screen === 'sessions';
  }

  private openSessions(): void {
    AppStore.resetHome();
    AppStore.go('sessions');
  }

  private keysText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + AppStore.keys.length + ' 把';
  }

  private appearanceText(): string {
    if (this.version < 0) {
      return '';
    }
    return '外观 · ' + AppStore.effectiveModeName();
  }

  private hostActive(h: Host): boolean {
    if (this.version < 0) {
      return false;
    }
    return AppStore.isHostPicked(h.id);
  }

  private intranetActive(): boolean {
    if (this.version < 0) {
      return false;
    }
    return AppStore.isHostPicked(INTRANET_HOST_ID);
  }

  private intranetSub(): string {
    if (this.version < 0) {
      return '';
    }
    const n = AppStore.intranet.length;
    return n > 0 ? n + ' 个网页服务' : '直接访问网页服务';
  }

  private mainActive(): boolean {
    if (this.version < 0) {
      return false;
    }
    return AppStore.screen === 'main';
  }

  private openHome(): void {
    if (this.version < 0) {
      return;
    }
    AppStore.closeSheet();
    AppStore.clearPicked();
    AppStore.resetHome();
  }

  private tapHost(h: Host): void {
    AppStore.togglePickedHost(h.id);
    AppStore.resetHome();
  }

  private tapIntranet(): void {
    AppStore.togglePickedHost(INTRANET_HOST_ID);
    AppStore.resetHome();
  }

  private openHostMenu(h: Host): void {
    AppStore.selectHost(h.id);
    AppStore.openSheet('hmore');
  }

  private openAddHost(): void {
    AppStore.openAddHost();
  }

  private openIntranetMenu(): void {
    AppStore.openSheet('intranetmore');
  }

  private openKeys(): void {
    AppStore.resetHome();
    AppStore.go('keys');
  }

  private openSettings(): void {
    AppStore.resetHome();
    AppStore.go('settings');
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Image($r('app.media.startIcon'))
          .width(30)
          .height(30)
          .borderRadius(9)
          .clip(true)
        Text('SSH 隧道')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .letterSpacing(0.2)
          .fontColor($r('app.color.text'))
          .maxLines(1)
        Blank()
        Text(this.hostCountText())
          .fontSize(12)
          .fontColor($r('app.color.text_3'))
          .maxLines(1)
      }
      .width('100%')
      .height(64)
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column() {
          Row({ space: 10 }) {
            Icon({ name: 'pulse', px: 18, color: this.mainActive() ? 'accent' : 'text' })
            Text('全部隧道')
              .fontSize(14.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.mainActive() ? $r('app.color.accent') : $r('app.color.text'))
              .maxLines(1)
            Blank()
            Text(this.tunnelCountText())
              .fontSize(12)
              .fontColor(this.mainActive() ? $r('app.color.accent') : $r('app.color.text_3'))
          }
          .width('100%')
          .height(44)
          .padding({ left: 10, right: 10, top: 0, bottom: 0 })
          .borderRadius(12)
          .alignItems(VerticalAlign.Center)
          .backgroundColor(this.mainActive() ? $r('app.color.accent_soft') : Color.Transparent)
          .onClick(() => { this.openHome(); })

          Row() {
            Text('主机')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_2'))
            Blank()
            Row({ space: 3 }) {
              Icon({ name: 'plus', px: 14, color: 'accent' })
              Text('添加主机')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.accent'))
            }
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.openAddHost(); })
          }
          .width('100%')
          .padding({ left: 8, right: 8, top: 14, bottom: 6 })
          .alignItems(VerticalAlign.Center)

          if (AppStore.settings.intranetEnabled === true) {
            Row({ space: 6 }) {
              Stack() {
                Icon({ name: 'globe', px: 19, color: 'text_2' })
              }
              .width(36)
              .height(36)
              .borderRadius(10)
              .backgroundColor(this.intranetActive() ? $r('app.color.surface') : $r('app.color.surface_2'))
              Text('内网')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(this.intranetSub())
                .fontSize(11.5)
                .fontColor($r('app.color.text_3'))
                .maxLines(1)
                .flexShrink(0)
              IconButton({
                icon: 'more',
                iconSize: 18,
                iconColor: 'text_2',
                boxSize: 32,
                boxRadius: 10,
                label: '内网更多操作',
                onTap: () => { this.openIntranetMenu(); }
              })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 10, bottom: 10 })
            .borderRadius(12)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.intranetActive() ? $r('app.color.surface_2') : Color.Transparent)
            .onClick(() => { this.tapIntranet(); })
          }

          ForEach(AppStore.hosts, (h: Host) => {
            Row({ space: 6 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                Stack() {
                  Icon({ name: 'server', px: 19, color: 'text_2' })
                }
                .width(36)
                .height(36)
                .borderRadius(10)
                .backgroundColor(this.hostActive(h) ? $r('app.color.surface') : $r('app.color.surface_2'))
                Row()
                  .width(10)
                  .height(10)
                  .borderRadius(5)
                  .backgroundColor(this.hostRunning(h) ? Theme.color('ok_dot') : Theme.color('text_3'))
                  .border({ width: 2, color: Theme.color('surface') })
                  .offset({ x: 2, y: 2 })
              }
              .width(36)
              .height(36)
              Text(h.name)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (AppStore.hostTunnelCount(h.id) > 0) {
                Text(AppStore.hostTunnelCount(h.id) + ' 条')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_2'))
                  .constraintSize({ minWidth: 22 })
                  .height(22)
                  .padding({ left: 7, right: 7, top: 0, bottom: 0 })
                  .borderRadius(11)
                  .backgroundColor(this.hostActive(h) ? $r('app.color.surface') : $r('app.color.surface_2'))
                  .textAlign(TextAlign.Center)
              } else if (!h.up) {
                Text('未连接')
                  .fontSize(11.5)
                  .fontColor($r('app.color.text_3'))
                  .flexShrink(0)
              }
              IconButton({
                icon: 'more',
                iconSize: 18,
                iconColor: 'text_2',
                boxSize: 32,
                boxRadius: 10,
                onTap: () => { this.openHostMenu(h); }
              })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 10, bottom: 10 })
            .borderRadius(12)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.hostActive(h) ? $r('app.color.surface_2') : Color.Transparent)
            .onClick(() => { this.tapHost(h); })
          }, (h: Host) => h.id + '_' + this.version)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 10, right: 10, top: 4, bottom: 10 })
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      Column() {
        Row({ space: 10 }) {
          Icon({ name: 'pulse', px: 18, color: this.sessionsActive() ? 'accent' : 'text_2' })
          Text('活动会话')
            .fontSize(14)
            .fontColor(this.sessionsActive() ? $r('app.color.accent') : $r('app.color.text'))
          Blank()
          Text(this.sessionsText())
            .fontSize(12.5)
            .fontColor(this.sessionsActive() ? $r('app.color.accent') : $r('app.color.text_3'))
        }
        .width('100%')
        .height(42)
        .padding({ left: 10, right: 10, top: 0, bottom: 0 })
        .borderRadius(10)
        .alignItems(VerticalAlign.Center)
        .backgroundColor(this.sessionsActive() ? $r('app.color.accent_soft') : Color.Transparent)
        .onClick(() => { this.openSessions(); })
        Row({ space: 10 }) {
          Icon({ name: 'key', px: 18, color: 'text_2' })
          Text('密钥管理')
            .fontSize(14)
            .fontColor($r('app.color.text'))
          Blank()
          Text(this.keysText())
            .fontSize(12.5)
            .fontColor($r('app.color.text_3'))
        }
        .width('100%')
        .height(42)
        .padding({ left: 10, right: 10, top: 0, bottom: 0 })
        .borderRadius(10)
        .alignItems(VerticalAlign.Center)
        .onClick(() => { this.openKeys(); })
        Row({ space: 10 }) {
          Icon({ name: 'sliders', px: 18, color: 'text_2' })
          Text('设置')
            .fontSize(14)
            .fontColor($r('app.color.text'))
          Blank()
          Text(this.appearanceText())
            .fontSize(12.5)
            .fontColor($r('app.color.text_3'))
        }
        .width('100%')
        .height(42)
        .padding({ left: 10, right: 10, top: 0, bottom: 0 })
        .borderRadius(10)
        .alignItems(VerticalAlign.Center)
        .onClick(() => { this.openSettings(); })
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 12 })
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      .alignItems(HorizontalAlign.Start)
    }
    .width(264)
    .height('100%')
    .backgroundColor($r('app.color.surface'))
    .border({ width: { right: 1 }, color: $r('app.color.line') })
    .alignItems(HorizontalAlign.Start)
  }
}
