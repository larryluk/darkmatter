import { Tunnel, HB_SECONDS, backoffFor } from '../model/Types';
import { Theme } from '../services/Theme';
import { Icon } from './Icon';
import { AppStore } from '../store/AppStore';
import { WebTabs } from '../services/WebTabs';
import { image } from '@kit.ImageKit';

export const EMPTY_TUNNEL: Tunnel = {
  id: '', hostId: '', name: '', rp: 0, lp: 0, rhost: '', lan: false, status: 'off', probe: 'pending', web: null,
  ms: 0, hb: 0, uptime: 0, retryEnabled: true, retryIn: 0, retries: 0, reconnected: 0, lastUp: false
};

@Component
export struct IconButton {
  @Prop icon: string = 'menu';
  @Prop iconSize: number = 22;
  @Prop iconColor: string = 'text';
  @Prop boxSize: number = 44;
  @Prop boxRadius: number = 12;
  @Prop bgColor: string = '';
  @Prop label: string = '';
  onTap: () => void = () => {};

  private hitPad(): number {
    if (this.boxSize >= 44) {
      return 0;
    }
    return (44 - this.boxSize) / 2;
  }

  build() {
    Stack() {
      Icon({ name: this.icon, px: this.iconSize, color: this.iconColor })
        .accessibilityLevel('no')
    }
    .width(this.boxSize)
    .height(this.boxSize)
    .borderRadius(this.boxRadius)
    .backgroundColor(this.bgColor.length > 0 ? Theme.color(this.bgColor) : Color.Transparent)
    .responseRegion({
      x: -this.hitPad(),
      y: -this.hitPad(),
      width: this.boxSize + this.hitPad() * 2,
      height: this.boxSize + this.hitPad() * 2
    })
    .accessibilityText(this.label.length > 0 ? this.label : this.icon)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
export struct WSwitch {
  @Prop checked: boolean = false;
  @Prop label: string = '';
  onToggle: (v: boolean) => void = (v: boolean) => {};

  build() {
    Stack({ alignContent: this.checked ? Alignment.End : Alignment.Start }) {
      Row()
        .width(20)
        .height(20)
        .borderRadius(10)
        .backgroundColor(this.checked ? '#FFFFFF' : Theme.color('text_3'))
    }
    .width(44)
    .height(24)
    .padding(2)
    .borderRadius(12)
    .backgroundColor(this.checked ? $r('app.color.accent_solid') : $r('app.color.surface_3'))
    .responseRegion({ x: -8, y: -10, width: 60, height: 44 })
    .accessibilityText(this.label.length > 0 ? this.label : (this.checked ? '已开启' : '已关闭'))
    .accessibilityRole(AccessibilityRoleType.SWITCH)
    .accessibilityChecked(this.checked)
    .onClick(() => {
      this.onToggle(!this.checked);
    })
  }
}

@Component
export struct Seg {
  @Prop options: string[] = [];
  @Prop selected: number = 0;
  onSelect: (idx: number) => void = (idx: number) => {};

  build() {
    Row() {
      ForEach(this.options, (opt: string, idx: number) => {
        Row() {
          Text(opt)
            .fontSize(14)
            .fontWeight(this.selected === idx ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selected === idx ? $r('app.color.text') : $r('app.color.text_2'))
            .maxLines(1)
        }
        .height(36)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(9)
        .backgroundColor(this.selected === idx ? $r('app.color.seg_on') : Color.Transparent)
        .border({ width: this.selected === idx ? 1 : 0, color: $r('app.color.line') })
        .onClick(() => {
          this.onSelect(idx);
        })
      }, (opt: string, idx: number) => idx + '|' + opt)
    }
    .width('100%')
    .padding(3)
    .borderRadius(12)
    .backgroundColor($r('app.color.surface_2'))
  }
}

@Component
export struct Tag {
  @Prop text: string = '';
  @Prop kind: string = 'neutral';
  @Prop icon: string = '';

  private bg(): string {
    if (this.kind === 'web') {
      return 'accent_soft';
    }
    if (this.kind === 'warn') {
      return 'warn_soft';
    }
    return 'surface_2';
  }

  private fg(): string {
    if (this.kind === 'web') {
      return 'accent';
    }
    if (this.kind === 'warn') {
      return 'warn';
    }
    return 'text_2';
  }

  build() {
    Row({ space: 4 }) {
      if (this.icon.length > 0) {
        Icon({ name: this.icon, px: 13, color: this.fg() })
      }
      Text(this.text)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.color(this.fg()))
        .maxLines(1)
    }
    .height(22)
    .padding({ left: 8, right: 8, top: 0, bottom: 0 })
    .borderRadius(11)
    .backgroundColor(Theme.color(this.bg()))
  }
}

@Component
export struct TunnelCard {
  @Prop tunnel: Tunnel = EMPTY_TUNNEL;
  @Prop hostName: string = '';
  @StorageLink('tickVersion') tickVer: number = 0;
  onTap: () => void = () => {};
  onQuick: () => void = () => {};

  // @Prop is a one-shot copy; per-second fields (hb/uptime/retryIn/ms) are read
  // live from the store so the tick observable alone re-renders this card.
  private live(): Tunnel {
    if (this.tickVer < 0) {
      return this.tunnel;
    }
    const cur = AppStore.tunnel(this.tunnel.id);
    return cur ? cur : this.tunnel;
  }

  private stateText(): string {
    if (this.live().status === 'down') {
      return this.live().retryEnabled ? '重连中 · 第 ' + this.live().retries + ' 次' : '已断开';
    }
    if (this.live().status === 'off') {
      return '已停止';
    }
    return '已连接';
  }

  private stateColor(): string {
    if (this.live().status === 'down') {
      return Theme.color('warn');
    }
    if (this.live().status === 'off') {
      return Theme.color('text_2');
    }
    return Theme.color('ok');
  }

  private dotColor(): string {
    if (this.live().status === 'down') {
      return Theme.color('warn_dot');
    }
    if (this.live().status === 'off') {
      return Theme.color('text_3');
    }
    return Theme.color('ok_dot');
  }

  private msText(): string {
    if (this.live().status === 'down') {
      return this.live().retryEnabled ? this.live().retryIn + 's 后重试' : '自动重连已关闭';
    }
    if (this.live().status === 'off') {
      return '';
    }
    return this.live().ms + ' ms';
  }

  private leftText(): string {
    if (this.live().status === 'down') {
      return this.live().retryEnabled ? this.live().retryIn + 's' : '—';
    }
    if (this.live().status === 'off') {
      return '—';
    }
    return (this.hbSec() - this.live().hb) + 's';
  }

  private hbSec(): number {
    const n = AppStore.settings.hbSeconds;
    return n > 0 ? n : HB_SECONDS;
  }

  private barPct(): number {
    if (this.live().status === 'down') {
      if (!this.live().retryEnabled) {
        return 100;
      }
      const span = backoffFor(this.live().retries);
      let p = 1 - this.live().retryIn / span;
      if (p < 0) {
        p = 0;
      }
      if (p > 1) {
        p = 1;
      }
      return Math.round(p * 1000) / 10;
    }
    if (this.live().status === 'off') {
      return 0;
    }
    return Math.round((this.live().hb / this.hbSec()) * 1000) / 10;
  }

  private subText(): string {
    let s = this.hostName;
    if (this.live().rhost && this.live().rhost.length > 0) {
      s += ' · ' + this.live().rhost;
    }
    s += ' · ' + (this.live().lan ? '局域网可访问' : '仅本机访问');
    return s;
  }

  private displayName(): string {
    return AppStore.tunnelDisplayName(this.live());
  }

  build() {
    Column() {
      if (this.displayName().length > 0) {
        Text(this.displayName())
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.color('text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 0 })
      }
      Row() {
        Row({ space: 6 }) {
          Row().width(7).height(7).borderRadius(4).backgroundColor(this.dotColor())
          Text(this.stateText())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.stateColor())
            .maxLines(1)
        }
        Text(this.msText())
          .fontSize(12)
          .fontColor(Theme.color('text_3'))
          .margin({ left: 8 })
          .maxLines(1)
        Blank()
        if (this.live().status === 'down') {
          Tag({ text: '已断开', kind: 'warn' })
        } else if (this.live().status === 'up') {
          if (this.live().probe === 'pending') {
            Tag({ text: '探测中', kind: 'neutral' })
          } else if (this.live().web !== null) {
            Tag({ text: '网页', kind: 'web', icon: 'globe' })
          } else {
            Tag({ text: 'TCP', kind: 'neutral' })
          }
        }
        IconButton({
          icon: this.live().status === 'up' ? 'stop' : 'play',
          iconSize: 16,
          iconColor: 'text_2',
          boxSize: 32,
          boxRadius: 16,
          bgColor: 'surface_2',
          label: this.live().status === 'up' ? '停止隧道' : '启动隧道',
          onTap: () => { this.onQuick(); }
        })
        .margin({ left: 4 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, top: this.displayName().length > 0 ? 6 : 14, bottom: 0 })

      Row({ space: 8 }) {
        Text('远程').fontSize(12).fontColor(Theme.color('text_3')).margin({ bottom: 2 })
        Text(':' + this.live().rp).fontSize(19).fontWeight(FontWeight.Medium).fontColor(Theme.color('text')).fontFamily('monospace').letterSpacing(-0.3)
        Icon({ name: 'arrow', px: 16, color: 'text_3' }).margin({ left: 4, right: 4 })
        Text('本地').fontSize(12).fontColor(Theme.color('text_3')).margin({ bottom: 2 })
        Text(':' + this.live().lp).fontSize(19).fontWeight(FontWeight.Medium).fontColor(Theme.color('text')).fontFamily('monospace').letterSpacing(-0.3)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      .padding({ left: 16, right: 16, top: 9, bottom: 0 })

      Row() {
        Text(this.subText())
          .fontSize(13)
          .fontColor(Theme.color('text_2'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 4 }) {
          Icon({ name: 'pulse', px: 14, color: 'text_3' })
          Text(this.leftText()).fontSize(12).fontColor(Theme.color('text_3')).maxLines(1)
        }
        .flexShrink(0)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, top: 8, bottom: 14 })

      Stack({ alignContent: Alignment.Start }) {
        Row().width('100%').height(2).backgroundColor(Theme.color('surface_3'))
        Row()
          .width(this.barPct() + '%')
          .height(2)
          .backgroundColor(this.live().status === 'down' ? Theme.color('warn_dot') : Theme.color('text_3'))
      }
      .width('100%')
      .height(2)
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
export struct TopBar {
  @Prop title: string = '';
  @Prop leftIcon: string = '';
  onLeft: () => void = () => {};
  @BuilderParam trailing: () => void = this.defaultTrailing;

  @Builder
  defaultTrailing() {
  }

  build() {
    Row({ space: 2 }) {
      if (this.leftIcon.length > 0) {
        IconButton({ icon: this.leftIcon, onTap: () => { this.onLeft(); } })
      }
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .letterSpacing(0.2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .padding({ left: 4, right: 4 })
      this.trailing()
    }
    .width('100%')
    .height(52)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 6, right: 6, top: 0, bottom: 0 })
    .backgroundColor($r('app.color.bg'))
  }
}

@Component
export struct SectionTitle {
  @Prop text: string = '';
  @Prop topMargin: number = 20;

  build() {
    Text(this.text)
      .width('100%')
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_2'))
      .padding({ left: 4, right: 4, top: 0, bottom: 0 })
      .margin({ top: this.topMargin, left: 0, right: 0, bottom: 8 })
  }
}

@Component
export struct HintText {
  @Prop text: string = '';
  @Prop topMargin: number = 0;
  @Prop bottomMargin: number = 0;
  @Prop horizontalPad: number = 4;

  build() {
    Text(this.text)
      .width('100%')
      .fontSize(12.5)
      .lineHeight(19.5)
      .fontColor($r('app.color.text_3'))
      .padding({ left: this.horizontalPad, right: this.horizontalPad, top: 0, bottom: 0 })
      .margin({ top: this.topMargin, left: 0, right: 0, bottom: this.bottomMargin })
  }
}

@Component
export struct InputRow {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop placeholder: string = '';
  @Prop labelWidth: number = 76;
  @Prop numeric: boolean = false;
  @Prop topBorder: boolean = false;
  @Prop error: string = '';
  @Prop inputId: string = '';
  onValue: (v: string) => void = (v: string) => {};

  build() {
    Column() {
      Row() {
        Text(this.label)
          .fontSize(14)
          .fontColor($r('app.color.text_2'))
          .width(this.labelWidth)
          .flexShrink(0)
          .maxLines(1)
        TextInput({ text: this.value, placeholder: this.placeholder })
          .id(this.inputId)
          .type(this.numeric ? InputType.Number : InputType.Normal)
          .fontSize(15)
          .fontColor($r('app.color.text'))
          .placeholderColor($r('app.color.text_3'))
          .placeholderFont({ size: 15 })
          .backgroundColor(Color.Transparent)
          .padding(0)
          .layoutWeight(1)
          .height(44)
          .onChange((v: string) => {
            this.onValue(v);
          })
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, top: 4, bottom: 4 })
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(12.5)
          .fontColor($r('app.color.danger'))
          .padding({ left: 16 + this.labelWidth, right: 16, bottom: 8 })
      }
    }
    .width('100%')
    .border({ width: { top: this.topBorder ? 1 : 0 }, color: $r('app.color.line') })
  }
}

@Component
export struct KvRow {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop mono: boolean = true;
  @Prop topBorder: boolean = false;
  @Prop labelWidth: number = 64;
  @Prop suffix: string = '';
  @Prop icon: string = '';
  @Prop stacked: boolean = false;
  onTap: () => void = () => {};

  build() {
    Row({ space: this.stacked ? 10 : 12 }) {
      if (this.stacked) {
        Column({ space: 2 }) {
          Text(this.label)
            .fontSize(12)
            .fontColor($r('app.color.text_3'))
          Text(this.value + this.suffix)
            .fontSize(14)
            .fontColor($r('app.color.text'))
            .fontFamily(this.mono ? 'monospace' : 'sans-serif')
            .wordBreak(WordBreak.BREAK_ALL)
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      } else {
        Text(this.label)
          .fontSize(14)
          .fontColor($r('app.color.text_2'))
          .width(this.labelWidth)
          .flexShrink(0)
          .maxLines(1)
        Text(this.value)
          .fontSize(14)
          .fontColor($r('app.color.text'))
          .fontFamily(this.mono ? 'monospace' : 'sans-serif')
          .layoutWeight(1)
          .wordBreak(WordBreak.BREAK_ALL)
        if (this.suffix.length > 0) {
          Text(this.suffix)
            .fontSize(14)
            .fontColor($r('app.color.text'))
            .fontFamily(this.mono ? 'monospace' : 'sans-serif')
            .flexShrink(0)
            .maxLines(1)
        }
      }
      if (this.icon.length > 0) {
        Icon({ name: this.icon, px: 16, color: 'text_3' })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .alignItems(VerticalAlign.Center)
    .padding({ left: 16, right: 16, top: this.stacked ? 8 : 6, bottom: this.stacked ? 8 : 6 })
    .border({ width: { top: this.topBorder ? 1 : 0 }, color: $r('app.color.line') })
    .onClick(() => { this.onTap(); })
  }
}

@Component
export struct RadioDot {
  @Prop checked: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.checked) {
        Row().width(10).height(10).borderRadius(5).backgroundColor(Theme.color('accent_solid'))
      }
    }
    .width(20)
    .height(20)
    .borderRadius(10)
    .border({ width: 1.5, color: this.checked ? Theme.color('accent_solid') : Theme.color('line_2') })
    .flexShrink(0)
  }
}

@Component
export struct WideHead {
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop withBack: boolean = false;
  onBack: () => void = () => {};
  @BuilderParam trailing: () => void = this.defaultTrailing;

  @Builder
  defaultTrailing() {
  }

  build() {
    Row({ space: 8 }) {
      if (this.withBack) {
        IconButton({ icon: 'back', onTap: () => { this.onBack(); } })
      }
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .letterSpacing(0.2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 4, right: 4 })
      if (this.sub.length > 0) {
        Text(this.sub)
          .fontSize(13)
          .fontColor($r('app.color.text_2'))
          .margin({ left: 2 })
          .maxLines(1)
      }
      Blank()
      this.trailing()
    }
    .width('100%')
    .height(60)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 24, top: 0, bottom: 0 })
    .backgroundColor($r('app.color.bg'))
  }
}

@Component
export struct WideFooter {
  @Prop wideInner: boolean = false;
  @BuilderParam content: () => void = this.defaultContent;

  @Builder
  defaultContent() {
  }

  build() {
    Row() {
      Row({ space: 10 }) {
        this.content()
      }
      .width('100%')
      .constraintSize({ maxWidth: this.wideInner ? '100%' : 560 })
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: 24, right: 24, top: 12, bottom: 16 })
      .backgroundColor($r('app.color.surface'))
      .border({ width: { top: 1 }, color: $r('app.color.line') })
  }
}

@Component
export struct WebThumb {
  @Prop tunnelId: string = '';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop compact: boolean = false;
  @StorageLink('appVersion') version: number = 0;

  private snap(): image.PixelMap | null {
    if (this.version < 0) {
      return null;
    }
    return WebTabs.snapshot(this.tunnelId);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.snap() !== null) {
        Image(this.snap()!)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .interpolation(ImageInterpolation.Medium)
      } else {
        Column({ space: 6 }) {
          Icon({ name: 'globe', px: this.compact ? 18 : 26, color: 'text_3' })
          if (!this.compact) {
            Text(this.title.length > 0 ? this.title : '尚未打开')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Theme.color('text_2'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 14, right: 14 })
            if (this.subtitle.length > 0) {
              Text(this.subtitle)
                .fontSize(11.5)
                .fontColor(Theme.color('text_3'))
                .maxLines(1)
            }
          }
        }
        .alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.surface_2'))
    .clip(true)
  }
}

@Component
export struct TunnelGridCard {
  @Prop tunnel: Tunnel = EMPTY_TUNNEL;
  @Prop hostName: string = '';
  @Prop dense: boolean = false;
  @StorageLink('tickVersion') tickVer: number = 0;
  @State cardW: number = 0;
  onTap: () => void = () => {};
  onQuick: () => void = () => {};

  private narrow(): boolean {
    return this.cardW > 0 && this.cardW < 200;
  }

  private tight(): boolean {
    return this.dense || this.narrow();
  }

  private live(): Tunnel {
    if (this.tickVer < 0) {
      return this.tunnel;
    }
    const cur = AppStore.tunnel(this.tunnel.id);
    return cur ? cur : this.tunnel;
  }

  private stateText(): string {
    if (this.live().status === 'down') {
      return '已断开';
    }
    if (this.live().status === 'off') {
      return '已停止';
    }
    if (this.live().probe === 'pending') {
      return '探测中';
    }
    return '已连接';
  }

  private stateColor(): string {
    if (this.live().status === 'down') {
      return Theme.color('warn');
    }
    if (this.live().status === 'off') {
      return Theme.color('text_2');
    }
    return Theme.color('ok');
  }

  private dotColor(): string {
    if (this.live().status === 'down') {
      return Theme.color('warn_dot');
    }
    if (this.live().status === 'off') {
      return Theme.color('text_3');
    }
    return Theme.color('ok_dot');
  }

  private msText(): string {
    if (this.live().status === 'down') {
      if (this.narrow()) {
        return this.live().retryEnabled ? this.live().retryIn + 's' : '已关闭';
      }
      return this.live().retryEnabled ? this.live().retryIn + 's 后重试' : '自动重连已关闭';
    }
    if (this.live().status === 'off') {
      return '';
    }
    return this.live().ms + ' ms';
  }

  private leftText(): string {
    if (this.live().status === 'down') {
      return this.live().retryEnabled ? this.live().retryIn + 's' : '—';
    }
    if (this.live().status === 'off') {
      return '—';
    }
    return (this.hbSec() - this.live().hb) + 's';
  }

  private hbSec(): number {
    const n = AppStore.settings.hbSeconds;
    return n > 0 ? n : HB_SECONDS;
  }

  private barPct(): number {
    if (this.live().status === 'down') {
      if (!this.live().retryEnabled) {
        return 100;
      }
      const span = backoffFor(this.live().retries);
      let p = 1 - this.live().retryIn / span;
      if (p < 0) {
        p = 0;
      }
      if (p > 1) {
        p = 1;
      }
      return Math.round(p * 1000) / 10;
    }
    if (this.live().status === 'off') {
      return 0;
    }
    return Math.round((this.live().hb / this.hbSec()) * 1000) / 10;
  }

  private subText(): string {
    let s = this.hostName;
    if (this.live().rhost && this.live().rhost.length > 0) {
      s += ' · ' + this.live().rhost;
    }
    if (this.narrow()) {
      s += ' · ' + (this.live().lan ? '局域网' : '仅本机');
    } else {
      s += ' · ' + (this.live().lan ? '局域网可访问' : '仅本机访问');
    }
    return s;
  }

  private thumbTitle(): string {
    const t = this.live();
    const display = AppStore.tunnelDisplayName(t);
    if (display.length > 0) {
      return display;
    }
    return '127.0.0.1:' + t.lp;
  }

  private displayName(): string {
    return AppStore.tunnelDisplayName(this.live());
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        WebThumb({
          tunnelId: this.live().id,
          title: this.thumbTitle(),
          subtitle: this.live().status === 'off' ? '' : this.stateText(),
          compact: this.tight()
        })
        Row({ space: this.tight() ? 4 : 6 }) {
          Row().width(7).height(7).borderRadius(4).backgroundColor(this.dotColor())
          Text(this.stateText())
            .fontSize(this.tight() ? 11.5 : 12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.stateColor())
            .maxLines(1)
            .flexShrink(0)
          if (this.msText().length > 0) {
            Text(this.msText())
              .fontSize(this.tight() ? 10.5 : 11.5)
              .fontColor(Theme.color('text_3'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(VerticalAlign.Center)
        .padding(this.tight() ? { left: 7, right: 7, top: 4, bottom: 4 } : { left: 9, right: 9, top: 5, bottom: 5 })
        .borderRadius(11)
        .backgroundColor($r('app.color.surface'))
        .border({ width: 1, color: $r('app.color.line') })
        .margin(this.tight() ? { left: 8, top: 8 } : { left: 10, top: 10 })
        Row() {
          Blank()
          IconButton({
            icon: this.live().status === 'up' ? 'stop' : 'play',
            iconSize: this.tight() ? 14 : 16,
            iconColor: 'text_2',
            boxSize: this.tight() ? 30 : 34,
            boxRadius: this.tight() ? 15 : 17,
            bgColor: 'surface',
            label: this.live().status === 'up' ? '停止隧道' : '启动隧道',
            onTap: () => { this.onQuick(); }
          })
        }
        .width('100%')
        .padding(this.tight() ? { left: 6, right: 6, top: 6 } : { left: 8, right: 8, top: 8 })
      }
      .width('100%')
      .aspectRatio(16 / 9)
      .backgroundColor($r('app.color.surface_2'))

      if (this.displayName().length > 0) {
        Text(this.displayName())
          .fontSize(this.tight() ? 12.5 : 14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.color('text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding(this.tight() ? { left: 10, right: 10, top: 6, bottom: 0 } : { left: 14, right: 14, top: 8, bottom: 0 })
      }

      if (this.narrow()) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('远程').fontSize(11).fontColor(Theme.color('text_3')).width(24)
            Text(':' + this.live().rp).fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(Theme.color('text')).fontFamily('monospace').letterSpacing(-0.3).maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          Row({ space: 6 }) {
            Text('本地').fontSize(11).fontColor(Theme.color('text_3')).width(24)
            Text(':' + this.live().lp).fontSize(15.5).fontWeight(FontWeight.Medium).fontColor(Theme.color('text')).fontFamily('monospace').letterSpacing(-0.3).maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 10, right: 10, top: 8, bottom: 0 })
      } else {
        Row({ space: this.dense ? 4 : 8 }) {
          Text('远程').fontSize(this.dense ? 10.5 : 11.5).fontColor(Theme.color('text_3')).margin({ bottom: 2 })
          Text(':' + this.live().rp).fontSize(this.dense ? 14.5 : 17).fontWeight(FontWeight.Medium).fontColor(Theme.color('text')).fontFamily('monospace').letterSpacing(-0.3).maxLines(1).flexShrink(0)
          Icon({ name: 'arrow', px: this.dense ? 12 : 14, color: 'text_3' }).margin(this.dense ? { left: 0, right: 0 } : { left: 2, right: 2 })
          Text('本地').fontSize(this.dense ? 10.5 : 11.5).fontColor(Theme.color('text_3')).margin({ bottom: 2 })
          Text(':' + this.live().lp).fontSize(this.dense ? 14.5 : 17).fontWeight(FontWeight.Medium).fontColor(Theme.color('text')).fontFamily('monospace').letterSpacing(-0.3).maxLines(1).flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
        .padding(this.dense ? { left: 10, right: 10, top: 9, bottom: 0 } : { left: 14, right: 14, top: 11, bottom: 0 })
      }

      Row() {
        Text(this.subText())
          .fontSize(this.tight() ? 11.5 : 12.5)
          .fontColor(Theme.color('text_2'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 4 }) {
          Icon({ name: 'pulse', px: this.tight() ? 12 : 13, color: 'text_3' })
          Text(this.leftText()).fontSize(this.tight() ? 10.5 : 11.5).fontColor(Theme.color('text_3')).maxLines(1)
        }
        .flexShrink(0)
        .margin({ left: 4 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding(this.tight() ? { left: 10, right: 10, top: 6, bottom: 10 } : { left: 14, right: 14, top: 7, bottom: 12 })

      Stack({ alignContent: Alignment.Start }) {
        Row().width('100%').height(2).backgroundColor(Theme.color('surface_3'))
        Row()
          .width(this.barPct() + '%')
          .height(2)
          .backgroundColor(this.live().status === 'down' ? Theme.color('warn_dot') : Theme.color('text_3'))
      }
      .width('100%')
      .height(2)
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const w: number = Number(newValue.width);
      if (w > 0 && Math.abs(w - this.cardW) > 0.5) {
        this.cardW = w;
      }
    })
    .onClick(() => {
      this.onTap();
    })
  }
}
