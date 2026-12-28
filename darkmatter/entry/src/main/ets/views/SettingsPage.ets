import { bundleManager } from '@kit.AbilityKit';
import { AppStore } from '../store/AppStore';
import { HB_OPTIONS } from '../model/Types';
import { HintText, RadioDot, SectionTitle, Seg, TopBar, WideHead, WSwitch } from '../components/Common';
import { Theme } from '../services/Theme';
import { Net } from '../services/Net';

interface ModeRow {
  mode: string;
  title: string;
  sub: string;
  left: string;
  right: string;
}

@Component
export struct SettingsPage {
  @StorageLink('appVersion') version: number = 0;
  @State idleText: string = '30';

  aboutToAppear(): void {
    const cur = AppStore.settings.idleMinutes;
    if (cur > 0) {
      this.idleText = '' + cur;
    }
  }

  private appVersion(): string {
    try {
      return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
    } catch (e) {
      return '1.2.1';
    }
  }

  private rows(): ModeRow[] {
    if (this.version < 0) {
      return [];
    }
    return [
      {
        mode: 'system',
        title: '跟随系统',
        sub: '当前：' + AppStore.effectiveModeName(),
        left: '#FFFFFF',
        right: '#15181C'
      },
      { mode: 'light', title: '白天', sub: '浅色主题', left: '#FFFFFF', right: '#E7EAEE' },
      { mode: 'dark', title: '黑夜', sub: '深色主题', left: '#15181C', right: '#2A2F36' }
    ];
  }

  private hbIndex(): number {
    if (this.version < 0) {
      return 0;
    }
    return HB_OPTIONS.indexOf(AppStore.settings.hbSeconds);
  }

  private lanOn(): boolean {
    if (this.version < 0) {
      return false;
    }
    return AppStore.settings.defaultLan === true;
  }

  private lanSub(): string {
    if (this.version < 0) {
      return '';
    }
    return AppStore.settings.defaultLan ? '新建映射默认对局域网开放，可在映射里单独关闭' : '新建映射默认仅本机可访问，可在映射里单独开启';
  }

  private autoOn(): boolean {
    if (this.version < 0) {
      return true;
    }
    return AppStore.settings.autoReconnect !== false;
  }

  private idleOn(): boolean {
    if (this.version < 0) {
      return false;
    }
    return AppStore.settings.idleMinutes > 0;
  }

  private idleMinutesShown(): number {
    if (this.version < 0) {
      return 30;
    }
    const n = AppStore.settings.idleMinutes;
    return n > 0 ? n : 30;
  }

  private intranetOn(): boolean {
    if (this.version < 0) {
      return false;
    }
    return AppStore.settings.intranetEnabled === true;
  }

  private toggleIdle(v: boolean): void {
    if (!v) {
      AppStore.setIdleMinutes(0);
      return;
    }
    const n = Number(this.idleText.trim());
    let m = 30;
    if (Number.isInteger(n) && n >= 1 && n <= 1440) {
      m = n;
    }
    this.idleText = '' + m;
    AppStore.setIdleMinutes(m);
  }

  private onIdleInput(v: string): void {
    this.idleText = v;
    const n = Number(v.trim());
    if (v.trim().length > 0 && Number.isInteger(n) && n >= 1 && n <= 1440) {
      AppStore.setIdleMinutes(n);
    }
  }

  @Builder
  Swatch(left: string, right: string, active: boolean) {
    Stack() {
      Row() {
        Row().layoutWeight(1).height('100%').backgroundColor(left)
        Row().layoutWeight(1).height('100%').backgroundColor(right)
      }
      .width('100%')
      .height('100%')
      Row().width(1).height('100%').backgroundColor(Theme.color('line_2'))
    }
    .width(44)
    .height(28)
    .borderRadius(9)
    .clip(true)
    .border({ width: active ? 1.5 : 1, color: active ? Theme.color('accent_solid') : Theme.color('line_2') })
    .accessibilityLevel('no')
  }

  @Builder
  Content() {
    SectionTitle({ text: '外观', topMargin: 4 })
    Column() {
      ForEach(this.rows(), (r: ModeRow, i: number) => {
        Row({ space: 12 }) {
          RadioDot({ checked: AppStore.settings.themeMode === r.mode })
          Column() {
            Text(r.title)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .maxLines(1)
            Text(r.sub)
              .fontSize(12)
              .fontColor($r('app.color.text_3'))
              .margin({ top: 1 })
              .maxLines(1)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          this.Swatch(r.left, r.right, AppStore.settings.themeMode === r.mode)
        }
        .width('100%')
        .constraintSize({ minHeight: 52 })
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .alignItems(VerticalAlign.Center)
        .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
        .onClick(() => { AppStore.setThemeMode(r.mode); })
      }, (r: ModeRow) => r.mode + '_' + AppStore.settings.themeMode + '_' + AppStore.effectiveModeName())
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })
    HintText({ text: '默认跟随系统：系统切换到深色模式后，应用自动变为黑夜主题。手动选择后不再跟随系统。' })

    SectionTitle({ text: '连接', topMargin: 20 })
    Column() {
      Column({ space: 10 }) {
        Column({ space: 2 }) {
          Text('心跳间隔')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
          Text('隧道连接期间每隔这么久发送一次心跳，并顺带探测服务类型')
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        Seg({
          options: ['10 秒', '30 秒', '60 秒'],
          selected: this.hbIndex(),
          onSelect: (idx: number) => {
            if (idx >= 0 && idx < HB_OPTIONS.length) {
              AppStore.setHbSeconds(HB_OPTIONS[idx]);
            }
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })

      Row() {
        Column() {
          Text('默认允许局域网访问')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
          Text(this.lanSub())
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ right: 12 })
        WSwitch({
          checked: this.lanOn(),
          label: '新建映射默认局域网开放',
          onToggle: (v: boolean) => { AppStore.setDefaultLan(v); }
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 60 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      .onClick(() => { AppStore.setDefaultLan(!this.lanOn()); })

      Row() {
        Column() {
          Text('新隧道自动重连')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
          Text('连接意外断开后自动按 2 / 4 / 8 秒退避重连')
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ right: 12 })
        WSwitch({
          checked: this.autoOn(),
          label: '自动重连',
          onToggle: (v: boolean) => { AppStore.setAutoReconnect(v); }
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 60 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      .onClick(() => { AppStore.setAutoReconnect(!this.autoOn()); })

      Column({ space: 10 }) {
        Row() {
          Column() {
            Text('空闲自动释放会话')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
            Text(this.idleOn() ? '空闲超过设定时间后自动断开 SSH 会话' : '一直不释放')
              .fontSize(12)
              .fontColor($r('app.color.text_3'))
              .margin({ top: 2 })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .margin({ right: 12 })
          WSwitch({
            checked: this.idleOn(),
            label: '空闲自动释放会话',
            onToggle: (v: boolean) => { this.toggleIdle(v); }
          })
        }
        .width('100%')
        .constraintSize({ minHeight: 60 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => { this.toggleIdle(!this.idleOn()); })
        if (this.idleOn()) {
          Row({ space: 8 }) {
            Text('空闲分钟数')
              .fontSize(14)
              .fontColor($r('app.color.text_2'))
            TextInput({ text: this.idleText, placeholder: '30' })
              .type(InputType.Number)
              .fontSize(15)
              .fontColor($r('app.color.text'))
              .placeholderColor($r('app.color.text_3'))
              .backgroundColor($r('app.color.surface_2'))
              .borderRadius(10)
              .padding({ left: 10, right: 10 })
              .width(88)
              .height(38)
              .onChange((v: string) => { this.onIdleInput(v); })
            Text('分钟（1–1440）')
              .fontSize(12.5)
              .fontColor($r('app.color.text_3'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        if (this.idleOn()) {
          Text('主机没有运行中的隧道且空闲超过 ' + this.idleMinutesShown() + ' 分钟后自动断开 SSH 会话')
            .fontSize(12)
            .lineHeight(18)
            .fontColor($r('app.color.text_3'))
            .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 12 })
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      .alignItems(HorizontalAlign.Start)

      Row() {
        Column() {
          Text('启用内网模式')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
          Text('在侧边栏显示「内网」主机，直接访问内网网页服务，无需创建隧道')
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ right: 12 })
        WSwitch({
          checked: this.intranetOn(),
          label: '启用内网模式',
          onToggle: (v: boolean) => { AppStore.setIntranetEnabled(v); }
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 60 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      .onClick(() => { AppStore.setIntranetEnabled(!this.intranetOn()); })
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })

    SectionTitle({ text: '安全', topMargin: 20 })
    Column() {
      Row() {
        Column() {
          Text('清除所有凭据')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.color('danger'))
          Text('删除已保存的主机密码与私钥，配置保留')
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        Text('清除')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.color('danger'))
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(17)
          .backgroundColor(Theme.color('danger_soft'))
          .maxLines(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 60 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => { AppStore.openSheet('clearcreds'); })
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })
    HintText({ text: '主机密码与私钥保存在系统凭据库（Asset Store）中，不会以明文写入应用数据文件。' })

    SectionTitle({ text: '密钥与关于', topMargin: 20 })
    Column() {
      Row() {
        Text('密钥管理')
          .fontSize(15)
          .fontColor($r('app.color.text'))
        Blank()
        Text('管理').fontSize(13).fontColor($r('app.color.text_3'))
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => { AppStore.go('keys'); })
      Row() {
        Text('应用').fontSize(15).fontColor($r('app.color.text'))
        Blank()
        Text('暗物质').fontSize(14).fontColor($r('app.color.text_3'))
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      Row() {
        Text('版本').fontSize(15).fontColor($r('app.color.text'))
        Blank()
        Text(this.appVersion()).fontSize(14).fontColor($r('app.color.text_3'))
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { top: 1 }, color: $r('app.color.line') })
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })

    Row({ space: 4 }) {
      Text('更多平台请访问')
        .fontSize(12.5)
        .fontColor($r('app.color.text_3'))
        .maxLines(1)
      Row({ space: 4 }) {
        Image($r('app.media.github'))
          .width(14)
          .height(14)
          .objectFit(ImageFit.Contain)
          .fillColor($r('app.color.accent'))
          .accessibilityLevel('no')
        Text('larryluk/darkmatter')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent'))
          .maxLines(1)
      }
      .height(36)
      .padding({ left: 4, right: 6 })
      .alignItems(VerticalAlign.Center)
      .accessibilityText('在浏览器中打开 larryluk/darkmatter')
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => { Net.openExternal('https://github.com/larryluk/darkmatter'); })
    }
    .width('100%')
    .padding({ left: 4, right: 4 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({ title: '设置', withBack: true, onBack: () => { AppStore.back(); } })
        Scroll() {
          Row() {
            Column() {
              this.Content()
            }
            .width('100%')
            .constraintSize({ maxWidth: 560 })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ left: 24, right: 24, top: 4, bottom: 24 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      } else {
        TopBar({ title: '设置', leftIcon: 'back', onLeft: () => { AppStore.back(); } })
        Scroll() {
          Column() {
            this.Content()
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 16, right: 16, top: 4, bottom: 30 })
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
