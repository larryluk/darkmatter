import { KeyInfo, Tunnel, Host, IntranetService, IntranetSyncMatch, PickedPem, effectiveRemoteHost } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { intranetSyncSummary, intranetSyncResultEmptyText, intranetSyncMatchSubtitle } from '../store/IntranetSyncLogic';
import { KeyService } from '../services/KeyService';
import { TunnelEngine } from '../services/TunnelEngine';
import { Net } from '../services/Net';
import { Icon } from '../components/Icon';
import { RadioDot, Seg, Tag, WebThumb } from '../components/Common';
import { Theme } from '../services/Theme';

@Component
export struct SheetLayer {
  @StorageLink('appVersion') version: number = 0;
  @State nkName: string = '';
  @State nkBitsIdx: number = 2;
  @State nkErr: string = '';
  @State nkBusy: boolean = false;
  @State impName: string = '';
  @State impPem: string = '';
  @State impErr: string = '';
  @State impBusy: boolean = false;
  @State impPicking: boolean = false;
  private bitsList: number[] = [2048, 3072, 4096];

  private tunnel(): Tunnel | null {
    if (this.version < 0) {
      return null;
    }
    return AppStore.tunnel(AppStore.currentTunnelId);
  }

  private sheetHost(): Host | null {
    if (this.version < 0) {
      return null;
    }
    return AppStore.host(AppStore.currentHostId);
  }

  private currentIntranet(): IntranetService | null {
    if (this.version < 0 || AppStore.currentIntranetId.length === 0) {
      return null;
    }
    return AppStore.intranetById(AppStore.currentIntranetId);
  }

  private activeIntranet(): IntranetService | null {
    if (this.version < 0) {
      return null;
    }
    const tabId = AppStore.webActiveTab;
    if (AppStore.isIntranetTab(tabId)) {
      return AppStore.intranetById(AppStore.intranetIdOfTab(tabId));
    }
    return null;
  }

  private webUrl(): string {
    const s = this.activeIntranet();
    if (s !== null) {
      return s.scheme + '://' + s.host + ':' + s.port + '/';
    }
    const t = this.tunnel();
    if (t === null) {
      return '';
    }
    const scheme = t.web !== null ? t.web.scheme : 'http';
    return scheme + '://127.0.0.1:' + t.lp + '/';
  }

  private doCreateKey(): void {
    if (this.nkBusy) {
      return;
    }
    const name = this.nkName.trim();
    if (!name) {
      this.nkErr = '请填写密钥名称';
      return;
    }
    this.nkErr = '';
    this.nkBusy = true;
    KeyService.createKey(name, this.bitsList[this.nkBitsIdx]).then((k: KeyInfo) => {
      this.nkBusy = false;
      AppStore.closeSheet();
      AppStore.selectKey(k.id);
      AppStore.go('pubkey');
      AppStore.toast('密钥对已创建');
    }).catch((e: Object) => {
      this.nkBusy = false;
      const err = e as Error;
      this.nkErr = err.message ? err.message : '密钥创建失败';
    });
  }

  private doPickPem(): void {
    if (this.impBusy) {
      return;
    }
    this.impErr = '';
    this.impBusy = true;
    this.impPicking = true;
    KeyService.pickPem().then((picked: PickedPem | null) => {
      this.impBusy = false;
      this.impPicking = false;
      if (picked === null) {
        return;
      }
      this.impName = picked.name;
      this.impPem = picked.pem;
      AppStore.toast('已读取私钥文件');
    }).catch((e: Object) => {
      this.impBusy = false;
      this.impPicking = false;
      const err = e as Error;
      this.impErr = err.message ? err.message : '无法读取选中的文件，请重试';
    });
  }

  private doImport(): void {
    if (this.impBusy) {
      return;
    }
    const name = this.impName.trim();
    if (!name) {
      this.impErr = '请填写密钥名称';
      return;
    }
    if (!this.impPem.trim()) {
      this.impErr = '请粘贴私钥内容';
      return;
    }
    this.impErr = '';
    this.impBusy = true;
    KeyService.importKey(name, this.impPem).then((k: KeyInfo) => {
      this.impBusy = false;
      this.impPem = '';
      this.impName = '';
      AppStore.closeSheet();
      AppStore.selectKey(k.id);
      AppStore.toast('已导入密钥 ' + k.name);
    }).catch((e: Object) => {
      this.impBusy = false;
      const err = e as Error;
      this.impErr = err.message ? err.message : '私钥导入失败';
    });
  }

  private toggleTunnel(t: Tunnel): void {
    if (t.status === 'up') {
      TunnelEngine.stopTunnel(t.id);
      AppStore.closeSheet();
      AppStore.toast('隧道已停止');
      return;
    }
    const wasDown = t.status === 'down';
    AppStore.closeSheet();
    TunnelEngine.startTunnel(t.id).then((ok: boolean) => {
      if (ok) {
        AppStore.toast(wasDown ? '已重新连接' : '隧道已启动');
      }
    }).catch((e: Object) => {
      const err = e as Error;
      AppStore.toast(err.message ? err.message : '隧道启动失败');
    });
  }

  private deleteTunnel(t: Tunnel): void {
    TunnelEngine.deleteTunnel(t.id);
    AppStore.closeSheet();
    AppStore.back();
    AppStore.toast('已删除映射');
  }

  private openExt(): void {
    const url = this.webUrl();
    AppStore.closeSheet();
    if (url.length > 0) {
      Net.openExternal(url);
    }
    AppStore.toast('已在系统浏览器中打开');
  }

  private copyLink(): void {
    const url = this.webUrl();
    AppStore.closeSheet();
    if (url.length > 0) {
      KeyService.copyText(url).then((ok: boolean) => {
        AppStore.toast(ok ? '已复制链接' : '复制失败');
      });
    }
  }

  private doDeleteKey(): void {
    const k = AppStore.key(AppStore.currentKeyId);
    AppStore.closeSheet();
    if (k !== null) {
      KeyService.deleteKey(k.id);
    }
    AppStore.back();
    AppStore.toast('已删除密钥');
  }

  private doDeleteHost(): void {
    const hostId = AppStore.currentHostId;
    AppStore.closeSheet();
    if (hostId.length === 0 || AppStore.host(hostId) === null) {
      return;
    }
    TunnelEngine.deleteHost(hostId);
    AppStore.resetHome();
    AppStore.toast('已删除主机');
  }

  private doDeleteIntranet(): void {
    const s = this.currentIntranet();
    AppStore.closeSheet();
    if (s === null) {
      return;
    }
    AppStore.deleteIntranet(s.id);
    AppStore.toast('已删除内网网页');
  }

  private doSaveRename(): void {
    const t = this.tunnel();
    AppStore.closeSheet();
    if (t === null) {
      return;
    }
    AppStore.renameTunnel(t.id, AppStore.renameDraft.trim());
    AppStore.toast('隧道名已保存');
  }

  private doExportKey(): void {
    const k = AppStore.key(AppStore.currentKeyId);
    AppStore.closeSheet();
    if (k === null) {
      return;
    }
    KeyService.exportPrivate(k).then((ok: boolean) => {
      AppStore.toast(ok ? '私钥已导出' : '导出失败或已取消');
    });
  }

  private doClearCreds(): void {
    AppStore.closeSheet();
    AppStore.clearCredentials();
    AppStore.toast('已清除所有凭据');
  }

  private delHostSub(): string {
    const n = AppStore.hostTunnelCount(AppStore.currentHostId);
    return n > 0 ? '将同时删除该主机的所有映射（共 ' + n + ' 条），且无法恢复' : '删除后无法恢复';
  }

  private delTunnelSub(): string {
    const t = this.tunnel();
    if (t === null) {
      return '';
    }
    return '远程 ' + effectiveRemoteHost(t.rhost) + ':' + t.rp + ' → 本地 :' + t.lp + ' 的映射将被删除，且无法恢复';
  }

  // 同步结果面板副标题：仅在同步完成且有匹配主机时显示摘要（与 macOS / Windows 一致）
  private syncResultSub(): string {
    if (AppStore.intranetSyncState !== 'done' || AppStore.intranetSyncMatches.length === 0) {
      return '';
    }
    return intranetSyncSummary(AppStore.intranetSyncMatches.length, AppStore.intranetSyncAdded, AppStore.intranetSyncUpdated);
  }

  // 匹配主机行副标题：「ip · 服务名1、服务名2」；回退展示名 ip:port 改写成「port 端口」（与 macOS / Windows / Android 同规则）
  private syncMatchSub(m: IntranetSyncMatch): string {
    return intranetSyncMatchSubtitle(m.ip, m.services);
  }

  @Builder
  LinkRow(icon: string, label: string, danger: boolean, top: boolean, action: () => void) {
    Row({ space: 10 }) {
      Icon({ name: icon, px: 20, color: danger ? 'danger' : 'text_2' })
        .accessibilityLevel('no')
      Text(label)
        .fontSize(15)
        .fontColor(danger ? Theme.color('danger') : Theme.color('text'))
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 16, right: 16, top: 0, bottom: 0 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { top: top ? 1 : 0 }, color: $r('app.color.line') })
    .onClick(() => { action(); })
  }

  @Builder
  SheetButton(label: () => string, primary: boolean, action: () => void) {
    Row() {
      Button(label(), { type: ButtonType.Capsule })
        .width('100%')
        .height(46)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(primary ? '#FFFFFF' : Theme.color('text'))
        .backgroundColor(primary ? Theme.color('accent_solid') : Theme.color('surface_2'))
    }
    .layoutWeight(1)
    .onClick(() => { action(); })
  }

  @Builder
  SheetDangerButton(label: () => string, action: () => void) {
    Row() {
      Button(label(), { type: ButtonType.Capsule })
        .width('100%')
        .height(46)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.color('danger'))
        .backgroundColor(Theme.color('danger_soft'))
    }
    .layoutWeight(1)
    .onClick(() => { action(); })
  }

  build() {
    Stack({ alignContent: AppStore.wide ? Alignment.Center : Alignment.Bottom }) {
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .onClick(() => { AppStore.closeSheet(); })
      Column() {
        if (!AppStore.wide) {
          Row()
            .width(36)
            .height(4)
            .borderRadius(2)
            .backgroundColor($r('app.color.line_2'))
            .margin({ top: 4, bottom: 14 })
        }

        if (this.version >= 0 && AppStore.sheet === 'keys') {
          Text('选择密钥').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('用私钥登录远程主机').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 12 })
          Column() {
            Scroll() {
              Column() {
                if (this.version >= 0 && AppStore.keys.length === 0) {
                  Row() {
                    Text('还没有密钥，请先创建或导入').fontSize(14).fontColor($r('app.color.text_3'))
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 14, bottom: 14 })
                }
                ForEach(AppStore.keys, (k: KeyInfo, i: number) => {
                  Row({ space: 12 }) {
                    RadioDot({ checked: AppStore.formKeyId === k.id })
                    Column() {
                      Text(k.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                      Text('RSA ' + k.bits + ' · ' + k.origin).fontSize(12).fontColor($r('app.color.text_3')).margin({ top: 1 }).maxLines(1).width('100%')
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 52 })
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .alignItems(VerticalAlign.Center)
                  .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
                  .onClick(() => {
                    AppStore.formKeyId = k.id;
                    AppStore.closeSheet();
                  })
                }, (k: KeyInfo) => k.id + '_' + this.version)
              }
              .width('100%')
            }
            .constraintSize({ maxHeight: 330 })
            .scrollBar(BarState.Off)
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
          .margin({ top: 12 })

          Column() {
            this.LinkRow('plus', '创建 RSA 密钥对', false, false, () => { AppStore.openSheet('newkey'); })
            this.LinkRow('up', '导入已有私钥', false, true, () => { AppStore.openSheet('import'); })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
          .margin({ top: 12 })
        } else if (this.version >= 0 && AppStore.sheet === 'newkey') {
          Text('创建 RSA 密钥对').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('私钥加密保存在系统凭据库，不会离开设备').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 0 })
          Column() {
            Row() {
              Text('名称').fontSize(14).fontColor($r('app.color.text_2')).width(76).flexShrink(0)
              TextInput({ text: this.nkName, placeholder: '例如 id_rsa_harmony' })
                .fontSize(15)
                .fontColor($r('app.color.text'))
                .placeholderColor($r('app.color.text_3'))
                .placeholderFont({ size: 15 })
                .backgroundColor(Color.Transparent)
                .padding(0)
                .layoutWeight(1)
                .height(44)
                .onChange((v: string) => { this.nkName = v; })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .alignItems(VerticalAlign.Center)
            .padding({ left: 16, right: 16, top: 4, bottom: 4 })
            Row({ space: 12 }) {
              Text('长度').fontSize(14).fontColor($r('app.color.text_2')).width(76).flexShrink(0)
              Row() {
                Seg({
                  options: ['2048', '3072', '4096'],
                  selected: this.nkBitsIdx,
                  onSelect: (idx: number) => { this.nkBitsIdx = idx; }
                })
              }
              .layoutWeight(1)
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .alignItems(VerticalAlign.Center)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .border({ width: { top: 1 }, color: $r('app.color.line') })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
          .margin({ top: 12 })
          if (this.nkErr.length > 0) {
            Text(this.nkErr).width('100%').fontSize(12.5).fontColor($r('app.color.danger')).padding({ left: 4, right: 4 }).margin({ top: 10 })
          }
          Row() {
            this.SheetButton(() => this.nkBusy ? '创建中…' : '创建', true, () => { this.doCreateKey(); })
          }
          .width('100%')
          .margin({ top: 16 })
        } else if (this.version >= 0 && AppStore.sheet === 'import') {
          Text('导入私钥').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('粘贴或从文件选择 OpenSSH / PEM 格式的私钥').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 0 })
          Column() {
            Row() {
              Text('名称').fontSize(14).fontColor($r('app.color.text_2')).width(76).flexShrink(0)
              TextInput({ text: this.impName, placeholder: '例如 id_rsa_backup' })
                .fontSize(15)
                .fontColor($r('app.color.text'))
                .placeholderColor($r('app.color.text_3'))
                .placeholderFont({ size: 15 })
                .backgroundColor(Color.Transparent)
                .padding(0)
                .layoutWeight(1)
                .height(44)
                .onChange((v: string) => { this.impName = v; })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .alignItems(VerticalAlign.Center)
            .padding({ left: 16, right: 16, top: 4, bottom: 4 })
            Column({ space: 8 }) {
              Text('私钥内容').fontSize(14).fontColor($r('app.color.text_2')).width('100%')
              TextArea({ text: this.impPem, placeholder: '-----BEGIN OPENSSH PRIVATE KEY-----' })
                .fontSize(12)
                .fontFamily('monospace')
                .lineHeight(18.6)
                .fontColor($r('app.color.text'))
                .placeholderColor($r('app.color.text_3'))
                .placeholderFont({ size: 12 })
                .backgroundColor($r('app.color.surface_2'))
                .borderRadius(12)
                .padding(12)
                .width('100%')
                .height(116)
                .onChange((v: string) => { this.impPem = v; })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 14 })
            .alignItems(HorizontalAlign.Start)
            .border({ width: { top: 1 }, color: $r('app.color.line') })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
          .margin({ top: 12 })
          Column() {
            this.LinkRow('folder', '从文件选择私钥文件', false, false, () => { this.doPickPem(); })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
          .margin({ top: 12 })
          if (this.impErr.length > 0) {
            Text(this.impErr).width('100%').fontSize(12.5).fontColor($r('app.color.danger')).padding({ left: 4, right: 4 }).margin({ top: 10 })
          }
          Row() {
            this.SheetButton(() => this.impBusy ? (this.impPicking ? '正在读取…' : '导入中…') : '导入', true, () => { this.doImport(); })
          }
          .width('100%')
          .margin({ top: 16 })
        } else if (this.version >= 0 && AppStore.sheet === 'tmore') {
          Text('映射操作').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 }).margin({ bottom: 12 })
          if (this.tunnel() !== null) {
            Column() {
              if (this.tunnel()!.status === 'up') {
                this.LinkRow('stop', '停止隧道', false, false, () => { this.toggleTunnel(this.tunnel()!); })
              } else {
                this.LinkRow('play', '启动隧道', false, false, () => { this.toggleTunnel(this.tunnel()!); })
              }
              this.LinkRow('trash', '删除映射', true, true, () => { AppStore.openSheet('deltunnel'); })
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.line') })
            .clip(true)
          }
        } else if (this.version >= 0 && AppStore.sheet === 'hmore') {
          if (this.sheetHost() !== null) {
            Text(this.sheetHost()!.name).width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.sheetHost()!.user + '@' + this.sheetHost()!.addr + ':' + this.sheetHost()!.port).width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 12 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Column() {
              this.LinkRow('plus', '新建隧道', false, false, () => {
                const h = this.sheetHost();
                AppStore.closeSheet();
                if (h !== null) {
                  AppStore.selectHost(h.id);
                  AppStore.resetHome();
                  AppStore.go('rules');
                }
              })
              this.LinkRow('sliders', '编辑主机', false, true, () => {
                const h = this.sheetHost();
                AppStore.closeSheet();
                if (h !== null) {
                  AppStore.editingHostId = h.id;
                  AppStore.go('addHost');
                }
              })
              this.LinkRow('trash', '删除主机和映射', true, true, () => { AppStore.openSheet('delhost'); })
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.line') })
            .clip(true)
          }
        } else if (this.version >= 0 && AppStore.sheet === 'intranetmore') {
          Text('内网').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('不经过 SSH，直接访问内网网页服务').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 12 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Column() {
            if (AppStore.intranetSyncRunning) {
              Row({ space: 10 }) {
                Icon({ name: 'refresh', px: 20, color: 'text_3' })
                  .accessibilityLevel('no')
                Text('同步网页服务')
                  .fontSize(15)
                  .fontColor($r('app.color.text_3'))
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .padding({ left: 16, right: 16, top: 0, bottom: 0 })
              .alignItems(VerticalAlign.Center)
              .opacity(0.55)
            } else {
              this.LinkRow('refresh', '同步网页服务', false, false, () => {
                AppStore.openIntranetSync();
              })
            }
            this.LinkRow('globe', '添加网页服务', false, true, () => {
              AppStore.closeSheet();
              AppStore.resetHome();
              AppStore.go('addIntranet');
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
        } else if (this.version >= 0 && AppStore.sheet === 'intranetcard') {
          if (this.currentIntranet() !== null) {
            Text(AppStore.intranetDisplayName(this.currentIntranet()!))
              .width('100%')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .padding({ left: 4, right: 4 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.currentIntranet()!.scheme + '://' + this.currentIntranet()!.host + ':' + this.currentIntranet()!.port)
              .width('100%')
              .fontSize(12.5)
              .fontColor($r('app.color.text_3'))
              .fontFamily('monospace')
              .padding({ left: 4, right: 4 })
              .margin({ top: 4, bottom: 12 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Column() {
              this.LinkRow('trash', '删除', true, false, () => { AppStore.openSheet('delintranet'); })
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.line') })
            .clip(true)
          }
        } else if (this.version >= 0 && AppStore.sheet === 'delintranet') {
          if (this.currentIntranet() !== null) {
            Text('删除内网网页？').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
            Text('将删除 ' + this.currentIntranet()!.scheme + '://' + this.currentIntranet()!.host + ':' + this.currentIntranet()!.port + ' 的内网网页，且无法恢复')
              .width('100%')
              .fontSize(12.5)
              .fontColor($r('app.color.text_3'))
              .padding({ left: 4, right: 4 })
              .margin({ top: 4 })
            Row({ space: 10 }) {
              this.SheetButton(() => '取消', false, () => { AppStore.closeSheet(); })
              this.SheetDangerButton(() => '删除', () => { this.doDeleteIntranet(); })
            }
            .width('100%')
            .margin({ top: 16 })
          }
        } else if (this.version >= 0 && AppStore.sheet === 'renametunnel') {
          if (this.tunnel() !== null) {
            Text('修改隧道名').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
            Text('留空则恢复默认显示（仅显示端口与地址）').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 0 })
            Column() {
              Row() {
                Text('隧道名').fontSize(14).fontColor($r('app.color.text_2')).width(76).flexShrink(0)
                TextInput({ text: AppStore.renameDraft, placeholder: '选填，给这条隧道起个好记的名字' })
                  .id('rename-tunnel-input')
                  .fontSize(15)
                  .fontColor($r('app.color.text'))
                  .placeholderColor($r('app.color.text_3'))
                  .placeholderFont({ size: 15 })
                  .backgroundColor(Color.Transparent)
                  .padding(0)
                  .layoutWeight(1)
                  .height(44)
                  .onChange((v: string) => { AppStore.renameDraft = v; })
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .alignItems(VerticalAlign.Center)
              .padding({ left: 16, right: 16, top: 4, bottom: 4 })
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.line') })
            .clip(true)
            .margin({ top: 12 })
            Row({ space: 10 }) {
              this.SheetButton(() => '取消', false, () => { AppStore.closeSheet(); })
              this.SheetButton(() => '保存', true, () => { this.doSaveRename(); })
            }
            .width('100%')
            .margin({ top: 16 })
          }
        } else if (this.version >= 0 && AppStore.sheet === 'deltunnel') {
          if (this.tunnel() !== null) {
            Text('删除映射？').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
            Text(this.delTunnelSub()).width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4 })
            Row({ space: 10 }) {
              this.SheetButton(() => '取消', false, () => { AppStore.closeSheet(); })
              this.SheetDangerButton(() => '删除', () => { this.deleteTunnel(this.tunnel()!); })
            }
            .width('100%')
            .margin({ top: 16 })
          }
        } else if (this.version >= 0 && AppStore.sheet === 'wmore') {
          Text('网页服务').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 }).margin({ bottom: 12 })
          Column() {
            if (AppStore.webCanBack) {
              this.LinkRow('back', '后退', false, false, () => {
                AppStore.closeSheet();
                AppStore.requestWebNav('back');
              })
            }
            if (AppStore.webCanFwd) {
              this.LinkRow('chevr', '前进', false, AppStore.webCanBack, () => {
                AppStore.closeSheet();
                AppStore.requestWebNav('fwd');
              })
            }
            this.LinkRow('close', '关闭当前标签', false, AppStore.webCanBack || AppStore.webCanFwd, () => {
              AppStore.closeSheet();
              AppStore.closeWebTab(AppStore.currentTunnelId);
            })
            this.LinkRow('ext', '在系统浏览器中打开', false, true, () => { this.openExt(); })
            this.LinkRow('copy', '复制链接', false, true, () => { this.copyLink(); })
            if (this.activeIntranet() === null) {
              this.LinkRow('link', '查看隧道详情', false, true, () => {
                AppStore.closeSheet();
                AppStore.closeWebWorkspace();
                AppStore.go('detail');
              })
            }
            this.LinkRow('back', '返回隧道列表', false, true, () => {
              AppStore.closeSheet();
              AppStore.closeWebWorkspace();
              AppStore.resetHome();
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
        } else if (this.version >= 0 && AppStore.sheet === 'webservices') {
          Text('网页服务').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('选择要打开的服务，标签会常驻在网页工作区').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 12 })
          Column() {
            if (AppStore.connectedWebTunnels().length === 0 && AppStore.intranetForService().length === 0) {
              Row() {
                Text('没有可用的网页服务').fontSize(14).fontColor($r('app.color.text_3'))
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 16, bottom: 16 })
            }
            ForEach(AppStore.connectedWebTunnels(), (t: Tunnel, i: number) => {
              Row({ space: 12 }) {
                Stack() {
                  WebThumb({ tunnelId: t.id, compact: true })
                }
                .width(96)
                .height(54)
                .borderRadius(8)
                .clip(true)
                .border({ width: 1, color: $r('app.color.line') })
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(AppStore.webTabTitle(t.id))
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    if (AppStore.webTabOpen(t.id)) {
                      Tag({ text: '已打开', kind: 'web' })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  Text('127.0.0.1:' + t.lp)
                    .fontSize(12.5)
                    .fontColor($r('app.color.text_3'))
                    .fontFamily('monospace')
                    .maxLines(1)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Icon({ name: 'chevr', px: 18, color: 'text_3' })
                  .accessibilityLevel('no')
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)
              .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
              .onClick(() => {
                AppStore.closeSheet();
                AppStore.openWebTab(t.id);
              })
            }, (t: Tunnel) => 'ws_' + t.id + '_' + this.version)
            ForEach(AppStore.intranetForService(), (s: IntranetService, i: number) => {
              Row({ space: 12 }) {
                Stack() {
                  Icon({ name: 'globe', px: 24, color: 'text_3' })
                }
                .width(96)
                .height(54)
                .borderRadius(8)
                .backgroundColor($r('app.color.surface_2'))
                .border({ width: 1, color: $r('app.color.line') })
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(AppStore.intranetDisplayName(s))
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Tag({ text: '内网', kind: 'neutral' })
                    if (AppStore.webTabOpen(AppStore.intranetTabId(s.id))) {
                      Tag({ text: '已打开', kind: 'web' })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  Text(s.scheme + '://' + s.host + ':' + s.port)
                    .fontSize(12.5)
                    .fontColor($r('app.color.text_3'))
                    .fontFamily('monospace')
                    .maxLines(1)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Icon({ name: 'chevr', px: 18, color: 'text_3' })
                  .accessibilityLevel('no')
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)
              .border({ width: { top: (i > 0 || AppStore.connectedWebTunnels().length > 0) ? 1 : 0 }, color: $r('app.color.line') })
              .onClick(() => {
                AppStore.closeSheet();
                AppStore.openIntranet(s.id);
              })
            }, (s: IntranetService) => 'wsi_' + s.id + '_' + this.version)
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
        } else if (this.version >= 0 && AppStore.sheet === 'syncresult') {
          Text('同步结果').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text(this.syncResultSub()).width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4, bottom: 12 })
          Column() {
            if (AppStore.intranetSyncMatches.length === 0) {
              Row() {
                Text(intranetSyncResultEmptyText(AppStore.intranetSyncState, AppStore.intranetSyncError, AppStore.intranetSyncRunning))
                  .fontSize(14)
                  .fontColor($r('app.color.text_3'))
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 16, bottom: 16 })
            }
            ForEach(AppStore.intranetSyncMatches, (m: IntranetSyncMatch, i: number) => {
              Row({ space: 12 }) {
                Icon({ name: 'server', px: 20, color: 'text_2' })
                  .accessibilityLevel('no')
                Column() {
                  Text(m.hostName.length > 0 ? m.hostName : '未知主机')
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(this.syncMatchSub(m))
                    .fontSize(12.5)
                    .fontColor($r('app.color.text_3'))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .margin({ top: 1 })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)
              .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
            }, (m: IntranetSyncMatch) => m.hostId + '_' + this.version)
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.line') })
          .clip(true)
          Row({ space: 10 }) {
            this.SheetButton(() => '完成', false, () => { AppStore.closeSheet(); })
            this.SheetButton(() => '重新同步', true, () => { AppStore.openIntranetSync(); })
          }
          .width('100%')
          .margin({ top: 16 })
        } else if (this.version >= 0 && AppStore.sheet === 'exportkey') {
          Text('导出私钥？').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('私钥将以明文 PEM 文件保存到你选择的位置，请妥善保管，不要分享给他人。').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4 })
          Row({ space: 10 }) {
            this.SheetButton(() => '取消', false, () => { AppStore.closeSheet(); })
            this.SheetButton(() => '导出', true, () => { this.doExportKey(); })
          }
          .width('100%')
          .margin({ top: 16 })
        } else if (this.version >= 0 && AppStore.sheet === 'clearcreds') {
          Text('清除所有凭据？').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('将删除 ' + AppStore.hosts.length + ' 台主机的密码和 ' + AppStore.keys.length + ' 把密钥的私钥，之后需要重新输入或导入。').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4 })
          Row({ space: 10 }) {
            this.SheetButton(() => '取消', false, () => { AppStore.closeSheet(); })
            this.SheetDangerButton(() => '清除', () => { this.doClearCreds(); })
          }
          .width('100%')
          .margin({ top: 16 })
        } else if (this.version >= 0 && AppStore.sheet === 'delkey') {
          Text('删除密钥？').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text('使用这把密钥的主机将无法再登录').width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4 })
          Row({ space: 10 }) {
            this.SheetButton(() => '取消', false, () => { AppStore.closeSheet(); })
            this.SheetButton(() => '删除', true, () => { this.doDeleteKey(); })
          }
          .width('100%')
          .margin({ top: 16 })
        } else if (this.version >= 0 && AppStore.sheet === 'delhost') {
          Text('删除主机？').width('100%').fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).padding({ left: 4, right: 4 })
          Text(this.delHostSub()).width('100%').fontSize(12.5).fontColor($r('app.color.text_3')).padding({ left: 4, right: 4 }).margin({ top: 4 })
          Row({ space: 10 }) {
            this.SheetButton(() => '取消', false, () => { AppStore.closeSheet(); })
            this.SheetDangerButton(() => '删除', () => { this.doDeleteHost(); })
          }
          .width('100%')
          .margin({ top: 16 })
        }
      }
      .width(AppStore.wide ? 440 : '100%')
      .constraintSize({ maxHeight: '86%' })
      .padding(AppStore.wide ? { left: 20, right: 20, top: 20, bottom: 22 } : { left: 16, right: 16, top: 8, bottom: 30 })
      .backgroundColor($r('app.color.surface'))
      .borderRadius(AppStore.wide ? 24 : { topLeft: 28, topRight: 28 })
      .border({ width: AppStore.wide ? 1 : 0, color: $r('app.color.line') })
    }
    .width('100%')
    .height('100%')
  }
}
