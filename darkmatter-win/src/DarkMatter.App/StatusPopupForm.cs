using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Windows.Forms;
using DarkMatter.Core;

namespace DarkMatter.App
{
    /// <summary>
    /// Borderless tray status popover mirroring StatusPopoverViewController.swift:
    /// header (icon + title + summary), separator, scrollable tunnel list (max 5 visible rows),
    /// batch bar, separator, footer. Layout is scaled from 96-DPI pixel units.
    /// </summary>
    internal sealed class StatusPopupForm : Form
    {
        private const int MaxVisibleRows = 5;

        private readonly float _scale;
        private readonly string _fontFamily;
        private readonly Bitmap _appIcon;
        private readonly Panel _root;
        private readonly ToolTip _toolTip;
        private Font _fTitle;
        private Font _fSummary;
        private Font _fRowTitle;
        private Font _fRowDetail;
        private Font _fRowStatus;
        private Font _fDot;
        private Font _fEmptyTitle;
        private Font _fEmptySub;
        private Font _fButton;
        private Palette _pal;
        private bool _dark;

        public Action<string> OnToggleTunnel;
        public Action OnStartAll;
        public Action OnStopAll;
        public Action OnOpenWindow;
        public Action OnQuit;
        public event EventHandler Deactivated;

        private sealed class Palette
        {
            public Color Background;
            public Color Text;
            public Color Secondary;
            public Color Tertiary;
            public Color Divider;
            public Color Blue;
            public Color Green;
            public Color Orange;
            public Color ButtonBg;
            public Color ButtonBorder;
            public Color ButtonHover;
        }

        private sealed class RowStyle
        {
            public string StatusText;
            public Color Tint;
            public string ButtonTitle;
            public bool ButtonEnabled;
        }

        public StatusPopupForm()
        {
            _scale = ComputeScale();
            _fontFamily = PickFontFamily();
            _appIcon = LoadAppIcon();
            _pal = PaletteFor(false);
            _dark = false;

            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            TopMost = true;
            StartPosition = FormStartPosition.Manual;
            AutoScaleMode = AutoScaleMode.None;
            KeyPreview = true;
            DoubleBuffered = true;
            Text = "暗物质";
            try { Icon = AppIconProvider.LoadIcon(); } catch { }

            _root = new Panel();
            _root.Dock = DockStyle.Fill;
            _root.BackColor = _pal.Background;
            Controls.Add(_root);

            _toolTip = new ToolTip();
            _toolTip.InitialDelay = 400;
            _toolTip.ReshowDelay = 100;
            _toolTip.ShowAlways = true;

            CreateFonts();
            BackColor = _pal.Background;
            ClientSize = new Size(S(380), S(140));
        }

        private static float ComputeScale()
        {
            try
            {
                using (var g = Graphics.FromHwnd(IntPtr.Zero))
                {
                    var dpi = g.DpiX;
                    if (dpi >= 96f && dpi <= 480f) return dpi / 96f;
                }
            }
            catch { }
            return 1f;
        }

        private static string PickFontFamily()
        {
            var wanted = new[] { "Microsoft YaHei UI", "Microsoft YaHei", "微软雅黑" };
            foreach (var name in wanted)
            {
                try
                {
                    using (var f = new Font(name, 10f))
                    {
                        if (string.Equals(f.FontFamily.Name, name, StringComparison.OrdinalIgnoreCase)) return name;
                    }
                }
                catch { }
            }
            try { return SystemFonts.MessageBoxFont.FontFamily.Name; } catch { return "Microsoft Sans Serif"; }
        }

        private static Bitmap LoadAppIcon()
        {
            try
            {
                var baseDir = AppDomain.CurrentDomain.BaseDirectory;
                var candidates = new[]
                {
                    Path.Combine(baseDir, "ui", "logo.png"),
                    Path.Combine(baseDir, "Resources", "ui", "logo.png")
                };
                foreach (var path in candidates)
                {
                    if (!File.Exists(path)) continue;
                    using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                    {
                        using (var img = Image.FromStream(fs))
                        {
                            return new Bitmap(img);
                        }
                    }
                }
            }
            catch { }
            try
            {
                using (var ic = AppIconProvider.LoadIcon())
                {
                    return ic.ToBitmap();
                }
            }
            catch { }
            return new Bitmap(30, 30);
        }

        private int S(float v)
        {
            return (int)Math.Round(v * _scale);
        }

        private Font MakeFont(float px, FontStyle style)
        {
            return new Font(_fontFamily, Math.Max(1f, px * _scale), style, GraphicsUnit.Pixel);
        }

        private void CreateFonts()
        {
            _fTitle = MakeFont(15f, FontStyle.Bold);
            _fSummary = MakeFont(11f, FontStyle.Regular);
            _fRowTitle = MakeFont(13f, FontStyle.Bold);
            _fRowDetail = MakeFont(11f, FontStyle.Regular);
            _fRowStatus = MakeFont(11f, FontStyle.Regular);
            _fDot = MakeFont(9f, FontStyle.Regular);
            _fEmptyTitle = MakeFont(13f, FontStyle.Bold);
            _fEmptySub = MakeFont(11f, FontStyle.Regular);
            _fButton = MakeFont(12f, FontStyle.Regular);
        }

        private void DisposeFonts()
        {
            var fonts = new[] { _fTitle, _fSummary, _fRowTitle, _fRowDetail, _fRowStatus, _fDot, _fEmptyTitle, _fEmptySub, _fButton };
            foreach (var f in fonts)
            {
                if (f == null) continue;
                try { f.Dispose(); } catch { }
            }
            _fTitle = _fSummary = _fRowTitle = _fRowDetail = _fRowStatus = _fDot = _fEmptyTitle = _fEmptySub = _fButton = null;
        }

        private static Palette PaletteFor(bool dark)
        {
            if (dark)
            {
                return new Palette
                {
                    Background = Color.FromArgb(0x2B, 0x2B, 0x2E),
                    Text = Color.FromArgb(0xFF, 0xFF, 0xFF),
                    Secondary = Color.FromArgb(0xA1, 0xA1, 0xA6),
                    Tertiary = Color.FromArgb(0x7C, 0x7C, 0x82),
                    Divider = Color.FromArgb(0x3F, 0x3F, 0x44),
                    Blue = Color.FromArgb(0x0A, 0x84, 0xFF),
                    Green = Color.FromArgb(0x30, 0xD1, 0x58),
                    Orange = Color.FromArgb(0xFF, 0x9F, 0x0A),
                    ButtonBg = Color.FromArgb(0x3A, 0x3A, 0x3C),
                    ButtonBorder = Color.FromArgb(0x58, 0x58, 0x5C),
                    ButtonHover = Color.FromArgb(0x48, 0x48, 0x4C)
                };
            }
            return new Palette
            {
                Background = Color.FromArgb(0xF6, 0xF6, 0xF8),
                Text = Color.FromArgb(0x1D, 0x1D, 0x1F),
                Secondary = Color.FromArgb(0x6E, 0x6E, 0x73),
                Tertiary = Color.FromArgb(0xA1, 0xA1, 0xA6),
                Divider = Color.FromArgb(0xDD, 0xDD, 0xE1),
                Blue = Color.FromArgb(0x00, 0x7A, 0xFF),
                Green = Color.FromArgb(0x34, 0xC7, 0x59),
                Orange = Color.FromArgb(0xFF, 0x95, 0x00),
                ButtonBg = Color.FromArgb(0xFF, 0xFF, 0xFF),
                ButtonBorder = Color.FromArgb(0xD1, 0xD1, 0xD6),
                ButtonHover = Color.FromArgb(0xEE, 0xEE, 0xF0)
            };
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                cp.ExStyle |= 0x00000080; // WS_EX_TOOLWINDOW: keep out of Alt+Tab
                cp.ClassStyle |= 0x00020000; // CS_DROPSHADOW
                return cp;
            }
        }

        protected override void OnDeactivate(EventArgs e)
        {
            base.OnDeactivate(e);
            try { if (Visible && !Disposing) Hide(); } catch { }
            var h = Deactivated;
            if (h != null) { try { h(this, EventArgs.Empty); } catch { } }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                Hide();
                return;
            }
            base.OnFormClosing(e);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            base.OnKeyDown(e);
            if (e.KeyCode == Keys.Escape)
            {
                e.Handled = true;
                Hide();
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                try { _toolTip.Dispose(); } catch { }
                DisposeFonts();
                try { if (_appIcon != null) _appIcon.Dispose(); } catch { }
            }
            base.Dispose(disposing);
        }

        private Label MakeLabel(string text, Font font, Color color)
        {
            var l = new Label();
            l.Text = text ?? "";
            l.Font = font;
            l.ForeColor = color;
            l.BackColor = _pal.Background;
            l.AutoSize = false;
            l.AutoEllipsis = true;
            l.UseMnemonic = false;
            l.TextAlign = ContentAlignment.MiddleLeft;
            l.Margin = Padding.Empty;
            l.Padding = Padding.Empty;
            return l;
        }

        private Button MakeButton(string text, int width, int height)
        {
            var b = new Button();
            b.Text = text ?? "";
            b.Font = _fButton;
            b.FlatStyle = FlatStyle.Flat;
            b.UseVisualStyleBackColor = false;
            b.BackColor = _pal.ButtonBg;
            b.ForeColor = _pal.Text;
            b.FlatAppearance.BorderSize = 1;
            b.FlatAppearance.BorderColor = _pal.ButtonBorder;
            b.FlatAppearance.MouseOverBackColor = _pal.ButtonHover;
            b.FlatAppearance.MouseDownBackColor = _pal.ButtonHover;
            b.TabStop = false;
            b.Cursor = Cursors.Hand;
            b.SetBounds(0, 0, width, height);
            return b;
        }

        /// <summary>Rebuild the popup content from the current snapshot, busy set and pending UI actions.</summary>
        public void Render(Snapshot snapshot, HashSet<string> busy, Dictionary<string, string> pending, bool dark)
        {
            if (snapshot == null) return;
            if (busy == null) busy = new HashSet<string>();
            if (pending == null) pending = new Dictionary<string, string>();

            _dark = dark;
            _pal = PaletteFor(dark);
            BackColor = _pal.Background;
            _root.BackColor = _pal.Background;
            _root.SuspendLayout();
            try
            {
                var old = new List<Control>();
                foreach (Control c in _root.Controls) old.Add(c);
                _root.Controls.Clear();
                foreach (var c in old) { try { c.Dispose(); } catch { } }

                var width = S(380);
                var padX = S(16);
                var padY = S(14);
                var gap = S(10);
                var contentW = width - padX * 2;
                var hosts = snapshot.Hosts ?? new List<Host>();
                var tunnels = snapshot.Tunnels ?? new List<Tunnel>();

                var headerH = S(38);
                var sepH = Math.Max(1, S(1));
                var footerH = S(28);
                var y = padY;

                var header = BuildHeader(hosts.Count, tunnels, contentW);
                Place(header, padX, y, contentW, headerH);
                y += headerH + gap;

                PlaceSeparator(padX, y, contentW, sepH);
                y += sepH + gap;

                if (tunnels.Count == 0)
                {
                    var emptyH = S(65);
                    Place(BuildEmpty(contentW), padX, y, contentW, emptyH);
                    y += emptyH + gap;
                }
                else
                {
                    var rowH = S(58);
                    var visible = Math.Min(tunnels.Count, MaxVisibleRows);
                    var listH = visible * rowH;
                    Place(BuildTunnelList(hosts, tunnels, busy, pending, contentW, rowH), padX, y, contentW, listH);
                    y += listH + gap;

                    var batchH = S(26);
                    Place(BuildBatchBar(tunnels, busy, pending, contentW, batchH), padX, y, contentW, batchH);
                    y += batchH + gap;
                }

                PlaceSeparator(padX, y, contentW, sepH);
                y += sepH + gap;

                Place(BuildFooter(contentW, footerH), padX, y, contentW, footerH);
                y += footerH;

                var totalH = Math.Max(S(140), y + padY);
                _root.Size = new Size(width, totalH);
                ClientSize = new Size(width, totalH);
            }
            finally
            {
                _root.ResumeLayout(false);
            }
        }

        private void Place(Control c, int x, int y, int w, int h)
        {
            c.Location = new Point(x, y);
            c.Size = new Size(w, h);
            _root.Controls.Add(c);
        }

        private void PlaceSeparator(int x, int y, int w, int h)
        {
            var sep = new Panel();
            sep.BackColor = _pal.Divider;
            sep.SetBounds(x, y, w, h);
            _root.Controls.Add(sep);
        }

        private Control BuildHeader(int hostCount, List<Tunnel> tunnels, int contentW)
        {
            var panel = new Panel();
            panel.BackColor = _pal.Background;

            var headerH = S(38);
            var iconSize = S(30);
            var icon = new PictureBox();
            icon.SizeMode = PictureBoxSizeMode.Zoom;
            icon.BackColor = _pal.Background;
            icon.Image = _appIcon;
            icon.SetBounds(0, (headerH - iconSize) / 2, iconSize, iconSize);
            panel.Controls.Add(icon);

            var running = 0;
            foreach (var t in tunnels) if (t.Status == "up") running++;

            var title = MakeLabel("暗物质", _fTitle, _pal.Text);
            title.SetBounds(S(40), 0, Math.Max(1, contentW - S(40)), S(21));
            panel.Controls.Add(title);

            var parts = new List<string>();
            parts.Add(hostCount.ToString(CultureInfo.InvariantCulture) + " 台主机");
            parts.Add(tunnels.Count.ToString(CultureInfo.InvariantCulture) + " 条隧道");
            if (tunnels.Count > 0) parts.Add(running.ToString(CultureInfo.InvariantCulture) + " 运行中");
            var summary = MakeLabel(string.Join(" · ", parts.ToArray()), _fSummary, _pal.Secondary);
            summary.SetBounds(S(40), S(21), Math.Max(1, contentW - S(40)), S(15));
            panel.Controls.Add(summary);
            return panel;
        }

        private Control BuildEmpty(int contentW)
        {
            var panel = new Panel();
            panel.BackColor = _pal.Background;
            var title = MakeLabel("还没有隧道", _fEmptyTitle, _pal.Text);
            title.TextAlign = ContentAlignment.MiddleCenter;
            title.SetBounds(0, S(14), contentW, S(18));
            panel.Controls.Add(title);
            var sub = MakeLabel("打开主窗口添加主机和映射", _fEmptySub, _pal.Secondary);
            sub.TextAlign = ContentAlignment.MiddleCenter;
            sub.SetBounds(0, S(14) + S(18) + S(4), contentW, S(15));
            panel.Controls.Add(sub);
            return panel;
        }

        private Control BuildTunnelList(List<Host> hosts, List<Tunnel> tunnels, HashSet<string> busy, Dictionary<string, string> pending, int contentW, int rowH)
        {
            var scroll = new Panel();
            scroll.BackColor = _pal.Background;
            scroll.AutoScroll = true;
            scroll.AutoScrollMinSize = new Size(0, tunnels.Count * rowH);
            var scrollbar = tunnels.Count > MaxVisibleRows ? S(SystemInformation.VerticalScrollBarWidth) : 0;
            var rowW = Math.Max(S(120), contentW - scrollbar);
            for (var i = 0; i < tunnels.Count; i++)
            {
                var t = tunnels[i];
                var hostName = "未知主机";
                foreach (var h in hosts)
                {
                    if (h.Id == t.HostId)
                    {
                        hostName = h.Name ?? "";
                        break;
                    }
                }
                string pend = null;
                pending.TryGetValue(t.Id, out pend);
                var row = BuildTunnelRow(t, hostName, busy.Contains(t.Id), pend, rowW, rowH);
                row.Location = new Point(0, i * rowH);
                scroll.Controls.Add(row);
            }
            return scroll;
        }

        private RowStyle Appearance(Tunnel t, bool busy, string pending)
        {
            if (pending == "start" || (busy && t.Status != "up"))
            {
                return new RowStyle { StatusText = "正在启动…", Tint = _pal.Blue, ButtonTitle = "处理中", ButtonEnabled = false };
            }
            if (pending == "stop" || (busy && t.Status == "up"))
            {
                return new RowStyle { StatusText = "正在停止…", Tint = _pal.Orange, ButtonTitle = "处理中", ButtonEnabled = false };
            }
            if (t.Status == "up")
            {
                var text = "已连接";
                if (t.Probe == "pending")
                {
                    text += " · 探测中…";
                }
                else
                {
                    if (t.Ms > 0) text += " · " + t.Ms.ToString(CultureInfo.InvariantCulture) + " ms";
                    if (t.Web != null) text += " · 网页 · " + (t.Web.Title ?? "");
                }
                return new RowStyle { StatusText = text, Tint = _pal.Green, ButtonTitle = "停止", ButtonEnabled = true };
            }
            if (t.Status == "down")
            {
                var text = "已断开";
                if (!string.IsNullOrEmpty(t.LastError)) text += " · " + t.LastError;
                else if (t.RetryEnabled) text += " · 自动重连中";
                return new RowStyle { StatusText = text, Tint = _pal.Orange, ButtonTitle = "启动", ButtonEnabled = true };
            }
            return new RowStyle { StatusText = "已停止", Tint = _pal.Tertiary, ButtonTitle = "启动", ButtonEnabled = true };
        }

        private Panel BuildTunnelRow(Tunnel t, string hostName, bool busy, string pending, int rowW, int rowH)
        {
            var row = new Panel();
            row.BackColor = _pal.Background;
            row.Size = new Size(rowW, rowH);
            var style = Appearance(t, busy, pending);

            var dotH = S(14);
            var dot = MakeLabel("●", _fDot, style.Tint);
            dot.TextAlign = ContentAlignment.MiddleCenter;
            dot.AutoEllipsis = false;
            dot.SetBounds(S(2), (rowH - dotH) / 2, S(10), dotH);
            row.Controls.Add(dot);

            var btnW = S(56);
            var btnH = S(24);
            var btnX = rowW - S(2) - btnW;
            var infoX = S(18);
            var infoW = Math.Max(S(40), btnX - S(10) - infoX);

            var displayName = DMDisplayNames.TunnelDisplayName(t);
            var title = MakeLabel(string.IsNullOrEmpty(displayName) ? hostName : displayName, _fRowTitle, _pal.Text);
            title.SetBounds(infoX, S(6), infoW, S(18));
            row.Controls.Add(title);

            var remote = string.IsNullOrEmpty(t.Rhost) ? "127.0.0.1" : t.Rhost;
            var detail = remote + ":" + t.Rp.ToString(CultureInfo.InvariantCulture) + " → 本地 :" + t.Lp.ToString(CultureInfo.InvariantCulture);
            if (t.Lan) detail += " · 局域网";
            var detailLabel = MakeLabel(detail, _fRowDetail, _pal.Secondary);
            detailLabel.SetBounds(infoX, S(23), infoW, S(15));
            row.Controls.Add(detailLabel);

            var status = MakeLabel(style.StatusText, _fRowStatus, style.Tint);
            status.SetBounds(infoX, S(39), infoW, S(15));
            row.Controls.Add(status);
            if (!string.IsNullOrEmpty(t.LastError)) _toolTip.SetToolTip(status, t.LastError);

            var btn = MakeButton(style.ButtonTitle, btnW, btnH);
            btn.SetBounds(btnX, (rowH - btnH) / 2, btnW, btnH);
            btn.Enabled = style.ButtonEnabled;
            _toolTip.SetToolTip(btn, style.ButtonTitle == "停止" ? ("停止 " + hostName + " 的隧道") : ("启动 " + hostName + " 的隧道"));
            var tunnelId = t.Id;
            btn.Click += delegate
            {
                var cb = OnToggleTunnel;
                if (cb != null) cb(tunnelId);
            };
            row.Controls.Add(btn);
            return row;
        }

        private Control BuildBatchBar(List<Tunnel> tunnels, HashSet<string> busy, Dictionary<string, string> pending, int contentW, int barH)
        {
            var hasStartable = false;
            var hasStoppable = false;
            foreach (var t in tunnels)
            {
                string pv = null;
                pending.TryGetValue(t.Id, out pv);
                if (t.Status != "up" && !busy.Contains(t.Id) && pv == null) hasStartable = true;
                if (t.Status != "off" || pv == "start") hasStoppable = true;
            }
            var panel = new Panel();
            panel.BackColor = _pal.Background;
            var btnH = S(24);
            var btnW = S(72);
            var y = (barH - btnH) / 2;
            var start = MakeButton("全部启动", btnW, btnH);
            start.Enabled = hasStartable;
            start.SetBounds(0, y, btnW, btnH);
            _toolTip.SetToolTip(start, "启动所有已停止的隧道");
            start.Click += delegate { var cb = OnStartAll; if (cb != null) cb(); };
            panel.Controls.Add(start);

            var stop = MakeButton("全部停止", btnW, btnH);
            stop.Enabled = hasStoppable;
            stop.SetBounds(S(80), y, btnW, btnH);
            _toolTip.SetToolTip(stop, "停止所有运行中的隧道");
            stop.Click += delegate { var cb = OnStopAll; if (cb != null) cb(); };
            panel.Controls.Add(stop);
            return panel;
        }

        private Control BuildFooter(int contentW, int footerH)
        {
            var panel = new Panel();
            panel.BackColor = _pal.Background;
            var openW = S(92);
            var openH = S(28);
            var open = MakeButton("打开主窗口", openW, openH);
            open.SetBounds(0, (footerH - openH) / 2, openW, openH);
            open.Click += delegate { var cb = OnOpenWindow; if (cb != null) cb(); };
            panel.Controls.Add(open);

            var quitW = S(84);
            var quitH = S(24);
            var quit = MakeButton("退出暗物质", quitW, quitH);
            quit.SetBounds(contentW - quitW, (footerH - quitH) / 2, quitW, quitH);
            quit.Click += delegate { var cb = OnQuit; if (cb != null) cb(); };
            panel.Controls.Add(quit);
            return panel;
        }
    }
}
