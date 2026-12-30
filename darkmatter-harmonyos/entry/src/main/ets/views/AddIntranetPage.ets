import { IntranetAddResult, isValidRemoteHost } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { HintText, InputRow, TopBar, WideFooter, WideHead } from '../components/Common';

@Component
export struct AddIntranetPage {
  @StorageLink('appVersion') version: number = 0;
  @State host: string = '';
  @State port: string = '';
  @State name: string = '';
  @State hostErr: string = '';
  @State portErr: string = '';
  @State err: string = '';
  @State busy: boolean = false;
  private alive: boolean = false;

  aboutToAppear(): void {
    this.alive = true;
  }

  aboutToDisappear(): void {
    this.alive = false;
  }

  private focusId(id: string): void {
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus(id);
      } catch (e) {
      }
    }, 60);
  }

  private submit(): void {
    if (this.busy) {
      return;
    }
    const host = this.host.trim();
    const portText = this.port.trim();
    const port = Number(portText);
    const name = this.name.trim();
    this.hostErr = '';
    this.portErr = '';
    this.err = '';
    let first = '';
    if (host.length === 0) {
      this.hostErr = '请填写远程主机 IP';
      first = 'ai_host';
    } else if (!isValidRemoteHost(host)) {
      this.hostErr = '请输入有效的 IP 或域名';
      first = 'ai_host';
    }
    if (portText.length === 0 || !Number.isInteger(port) || port < 1 || port > 65535) {
      this.portErr = '端口需为 1 到 65535 之间的整数';
      if (first === '') {
        first = 'ai_port';
      }
    }
    if (first.length > 0) {
      this.focusId(first);
      return;
    }
    if (AppStore.findIntranet(host, port) !== null) {
      this.hostErr = '该内网地址已存在';
      this.focusId('ai_host');
      return;
    }
    this.busy = true;
    AppStore.addIntranet(host, port, name).then((res: IntranetAddResult) => {
      if (!this.alive) {
        return;
      }
      this.busy = false;
      if (!res.ok) {
        const msg = res.error.length > 0 ? res.error : '无法添加该内网网页';
        if (msg === '请填写远程主机 IP' || msg === '请输入有效的 IP 或域名' || msg === '该内网地址已存在') {
          this.hostErr = msg;
          this.focusId('ai_host');
        } else if (msg === '端口需为 1 到 65535 之间的整数') {
          this.portErr = msg;
          this.focusId('ai_port');
        } else {
          this.err = msg;
        }
        return;
      }
      AppStore.toast('已添加内网网页');
      AppStore.applyIntranetFilter();
      AppStore.resetHome();
      AppStore.openIntranet(res.id);
    }).catch((e: Object) => {
      if (!this.alive) {
        return;
      }
      this.busy = false;
      this.err = '探测失败，请稍后重试';
    });
  }

  @Builder
  formContent() {
    Column() {
      HintText({
        text: '内网模式不经过 SSH 隧道，直接访问该地址；只有探测到网页服务才会创建。',
        topMargin: 2,
        bottomMargin: 12
      })
      Column() {
        InputRow({
          label: '远程主机 IP',
          value: this.host,
          placeholder: 'IP 或域名，例如 192.168.1.10',
          labelWidth: 104,
          inputId: 'ai_host',
          error: this.hostErr,
          onValue: (v: string) => {
            this.host = v;
            if (this.hostErr.length > 0) {
              this.hostErr = '';
            }
            if (this.err.length > 0) {
              this.err = '';
            }
          }
        })
        InputRow({
          label: '端口',
          value: this.port,
          placeholder: '服务端口，例如 8080',
          labelWidth: 104,
          numeric: true,
          topBorder: true,
          inputId: 'ai_port',
          error: this.portErr,
          onValue: (v: string) => {
            this.port = v;
            if (this.portErr.length > 0) {
              this.portErr = '';
            }
            if (this.err.length > 0) {
              this.err = '';
            }
          }
        })
        InputRow({
          label: '服务名',
          value: this.name,
          placeholder: '选填，留空时显示网页标题',
          labelWidth: 104,
          topBorder: true,
          inputId: 'ai_name',
          onValue: (v: string) => {
            this.name = v;
            if (this.err.length > 0) {
              this.err = '';
            }
          }
        })
      }
      .width('100%')
      .backgroundColor($r('app.color.surface'))
      .borderRadius(16)
      .border({ width: 1, color: $r('app.color.line') })
      .clip(true)
      if (this.err.length > 0) {
        Text(this.err)
          .fontSize(12.5)
          .lineHeight(18)
          .fontColor($r('app.color.danger'))
          .width('100%')
          .padding({ left: 4, right: 4 })
          .margin({ top: 10 })
      }
      HintText({
        text: '支持 HTTP 与 HTTPS 网页服务；探测成功后会直接打开该网页。',
        topMargin: 12,
        bottomMargin: 0
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({ title: '添加内网网页', withBack: true, onBack: () => { AppStore.back(); } })
        Scroll() {
          Row() {
            Column() {
              this.formContent()
            }
            .width('100%')
            .constraintSize({ maxWidth: 560 })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Top)
          .padding({ left: 24, right: 24, top: 4, bottom: 30 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        WideFooter() {
          Button(this.busy ? '正在探测…' : '探测并添加', { type: ButtonType.Capsule })
            .constraintSize({ minWidth: 200 })
            .height(46)
            .padding({ left: 24, right: 24, top: 0, bottom: 0 })
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor($r('app.color.accent_solid'))
            .opacity(this.busy ? 0.55 : 1)
            .enabled(!this.busy)
            .onClick(() => { this.submit(); })
        }
      } else {
        TopBar({ title: '添加内网网页', leftIcon: 'back', onLeft: () => { AppStore.back(); } })
        Scroll() {
          Column() {
            this.formContent()
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: 30 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        Row() {
          Button(this.busy ? '正在探测…' : '探测并添加', { type: ButtonType.Capsule })
            .width('100%')
            .height(46)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor($r('app.color.accent_solid'))
            .opacity(this.busy ? 0.55 : 1)
            .enabled(!this.busy)
            .onClick(() => { this.submit(); })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 28 })
        .backgroundColor($r('app.color.surface'))
        .border({ width: { top: 1 }, color: $r('app.color.line') })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
