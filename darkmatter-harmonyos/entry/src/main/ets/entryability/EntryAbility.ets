import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { AppStore } from '../store/AppStore';
import { TunnelEngine } from '../services/TunnelEngine';
import { KeepAlive } from '../services/KeepAlive';
import { Net } from '../services/Net';
import { WebRuntime } from '../services/WebRuntime';
import { SystemBar } from '../services/SystemBar';

const DOMAIN = 0x0000;

function wideFor(widthPx: number, heightPx: number): boolean {
  let density = 1;
  try {
    density = display.getDefaultDisplaySync().densityPixels;
  } catch (e) {
    density = 1;
  }
  const w = widthPx / density;
  const h = heightPx / density;
  return w >= 840 || (w >= 720 && w > h * 1.25);
}

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private sizeListener: (size: window.Size) => void = (size: window.Size) => {
    AppStore.setWide(wideFor(size.width, size.height));
  };

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'wormhole', '%{public}s', 'Ability onCreate');
    AppStore.init(this.context);
    WebRuntime.init();
    TunnelEngine.startTicker();
    Net.startWatch(() => {
      TunnelEngine.onNetworkAvailable();
    }, () => {
      TunnelEngine.onNetworkLost();
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    AppStore.setSystemDark(newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'wormhole', '%{public}s', 'Ability onDestroy');
    AppStore.flushSave();
    KeepAlive.end();
    TunnelEngine.shutdown();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.watchWindowSize(windowStage);
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'wormhole', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'wormhole', 'Succeeded in loading the content.');
      if (this.mainWindow === null) {
        this.watchWindowSize(windowStage);
      }
    });
  }

  private watchWindowSize(windowStage: window.WindowStage): void {
    try {
      const win = windowStage.getMainWindowSync();
      this.mainWindow = win;
      SystemBar.attach(win);
      const rect = win.getWindowProperties().windowRect;
      AppStore.setWide(wideFor(rect.width, rect.height));
      win.on('windowSizeChange', this.sizeListener);
    } catch (e) {
    }
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow !== null) {
      try {
        this.mainWindow.off('windowSizeChange');
      } catch (e) {
      }
      this.mainWindow = null;
      SystemBar.detach();
    }
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'wormhole', '%{public}s', 'Ability onForeground');
    KeepAlive.end();
    Net.clearCache();
    WebRuntime.resume();
    TunnelEngine.resumeFromBackground();
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'wormhole', '%{public}s', 'Ability onBackground');
    AppStore.flushSave();
    WebRuntime.suspend();
    if (TunnelEngine.hasActive()) {
      KeepAlive.begin();
    } else {
      KeepAlive.end();
    }
  }
}
