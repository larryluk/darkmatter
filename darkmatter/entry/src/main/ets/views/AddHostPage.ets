import { KeyInfo, Host } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { Icon } from '../components/Icon';
import { HintText, IconButton, InputRow, Seg, TopBar, WideFooter, WideHead } from '../components/Common';
import { Theme } from '../services/Theme';
import { TunnelEngine } from '../services/TunnelEngine';

@Component
export struct AddHostPage {
  @StorageLink('appVersion') version: number = 0;
  @State name: string = '';
  @State addr: string = '';
  @State port: string = '22';
  @State user: string = '';
  @State authIdx: number = 0;
  @State password: string = '';
  @State showPw: boolean = false;
  @State editing: boolean = false;
  @State editId: string = '';
  @State nameErr: string = '';
  @State addrErr: string = '';
  @State portErr: string = '';
  @State userErr: string = '';
  @State pwErr: string = '';
  @State keyErr: string = '';

  aboutToAppear(): void {
    if (AppStore.editingHostId.length > 0) {
      const host = AppStore.host(AppStore.editingHostId);
      if (host !== null) {
        this.editing = true;
        this.editId = host.id;
        this.fill(host);
        return;
      }
      AppStore.editingHostId = '';
    }
    const pending = AppStore.pendingHost;
    if (pending !== null) {
      this.fill(pending);
    }
  }

  private fill(h: Host): void {
    this.name = h.name;
    this.addr = h.addr;
    this.port = '' + h.port;
    this.user = h.user;
    this.authIdx = h.auth === 'key' ? 1 : 0;
    this.password = h.password;
    if (h.keyId.length > 0) {
      AppStore.formKeyId = h.keyId;
    }
  }

  private selectedKey(): KeyInfo | null {
    if (this.version < 0) {
      return null;
    }
    return AppStore.key(AppStore.formKeyId);
  }

  private submitHint(): string {
    if (this.editing) {
      return '保存后返回上一页；如主机已连接，将断开并需要重新连接。';
    }
    return '保存后可在侧边栏主机的更多菜单中新建隧道。';
  }

  private focusId(id: string): void {
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus(id);
      } catch (e) {
      }
    }, 60);
  }

  private clearErrors(): void {
    this.nameErr = '';
    this.addrErr = '';
    this.portErr = '';
    this.userErr = '';
    this.pwErr = '';
    this.keyErr = '';
  }

  private doConnect(): void {
    const name = this.name.trim();
    const addr = this.addr.trim();
    const user = this.user.trim();
    const port = Number(this.port.trim());
    const auth = this.authIdx === 1 ? 'key' : 'password';
    this.clearErrors();
    let first = '';
    if (name.length === 0) { this.nameErr = '请填写名称'; first = 'ah_name'; }
    if (addr.length === 0) { this.addrErr = '请填写主机地址'; if (first === '') { first = 'ah_addr'; } }
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
      this.portErr = '端口需为 1 到 65535 之间的整数';
      if (first === '') { first = 'ah_port'; }
    }
    if (user.length === 0) { this.userErr = '请填写用户名'; if (first === '') { first = 'ah_user'; } }
    if (auth === 'password' && this.password.length === 0) {
      this.pwErr = '请填写密码';
      if (first === '') { first = 'ah_pw'; }
    }
    if (auth === 'key' && this.selectedKey() === null) {
      this.keyErr = '请选择一把密钥';
    }
    if (first.length > 0) {
      this.focusId(first);
      return;
    }
    if (first.length === 0 && this.keyErr.length > 0) {
      return;
    }
    if (this.editing) {
      const host = AppStore.host(this.editId);
      AppStore.editingHostId = '';
      if (host === null) {
        AppStore.back();
        return;
      }
      const wasUp = host.up;
      host.name = name;
      host.addr = addr;
      host.port = port;
      host.user = user;
      host.auth = auth;
      host.password = auth === 'password' ? this.password : '';
      host.keyId = auth === 'key' ? AppStore.formKeyId : '';
      AppStore.updateHost(host);
      if (wasUp) {
        TunnelEngine.disconnectHost(host.id);
      }
      AppStore.toast('主机已保存');
      AppStore.back();
      return;
    }
    for (let i = 0; i < AppStore.hosts.length; i++) {
      const h = AppStore.hosts[i];
      if (h.addr === addr && h.port === port && h.user === user) {
        AppStore.editingHostId = '';
        AppStore.pendingHost = null;
        AppStore.selectHost(h.id);
        AppStore.toast('已存在相同主机');
        AppStore.resetHome();
        return;
      }
    }
    AppStore.editingHostId = '';
    AppStore.pendingHost = null;
    const host = AppStore.addHost(name, addr, port, user, auth,
      auth === 'password' ? this.password : '', auth === 'key' ? AppStore.formKeyId : '');
    AppStore.selectHost(host.id);
    AppStore.toast('主机已保存');
    AppStore.resetHome();
  }


  @Builder
  formContent() {
    Column() {
          Column() {
            InputRow({
              label: '名称', value: this.name, placeholder: '备注名，例如 prod-server',
              inputId: 'ah_name', error: this.nameErr,
              onValue: (v: string) => { this.name = v; if (this.nameErr.length > 0) { this.nameErr = ''; } }
            })
            InputRow({
              label: '地址', value: this.addr, placeholder: 'IP 或域名', topBorder: true,
              inputId: 'ah_addr', error: this.addrErr,
              onValue: (v: string) => { this.addr = v; if (this.addrErr.length > 0) { this.addrErr = ''; } }
            })
            InputRow({
              label: '端口', value: this.port, placeholder: '22', numeric: true, topBorder: true,
              inputId: 'ah_port', error: this.portErr,
              onValue: (v: string) => { this.port = v; if (this.portErr.length > 0) { this.portErr = ''; } }
            })
            InputRow({
              label: '用户名', value: this.user, placeholder: '登录用户', topBorder: true,
              inputId: 'ah_user', error: this.userErr,
              onValue: (v: string) => { this.user = v; if (this.userErr.length > 0) { this.userErr = ''; } }
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)

          Text('认证方式')
            .width('100%')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_2'))
            .padding({ left: 4, right: 4 })
            .margin({ top: 20, bottom: 8 })

          Column() {
            Row() {
              Seg({
                options: ['密码', '密钥'],
                selected: this.authIdx,
                onSelect: (idx: number) => {
                  this.authIdx = idx;
                  this.pwErr = '';
                  this.keyErr = '';
                }
              })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 4 })

            if (this.authIdx === 0) {
              Row() {
                Text('密码')
                  .fontSize(14)
                  .fontColor($r('app.color.text_2'))
                  .width(76)
                  .flexShrink(0)
                  .maxLines(1)
                TextInput({ text: this.password, placeholder: '登录密码' })
                  .id('ah_pw')
                  .type(InputType.Password)
                  .showPassword(this.showPw)
                  .showPasswordIcon(false)
                  .fontSize(15)
                  .fontColor($r('app.color.text'))
                  .placeholderColor($r('app.color.text_3'))
                  .placeholderFont({ size: 15 })
                  .backgroundColor(Color.Transparent)
                  .padding(0)
                  .layoutWeight(1)
                  .height(44)
                  .onChange((v: string) => { this.password = v; if (this.pwErr.length > 0) { this.pwErr = ''; } })
                IconButton({
                  icon: this.showPw ? 'eyeoff' : 'eye', iconSize: 20, iconColor: 'text_2', boxSize: 36, boxRadius: 10,
                  label: this.showPw ? '隐藏密码' : '显示密码',
                  onTap: () => { this.showPw = !this.showPw; }
                })
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .alignItems(VerticalAlign.Center)
              .padding({ left: 16, right: 8, top: 4, bottom: 4 })
              .border({ width: { top: 1 }, color: $r('app.color.line') })
              if (this.pwErr.length > 0) {
                Text(this.pwErr)
                  .width('100%')
                  .fontSize(12.5)
                  .fontColor($r('app.color.danger'))
                  .padding({ left: 92, right: 16, bottom: 8 })
              }
            } else {
              Row() {
                Text('密钥')
                  .fontSize(14)
                  .fontColor($r('app.color.text_2'))
                  .width(76)
                  .flexShrink(0)
                  .maxLines(1)
                Column() {
                  Text(this.selectedKey() !== null ? this.selectedKey()!.name : '未选择密钥')
                    .fontSize(15)
                    .fontColor($r('app.color.text'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(this.selectedKey() !== null ? 'RSA ' + this.selectedKey()!.bits + ' · ' + this.selectedKey()!.origin : '点此选择')
                    .fontSize(12)
                    .fontColor($r('app.color.text_3'))
                    .margin({ top: 1 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Icon({ name: 'chevr', px: 18, color: 'text_3' })
                  .accessibilityLevel('no')
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .alignItems(VerticalAlign.Center)
              .padding({ left: 16, right: 16, top: 6, bottom: 6 })
              .border({ width: { top: 1 }, color: $r('app.color.line') })
              .onClick(() => { AppStore.openSheet('keys'); })

              Row({ space: 10 }) {
                Icon({ name: 'plus', px: 20, color: 'text_2' })
                  .accessibilityLevel('no')
                Text('创建 RSA 密钥对').fontSize(15).fontColor($r('app.color.text'))
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .padding({ left: 16, right: 16, top: 0, bottom: 0 })
              .alignItems(VerticalAlign.Center)
              .border({ width: { top: 1 }, color: $r('app.color.line') })
              .onClick(() => { AppStore.openSheet('newkey'); })

              Row({ space: 10 }) {
                Icon({ name: 'up', px: 20, color: 'text_2' })
                  .accessibilityLevel('no')
                Text('导入已有私钥').fontSize(15).fontColor($r('app.color.text'))
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .padding({ left: 16, right: 16, top: 0, bottom: 0 })
              .alignItems(VerticalAlign.Center)
              .border({ width: { top: 1 }, color: $r('app.color.line') })
              .onClick(() => { AppStore.openSheet('import'); })
              if (this.keyErr.length > 0) {
                Text(this.keyErr)
                  .width('100%')
                  .fontSize(12.5)
                  .fontColor($r('app.color.danger'))
                  .padding({ left: 92, right: 16, bottom: 8 })
              }
            }
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)

          HintText({
            text: this.authIdx === 0
              ? '密码加密保存在系统凭据库内，连接时用于 SSH 登录。'
              : '密钥登录需要先把公钥添加到远程主机的 ~/.ssh/authorized_keys。',
            topMargin: 12, bottomMargin: 12
          })
          HintText({
            text: this.submitHint(),
            topMargin: 0, bottomMargin: 0
          })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({ title: this.editing ? '编辑主机' : '添加主机', withBack: true, onBack: () => { AppStore.back(); } })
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
          Button('保存', { type: ButtonType.Capsule })
            .constraintSize({ minWidth: 200 })
            .height(46)
            .padding({ left: 24, right: 24, top: 0, bottom: 0 })
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor($r('app.color.accent_solid'))
            .onClick(() => { this.doConnect(); })
        }
      } else {
        TopBar({ title: this.editing ? '编辑主机' : '添加主机', leftIcon: 'back', onLeft: () => { AppStore.back(); } })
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
          Button('保存', { type: ButtonType.Capsule })
            .width('100%')
            .height(46)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor($r('app.color.accent_solid'))
            .onClick(() => { this.doConnect(); })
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
