import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const CANCEL_MARGIN_MS = 1000;

/**
 * Keeps the process runnable for a short window after the app goes to the
 * background by requesting a transient task (requestSuspendDelay), and
 * cancels it before the system-imposed deadline.
 */
export class KeepAlive {
  private static requestId: number = -1;
  private static timer: number = -1;
  private static gen: number = 0;

  static isActive(): boolean {
    return KeepAlive.requestId !== -1;
  }

  static begin(): void {
    if (KeepAlive.requestId !== -1) {
      return;
    }
    const gen = KeepAlive.gen + 1;
    KeepAlive.gen = gen;
    try {
      const info = backgroundTaskManager.requestSuspendDelay('保持 SSH 隧道连接', () => {
        if (KeepAlive.gen !== gen) {
          return;
        }
        hilog.info(DOMAIN, 'wormhole', '%{public}s', 'Transient task timeout callback');
        KeepAlive.end();
      });
      KeepAlive.requestId = info.requestId;
      const delay = info.actualDelayTime > CANCEL_MARGIN_MS
        ? info.actualDelayTime - CANCEL_MARGIN_MS : info.actualDelayTime;
      hilog.info(DOMAIN, 'wormhole', 'Transient task granted: id=%{public}d delay=%{public}dms',
        info.requestId, info.actualDelayTime);
      KeepAlive.timer = setTimeout(() => {
        if (KeepAlive.gen !== gen) {
          return;
        }
        hilog.info(DOMAIN, 'wormhole', '%{public}s', 'Transient task window ending, cancelling');
        KeepAlive.end();
      }, Math.max(delay, 0));
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, 'wormhole', 'requestSuspendDelay failed: code=%{public}d msg=%{public}s',
        err.code, err.message);
    }
  }

  static end(): void {
    KeepAlive.gen++;
    if (KeepAlive.timer !== -1) {
      clearTimeout(KeepAlive.timer);
      KeepAlive.timer = -1;
    }
    const id = KeepAlive.requestId;
    KeepAlive.requestId = -1;
    if (id === -1) {
      return;
    }
    try {
      backgroundTaskManager.cancelSuspendDelay(id);
      hilog.info(DOMAIN, 'wormhole', 'Transient task cancelled: id=%{public}d', id);
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, 'wormhole', 'cancelSuspendDelay failed: code=%{public}d msg=%{public}s',
        err.code, err.message);
    }
  }
}
