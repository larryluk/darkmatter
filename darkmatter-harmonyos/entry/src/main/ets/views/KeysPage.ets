import { KeyInfo } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { Icon } from '../components/Icon';
import { HintText, IconButton, TopBar, WideHead } from '../components/Common';

@Component
export struct KeysPage {
  @StorageLink('appVersion') version: number = 0;

  private rowIndexes(): number[] {
    const rows = Math.ceil(AppStore.keys.length / 2);
    const out: number[] = [];
    for (let i = 0; i < rows; i++) {
      out.push(i);
    }
    return out;
  }

  private openKey(k: KeyInfo): void {
    AppStore.selectKey(k.id);
    AppStore.go('pubkey');
  }

  @Builder
  KeyCard(k: KeyInfo) {
    Row({ space: 12 }) {
      Stack() {
        Icon({ name: 'key', px: 20, color: 'text_2' })
      }
      .width(40)
      .height(40)
      .borderRadius(12)
      .backgroundColor($r('app.color.surface_2'))
      Column() {
        Text(k.name)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text('RSA ' + k.bits + ' · ' + k.origin + ' · ' + k.date)
          .fontSize(12)
          .fontColor($r('app.color.text_3'))
          .margin({ top: 1 })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Icon({ name: 'chevr', px: 18, color: 'text_3' })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .onClick(() => { this.openKey(k); })
  }

  @Builder
  WideTrailing() {
    Row({ space: 8 }) {
      Row({ space: 6 }) {
        Icon({ name: 'up', px: 16, color: 'text' })
        Text('导入私钥')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
      }
      .height(36)
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .borderRadius(18)
      .alignItems(VerticalAlign.Center)
      .backgroundColor($r('app.color.surface_2'))
      .onClick(() => { AppStore.openSheet('import'); })
      Row({ space: 6 }) {
        Icon({ name: 'plus', px: 16, color: 'white' })
        Text('创建密钥对')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
      }
      .height(36)
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .borderRadius(18)
      .alignItems(VerticalAlign.Center)
      .backgroundColor($r('app.color.accent_solid'))
      .onClick(() => { AppStore.openSheet('newkey'); })
    }
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({ title: '密钥管理', withBack: true, onBack: () => { AppStore.back(); } }) {
          this.WideTrailing()
        }
        Scroll() {
          Column() {
            HintText({
              text: '把公钥添加到远程主机的 ~/.ssh/authorized_keys 后，即可用对应私钥登录。',
              horizontalPad: 2, bottomMargin: 14
            })
            if (AppStore.keys.length === 0) {
              Column() {
                Stack() {
                  Icon({ name: 'key', px: 34, color: 'text_3' })
                }
                .width(72)
                .height(72)
                .borderRadius(22)
                .backgroundColor($r('app.color.surface'))
                .border({ width: 1, color: $r('app.color.line') })
                Text('还没有密钥')
                  .fontSize(17)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text'))
                  .margin({ top: 18 })
                Text('创建 RSA 密钥对，或导入已有私钥。')
                  .fontSize(13.5)
                  .lineHeight(21.5)
                  .fontColor($r('app.color.text_2'))
                  .margin({ top: 6 })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Center)
              .padding({ top: 48, bottom: 30 })
            } else {
              ForEach(this.rowIndexes(), (ri: number) => {
                Row({ space: 14 }) {
                  Column() {
                    this.KeyCard(AppStore.keys[ri * 2])
                  }
                  .layoutWeight(1)
                  if (ri * 2 + 1 < AppStore.keys.length) {
                    Column() {
                      this.KeyCard(AppStore.keys[ri * 2 + 1])
                    }
                    .layoutWeight(1)
                  } else {
                    Column()
                      .layoutWeight(1)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .margin({ bottom: 14 })
              }, (ri: number) => 'krow_' + ri + '_' + this.version)
            }
            HintText({ text: '私钥加密保存在系统凭据库，不会离开设备。', topMargin: 16, horizontalPad: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 24, right: 24, top: 4, bottom: 24 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      } else {
        TopBar({ title: '密钥管理', leftIcon: 'back', onLeft: () => { AppStore.back(); } }) {
          IconButton({ icon: 'plus', onTap: () => { AppStore.openSheet('newkey'); } })
        }
        Scroll() {
          Column() {
            HintText({
              text: '把公钥添加到远程主机的 ~/.ssh/authorized_keys 后，即可用对应私钥登录。',
              bottomMargin: 12
            })

            Column() {
              if (this.version >= 0 && AppStore.keys.length === 0) {
                Row() {
                  Text('还没有密钥').fontSize(15).fontColor($r('app.color.text_3'))
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)
              }
              ForEach(AppStore.keys, (k: KeyInfo, i: number) => {
                Row({ space: 12 }) {
                  Stack() {
                    Icon({ name: 'key', px: 18, color: 'text_2' })
                  }
                  .width(36)
                  .height(36)
                  .borderRadius(10)
                  .backgroundColor($r('app.color.surface_2'))
                  Column() {
                    Text(k.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text('RSA ' + k.bits + ' · ' + k.origin)
                      .fontSize(12)
                      .fontColor($r('app.color.text_3'))
                      .margin({ top: 1 })
                      .maxLines(1)
                      .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  Icon({ name: 'chevr', px: 18, color: 'text_3' })
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)
                .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
                .onClick(() => { this.openKey(k); })
              }, (k: KeyInfo) => k.id + '_' + this.version)
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.line') })
            .clip(true)
            .margin({ bottom: 16 })

            Column() {
              Row({ space: 10 }) {
                Icon({ name: 'up', px: 20, color: 'text_2' })
                Text('导入私钥').fontSize(15).fontColor($r('app.color.text'))
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .padding({ left: 16, right: 16, top: 0, bottom: 0 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => { AppStore.openSheet('import'); })
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.line') })
            .clip(true)

            HintText({ text: '私钥加密保存在系统凭据库，不会离开设备。', topMargin: 16 })
          }
          .width('100%')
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
