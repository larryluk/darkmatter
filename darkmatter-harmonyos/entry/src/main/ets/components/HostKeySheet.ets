import { AppStore } from '../store/AppStore';
import { TunnelEngine } from '../services/TunnelEngine';
import { HostKeyPrompt } from '../model/Types';
import { Icon } from './Icon';

@Component
export struct HostKeySheet {
  @StorageLink('appVersion') version: number = 0;
  @State busy: boolean = false;

  private prompt(): HostKeyPrompt | null {
    return AppStore.hostKeyPrompt;
  }

  private confirm(): void {
    const p = AppStore.hostKeyPrompt;
    if (p === null || this.busy) {
      return;
    }
    this.busy = true;
    AppStore.trustHostKey(p.hostId, p.fingerprint);
    const retry = p.retryTunnelId;
    if (retry === '') {
      this.busy = false;
      return;
    }
    TunnelEngine.startTunnel(retry).catch((err: Object) => {
      const e = err as Error;
      AppStore.toast(e && e.message ? e.message : '重试失败');
    }).finally(() => {
      this.busy = false;
    });
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.version >= 0 && AppStore.hostKeyPrompt !== null) {
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.scrim'))
          .onClick(() => { AppStore.closeHostKeyPrompt(); })
        Column() {
          Row() {
            Icon({ name: 'warn', px: 18, color: AppStore.hostKeyPrompt!.mismatch ? 'danger' : 'warn' })
          }
          .width(40)
          .height(40)
          .borderRadius(20)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(AppStore.hostKeyPrompt!.mismatch ? $r('app.color.danger_soft') : $r('app.color.warn_soft'))

          Text(AppStore.hostKeyPrompt!.mismatch ? '主机指纹已变更' : '确认主机指纹')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppStore.hostKeyPrompt!.mismatch ? $r('app.color.danger') : $r('app.color.text'))
            .margin({ top: 12 })
            .width('100%')
            .textAlign(TextAlign.Center)

          Text(AppStore.hostKeyPrompt!.mismatch
            ? '主机「' + AppStore.hostKeyPrompt!.hostName + '」的密钥指纹与已信任的不同。若未经确认，可能存在中间人攻击，请先联系管理员核实。'
            : '首次连接主机「' + AppStore.hostKeyPrompt!.hostName + '」。请核对以下指纹，与服务器管理员确认一致后再信任。')
            .fontSize(13)
            .fontColor($r('app.color.text_2'))
            .lineHeight(19)
            .margin({ top: 8 })
            .width('100%')
            .textAlign(TextAlign.Center)

          if (AppStore.hostKeyPrompt!.mismatch) {
            Column({ space: 4 }) {
              Text('已信任指纹')
                .fontSize(11.5)
                .fontColor($r('app.color.text_3'))
                .width('100%')
              Text('SHA256:' + AppStore.hostKeyPrompt!.oldFingerprint)
                .fontSize(13)
                .fontFamily('monospace')
                .fontColor($r('app.color.text_2'))
                .width('100%')
            }
            .width('100%')
            .padding(12)
            .margin({ top: 14 })
            .borderRadius(12)
            .backgroundColor($r('app.color.surface_2'))
            .alignItems(HorizontalAlign.Start)
            Column({ space: 4 }) {
              Text('当前指纹')
                .fontSize(11.5)
                .fontColor($r('app.color.danger'))
                .width('100%')
              Text('SHA256:' + AppStore.hostKeyPrompt!.fingerprint)
                .fontSize(13)
                .fontFamily('monospace')
                .fontColor($r('app.color.text'))
                .width('100%')
            }
            .width('100%')
            .padding(12)
            .margin({ top: 8 })
            .borderRadius(12)
            .backgroundColor($r('app.color.danger_soft'))
            .alignItems(HorizontalAlign.Start)
          } else {
            Column({ space: 4 }) {
              Text('SHA256 指纹')
                .fontSize(11.5)
                .fontColor($r('app.color.text_3'))
                .width('100%')
              Text('SHA256:' + AppStore.hostKeyPrompt!.fingerprint)
                .fontSize(13.5)
                .fontFamily('monospace')
                .fontColor($r('app.color.text'))
                .width('100%')
            }
            .width('100%')
            .padding(12)
            .margin({ top: 14 })
            .borderRadius(12)
            .backgroundColor($r('app.color.surface_2'))
            .alignItems(HorizontalAlign.Start)
          }

          Row({ space: 10 }) {
            Text('取消')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(48)
              .borderRadius(24)
              .backgroundColor($r('app.color.surface_2'))
              .onClick(() => { AppStore.closeHostKeyPrompt(); })
            Text(AppStore.hostKeyPrompt!.mismatch ? '替换信任并继续' : '信任并继续')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppStore.hostKeyPrompt!.mismatch ? $r('app.color.danger') : 'white')
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(48)
              .borderRadius(24)
              .backgroundColor(AppStore.hostKeyPrompt!.mismatch ? $r('app.color.danger_soft') : $r('app.color.accent_solid'))
              .opacity(this.busy ? 0.6 : 1)
              .onClick(() => { this.confirm(); })
          }
          .width('100%')
          .margin({ top: 18 })
        }
        .width('88%')
        .constraintSize({ maxWidth: 420 })
        .padding({ left: 20, right: 20, top: 22, bottom: 20 })
        .backgroundColor($r('app.color.surface'))
        .borderRadius(24)
        .border({ width: 1, color: $r('app.color.line') })
        .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
        .onClick(() => {})
      }
    }
    .width('100%')
    .height('100%')
  }
}
