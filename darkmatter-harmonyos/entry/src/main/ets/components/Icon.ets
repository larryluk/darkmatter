import { Theme } from '../services/Theme';

const ICON_PATHS: Map<string, string> = new Map<string, string>([
  ['menu', 'M4 7h16M4 12h16M4 17h16'],
  ['plus', 'M12 5v14M5 12h14'],
  ['back', 'M15 5l-7 7 7 7'],
  ['key', 'M4.5 15a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0 -7 0M10.5 12.5L19 4M16 7l2.5 2.5M13.5 9.5l2 2'],
  ['server', 'M4 6.6A1.6 1.6 0 0 1 5.6 5h12.8A1.6 1.6 0 0 1 20 6.6v2.8a1.6 1.6 0 0 1 -1.6 1.6H5.6A1.6 1.6 0 0 1 4 9.4zM4 14.6A1.6 1.6 0 0 1 5.6 13h12.8A1.6 1.6 0 0 1 20 14.6v2.8a1.6 1.6 0 0 1 -1.6 1.6H5.6A1.6 1.6 0 0 1 4 17.4zM7.6 8h0.01M7.6 16h0.01'],
  ['globe', 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0 -16 0M4 12h16M12 4c2.5 2.3 3.8 5 3.8 8s-1.3 5.7 -3.8 8c-2.5-2.3 -3.8-5 -3.8-8s1.3-5.7 3.8-8z'],
  ['refresh', 'M19 12a7.07 7.07 0 1 1 -2.07 -5.07M13 7h4V3'],
  ['copy', 'M11 9h6a2 2 0 0 1 2 2v6a2 2 0 0 1 -2 2h-6a2 2 0 0 1 -2 -2v-6a2 2 0 0 1 2 -2zM5 15V6.5A1.5 1.5 0 0 1 6.5 5H15'],
  ['eye', 'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM9.2 12a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0 -5.6 0'],
  ['eyeoff', 'M3 3l18 18M10.6 6.2A9.6 9.6 0 0 1 12 6c6 0 9.5 6 9.5 6a16 16 0 0 1 -3 3.6M6.5 8.4A16 16 0 0 0 2.5 12s3.5 6 9.5 6a9.4 9.4 0 0 0 4 -0.9'],
  ['check', 'M5 12.5l4.5 4.5L19 7.5'],
  ['chevr', 'M9 6l6 6-6 6'],
  ['pulse', 'M3 12h4l2-5 4 10 2-5h6'],
  ['arrow', 'M5 12h14M13 6l6 6-6 6'],
  ['trash', 'M4 7h16M9 7V5h6v2M6.5 7l0.8 12h9.4l0.8 -12'],
  ['stop', 'M8.5 6.5h7a2 2 0 0 1 2 2v7a2 2 0 0 1 -2 2h-7a2 2 0 0 1 -2 -2v-7a2 2 0 0 1 2 -2z'],
  ['play', 'M8 5.5v13l10-6.5z'],
  ['sun', 'M8.4 12a3.6 3.6 0 1 0 7.2 0a3.6 3.6 0 1 0 -7.2 0M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6L7 7M17 17l1.4 1.4M5.6 18.4L7 17M17 7l1.4 -1.4'],
  ['moon', 'M19.5 14.2A8 8 0 0 1 9.8 4.5a8 8 0 1 0 9.7 9.7z'],
  ['down', 'M12 4v11M7 10l5 5 5-5M5 19h14'],
  ['up', 'M12 15V4M7 9l5-5 5 5M5 19h14'],
  ['ext', 'M14 5h5v5M19 5l-8 8M18 14v4a1.5 1.5 0 0 1 -1.5 1.5h-10A1.5 1.5 0 0 1 5 18V8a1.5 1.5 0 0 1 1.5 -1.5H10'],
  ['link', 'M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0 -5.7 -5.7l-1 1M14 10a4 4 0 0 0 -5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1'],
  ['warn', 'M12 4.5l8.5 15h-17zM12 10v4M12 17h0.01'],
  ['folder', 'M5 5.5h4.2l1.8 2H19a1.5 1.5 0 0 1 1.5 1.5v8a1.5 1.5 0 0 1 -1.5 1.5H5A1.5 1.5 0 0 1 3.5 17V7A1.5 1.5 0 0 1 5 5.5z'],
  ['folderplus', 'M5 5.5h4.2l1.8 2H19a1.5 1.5 0 0 1 1.5 1.5v8a1.5 1.5 0 0 1 -1.5 1.5H5A1.5 1.5 0 0 1 3.5 17V7A1.5 1.5 0 0 1 5 5.5zM12 10.5v5M9.5 13h5'],
  ['doc', 'M8 3.5h6l4 4V19a1.5 1.5 0 0 1 -1.5 1.5h-9A1.5 1.5 0 0 1 6 19V5.5A1.5 1.5 0 0 1 7.5 4zM9 12.5h6M9 15.5h6'],
  ['image', 'M6 5h12a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2H6a2 2 0 0 1 -2 -2V7a2 2 0 0 1 2 -2zM7.5 10a1.5 1.5 0 1 0 3 0a1.5 1.5 0 1 0 -3 0M5 17l4.5 -4.5 3.5 3.5 2.5 -2.5 3.5 3.5'],
  ['archive', 'M4.5 8.5h15v10a1.5 1.5 0 0 1 -1.5 1.5H6a1.5 1.5 0 0 1 -1.5 -1.5zM3.5 4.5h17v4h-17zM10 12.5h4'],
  ['search', 'M5 11a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M15.5 15.5L20 20'],
  ['sliders', 'M4 7h9M17 7h3M4 17h3M11 17h9M13 7a2 2 0 1 0 4 0a2 2 0 1 0 -4 0M7 17a2 2 0 1 0 4 0a2 2 0 1 0 -4 0'],
  ['logo', 'M4.6 9h3.3a1.6 1.6 0 0 1 1.6 1.6v2.8a1.6 1.6 0 0 1 -1.6 1.6H4.6A1.6 1.6 0 0 1 3 13.4v-2.8A1.6 1.6 0 0 1 4.6 9zM16.1 9h3.3A1.6 1.6 0 0 1 21 10.6v2.8a1.6 1.6 0 0 1 -1.6 1.6h-3.3a1.6 1.6 0 0 1 -1.6 -1.6v-2.8A1.6 1.6 0 0 1 16.1 9zM9.5 12h5'],
  ['more', 'M5 12h0.01M12 12h0.01M19 12h0.01'],
  ['close', 'M6 6l12 12M18 6L6 18'],
  ['dchev', 'M6 9l6 6 6-6'],
]);

@Component
export struct Icon {
  @Prop name: string = 'server';
  @Prop px: number = 22;
  @Prop color: string = 'text';
  @StorageLink('appVersion') @Watch('onVersion') version: number = 0;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private lastColor: string = '';

  onVersion(): void {
    if (!this.ready) {
      return;
    }
    const next = Theme.color(this.color);
    if (next !== this.lastColor) {
      this.draw();
    }
  }

  private draw(): void {
    const s = this.px;
    const c = Theme.color(this.color);
    this.lastColor = c;
    const ctx = this.ctx;
    try {
      // Canvas 2D drawing units are physical pixels on HarmonyOS; convert vp to px.
      const density = this.getUIContext().vp2px(1);
      const side = s * density;
      ctx.reset();
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.clearRect(0, 0, side, side);
      ctx.scale(side / 24, side / 24);
      // Canvas path coords are px, but lineWidth is vp and is also scaled by the CTM.
      ctx.lineWidth = 1.7 / density;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.strokeStyle = c;
      ctx.fillStyle = c;
      if (this.name === 'more') {
        ctx.lineWidth = 3.0 / density;
      }
      const d = ICON_PATHS.get(this.name) ?? ICON_PATHS.get('server') ?? '';
      const path = new Path2D(d);
      ctx.stroke(path);
    } catch (e) {
    }
  }

  build() {
    Canvas(this.ctx)
      .width(this.px)
      .height(this.px)
      .backgroundColor(Color.Transparent)
      .accessibilityLevel('no')
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
  }
}
