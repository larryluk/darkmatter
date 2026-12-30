import { Host, Tunnel, IntranetService, effectiveRemoteHost, INTRANET_HOST_ID, INTRANET_TAB_PREFIX } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { TunnelEngine } from '../services/TunnelEngine';
import { Icon } from '../components/Icon';
import { HintText, IconButton, Seg, Tag, TopBar, TunnelCard, TunnelGridCard, WideHead } from '../components/Common';
import { Theme } from '../services/Theme';

interface HomeChipItem {
  key: string;
  label: string;
  isHost: boolean;
  id: string;
}

@Component
struct BatchButton {
  @Prop label: string = '';
  @Prop primary: boolean = false;
  @Prop canTap: boolean = true;
  @Prop busy: boolean = false;
  onTap: () => void = () => {};
  build() {
    Row() {
      Text(this.label)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.primary && this.canTap ? $r('app.color.accent') : (this.canTap ? $r('app.color.text_2') : $r('app.color.text_3')))
        .height(36)
        .padding({ left: 14, right: 14 })
        .borderRadius(18)
        .backgroundColor(this.primary && this.canTap ? $r('app.color.accent_soft') : $r('app.color.surface'))
        .border({ width: 1, color: this.primary && this.canTap ? $r('app.color.accent_soft') : $r('app.color.line') })
        .textAlign(TextAlign.Center)
        .align(Alignment.Center)
        .opacity(this.canTap && !this.busy ? 1 : 0.55)
    }
    .height(44)
    .alignItems(VerticalAlign.Center)
    .enabled(this.canTap && !this.busy)
    .onClick(() => {
      if (this.canTap && !this.busy) {
        this.onTap();
      }
    })
    .accessibilityText(this.label)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }
}

@Component
export struct HomePage {
  @StorageLink('appVersion') version: number = 0;
  @State filter: string = 'all';
  @State search: string = '';
  @State batchBusy: boolean = false;
  @State dropdownOpen: boolean = false;
  private blurTimer: number = -1;
  private insideClickAt: number = 0;
  private suppressReopenUntil: number = 0;
  private filters: string[] = ['全部', '已连接', '已停止', '网页'];
  private filterKeys: string[] = ['all', 'up', 'off', 'web'];

  aboutToDisappear(): void {
    this.cancelClose();
  }

  private totalText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + this.totalVisible();
  }

  private webCount(): number {
    if (this.version < 0) {
      return 0;
    }
    let n = 0;
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.status === 'up' && t.web !== null) {
        n++;
      }
    }
    if (AppStore.settings.intranetEnabled === true) {
      n += AppStore.intranet.length;
    }
    return n;
  }

  private openTunnel(t: Tunnel): void {
    if (t.status === 'up' && t.probe === 'done' && t.web !== null) {
      AppStore.openWebTab(t.id);
    } else {
      AppStore.selectTunnel(t.id);
      AppStore.go('detail');
    }
  }

  private quickToggle(t: Tunnel): void {
    if (t.status === 'up') {
      TunnelEngine.stopTunnel(t.id);
      AppStore.toast('隧道已停止');
      return;
    }
    TunnelEngine.startTunnel(t.id).then((ok: boolean) => {
      if (ok) {
        AppStore.toast('隧道已启动');
      } else {
        AppStore.toast('隧道正忙，请稍后再试');
      }
    }).catch((e: Object) => {
      const err = e as Error;
      AppStore.toast(err.message ? err.message : '隧道启动失败');
    });
  }

  private subText(): string {
    if (this.version < 0) {
      return '';
    }
    return '' + this.totalVisible() + ' 条隧道';
  }

  private upCount(): number {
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

  private startableCount(): number {
    if (this.version < 0) {
      return 0;
    }
    let n = 0;
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].status !== 'up') {
        n++;
      }
    }
    return n;
  }

  private stoppableCount(): number {
    if (this.version < 0) {
      return 0;
    }
    let n = 0;
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].status !== 'off') {
        n++;
      }
    }
    return n;
  }

  private startLabel(): string {
    if (this.batchBusy) {
      return '启动中…';
    }
    const up = this.upCount();
    const rest = this.startableCount();
    if (up === 0) {
      return '全部启动';
    }
    return rest > 0 ? '启动其余 ' + rest + ' 条' : '全部启动';
  }

  private stopLabel(): string {
    return '全部停止';
  }

  private hbText(): string {
    if (this.version < 0) {
      return '';
    }
    const n = AppStore.settings.hbSeconds;
    return '心跳 ' + (n > 0 ? n : 10) + ' 秒';
  }

  private filterIndex(): number {
    if (this.version < 0) {
      return 0;
    }
    const idx = this.filterKeys.indexOf(this.filter);
    return idx < 0 ? 0 : idx;
  }

  private setFilter(idx: number): void {
    if (idx >= 0 && idx < this.filterKeys.length) {
      this.filter = this.filterKeys[idx];
    }
  }

  private matchesSearch(t: Tunnel, q: string): boolean {
    if (q.length === 0) {
      return true;
    }
    const host = AppStore.host(t.hostId);
    if (host !== null) {
      if (host.name.toLowerCase().indexOf(q) >= 0) {
        return true;
      }
      if (host.addr.toLowerCase().indexOf(q) >= 0) {
        return true;
      }
      if (host.user.toLowerCase().indexOf(q) >= 0) {
        return true;
      }
    }
    if (('' + t.rp).indexOf(q) >= 0 || ('' + t.lp).indexOf(q) >= 0) {
      return true;
    }
    if (t.name && t.name.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    const display = AppStore.tunnelDisplayName(t);
    if (display.length > 0 && display.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (t.web !== null && t.web.title.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (t.rhost.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (effectiveRemoteHost(t.rhost).toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    return false;
  }

  private pickedHosts(): string[] {
    if (this.version < 0) {
      return [];
    }
    return AppStore.validPickedHosts();
  }

  private pickedTunnels(): string[] {
    if (this.version < 0) {
      return [];
    }
    return AppStore.validPickedTunnels();
  }

  private hasSelection(): boolean {
    return this.pickedHosts().length > 0 || this.pickedTunnels().length > 0;
  }

  private selectionKey(): string {
    return this.pickedHosts().join(',') + '|' + this.pickedTunnels().join(',');
  }

  private hostSelected(h: Host): boolean {
    return this.pickedHosts().indexOf(h.id) >= 0;
  }

  private intranetSelected(): boolean {
    return this.pickedHosts().indexOf(INTRANET_HOST_ID) >= 0;
  }

  private tunnelSelected(t: Tunnel): boolean {
    return this.pickedTunnels().indexOf(t.id) >= 0;
  }

  private tunnelHostName(t: Tunnel): string {
    const h = AppStore.host(t.hostId);
    return h !== null ? h.name : '未知主机';
  }

  private tunnelChipText(t: Tunnel): string {
    return this.tunnelHostName(t) + ' :' + t.rp + '→:' + t.lp;
  }

  private tunnelStatusText(t: Tunnel): string {
    if (t.status === 'up') {
      return '已连接';
    }
    if (t.status === 'down') {
      return '已断开';
    }
    return '已停止';
  }

  private tunnelRowSub(t: Tunnel): string {
    let s = this.tunnelHostName(t);
    const rh = effectiveRemoteHost(t.rhost);
    if (rh !== '127.0.0.1') {
      s += ' · ' + rh;
    }
    s += ' · ' + this.tunnelStatusText(t);
    return s;
  }

  private chipItems(): HomeChipItem[] {
    const out: HomeChipItem[] = [];
    const hostIds = this.pickedHosts();
    for (let i = 0; i < hostIds.length; i++) {
      const id = hostIds[i];
      if (id === INTRANET_HOST_ID) {
        out.push({ key: 'h_' + id + '_内网', label: '内网', isHost: true, id: id });
      } else {
        const h = AppStore.host(id);
        if (h !== null) {
          out.push({ key: 'h_' + h.id + '_' + h.name, label: h.name, isHost: true, id: h.id });
        }
      }
    }
    const tunnelIds = this.pickedTunnels();
    for (let i = 0; i < tunnelIds.length; i++) {
      const t = AppStore.tunnel(tunnelIds[i]);
      if (t !== null) {
        const label = this.tunnelChipText(t);
        out.push({ key: 't_' + t.id + '_' + label, label: label, isHost: false, id: t.id });
      }
    }
    return out;
  }

  private matchedTunnels(): Tunnel[] {
    const out: Tunnel[] = [];
    const q = this.search.trim().toLowerCase();
    if (q.length === 0) {
      return out;
    }
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (this.matchesSearch(t, q)) {
        out.push(t);
      }
    }
    return out;
  }

  private toggleHost(id: string): void {
    AppStore.togglePickedHost(id);
  }

  private toggleTunnel(id: string): void {
    AppStore.togglePickedTunnel(id);
  }

  private cancelClose(): void {
    if (this.blurTimer >= 0) {
      clearTimeout(this.blurTimer);
      this.blurTimer = -1;
    }
  }

  private scheduleClose(): void {
    this.cancelClose();
    this.blurTimer = setTimeout(() => {
      this.blurTimer = -1;
      this.dropdownOpen = false;
    }, 160);
  }

  private openDropdown(): void {
    this.cancelClose();
    this.dropdownOpen = true;
  }

  private focusSearchInput(): void {
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus('home-search-input');
      } catch (e) {
      }
    }, 60);
  }

  private keepDropdownOpen(): void {
    this.openDropdown();
    this.focusSearchInput();
  }

  private keepDropdownState(): void {
    if (this.dropdownOpen) {
      this.keepDropdownOpen();
    } else {
      this.cancelClose();
    }
  }

  private clearSearchState(): void {
    this.cancelClose();
    if (this.search.length > 0) {
      this.suppressReopenUntil = Date.now() + 600;
    }
    this.search = '';
    AppStore.clearPicked();
    this.dropdownOpen = false;
  }

  private handleRootClick(): void {
    const now = Date.now();
    if (this.insideClickAt > 0 && now - this.insideClickAt < 80) {
      this.insideClickAt = 0;
      return;
    }
    this.insideClickAt = 0;
    this.cancelClose();
    this.dropdownOpen = false;
  }

  private visibleTunnels(): Tunnel[] {
    if (this.version < 0) {
      return [];
    }
    const out: Tunnel[] = [];
    const q = this.search.trim().toLowerCase();
    const selHosts = this.pickedHosts();
    const selTunnels = this.pickedTunnels();
    const hasSel = selHosts.length > 0 || selTunnels.length > 0;
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (this.filter === 'up' && t.status !== 'up') {
        continue;
      }
      if (this.filter === 'off' && t.status !== 'off') {
        continue;
      }
      if (this.filter === 'web' && (t.status !== 'up' || t.web === null)) {
        continue;
      }
      if (!this.matchesSearch(t, q)) {
        continue;
      }
      if (hasSel) {
        let hit = selHosts.indexOf(t.hostId) >= 0;
        if (!hit) {
          for (let k = 0; k < selTunnels.length; k++) {
            if (selTunnels[k] === t.id) {
              hit = true;
              break;
            }
          }
        }
        if (!hit) {
          continue;
        }
      }
      out.push(t);
    }
    return out;
  }

  private matchesIntranetSearch(s: IntranetService, q: string): boolean {
    if (q.length === 0) {
      return true;
    }
    if ((s.name ?? '').toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    const sourceTunnelId = s.sourceTunnelId ?? '';
    if (sourceTunnelId.length > 0) {
      const st = AppStore.tunnel(sourceTunnelId);
      if (st !== null) {
        if ((st.name ?? '').toLowerCase().indexOf(q) >= 0) {
          return true;
        }
        if (st.web !== null && st.web.title.toLowerCase().indexOf(q) >= 0) {
          return true;
        }
      }
    }
    if (AppStore.intranetDisplayName(s).toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (s.host.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (('' + s.port).indexOf(q) >= 0) {
      return true;
    }
    if (s.title.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    const url = (s.scheme + '://' + s.host + ':' + s.port).toLowerCase();
    return url.indexOf(q) >= 0;
  }

  private visibleIntranet(): IntranetService[] {
    const out: IntranetService[] = [];
    if (this.version < 0 || AppStore.settings.intranetEnabled !== true) {
      return out;
    }
    if (this.filter === 'up' || this.filter === 'off') {
      return out;
    }
    const selHosts = this.pickedHosts();
    const selTunnels = this.pickedTunnels();
    const hasSel = selHosts.length > 0 || selTunnels.length > 0;
    if (hasSel && selHosts.indexOf(INTRANET_HOST_ID) < 0) {
      return out;
    }
    const q = this.search.trim().toLowerCase();
    for (let i = 0; i < AppStore.intranet.length; i++) {
      if (this.matchesIntranetSearch(AppStore.intranet[i], q)) {
        out.push(AppStore.intranet[i]);
      }
    }
    return out;
  }

  private totalVisible(): number {
    return this.visibleTunnels().length + this.visibleIntranet().length;
  }

  private matchedIntranet(): IntranetService[] {
    const out: IntranetService[] = [];
    if (this.version < 0 || AppStore.settings.intranetEnabled !== true) {
      return out;
    }
    const q = this.search.trim().toLowerCase();
    if (q.length === 0) {
      return out;
    }
    for (let i = 0; i < AppStore.intranet.length; i++) {
      if (this.matchesIntranetSearch(AppStore.intranet[i], q)) {
        out.push(AppStore.intranet[i]);
      }
    }
    return out;
  }

  private intranetUrl(s: IntranetService): string {
    return s.scheme + '://' + s.host + ':' + s.port;
  }

  private openIntranet(s: IntranetService): void {
    AppStore.openWebTab(INTRANET_TAB_PREFIX + s.id);
  }

  private openIntranetMenu(s: IntranetService): void {
    AppStore.currentIntranetId = s.id;
    AppStore.openSheet('intranetcard');
  }

  private rowIndexes(cols: number): number[] {
    const rows = Math.ceil(this.visibleTunnels().length / cols);
    const out: number[] = [];
    for (let i = 0; i < rows; i++) {
      out.push(i);
    }
    return out;
  }

  private intranetRowIndexes(cols: number): number[] {
    const rows = Math.ceil(this.visibleIntranet().length / cols);
    const out: number[] = [];
    for (let i = 0; i < rows; i++) {
      out.push(i);
    }
    return out;
  }

  private colIndexes(cols: number): number[] {
    const out: number[] = [];
    for (let i = 0; i < cols; i++) {
      out.push(i);
    }
    return out;
  }

  private lastUpCount(): number {
    if (this.version < 0) {
      return 0;
    }
    return AppStore.lastUpTunnels().length;
  }

  private showRestore(): boolean {
    return this.version >= 0 && !AppStore.restoreDismissed && this.lastUpCount() > 0;
  }

  private async startList(ids: string[]): Promise<void> {
    let ok = 0;
    let fail = 0;
    for (let i = 0; i < ids.length; i++) {
      try {
        const r = await TunnelEngine.startTunnel(ids[i]);
        if (r) {
          ok++;
        } else {
          fail++;
        }
      } catch (e) {
        fail++;
      }
    }
    this.batchBusy = false;
    if (ok > 0 && fail === 0) {
      AppStore.toast('已启动 ' + ok + ' 条隧道');
    } else if (ok > 0) {
      AppStore.toast('已启动 ' + ok + ' 条，' + fail + ' 条失败');
    } else if (fail > 0) {
      AppStore.toast('启动失败，请打开隧道查看原因');
    } else {
      AppStore.toast('没有需要启动的隧道');
    }
  }

  private restoreAll(): void {
    if (this.batchBusy) {
      return;
    }
    const list = AppStore.lastUpTunnels();
    const ids: string[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].status !== 'up') {
        ids.push(list[i].id);
      }
    }
    if (ids.length === 0) {
      return;
    }
    this.batchBusy = true;
    this.startList(ids);
  }

  private startAll(): void {
    if (this.batchBusy) {
      return;
    }
    const ids: string[] = [];
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      if (AppStore.tunnels[i].status !== 'up') {
        ids.push(AppStore.tunnels[i].id);
      }
    }
    if (ids.length === 0) {
      AppStore.toast('所有隧道都已连接');
      return;
    }
    this.batchBusy = true;
    this.startList(ids);
  }

  private stopAll(): void {
    let n = 0;
    for (let i = 0; i < AppStore.tunnels.length; i++) {
      const t = AppStore.tunnels[i];
      if (t.status !== 'off') {
        TunnelEngine.stopTunnel(t.id);
        n++;
      }
    }
    AppStore.toast(n > 0 ? '已停止 ' + n + ' 条隧道' : '没有正在运行的隧道');
  }

  @Builder
  RestoreBanner() {
    Row({ space: 8 }) {
      Icon({ name: 'refresh', px: 16, color: 'warn' })
      Text('上次有 ' + this.lastUpCount() + ' 条隧道在运行')
        .fontSize(13)
        .fontColor($r('app.color.text'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text('忽略')
        .fontSize(13)
        .fontColor($r('app.color.text_2'))
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .onClick(() => { AppStore.dismissRestore(); })
      Text('恢复')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.accent'))
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .onClick(() => { this.restoreAll(); })
    }
    .width('100%')
    .padding({ left: 12, right: 4, top: 4, bottom: 4 })
    .margin({ bottom: 12 })
    .borderRadius(12)
    .backgroundColor($r('app.color.warn_soft'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  IntranetSyncBanner() {
    Row({ space: 8 }) {
      if (AppStore.intranetSyncRunning) {
        LoadingProgress()
          .width(16)
          .height(16)
          .color(Theme.color('warn'))
          .accessibilityLevel('no')
      } else {
        Icon({ name: 'globe', px: 16, color: 'warn' })
      }
      Text(AppStore.intranetSyncBanner)
        .fontSize(13)
        .fontColor($r('app.color.text'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (!AppStore.intranetSyncRunning) {
        if (AppStore.intranetSyncState === 'done' && AppStore.intranetSyncMatches.length > 0) {
          Text('查看')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.accent'))
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .onClick(() => { AppStore.openSheet('syncresult'); })
        }
        Text('好的')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent'))
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .onClick(() => { AppStore.dismissIntranetSyncBanner(); })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 4, top: 4, bottom: 4 })
    .margin({ bottom: 12 })
    .borderRadius(12)
    .backgroundColor($r('app.color.warn_soft'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  WebChip() {
    Row() {
      Row({ space: 4 }) {
        Icon({ name: 'globe', px: 13, color: this.webCount() > 0 ? 'accent' : 'text_3' })
        Text('网页 ' + this.webCount())
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.webCount() > 0 ? $r('app.color.accent') : $r('app.color.text_3'))
      }
      .height(28)
      .padding({ left: 10, right: 10 })
      .borderRadius(14)
      .backgroundColor(this.webCount() > 0 ? $r('app.color.accent_soft') : $r('app.color.surface_2'))
      .alignItems(VerticalAlign.Center)
    }
    .height(44)
    .alignItems(VerticalAlign.Center)
    .onClick(() => { AppStore.openSheet('webservices'); })
    .accessibilityText('网页服务 ' + this.webCount() + ' 个')
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }

  @Builder
  HbChip() {
    Row() {
      Row({ space: 4 }) {
        Icon({ name: 'pulse', px: 14, color: 'text_3' })
        Text(this.hbText())
          .fontSize(12.5)
          .fontColor($r('app.color.text_2'))
          .maxLines(1)
        Icon({ name: 'chevr', px: 14, color: 'text_3' })
      }
      .height(28)
      .padding({ left: 8, right: 4 })
      .borderRadius(14)
      .backgroundColor($r('app.color.surface'))
      .alignItems(VerticalAlign.Center)
    }
    .height(44)
    .alignItems(VerticalAlign.Center)
    .onClick(() => { AppStore.go('settings'); })
    .accessibilityText(this.hbText() + '，前往设置')
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }

  @Builder
  SegFilter() {
    Seg({
      options: this.filters,
      selected: this.filterIndex(),
      onSelect: (idx: number) => { this.setFilter(idx); }
    })
  }

  @Builder
  Controls(wide: boolean) {
    if (wide) {
      Row({ space: 4 }) {
        Row() {
          this.SegFilter()
        }
        .width(340)
        Blank()
        BatchButton({ label: this.startLabel(), primary: true, canTap: this.startableCount() > 0, busy: this.batchBusy, onTap: () => { this.startAll(); } })
        BatchButton({ label: this.stopLabel(), primary: false, canTap: this.stoppableCount() > 0, busy: this.batchBusy, onTap: () => { this.stopAll(); } })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ bottom: 14 })
    } else {
      Column({ space: 4 }) {
        this.SegFilter()
        Row() {
          if (this.filter !== 'all' || this.search.trim().length > 0 || this.hasSelection()) {
            Text(this.totalVisible() + ' / ' + AppStore.totalTunnelCount())
              .fontSize(12)
              .fontColor($r('app.color.text_3'))
              .margin({ left: 4 })
          }
          Blank()
          BatchButton({ label: this.startLabel(), primary: true, canTap: this.startableCount() > 0, busy: this.batchBusy, onTap: () => { this.startAll(); } })
          BatchButton({ label: this.stopLabel(), primary: false, canTap: this.stoppableCount() > 0, busy: this.batchBusy, onTap: () => { this.stopAll(); } })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .margin({ bottom: 10 })
    }
  }

  @Builder
  SearchBox() {
    Row({ space: 8 }) {
      Icon({ name: 'search', px: 17, color: 'text_3' })
        .onClick(() => {
          this.openDropdown();
          this.focusSearchInput();
        })
      TextInput({ text: this.search, placeholder: '搜索主机、端口或地址' })
        .id('home-search-input')
        .fontSize(14)
        .fontColor($r('app.color.text'))
        .placeholderColor($r('app.color.text_3'))
        .placeholderFont({ size: 14 })
        .backgroundColor(Color.Transparent)
        .padding(0)
        .layoutWeight(1)
        .height(38)
        .onClick(() => {
          this.openDropdown();
        })
        .onChange((v: string) => {
          this.search = v;
          if (v.length === 0 && this.suppressReopenUntil > 0 && Date.now() <= this.suppressReopenUntil) {
            this.suppressReopenUntil = 0;
            this.cancelClose();
            this.dropdownOpen = false;
            return;
          }
          this.openDropdown();
        })
        .onFocus(() => {
          this.openDropdown();
        })
        .onBlur(() => {
          this.scheduleClose();
        })
      if (this.search.length > 0 || this.hasSelection()) {
        Stack() {
          Icon({ name: 'close', px: 15, color: 'text_3' })
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .onClick(() => {
          this.clearSearchState();
        })
        .accessibilityText('清除搜索')
        .accessibilityRole(AccessibilityRoleType.BUTTON)
      }
    }
    .width('100%')
    .height(40)
    .padding({ left: 12, right: 6 })
    .borderRadius(12)
    .backgroundColor($r('app.color.surface'))
    .border({ width: 1, color: $r('app.color.line') })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  SearchArea() {
    Column() {
      this.SearchBox()
      if (this.chipItems().length > 0) {
        this.SelectedChips()
      }
      if (this.dropdownOpen) {
        this.DropdownPanel()
      }
    }
    .width('100%')
    .margin({ bottom: 10 })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.cancelClose();
      }
    })
    .onClick(() => {
      this.insideClickAt = Date.now();
      this.cancelClose();
    })
  }

  @Builder
  SelectedChips() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      ForEach(this.chipItems(), (c: HomeChipItem) => {
        Row({ space: 2 }) {
          Text(c.label)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_2'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 190 })
          Stack() {
            Icon({ name: 'close', px: 10, color: 'text_3' })
          }
          .width(20)
          .height(20)
          .borderRadius(10)
          .onClick(() => {
            if (c.isHost) {
              this.toggleHost(c.id);
            } else {
              this.toggleTunnel(c.id);
            }
            this.keepDropdownState();
          })
          .accessibilityText('取消选择 ' + c.label)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
        }
        .height(28)
        .padding({ left: 10, right: 4 })
        .margin({ right: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor($r('app.color.surface_2'))
        .border({ width: 1, color: $r('app.color.line') })
        .alignItems(VerticalAlign.Center)
      }, (c: HomeChipItem) => 'chip_' + c.key)
      Row() {
        Text('清空已选')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent'))
          .maxLines(1)
      }
      .height(28)
      .padding({ left: 10, right: 10 })
      .margin({ right: 6, bottom: 6 })
      .borderRadius(14)
      .backgroundColor($r('app.color.accent_soft'))
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        AppStore.clearPicked();
        this.keepDropdownState();
      })
      .accessibilityText('清空已选')
      .accessibilityRole(AccessibilityRoleType.BUTTON)
    }
    .width('100%')
    .margin({ top: 6 })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.cancelClose();
      }
    })
  }

  @Builder
  DropdownPanel() {
    Column() {
      Scroll() {
        Column() {
          if (this.search.trim().length === 0) {
            Text('已配置的主机')
              .width('100%')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_3'))
              .padding({ left: 14, right: 14, top: 12, bottom: 6 })
            if (AppStore.settings.intranetEnabled === true) {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.Center }) {
                  if (this.intranetSelected()) {
                    Icon({ name: 'check', px: 12, color: 'accent' })
                  }
                }
                .width(18)
                .height(18)
                .borderRadius(9)
                .border({ width: 1.5, color: this.intranetSelected() ? $r('app.color.accent') : $r('app.color.line_2') })
                .backgroundColor(this.intranetSelected() ? $r('app.color.accent_soft') : Color.Transparent)
                Column({ space: 2 }) {
                  Text('内网')
                    .width('100%')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text'))
                    .maxLines(1)
                  Text(AppStore.intranet.length > 0 ? AppStore.intranet.length + ' 个网页服务' : '直接访问网页服务')
                    .width('100%')
                    .fontSize(12)
                    .fontColor($r('app.color.text_2'))
                    .maxLines(1)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Text('内网').fontSize(12).fontColor($r('app.color.text_3')).flexShrink(0)
              }
              .width('100%')
              .constraintSize({ minHeight: 56 })
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.toggleHost(INTRANET_HOST_ID);
                this.keepDropdownOpen();
              })
              .accessibilityText('内网，直接访问网页服务')
              .accessibilityRole(AccessibilityRoleType.BUTTON)
            }
            if (AppStore.hosts.length === 0 && AppStore.settings.intranetEnabled !== true) {
              Text('还没有配置好的主机')
                .width('100%')
                .fontSize(13)
                .fontColor($r('app.color.text_3'))
                .textAlign(TextAlign.Center)
                .padding({ top: 18, bottom: 20 })
            } else {
              ForEach(AppStore.hosts, (h: Host, i: number) => {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.hostSelected(h)) {
                      Icon({ name: 'check', px: 12, color: 'accent' })
                    }
                  }
                  .width(18)
                  .height(18)
                  .borderRadius(9)
                  .border({ width: 1.5, color: this.hostSelected(h) ? $r('app.color.accent') : $r('app.color.line_2') })
                  .backgroundColor(this.hostSelected(h) ? $r('app.color.accent_soft') : Color.Transparent)
                  Column({ space: 2 }) {
                    Text(h.name)
                      .width('100%')
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(h.user + '@' + h.addr + ':' + h.port)
                      .width('100%')
                      .fontSize(12)
                      .fontFamily('monospace')
                      .fontColor($r('app.color.text_2'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  Text(h.up ? '已连接' : '未连接')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(h.up ? $r('app.color.ok') : $r('app.color.text_3'))
                    .maxLines(1)
                    .flexShrink(0)
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)
                .border({ width: { top: (i > 0 || AppStore.settings.intranetEnabled === true) ? 1 : 0 }, color: $r('app.color.line') })
                .onClick(() => {
                  this.toggleHost(h.id);
                  this.keepDropdownOpen();
                })
                .accessibilityText(h.name + '，' + h.user + '@' + h.addr + ':' + h.port + '，' + (h.up ? '已连接' : '未连接'))
                .accessibilityRole(AccessibilityRoleType.BUTTON)
              }, (h: Host) => 'dh_' + h.id + '_' + (this.hostSelected(h) ? '1' : '0') + '_' + (h.up ? '1' : '0') + '_' + h.name + '_' + h.user + '_' + h.addr + '_' + h.port + '_' + this.version)
            }
          } else {
            Text('相关隧道')
              .width('100%')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_3'))
              .padding({ left: 14, right: 14, top: 12, bottom: 6 })
            if (this.matchedTunnels().length === 0 && this.matchedIntranet().length === 0) {
              Text('没有匹配的隧道')
                .width('100%')
                .fontSize(13)
                .fontColor($r('app.color.text_3'))
                .textAlign(TextAlign.Center)
                .padding({ top: 18, bottom: 20 })
            } else {
              ForEach(this.matchedTunnels(), (t: Tunnel, i: number) => {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.tunnelSelected(t)) {
                      Icon({ name: 'check', px: 12, color: 'accent' })
                    }
                  }
                  .width(18)
                  .height(18)
                  .borderRadius(9)
                  .border({ width: 1.5, color: this.tunnelSelected(t) ? $r('app.color.accent') : $r('app.color.line_2') })
                  .backgroundColor(this.tunnelSelected(t) ? $r('app.color.accent_soft') : Color.Transparent)
                  Column({ space: 3 }) {
                    Row({ space: 4 }) {
                      Text('远程').fontSize(11).fontColor($r('app.color.text_3')).margin({ bottom: 2 })
                      Text(':' + t.rp).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).fontFamily('monospace').letterSpacing(-0.3).maxLines(1)
                      Icon({ name: 'arrow', px: 13, color: 'text_3' })
                      Text('本地').fontSize(11).fontColor($r('app.color.text_3')).margin({ bottom: 2 })
                      Text(':' + t.lp).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text')).fontFamily('monospace').letterSpacing(-0.3).maxLines(1)
                    }
                    .alignItems(VerticalAlign.Bottom)
                    Text(this.tunnelRowSub(t))
                      .width('100%')
                      .fontSize(12)
                      .fontColor($r('app.color.text_2'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  Text(this.tunnelStatusText(t))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(t.status === 'up' ? $r('app.color.ok') : (t.status === 'down' ? $r('app.color.warn') : $r('app.color.text_2')))
                    .maxLines(1)
                    .flexShrink(0)
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)
                .border({ width: { top: i > 0 ? 1 : 0 }, color: $r('app.color.line') })
                .onClick(() => {
                  this.toggleTunnel(t.id);
                  this.keepDropdownOpen();
                })
                .accessibilityText('远程 :' + t.rp + ' 到本地 :' + t.lp + '，' + this.tunnelRowSub(t))
                .accessibilityRole(AccessibilityRoleType.BUTTON)
              }, (t: Tunnel) => 'dt_' + t.id + '_' + (this.tunnelSelected(t) ? '1' : '0') + '_' + t.status + '_' + t.rp + '_' + t.lp + '_' + t.rhost + '_' + t.hostId + '_' + this.version)
              ForEach(this.matchedIntranet(), (s: IntranetService, i: number) => {
                Row({ space: 10 }) {
                  Stack() {
                    Icon({ name: 'globe', px: 16, color: 'accent' })
                  }
                  .width(18)
                  .height(18)
                  Column({ space: 3 }) {
                    Text(AppStore.intranetDisplayName(s))
                      .width('100%')
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.intranetUrl(s))
                      .width('100%')
                      .fontSize(12)
                      .fontColor($r('app.color.text_2'))
                      .fontFamily('monospace')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  Tag({ text: '内网', kind: 'neutral' })
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)
                .border({ width: { top: 1 }, color: $r('app.color.line') })
                .onClick(() => {
                  this.openIntranet(s);
                })
                .accessibilityText('内网网页 ' + AppStore.intranetDisplayName(s) + '，' + this.intranetUrl(s))
                .accessibilityRole(AccessibilityRoleType.BUTTON)
              }, (s: IntranetService) => 'dti_' + s.id + '_' + this.version)
            }
          }
        }
        .width('100%')
      }
      .constraintSize({ maxHeight: 320 })
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .margin({ top: 6 })
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.cancelClose();
      }
    })
  }

  @Builder
  FilterEmpty() {
    Column({ space: 6 }) {
      Icon({ name: 'search', px: 28, color: 'text_3' })
      Text('没有符合条件的隧道')
        .fontSize(13.5)
        .fontColor($r('app.color.text_2'))
      Text('请调整或清除搜索内容与筛选条件')
        .fontSize(12.5)
        .fontColor($r('app.color.text_3'))
      Text('清除搜索与筛选')
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.accent'))
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor($r('app.color.accent_soft'))
        .margin({ top: 6 })
        .onClick(() => {
          this.filter = 'all';
          this.clearSearchState();
        })
        .accessibilityText('清除搜索与筛选')
        .accessibilityRole(AccessibilityRoleType.BUTTON)
    }
    .width('100%')
    .padding({ top: 26, bottom: 26 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  GridCards(cols: number) {
    ForEach(this.rowIndexes(cols), (ri: number) => {
      Row({ space: 14 }) {
        ForEach(this.colIndexes(cols), (ci: number) => {
          if (ri * cols + ci < this.visibleTunnels().length) {
            Column() {
              TunnelGridCard({
                tunnel: this.visibleTunnels()[ri * cols + ci],
                hostName: AppStore.hostName(this.visibleTunnels()[ri * cols + ci].hostId),
                dense: cols >= 3,
                onTap: () => { this.openTunnel(this.visibleTunnels()[ri * cols + ci]); },
                onQuick: () => { this.quickToggle(this.visibleTunnels()[ri * cols + ci]); }
              })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          } else {
            Column()
              .layoutWeight(1)
          }
        }, (ci: number) => 'col_' + ci)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .margin({ bottom: 14 })
    }, (ri: number) => 'grow_' + ri + '_' + cols + '_' + this.filter + '_' + this.search + '_' + this.selectionKey() + '_' + this.version)
  }

  @Builder
  IntranetListCard(s: IntranetService) {
    Column() {
      Row({ space: 6 }) {
        Tag({ text: '内网', kind: 'neutral' })
        Tag({ text: '网页', kind: 'web', icon: 'globe' })
        Blank()
        IconButton({
          icon: 'more',
          iconSize: 16,
          iconColor: 'text_2',
          boxSize: 32,
          boxRadius: 16,
          bgColor: 'surface_2',
          label: '内网网页更多',
          onTap: () => { this.openIntranetMenu(s); }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 12, top: 10, bottom: 0 })
      Text(AppStore.intranetDisplayName(s))
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 0 })
      Text(this.intranetUrl(s))
        .fontSize(12.5)
        .fontColor($r('app.color.text_2'))
        .fontFamily('monospace')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ left: 16, right: 16, top: 6, bottom: 14 })
    }
    .width('100%')
    .margin({ bottom: 12 })
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .onClick(() => { this.openIntranet(s); })
  }

  @Builder
  IntranetGridCard(s: IntranetService) {
    Column() {
      Row({ space: 6 }) {
        Tag({ text: '内网', kind: 'neutral' })
        Tag({ text: '网页', kind: 'web', icon: 'globe' })
        Blank()
        IconButton({
          icon: 'more',
          iconSize: 15,
          iconColor: 'text_2',
          boxSize: 30,
          boxRadius: 15,
          bgColor: 'surface_2',
          label: '内网网页更多',
          onTap: () => { this.openIntranetMenu(s); }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 8, top: 10, bottom: 0 })
      Text(AppStore.intranetDisplayName(s))
        .fontSize(15.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 0 })
      Text(this.intranetUrl(s))
        .fontSize(12)
        .fontColor($r('app.color.text_2'))
        .fontFamily('monospace')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ left: 12, right: 12, top: 6, bottom: 14 })
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.line') })
    .clip(true)
    .onClick(() => { this.openIntranet(s); })
  }

  @Builder
  IntranetGrid(cols: number) {
    ForEach(this.intranetRowIndexes(cols), (ri: number) => {
      Row({ space: 14 }) {
        ForEach(this.colIndexes(cols), (ci: number) => {
          if (ri * cols + ci < this.visibleIntranet().length) {
            Column() {
              this.IntranetGridCard(this.visibleIntranet()[ri * cols + ci])
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          } else {
            Column()
              .layoutWeight(1)
          }
        }, (ci: number) => 'icol_' + ci)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .margin({ bottom: 14 })
    }, (ri: number) => 'igrow_' + ri + '_' + cols + '_' + this.filter + '_' + this.search + '_' + this.selectionKey() + '_' + this.version)
  }

  build() {
    Column() {
      if (this.version >= 0 && AppStore.wide) {
        WideHead({ title: '隧道', sub: this.subText() }) {
          Row({ space: 10 }) {
            this.WebChip()
            this.HbChip()
            Row({ space: 6 }) {
              Icon({ name: 'plus', px: 16, color: 'white' })
              Text('添加主机')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
            .height(36)
            .padding({ left: 16, right: 16, top: 0, bottom: 0 })
            .borderRadius(18)
            .alignItems(VerticalAlign.Center)
            .backgroundColor($r('app.color.accent_solid'))
            .onClick(() => { AppStore.openAddHost(); })
          }
          .alignItems(VerticalAlign.Center)
        }
        if (this.version >= 0 && AppStore.intranetSyncBanner.length > 0) {
          Column() {
            this.IntranetSyncBanner()
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 4 })
        }
        if (AppStore.totalTunnelCount() === 0) {
          Column() {
            Stack() {
              Icon({ name: 'logo', px: 34, color: 'text_3' })
            }
            .width(72)
            .height(72)
            .borderRadius(22)
            .backgroundColor($r('app.color.surface'))
            .border({ width: 1, color: $r('app.color.line') })
            Text('还没有隧道')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .margin({ top: 18 })
            Text(AppStore.settings.intranetEnabled === true ? '添加一台主机后，在左侧主机的更多菜单中新建隧道；\n也可以在「内网」主机的更多菜单中添加或同步网页服务。' : '添加一台主机后，在左侧主机的更多菜单中新建隧道，\n远程服务就能在本地使用。')
              .fontSize(13.5)
              .lineHeight(21.5)
              .fontColor($r('app.color.text_2'))
              .textAlign(TextAlign.Center)
              .margin({ top: 6, bottom: 22 })
            Button('添加主机', { type: ButtonType.Capsule })
              .constraintSize({ minWidth: 200 })
              .height(46)
              .padding({ left: 24, right: 24, top: 0, bottom: 0 })
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor($r('app.color.accent_solid'))
              .onClick(() => { AppStore.openAddHost(); })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .padding({ left: 20, right: 20, top: 0, bottom: 30 })
        } else {
          Scroll() {
            Column() {
              if (this.showRestore()) {
                this.RestoreBanner()
              }
              this.SearchArea()
              this.Controls(true)
              if (this.totalVisible() === 0) {
                this.FilterEmpty()
              } else {
                this.GridCards(AppStore.gridCols >= 2 ? AppStore.gridCols : 2)
                this.IntranetGrid(AppStore.gridCols >= 2 ? AppStore.gridCols : 2)
              }
              HintText({
                text: '带「网页」标签的隧道点开即用；其他服务请在本地通过 127.0.0.1:端口 连接。'
              })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 24, right: 24, top: 4, bottom: 96 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
        }
      } else {
        TopBar({ title: '隧道', leftIcon: 'menu', onLeft: () => { AppStore.openDrawer(); } }) {
          IconButton({ icon: 'plus', onTap: () => { AppStore.openAddHost(); } })
        }
        if (this.version >= 0 && AppStore.intranetSyncBanner.length > 0) {
          Column() {
            this.IntranetSyncBanner()
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 4 })
        }
        if (this.version >= 0 && AppStore.totalTunnelCount() === 0) {
          Column() {
            Image($r('app.media.startIcon'))
              .width(72)
              .height(72)
              .borderRadius(22)
              .clip(true)
              .border({ width: 1, color: $r('app.color.line') })
            Text('还没有隧道')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .margin({ top: 20 })
            Text(AppStore.settings.intranetEnabled === true ? '添加一台主机后，在主机的更多菜单中新建隧道；\n也可以在「内网」主机的更多菜单中添加或同步网页服务。' : '添加一台主机后，在主机的更多菜单中新建隧道，\n远程服务就能在本地使用。')
              .fontSize(13.5)
              .lineHeight(21.5)
              .fontColor($r('app.color.text_2'))
              .textAlign(TextAlign.Center)
              .margin({ top: 6, bottom: 22 })
            Button('添加主机', { type: ButtonType.Capsule })
              .height(46)
              .padding({ left: 26, right: 26, top: 0, bottom: 0 })
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor($r('app.color.accent_solid'))
              .onClick(() => { AppStore.openAddHost(); })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .padding({ left: 20, right: 20, top: 0, bottom: 60 })
        } else {
          Scroll() {
            Column() {
              if (this.showRestore()) {
                this.RestoreBanner()
              }
              this.SearchArea()
              Row() {
                Row() {
                  Text(this.totalText()).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.text'))
                  Text(' 条隧道').fontSize(13).fontColor($r('app.color.text_2'))
                }
                .alignItems(VerticalAlign.Center)
                .padding({ left: 4 })
                this.WebChip()
                Blank()
                this.HbChip()
              }
              .width('100%')
              .padding({ left: 0, right: 0, top: 0, bottom: 4 })
              .alignItems(VerticalAlign.Center)

              this.Controls(false)

              if (this.totalVisible() === 0) {
                this.FilterEmpty()
              }
              if (this.version >= 0 && AppStore.gridCols >= 2) {
                this.GridCards(AppStore.gridCols)
                this.IntranetGrid(AppStore.gridCols)
              } else {
                ForEach(this.visibleTunnels(), (t: Tunnel) => {
                  TunnelCard({
                    tunnel: t,
                    hostName: AppStore.hostName(t.hostId),
                    onTap: () => { this.openTunnel(t); },
                    onQuick: () => { this.quickToggle(t); }
                  })
                  .margin({ bottom: 12 })
                }, (t: Tunnel) => t.id + '_' + this.filter + '_' + this.search + '_' + this.selectionKey() + '_' + this.version)
                ForEach(this.visibleIntranet(), (s: IntranetService) => {
                  this.IntranetListCard(s)
                }, (s: IntranetService) => 'il_' + s.id + '_' + this.filter + '_' + this.search + '_' + this.selectionKey() + '_' + this.version)
              }

              HintText({
                text: '带「网页」标签的隧道点开即用；其他服务请在本地通过 127.0.0.1:端口 连接。',
                topMargin: 4
              })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 4, bottom: 96 })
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
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const w: number = Number(newValue.width);
      if (w > 0) {
        AppStore.setWidth(w);
      }
    })
    .onClick(() => {
      this.handleRootClick();
    })
  }
}
