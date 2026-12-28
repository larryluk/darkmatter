function buildLight(): Map<string, string> {
  const m = new Map<string, string>();
  m.set('bg', '#F3F4F6');
  m.set('surface', '#FFFFFF');
  m.set('surface_2', '#F3F4F6');
  m.set('surface_3', '#E7EAEE');
  m.set('line', '#E4E7EB');
  m.set('line_2', '#D3D8DE');
  m.set('text', '#15181C');
  m.set('text_2', '#56606B');
  m.set('text_3', '#66707C');
  m.set('accent', '#0A59F7');
  m.set('accent_solid', '#0A59F7');
  m.set('accent_soft', '#E8EFFE');
  m.set('ok', '#07733D');
  m.set('ok_dot', '#10A35C');
  m.set('ok_soft', '#E3F5EB');
  m.set('warn', '#8F5300');
  m.set('warn_dot', '#D98A00');
  m.set('warn_soft', '#FDF1DC');
  m.set('danger', '#BF3030');
  m.set('danger_soft', '#FCE9E9');
  m.set('seg_on', '#FFFFFF');
  m.set('scrim', '#610F1216');
  m.set('toast_bg', '#1B1F24');
  m.set('toast_fg', '#FFFFFF');
  m.set('white', '#FFFFFF');
  return m;
}

function buildDark(): Map<string, string> {
  const m = new Map<string, string>();
  m.set('bg', '#0D0F12');
  m.set('surface', '#16191D');
  m.set('surface_2', '#1E2227');
  m.set('surface_3', '#2A2F36');
  m.set('line', '#262B31');
  m.set('line_2', '#363C45');
  m.set('text', '#E9ECEF');
  m.set('text_2', '#9BA5B1');
  m.set('text_3', '#7C8693');
  m.set('accent', '#5B93FF');
  m.set('accent_solid', '#2F6FF0');
  m.set('accent_soft', '#172744');
  m.set('ok', '#34C77B');
  m.set('ok_dot', '#34C77B');
  m.set('ok_soft', '#12291E');
  m.set('warn', '#F0A43A');
  m.set('warn_dot', '#F0A43A');
  m.set('warn_soft', '#2C2212');
  m.set('danger', '#F26D6D');
  m.set('danger_soft', '#2E1A1A');
  m.set('seg_on', '#2C323A');
  m.set('scrim', '#94000000');
  m.set('toast_bg', '#E9ECEF');
  m.set('toast_fg', '#111418');
  m.set('white', '#FFFFFF');
  return m;
}

const LIGHT_MAP: Map<string, string> = buildLight();
const DARK_MAP: Map<string, string> = buildDark();

export class Theme {
  static dark: boolean = false;

  static setDark(value: boolean): void {
    Theme.dark = value;
  }

  static color(token: string): string {
    if (token.startsWith('#')) {
      return token;
    }
    const map = Theme.dark ? DARK_MAP : LIGHT_MAP;
    const value = map.get(token);
    return value ? value : '#000000';
  }
}
