import { Host, Tunnel, effectiveRemoteHost, isValidRemoteHost } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { TunnelEngine } from '../services/TunnelEngine';
import { Net } from '../services/Net';
import { HintText, IconButton, InputRow, KvRow, SectionTitle, Tag, TopBar, WSwitch, WideFooter, WideHead } from '../components/Common';
import { Theme } from '../services/Theme';
import { parseSshCommand, SshImportResult } from '../services/SshImport';

interface ServiceTemplate {
  label: string;
  port: number;
}

const SERVICE_TEMPLATES: ServiceTemplate[] = [
  { label: 'MySQL', port: 3306 },
  { label: 'PostgreSQL', port: 5432 },
  { label: 'Redis', port: 6379 },
  { label: 'MongoDB', port: 27017 },
  { label: 'Web', port: 8080 }
];

@Component
export struct RulesPage {
  @StorageLink('appVersion') version: number = 0;
  @State rp: string = '';
  @State lp: string = '';
  @State rhost: string = '';
  @State tunnelName: string = '';
  @State lan: boolean = false;
  @State rpErr: string = '';
  @State lpErr: string = '';
  @State rhostErr: string = '';
  @State sshPanelOpen: boolean = false;
  @State sshCmdText: string = '';
  @State sshErr: string = '';
  @State sshNotice: string = '';

  aboutToAppear(): void {
    this.lan = AppStore.settings.defaultLan === true;
  }

  private hbSec(): number {
    const n = AppStore.settings.hbSeconds;
    return n > 0 ? n : 10;
  }

  private accessPort(): string {
    const lp = this.lp.trim();
    if (lp.length > 0) {
      return lp;
    }
    const rp = this.rp.trim();
    return rp.length > 0 ? rp : '';
  }

  private accessHint(): string {
    const host = this.lan ? Net.displayIp() : '127.0.0.1';
    const port = this.accessPort();
    if (port.length === 0) {
      return (this.lan ? '局域网设备可通过 ' : '仅本机可通过 ') + host + ' 访问（端口随远程端口）';
    }
    return (this.lan ? '局域网设备可通过 ' : '仅本机可通过 ') + host + ':' + port + ' 访问';
  }

  private focusField(id: string): void {
    setTimeout(() => {
      try { this.getUIContext().getFocusController().requestFocus(id); } catch (e) {}
    }, 60);
  }

  private host(): Host | null {
    if (this.version < 0) {
      return null;
    }
    return AppStore.host(AppStore.currentHostId);
  }

  private authName(h: Host): string {
    return h.auth === 'key' ? '密钥' : '密码';
  }

  private authText(h: Host): string {
    let text = this.authName(h);
    if (h.auth === 'key') {
      const k = AppStore.key(h.keyId);
      if (k !== null) {
        text += ' · RSA ' + k.bits + ' · ' + k.name;
      }
    }
    return text;
  }

  private openTunnel(t: Tunnel): void {
    if (t.status === 'up' && t.probe === 'done' && t.web !== null) {
      AppStore.openWebTab(t.id);
    } else {
      AppStore.selectTunnel(t.id);
      AppStore.go('detail');
    }
  }

  private validRemoteHost(v: string): boolean {
    return isValidRemoteHost(v);
  }

  private applyTemplate(port: number): void {
    this.rp = port.toString();
    this.lp = port.toString();
    this.rhost = '';
    this.rpErr = '';
    this.lpErr = '';
    this.rhostErr = '';
  }

  private openSshPanel(): void {
    this.sshPanelOpen = true;
    this.sshErr = '';
    this.sshNotice = '';
  }

  private closeSshPanel(): void {
    this.sshPanelOpen = false;
    this.sshErr = '';
    this.sshNotice = '';
  }

  private importSshCommand(): void {
    const h = this.host();
    this.sshErr = '';
    this.sshNotice = '';
    const parsed: SshImportResult = parseSshCommand(this.sshCmdText);
    if (!parsed.ok) {
      this.sshErr = parsed.error;
      return;
    }
    if (parsed.rhost.length > 0 && !this.validRemoteHost(parsed.rhost)) {
      this.sshErr = '命令中的远程主机地址不合法，请检查后重试';
      return;
    }
    const notices: string[] = [];
    for (let i = 0; i < parsed.notices.length; i++) {
      notices.push(parsed.notices[i]);
    }
    if (h !== null && parsed.targetHost.length > 0) {
      let differs = false;
      if (parsed.targetHost.toLowerCase() !== h.addr.toLowerCase()) {
        differs = true;
      }
      if (parsed.targetUser.length > 0 && parsed.targetUser !== h.user) {
        differs = true;
      }
      if (parsed.targetPort > 0 && parsed.targetPort !== h.port) {
        differs = true;
      }
      if (differs) {
        let target: string = parsed.targetHost;
        if (parsed.targetUser.length > 0) {
          target = parsed.targetUser + '@' + target;
        }
        if (parsed.targetPort > 0) {
          target = target + ':' + parsed.targetPort;
        }
        notices.push('命令中的主机 ' + target + ' 与当前主机不同，仅已填入端口映射');
      }
    }
    this.rp = parsed.rport.toString();
    this.lp = parsed.lport.toString();
    this.rhost = parsed.rhost;
    this.lan = parsed.lan;
    this.rpErr = '';
    this.lpErr = '';
    this.rhostErr = '';
    this.sshPanelOpen = false;
    this.sshErr = '';
    this.sshNotice = notices.length > 0 ? notices.join('；') : '';
    AppStore.toast('已从命令导入映射');
  }

  private save(): void {
    const h = this.host();
    if (h === null) { return; }
    const rp = Number(this.rp.trim());
    const rhost = this.rhost.trim();
    this.rpErr = '';
    this.lpErr = '';
    this.rhostErr = '';
    if (rhost.length > 0 && !this.validRemoteHost(rhost)) {
      this.rhostErr = '请输入有效的 IP 或域名，留空则为 127.0.0.1';
      this.focusField('rhost');
      return;
    }
    const remoteHost = effectiveRemoteHost(rhost);
    if (this.rp.trim().length === 0 || !Number.isInteger(rp) || rp < 1 || rp > 65535) {
      this.rpErr = '远程主机端口需在 1 到 65535 之间';
      this.focusField('rp');
      return;
    }
    const lp = this.lp.trim().length === 0 ? rp : Number(this.lp.trim());
    if (!Number.isInteger(lp) || lp < 1 || lp > 65535) {
      this.lpErr = '本地主机端口需在 1 到 65535 之间';
      this.focusField('lp');
      return;
    }
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.lp === lp) {
        this.lpErr = '本地端口 ' + lp + ' 已被占用';
        this.focusField('lp');
        return;
      }
      if (t.hostId === h.id && t.rp === rp && effectiveRemoteHost(t.rhost) === remoteHost) {
        this.rpErr = '远程端口 ' + rp + ' 已有映射';
        this.focusField('rp');
        return;
      }
    }
    const t = AppStore.addTunnel(h.id, rp, lp, this.lan, rhost, this.tunnelName.trim());
    AppStore.resetHome();
    AppStore.toast('隧道已开启，正在探测服务');
    TunnelEngine.startTunnel(t.id).then((ok: boolean) => {
    }).catch((e: Object) => {
      const err = e as Error;
      AppStore.toast(err.message ? err.message : '隧道启动失败');
    });
  }

  @Builder
  MapDiagram(pad: number) {
    Row({ space: 8 }) {
      Column() {
        Text('本机').fontSize(12).fontColor($r('app.color.text_3'))
        Text(':' + (this.lp.trim().length > 0 ? this.lp.trim() : (this.rp.trim().length > 0 ? this.rp.trim() : '端口')))
          .fontSize(19)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .fontFamily('monospace')
          .margin({ top: 2, bottom: 2 })
          .maxLines(1)
        Text(this.lan ? '0.0.0.0' : '127.0.0.1')
          .fontSize(12)
          .fontColor($r('app.color.text_3'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Stack() {
        Row().width('100%').height(1).backgroundColor($r('app.color.line_2'))
        Text('SSH 隧道')
          .fontSize(11)
          .fontColor($r('app.color.text_3'))
          .padding({ left: 8, right: 8, top: 0, bottom: 0 })
          .height(20)
          .backgroundColor($r('app.color.surface'))
      }
      .width(64)
      .height(28)
      Column() {
        Text('远程主机').fontSize(12).fontColor($r('app.color.text_3'))
        Text(':' + (this.rp.trim().length > 0 ? this.rp.trim() : '端口'))
          .fontSize(19)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .fontFamily('monospace')
          .margin({ top: 2, bottom: 2 })
          .maxLines(1)
        Text(effectiveRemoteHost(this.rhost)).fontSize(12).fontColor($r('app.color.text_3'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding(pad)
    .alignItems(VerticalAlign.Center)
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .margin({ bottom: 16 })
  }

  @Builder
  ExistingMappings() {
    Column() {
      if (AppStore.tunnelsForHost(AppStore.currentHostId).length === 0) {
        Text('这台主机还没有映射')
          .fontSize(15)
          .fontColor($r('app.color.text_3'))
          .width('100%')
          .constraintSize({ minHeight: 56 })
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      } else {
        ForEach(AppStore.tunnelsForHost(AppStore.currentHostId), (t: Tunnel, i: number) => {
          Row({ space: 8 }) {
            Column() {
              Text('远程 :' + t.rp + ' → 本地 :' + t.lp)
                .fontSize(14)
                .fontColor($r('app.color.text'))
                .fontFamily('monospace')
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (effectiveRemoteHost(t.rhost) !== '127.0.0.1') {
                Text('远程主机 ' + effectiveRemoteHost(t.rhost))
                  .fontSize(11.5)
                  .fontColor($r('app.color.text_3'))
                  .fontFamily('monospace')
                  .width('100%')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 2 })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            if (t.web !== null) {
              Tag({ text: '网页', kind: 'web', icon: 'globe' })
            } else {
              Tag({ text: 'TCP', kind: 'neutral' })
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 56 })
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)
          .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
          .onClick(() => { this.openTunnel(t); })
        }, (t: Tunnel) => t.id + '_' + this.version)
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })
  }

  @Builder
  ServiceTemplates() {
    Column() {
      Text('常见服务模板')
        .fontSize(12.5)
        .fontColor($r('app.color.text_3'))
        .width('100%')
        .margin({ bottom: 8 })
      Scroll() {
        Row({ space: 8 }) {
          ForEach(SERVICE_TEMPLATES, (tpl: ServiceTemplate) => {
            Row({ space: 6 }) {
              Text(tpl.label)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text'))
                .maxLines(1)
              Text(tpl.port.toString())
                .fontSize(12)
                .fontColor($r('app.color.text_3'))
                .fontFamily('monospace')
                .maxLines(1)
            }
            .height(34)
            .padding({ left: 12, right: 12, top: 0, bottom: 0 })
            .borderRadius(17)
            .backgroundColor($r('app.color.surface_2'))
            .border({ width: 1, color: $r('app.color.line') })
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.applyTemplate(tpl.port); })
          }, (tpl: ServiceTemplate) => tpl.label + '_' + tpl.port)
        }
        .padding({ top: 0, bottom: 0 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .align(Alignment.Start)
      Row({ space: 8 }) {
        Row()
          .width(1)
          .height(13)
          .backgroundColor($r('app.color.line_2'))
        Text('22 SSH · 80/443 网页 · 3306 MySQL · 5432 PostgreSQL · 6379 Redis · 27017 MongoDB · 8080 常用网页或代理。')
          .fontSize(11.5)
          .lineHeight(17)
          .fontColor($r('app.color.text_3'))
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .margin({ top: 10 })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  @Builder
  NewMapForm() {
    Column() {
      this.ServiceTemplates()
      InputRow({ label: '隧道名', value: this.tunnelName, placeholder: '选填，给这条隧道起个好记的名字', labelWidth: 104, inputId: 'tname', error: '', onValue: (v: string) => { this.tunnelName = v; } })
      InputRow({ label: '远程主机 IP', value: this.rhost, placeholder: '留空为 127.0.0.1', labelWidth: 104, topBorder: true, inputId: 'rhost', error: this.rhostErr, onValue: (v: string) => { this.rhost = v; this.rhostErr = ''; } })
      InputRow({ label: '远程主机端口', value: this.rp, placeholder: '远程服务监听的端口', labelWidth: 104, numeric: true, topBorder: true, inputId: 'rp', error: this.rpErr, onValue: (v: string) => { this.rp = v; this.rpErr = ''; } })
      InputRow({ label: '本地主机端口', value: this.lp, placeholder: '留空则与远程一致', labelWidth: 104, numeric: true, topBorder: true, inputId: 'lp', error: this.lpErr, onValue: (v: string) => { this.lp = v; this.lpErr = ''; } })
      Column({ space: 6 }) {
        Row() {
          Button('粘贴 ssh -L 命令', { type: ButtonType.Capsule })
            .height(34)
            .fontSize(13)
            .fontColor($r('app.color.accent'))
            .backgroundColor($r('app.color.accent_soft'))
            .padding({ left: 14, right: 14, top: 0, bottom: 0 })
            .onClick(() => { this.openSshPanel(); })
        }
        .width('100%')
        if (this.sshNotice.length > 0) {
          Text(this.sshNotice)
            .fontSize(12)
            .lineHeight(18)
            .fontColor($r('app.color.warn'))
            .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      Column() {
        Row() {
          Text('允许局域网访问')
            .fontSize(14)
            .fontColor($r('app.color.text_2'))
            .layoutWeight(1)
            .maxLines(1)
          WSwitch({ checked: this.lan, label: '局域网访问', onToggle: (v: boolean) => { this.lan = v; } })
        }
        .width('100%')
        .constraintSize({ minHeight: 44 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => { this.lan = !this.lan; })
        Text(this.accessHint())
          .fontSize(12)
          .lineHeight(18)
          .fontColor($r('app.color.text_3'))
          .margin({ top: 4 })
          .width('100%')
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 6, bottom: 10 })
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      Text('仅支持本地转发（-L）：本机端口 → SSH 隧道 → 远程主机端口。')
        .fontSize(12)
        .lineHeight(18)
        .fontColor($r('app.color.text_3'))
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 10 })
        .border({ width: { top: 1 }, color: $r('app.color.line') })
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 12 })
  }

  @Builder
  ConnInfo() {
    Column() {
      if (this.host() !== null) {
        KvRow({ label: '主机', value: this.host()!.addr, suffix: ':' + this.host()!.port, mono: false, labelWidth: 44 })
        KvRow({ label: '用户', value: this.host()!.user, mono: false, topBorder: true, labelWidth: 44 })
        KvRow({ label: '认证', value: this.authText(this.host()!), mono: false, topBorder: true, labelWidth: 44 })
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .margin({ bottom: 16 })
  }

  @Builder
  WideTrailing() {
    Row({ space: 10 }) {
      Row({ space: 6 }) {
        Row().width(7).height(7).borderRadius(4).backgroundColor(this.host() !== null && this.host()!.up ? Theme.color('ok_dot') : Theme.color('text_3')).accessibilityLevel('no')
        Text(this.host() !== null && this.host()!.up ? '已连接' : '未连接').fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.host() !== null && this.host()!.up ? $r('app.color.ok') : $r('app.color.text_3'))
      }
      .alignItems(VerticalAlign.Center)
      Row({ space: 0 }) {
        Text(this.host() !== null ? this.host()!.user + '@' + this.host()!.addr : '')
          .fontSize(12.5)
          .fontColor($r('app.color.text_3'))
          .fontFamily('monospace')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
        Text(this.host() !== null ? ':' + this.host()!.port : '')
          .fontSize(12.5)
          .fontColor($r('app.color.text_3'))
          .fontFamily('monospace')
          .maxLines(1)
          .flexShrink(0)
      }
      .alignItems(VerticalAlign.Center)
      .constraintSize({ maxWidth: 320 })
      IconButton({ icon: 'more', label: '更多', onTap: () => { AppStore.openSheet('hmore'); } })
    }
    .alignItems(VerticalAlign.Center)
  }

  private hintText(): string {
    if (this.version < 0) { return ''; }
    const n = this.hbSec();
    return AppStore.wide
      ? '保存后立即开启隧道，并每 ' + n + ' 秒发送一次心跳；首次心跳会探测该端口是否为网页服务。'
      : '保存后立即开启隧道、发送第一次心跳探测该端口是否为网页服务，之后每 ' + n + ' 秒一次心跳。';
  }

  @Builder
  SshImportPanel() {
    Stack() {
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick(() => { this.closeSshPanel(); })
      Column({ space: 12 }) {
        Row() {
          Text('粘贴 ssh -L 命令')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text'))
            .layoutWeight(1)
          IconButton({ icon: 'close', label: '关闭', onTap: () => { this.closeSshPanel(); } })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Text('支持 ssh -L [bind:]lport:rhost:rport user@host，例如：ssh -N -L 3306:127.0.0.1:3306 user@host')
          .fontSize(12.5)
          .lineHeight(18)
          .fontColor($r('app.color.text_3'))
          .width('100%')
        TextArea({ text: this.sshCmdText, placeholder: 'ssh -L 3306:127.0.0.1:3306 user@host' })
          .fontSize(12.5)
          .fontFamily('monospace')
          .lineHeight(18.6)
          .fontColor($r('app.color.text'))
          .placeholderColor($r('app.color.text_3'))
          .backgroundColor($r('app.color.surface_2'))
          .borderRadius(12)
          .padding(12)
          .width('100%')
          .height(116)
          .onChange((v: string) => { this.sshCmdText = v; this.sshErr = ''; })
        if (this.sshErr.length > 0) {
          Text(this.sshErr)
            .fontSize(12.5)
            .lineHeight(18)
            .fontColor($r('app.color.danger'))
            .width('100%')
        }
        if (this.sshNotice.length > 0) {
          Text(this.sshNotice)
            .fontSize(12.5)
            .lineHeight(18)
            .fontColor($r('app.color.warn'))
            .width('100%')
        }
        Row({ space: 10 }) {
          Button('取消', { type: ButtonType.Capsule })
            .height(42)
            .layoutWeight(1)
            .fontSize(15)
            .fontColor($r('app.color.text'))
            .backgroundColor($r('app.color.surface_2'))
            .onClick(() => { this.closeSshPanel(); })
          Button('解析并填入', { type: ButtonType.Capsule })
            .height(42)
            .layoutWeight(1)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor($r('app.color.accent_solid'))
            .onClick(() => { this.importSshCommand(); })
        }
        .width('100%')
      }
      .width(AppStore.wide ? 480 : '90%')
      .padding(16)
      .backgroundColor($r('app.color.surface'))
      .borderRadius(18)
      .border({ width: 1, color: $r('app.color.line') })
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        if (this.version >= 0 && AppStore.wide) {
        WideHead({
          title: this.host() !== null ? this.host()!.name : '新建映射',
          withBack: true,
          onBack: () => { AppStore.back(); }
        }) {
          this.WideTrailing()
        }
        Scroll() {
          Row({ space: 16 }) {
            Column() {
              SectionTitle({ text: '已有映射', topMargin: 2 })
              this.ExistingMappings()
              SectionTitle({ text: '新建映射', topMargin: 20 })
              this.NewMapForm()
              HintText({ text: this.hintText(), topMargin: 4 })
            }
            .layoutWeight(107)
            .alignItems(HorizontalAlign.Start)

            Column() {
              SectionTitle({ text: '映射示意', topMargin: 2 })
              this.MapDiagram(16)
              SectionTitle({ text: '连接信息', topMargin: 20 })
              this.ConnInfo()
            }
            .layoutWeight(93)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ left: 16, right: 16, top: 4, bottom: 24 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        WideFooter({ wideInner: true }) {
          Button('保存并开启隧道', { type: ButtonType.Capsule })
            .constraintSize({ minWidth: 200 })
            .height(46)
            .padding({ left: 24, right: 24, top: 0, bottom: 0 })
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor($r('app.color.accent_solid'))
            .onClick(() => { this.save(); })
        }
      } else {
        TopBar({ title: this.host() !== null ? this.host()!.name : '新建映射', leftIcon: 'back', onLeft: () => { AppStore.back(); } }) {
          IconButton({ icon: 'more', label: '更多', onTap: () => { AppStore.openSheet('hmore'); } })
        }
        Scroll() {
          Column() {
            if (this.host() !== null) {
              Column() {
                Row({ space: 8 }) {
                  Row({ space: 6 }) {
                    Row().width(7).height(7).borderRadius(4).backgroundColor(this.host()!.up ? Theme.color('ok_dot') : Theme.color('text_3')).accessibilityLevel('no')
                    Text(this.host()!.up ? '已连接' : '未连接').fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.host()!.up ? $r('app.color.ok') : $r('app.color.text_3'))
                  }
                  .alignItems(VerticalAlign.Center)
                  Text(this.authName(this.host()!) + '登录')
                    .fontSize(13)
                    .fontColor($r('app.color.text_2'))
                    .maxLines(1)
                  Blank()
                  Text(':' + this.host()!.port)
                    .fontSize(12)
                    .fontColor($r('app.color.text_3'))
                    .fontFamily('monospace')
                    .maxLines(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Text(this.host()!.user + '@' + this.host()!.addr)
                  .fontSize(12.5)
                  .fontColor($r('app.color.text_2'))
                  .fontFamily('monospace')
                  .width('100%')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 4 })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .borderRadius(12)
              .backgroundColor($r('app.color.surface'))
              .border({ width: 1, color: $r('app.color.line') })
              .margin({ bottom: 16 })
            }

            SectionTitle({ text: '已有映射', topMargin: 4 })
            this.ExistingMappings()
            SectionTitle({ text: '新建映射', topMargin: 20 })
            this.NewMapForm()

            this.MapDiagram(16)
            HintText({ text: this.hintText() })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: 30 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.Top)

        Row() {
          Column() {
            Button('保存并开启隧道', { type: ButtonType.Capsule })
              .width('100%')
              .height(46)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor($r('app.color.accent_solid'))
              .onClick(() => { this.save(); })
          }
          .width('100%')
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
      if (this.sshPanelOpen) {
        this.SshImportPanel()
      }
    }
    .width('100%')
    .height('100%')
  }
}
