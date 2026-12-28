import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;

/**
 * App-level ArkWeb policy and lifecycle hooks shared by every web tab.
 *
 * - Third-party cookies: ArkWeb defaults to false; cross-origin iframe logins
 *   embedded in local web UIs silently fail unless this is enabled.
 * - Background suspension: ArkWeb keeps timers running while the app is in the
 *   background, so local services keep polling (qBittorrent sync, DSH streams).
 *   onInactive() alone does not pause JavaScript; pauseAllTimers() does.
 */
export class WebRuntime {
  private static controllers: webview.WebviewController[] = [];

  /** Call once at ability creation and again once a Web component exists. */
  static init(): void {
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
      hilog.info(DOMAIN, 'wormhole', 'cookie policy: thirdParty=%{public}s',
        String(webview.WebCookieManager.isThirdPartyCookieAllowed()));
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, 'wormhole', 'cookie config failed: code=%{public}d msg=%{public}s', err.code, err.message);
    }
  }

  static register(c: webview.WebviewController): void {
    if (WebRuntime.controllers.indexOf(c) < 0) {
      WebRuntime.controllers.push(c);
    }
    // Re-apply once a Web component exists: the cookie manager may not be
    // ready yet at ability creation.
    WebRuntime.init();
  }

  static unregister(c: webview.WebviewController): void {
    const idx = WebRuntime.controllers.indexOf(c);
    if (idx >= 0) {
      WebRuntime.controllers.splice(idx, 1);
    }
  }

  /** App moved to background: stop web timers and animations. */
  static suspend(): void {
    for (let i = 0; i < WebRuntime.controllers.length; i++) {
      try {
        WebRuntime.controllers[i].onInactive();
      } catch (e) {
      }
    }
    try {
      webview.WebviewController.pauseAllTimers();
    } catch (e) {
    }
  }

  /** App returned to foreground: resume web timers and animations. */
  static resume(): void {
    try {
      webview.WebviewController.resumeAllTimers();
    } catch (e) {
    }
    for (let i = 0; i < WebRuntime.controllers.length; i++) {
      try {
        WebRuntime.controllers[i].onActive();
      } catch (e) {
      }
    }
  }
}
