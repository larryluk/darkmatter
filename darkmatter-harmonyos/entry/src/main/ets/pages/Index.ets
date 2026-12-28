import { AppStore } from '../store/AppStore';
import { HomePage } from '../views/HomePage';
import { DrawerPanel } from '../views/Drawer';
import { AddHostPage } from '../views/AddHostPage';
import { AddIntranetPage } from '../views/AddIntranetPage';
import { RulesPage } from '../views/RulesPage';
import { DetailPage } from '../views/DetailPage';
import { WebWorkspace } from '../views/WebWorkspace';
import { KeysPage } from '../views/KeysPage';
import { PubKeyPage } from '../views/PubKeyPage';
import { SettingsPage } from '../views/SettingsPage';
import { SessionsPage } from '../views/SessionsPage';
import { SheetLayer } from '../components/Sheets';
import { SidePanel } from '../views/SidePanel';
import { Icon } from '../components/Icon';
import { HostKeySheet } from '../components/HostKeySheet';
import { display } from '@kit.ArkUI';

@Entry
@Component
struct Index {
  @StorageLink('appVersion') version: number = 0;
  @State fabX: number = -1;
  @State fabY: number = -1;
  @State fabW: number = 0;
  @State fabH: number = 0;
  private fabMoved: boolean = false;
  private fabStartX: number = 0;
  private fabStartY: number = 0;
  private pathStack: NavPathStack = new NavPathStack();

  aboutToAppear(): void {
    AppStore.navStack = this.pathStack;
    try {
      const d = display.getDefaultDisplaySync();
      this.fabW = d.width / d.densityPixels;
      this.fabH = d.height / d.densityPixels;
    } catch (e) {
    }
    AppStore.bump();
  }

  onBackPress(): boolean {
    if (AppStore.sheet !== '') {
      AppStore.closeSheet();
      return true;
    }
    if (AppStore.drawerOpen) {
      AppStore.closeDrawer();
      return true;
    }
    if (AppStore.webOpen) {
      AppStore.closeWebWorkspace();
      return true;
    }
    return false;
  }

  @Builder
  pageMap(name: string) {
    if (name === 'addHost') {
      NavDestination() {
        AddHostPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    } else if (name === 'addIntranet') {
      NavDestination() {
        AddIntranetPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    } else if (name === 'rules') {
      NavDestination() {
        RulesPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    } else if (name === 'detail') {
      NavDestination() {
        DetailPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    } else if (name === 'keys') {
      NavDestination() {
        KeysPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    } else if (name === 'pubkey') {
      NavDestination() {
        PubKeyPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    } else if (name === 'settings') {
      NavDestination() {
        SettingsPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    } else if (name === 'sessions') {
      NavDestination() {
        SessionsPage()
      }
      .hideTitleBar(true)
      .backgroundColor($r('app.color.bg'))
    }
  }

  private fabMaxX(): number {
    return Math.max(16, this.fabW - 16 - 56);
  }

  private fabMaxY(): number {
    return Math.max(16, this.fabH - 24 - 56);
  }

  private fabXPos(): number {
    if (this.fabMoved) {
      return this.fabX;
    }
    return this.fabMaxX();
  }

  private fabYPos(): number {
    if (this.version < 0) {
      return 24;
    }
    if (this.fabMoved) {
      return this.fabY;
    }
    return this.fabMaxY();
  }

  private clampFab(): void {
    this.fabX = Math.min(Math.max(this.fabX, 16), this.fabMaxX());
    this.fabY = Math.min(Math.max(this.fabY, 16), this.fabMaxY());
  }

  @Builder
  fabLayer() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.fabW > 0) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Row() {
          Icon({ name: 'globe', px: 24, color: 'accent' })
        }
        .width(56)
        .height(56)
        .borderRadius(28)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundColor($r('app.color.surface'))
        .border({ width: 1, color: $r('app.color.line') })
        .shadow({ radius: 14, color: '#22000000', offsetX: 0, offsetY: 4 })
        if (this.version >= 0 && AppStore.webServiceCount() > 0) {
          Stack() {
            Text('' + (this.version >= 0 ? AppStore.webServiceCount() : 0))
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('white')
          }
          .width(20)
          .height(20)
          .borderRadius(10)
          .backgroundColor($r('app.color.accent_solid'))
          .border({ width: 2, color: $r('app.color.surface') })
          .offset({ x: 2, y: -2 })
          .hitTestBehavior(HitTestMode.None)
        }
      }
      .width(56)
      .height(56)
      .position({ x: this.fabXPos(), y: this.fabYPos() })
      .accessibilityText('网页服务工作区，' + (this.version >= 0 ? AppStore.webServiceCount() : 0) + ' 个可用')
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        if (AppStore.webTabs.length > 0) {
          AppStore.openWebWorkspace();
        } else {
          AppStore.openSheet('webservices');
        }
      })
      .gesture(
        PanGesture({ direction: PanDirection.All, distance: 4 })
          .onActionStart(() => {
            this.fabStartX = this.fabXPos();
            this.fabStartY = this.fabYPos();
          })
          .onActionUpdate((event: GestureEvent) => {
            this.fabMoved = true;
            this.fabX = Math.min(Math.max(this.fabStartX + event.offsetX, 16), this.fabMaxX());
            this.fabY = Math.min(Math.max(this.fabStartY + event.offsetY, 16), this.fabMaxY());
          })
          .onActionEnd(() => {
            this.fabX = this.fabX <= (this.fabMaxX() + 16) / 2 ? 16 : this.fabMaxX();
          })
      )
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const w = Number(newValue.width);
      const h = Number(newValue.height);
      if (!isNaN(w) && w > 0) {
        this.fabW = w;
      }
      if (!isNaN(h) && h > 0) {
        this.fabH = h;
      }
      if (this.fabMoved) {
        this.clampFab();
      }
    })
  }

  @Builder
  mainNav() {
    Navigation(this.pathStack) {
      HomePage()
    }
    .navDestination(this.pageMap)
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }

  build() {
    Stack() {
      if (this.version >= 0 && AppStore.wide) {
        Row() {
          SidePanel()
          Column() {
            this.mainNav()
          }
          .layoutWeight(1)
          .height('100%')
          .backgroundColor($r('app.color.bg'))
        }
        .width('100%')
        .height('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        this.mainNav()
      }

      if (this.version >= 0 && AppStore.webMounted && AppStore.webTabs.length > 0) {
        WebWorkspace()
      }
      if (this.version >= 0 && AppStore.showFab()) {
        this.fabLayer()
      }
      if (this.version >= 0 && !AppStore.wide && AppStore.drawerOpen) {
        DrawerPanel()
      }
      if (this.version >= 0 && AppStore.sheet !== '') {
        SheetLayer()
      }
      if (this.version >= 0 && AppStore.hostKeyPrompt !== null) {
        HostKeySheet()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
