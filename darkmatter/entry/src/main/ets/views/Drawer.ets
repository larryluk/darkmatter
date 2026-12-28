import { Host, INTRANET_HOST_ID } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { Icon } from '../components/Icon';
import { IconButton } from '../components/Common';
import { Theme } from '../services/Theme';
import { TunnelEngine } from '../services/TunnelEngine';

@Component
export struct DrawerPanel {
  @StorageLink('appVersion') version: number = 0;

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

  private summaryText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + AppStore.hosts.length + ' 台主机 · ' + AppStore.totalTunnelCount() + ' 条隧道 · ' + this.runningCount() + ' 运行';
  }

  private keysText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + AppStore.keys.length + ' 把';
  }

  private sessionsText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + TunnelEngine.liveControlHosts().length;
  }

  private appearanceText(): string {
    if (this.version < 0) {
      return '';
    }
    return '外观 · ' + AppStore.effectiveModeName();
  }

  private tapHost(h: Host): void {
    AppStore.togglePickedHost(h.id);
    AppStore.closeDrawer();
    AppStore.resetHome();
  }

  private tapIntranet(): void {
    AppStore.togglePickedHost(INTRANET_HOST_ID);
    AppStore.closeDrawer();
    AppStore.resetHome();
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

  private homeActive(): boolean {
    return this.version >= 0 && AppStore.screen === 'main';
  }

  private tunnelCountText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + AppStore.totalTunnelCount();
  }

  private openHome(): void {
    AppStore.clearPicked();
    AppStore.closeDrawer();
    AppStore.resetHome();
  }

  private openHostMenu(h: Host): void {
    AppStore.selectHost(h.id);
    AppStore.openSheet('hmore');
  }

  private addHost(): void {
    AppStore.closeDrawer();
    AppStore.openAddHost();
  }

  private openSessions(): void {
    AppStore.closeDrawer();
    AppStore.go('sessions');
  }

  private openKeys(): void {
    AppStore.closeDrawer();
    AppStore.go('keys');
  }

  private openSettings(): void {
    AppStore.closeDrawer();
    AppStore.go('settings');
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick(() => { AppStore.closeDrawer(); })
      Column() {
        Row({ space: 12 }) {
          Image($r('app.media.startIcon'))
            .width(40)
            .height(40)
            .borderRadius(12)
            .clip(true)
          Column() {
            Text('暗物质')
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .maxLines(1)
            Text(this.summaryText())
              .fontSize(12.5)
              .fontColor($r('app.color.text_3'))
              .margin({ top: 2 })
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 0, bottom: 18 })
        .alignItems(VerticalAlign.Center)

        Row() {
          Text('主机')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_2'))
          Blank()
          Row({ space: 4 }) {
            Icon({ name: 'plus', px: 14, color: 'accent' })
            Text('添加主机')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.accent'))
          }
          .height(44)
          .padding({ left: 8, right: 8 })
          .alignItems(VerticalAlign.Center)
          .onClick(() => { this.addHost(); })
          .accessibilityText('添加主机')
          .accessibilityRole(AccessibilityRoleType.BUTTON)
        }
        .width('100%')
        .padding({ left: 0, right: 0, top: 6, bottom: 0 })
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Column() {
            Row({ space: 10 }) {
              Icon({ name: 'pulse', px: 20, color: this.homeActive() ? 'accent' : 'text_2' })
              Text('全部隧道')
                .fontSize(15)
                .fontWeight(this.homeActive() ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.homeActive() ? $r('app.color.accent') : $r('app.color.text'))
                .maxLines(1)
              Blank()
              Text(this.tunnelCountText())
                .fontSize(13)
                .fontColor(this.homeActive() ? $r('app.color.accent') : $r('app.color.text_3'))
            }
            .width('100%')
            .height(46)
            .padding({ left: 10, right: 10, top: 0, bottom: 0 })
            .borderRadius(12)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.homeActive() ? $r('app.color.accent_soft') : Color.Transparent)
            .onClick(() => { this.openHome(); })
            .accessibilityText('全部隧道')
            .accessibilityRole(AccessibilityRoleType.BUTTON)

            if (AppStore.settings.intranetEnabled === true) {
              Row({ space: 6 }) {
                Stack() {
                  Icon({ name: 'globe', px: 20, color: 'text_2' })
                }
                .width(44)
                .height(46)
                .borderRadius(12)
                .backgroundColor($r('app.color.surface_2'))
                Text('内网')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(this.intranetSub())
                  .fontSize(12)
                  .fontColor($r('app.color.text_3'))
                  .maxLines(1)
                  .flexShrink(0)
                IconButton({
                  icon: 'more',
                  iconSize: 20,
                  iconColor: 'text_2',
                  boxSize: 32,
                  boxRadius: 10,
                  label: '内网更多操作',
                  onTap: () => { AppStore.openSheet('intranetmore'); }
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: 8, right: 8, top: 10, bottom: 10 })
              .borderRadius(14)
              .backgroundColor(this.intranetActive() ? $r('app.color.surface_2') : Color.Transparent)
              .onClick(() => { this.tapIntranet(); })
            }
            ForEach(AppStore.hosts, (h: Host) => {
              Row({ space: 6 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  Stack() {
                    Icon({ name: 'server', px: 20, color: 'text_2' })
                  }
                  .width(40)
                  .height(40)
                  .borderRadius(12)
                  .backgroundColor($r('app.color.surface_2'))
                  Row()
                    .width(10)
                    .height(10)
                    .borderRadius(5)
                    .backgroundColor(this.hostRunning(h) ? Theme.color('ok_dot') : Theme.color('text_3'))
                    .border({ width: 2, color: Theme.color('surface') })
                    .margin({ right: 2, bottom: 2 })
                }
                .width(44)
                .height(46)
                Text(h.name)
                  .fontSize(15)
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
                    .height(22)
                    .padding({ left: 8, right: 8, top: 0, bottom: 0 })
                    .borderRadius(11)
                    .backgroundColor($r('app.color.surface_2'))
                    .textAlign(TextAlign.Center)
                    .align(Alignment.Center)
                } else if (!h.up) {
                  Text('未连接').fontSize(12).fontColor($r('app.color.text_3'))
                }
                IconButton({
                  icon: 'more',
                  iconSize: 20,
                  iconColor: 'text_2',
                  boxSize: 32,
                  boxRadius: 10,
                  label: h.name + ' 更多操作',
                  onTap: () => { this.openHostMenu(h); }
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: 8, right: 8, top: 10, bottom: 10 })
              .borderRadius(14)
              .backgroundColor(AppStore.isHostPicked(h.id) ? $r('app.color.surface_2') : Color.Transparent)
              .onClick(() => { this.tapHost(h); })
            }, (h: Host) => h.id + '_' + this.version)
          }
          .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)

        Column() {
          Row({ space: 12 }) {
            Icon({ name: 'pulse', px: 20, color: AppStore.screen === 'sessions' ? 'accent' : 'text_2' })
            Text('活动会话')
              .fontSize(15)
              .fontColor(AppStore.screen === 'sessions' ? $r('app.color.accent') : $r('app.color.text'))
            Blank()
            Text(this.sessionsText())
              .fontSize(13)
              .fontColor(AppStore.screen === 'sessions' ? $r('app.color.accent') : $r('app.color.text_3'))
          }
          .width('100%')
          .height(46)
          .padding({ left: 8, right: 8, top: 0, bottom: 0 })
          .borderRadius(12)
          .alignItems(VerticalAlign.Center)
          .onClick(() => { this.openSessions(); })
          Row({ space: 12 }) {
            Icon({ name: 'key', px: 20, color: 'text_2' })
            Text('密钥管理').fontSize(15).fontColor($r('app.color.text'))
            Blank()
            Text(this.keysText()).fontSize(13).fontColor($r('app.color.text_3'))
          }
          .width('100%')
          .height(46)
          .padding({ left: 8, right: 8, top: 0, bottom: 0 })
          .borderRadius(12)
          .alignItems(VerticalAlign.Center)
          .onClick(() => { this.openKeys(); })
          Row({ space: 12 }) {
            Icon({ name: 'sliders', px: 20, color: 'text_2' })
            Text('设置').fontSize(15).fontColor($r('app.color.text'))
            Blank()
            Text(this.appearanceText()).fontSize(13).fontColor($r('app.color.text_3'))
          }
          .width('100%')
          .height(46)
          .padding({ left: 8, right: 8, top: 0, bottom: 0 })
          .borderRadius(12)
          .alignItems(VerticalAlign.Center)
          .onClick(() => { this.openSettings(); })
        }
        .width('100%')
        .padding({ top: 8 })
        .border({ width: { top: 1 }, color: $r('app.color.line') })
      }
      .width(296)
      .height('100%')
      .padding({ left: 12, right: 12, top: 42, bottom: 26 })
      .backgroundColor($r('app.color.surface'))
      .borderRadius({ topRight: 28, bottomRight: 28 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }
}
