import { image } from '@kit.ImageKit';

export class WebTabs {
  private static snaps: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private static titles: Map<string, string> = new Map<string, string>();
  private static urls: Map<string, string> = new Map<string, string>();

  static snapshot(id: string): image.PixelMap | null {
    const p = WebTabs.snaps.get(id);
    return p === undefined ? null : p;
  }

  static setSnapshot(id: string, pm: image.PixelMap): void {
    WebTabs.snaps.set(id, pm);
  }

  static title(id: string): string {
    const t = WebTabs.titles.get(id);
    return t === undefined ? '' : t;
  }

  static setTitle(id: string, title: string): void {
    if (title.length > 0) {
      WebTabs.titles.set(id, title);
    }
  }

  static url(id: string): string {
    const u = WebTabs.urls.get(id);
    return u === undefined ? '' : u;
  }

  static setUrl(id: string, url: string): void {
    if (url.length > 0) {
      WebTabs.urls.set(id, url);
    }
  }

  static clear(id: string): void {
    WebTabs.snaps.delete(id);
    WebTabs.titles.delete(id);
    WebTabs.urls.delete(id);
  }

  static prune(valid: string[]): void {
    const drop: string[] = [];
    WebTabs.snaps.forEach((_v: image.PixelMap, k: string) => {
      if (valid.indexOf(k) < 0) {
        drop.push(k);
      }
    });
    for (let i = 0; i < drop.length; i++) {
      WebTabs.clear(drop[i]);
    }
  }
}
