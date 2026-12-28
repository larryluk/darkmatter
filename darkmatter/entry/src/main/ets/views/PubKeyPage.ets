import { KeyInfo } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { KeyService } from '../services/KeyService';
import { Icon } from '../components/Icon';
import { HintText, KvRow, SectionTitle, TopBar, WideHead } from '../components/Common';
import { Theme } from '../services/Theme';

@Component
export struct PubKeyPage {
  @StorageLink('appVersion') version: number = 0;

  private curKey(): KeyInfo | null {
    if (this.version < 0) {
      return null;
    }
    return AppStore.key(AppStore.currentKeyId);
  }

  private shortFp(k: KeyInfo): string {
    const fp = k.fingerprint.startsWith('SHA256:') ? k.fingerprint.substring(7) : k.fingerprint;
    let out = '';
    for (let i = 0; i < fp.length; i += 4) {
      if (i > 0) {
        out += ' ';
      }
      out += fp.substring(i, i + 4);
    }
    return out;
  }

  private copyPub(k: KeyInfo): void {
    KeyService.copyPublic(k).then((ok: boolean) => {
      AppStore.toast(ok ? '已复制公钥' : '复制失败');
    });
  }

  private exportPriv(): void {
    AppStore.openSheet('exportkey');
  }

  @Builder
  MetaBlock(k: KeyInfo) {
    Column() {
      Text(k.name)
        .fontSize(22)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      Text('RSA ' + k.bits + ' · ' + k.origin + ' · ' + k.date)
        .fontSize(13)
        .fontColor($r('app.color.text_2'))
        .margin({ top: 4 })
        .maxLines(1)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 4, right: 4, top: 8, bottom: 16 })
  }

  @Builder
  CopyButton(k: KeyInfo) {
    Row() {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 8 }) {
          Icon({ name: 'copy', px: 19, color: 'white' })
          Text('复制公钥').fontSize(16).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .height(46)
      .backgroundColor($r('app.color.accent_solid'))
      .onClick(() => { this.copyPub(k); })
    }
    .width('100%')
    .margin({ bottom: 16 })
  }

  @Builder
  KeyActions(k: KeyInfo) {
    Column() {
      Row({ space: 10 }) {
        Icon({ name: 'down', px: 20, color: 'text_2' })
        Text('导出私钥').fontSize(15).fontColor($r('app.color.text'))
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => { this.exportPriv(); })
      Row({ space: 10 }) {
        Icon({ name: 'trash', px: 20, color: 'danger' })
        Text('删除密钥').fontSize(15).fontColor(Theme.color('danger'))
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      .onClick(() => { AppStore.openSheet('delkey'); })
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })
  }

  @Builder
  PubKeyBox(k: KeyInfo) {
    Text(k.publicKey)
      .width('100%')
      .fontSize(12)
      .lineHeight(19.2)
      .fontFamily('monospace')
      .fontColor($r('app.color.text'))
      .wordBreak(WordBreak.BREAK_ALL)
      .padding(14)
      .backgroundColor($r('app.color.surface'))
      .borderRadius(14)
      .border({ width: 1, color: $r('app.color.line') })
      .margin({ bottom: 16 })
  }

  @Builder
  FpBlock(k: KeyInfo) {
    Column() {
      KvRow({ label: 'SHA256', value: this.shortFp(k), labelWidth: 64 })
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({ title: '公钥', withBack: true, onBack: () => { AppStore.back(); } })
        if (this.curKey() === null) {
          Column() {
            Text('密钥不存在').fontSize(15).fontColor($r('app.color.text_2'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Row({ space: 24 }) {
              Column() {
                this.MetaBlock(this.curKey()!)
                this.CopyButton(this.curKey()!)
                this.KeyActions(this.curKey()!)
                HintText({ text: '把公钥追加到远程主机的 ~/.ssh/authorized_keys，权限设为 600。' })
              }
              .layoutWeight(115)
              .alignItems(HorizontalAlign.Start)
              Column() {
                SectionTitle({ text: '公钥', topMargin: 2 })
                this.PubKeyBox(this.curKey()!)
                SectionTitle({ text: '指纹', topMargin: 20 })
                this.FpBlock(this.curKey()!)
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
        TopBar({ title: '公钥', leftIcon: 'back', onLeft: () => { AppStore.back(); } })
        if (this.curKey() === null) {
          Column() {
            Text('密钥不存在').fontSize(15).fontColor($r('app.color.text_2'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll() {
            Column() {
              this.MetaBlock(this.curKey()!)
              SectionTitle({ text: '公钥', topMargin: 16 })
              this.PubKeyBox(this.curKey()!)
              this.CopyButton(this.curKey()!)
              SectionTitle({ text: '指纹', topMargin: 4 })
              this.FpBlock(this.curKey()!)
              this.KeyActions(this.curKey()!)
              HintText({ text: '把公钥追加到远程主机的 ~/.ssh/authorized_keys，权限设为 600。' })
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
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
