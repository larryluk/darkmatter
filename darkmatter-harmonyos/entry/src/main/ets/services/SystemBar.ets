import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Theme } from './Theme';

const DOMAIN = 0x0000;

/**
 * Keeps the system status/navigation bar readable against the app theme.
 *
 * The system bar content color follows the system color mode, not the app's
 * `setColorMode` override, so a manually themed dark app on a light system
 * (or vice versa) ends up with dark icons on a dark background.
 */
export class SystemBar {
  private static win: window.Window | null = null;

  static attach(w: window.Window): void {
    SystemBar.win = w;
    SystemBar.apply();
  }

  static detach(): void {
    SystemBar.win = null;
  }

  static apply(): void {
    const w = SystemBar.win;
    if (w === null) {
      return;
    }
    const dark = Theme.dark;
    const bg = Theme.color('bg');
    const content = dark ? '#FFFFFF' : '#000000';
    try {
      w.setWindowSystemBarProperties({
        statusBarColor: bg,
        statusBarContentColor: content,
        navigationBarColor: bg,
        navigationBarContentColor: content,
        isStatusBarLightIcon: dark,
        isNavigationBarLightIcon: dark
      }).catch((e: BusinessError) => {
        hilog.warn(DOMAIN, 'wormhole', 'system bar sync failed: code=%{public}d msg=%{public}s', e.code, e.message);
      });
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, 'wormhole', 'system bar sync failed: code=%{public}d msg=%{public}s', err.code, err.message);
    }
  }
}
