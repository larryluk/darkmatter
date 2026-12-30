using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.Windows.Forms;
using DarkMatter.Core;

namespace DarkMatter.App
{
    /// <summary>
    /// System tray icon + status popover, mirroring StatusBarController.swift:
    /// tooltip, left-click popover, double-click main window, context menu, pending/batch action bookkeeping.
    /// </summary>
    internal sealed class TrayController : IDisposable
    {
        private readonly IAppCore _core;
        private readonly Form _owner;
        private readonly Action _onOpenMainWindow;
        private readonly Action _onQuit;
        private readonly Action<string> _toast;
        private readonly Icon _icon;
        private readonly ContextMenuStrip _menu;
        private readonly NotifyIcon _notify;
        private readonly System.Windows.Forms.Timer _clickTimer;
        private readonly Dictionary<string, string> _pending = new Dictionary<string, string>();
        private StatusPopupForm _popup;
        private int _batchStartGeneration;
        private string _lastSignature = "";
        private string _themeMode = "system";
        private bool _osDark;
        private bool _anchorSet;
        private Point _anchor;
        private int _lastDeactivateTick;
        private bool _disposed;

        public TrayController(IAppCore core, Form owner, Action onOpenMainWindow, Action onQuit, Action<string> toast)
        {
            _core = core;
            _owner = owner;
            _onOpenMainWindow = onOpenMainWindow;
            _onQuit = onQuit;
            _toast = toast;

            _icon = AppIconProvider.LoadSmallIcon();

            _menu = new ContextMenuStrip();
            var miOpen = new ToolStripMenuItem("打开主窗口");
            miOpen.Click += delegate { var cb = _onOpenMainWindow; if (cb != null) cb(); };
            var miQuit = new ToolStripMenuItem("退出暗物质");
            miQuit.Click += delegate { var cb = _onQuit; if (cb != null) cb(); };
            _menu.Items.Add(miOpen);
            _menu.Items.Add(new ToolStripSeparator());
            _menu.Items.Add(miQuit);

            _notify = new NotifyIcon();
            _notify.Icon = _icon;
            _notify.Text = "暗物质 · 暂无隧道";
            _notify.ContextMenuStrip = _menu;
            _notify.Visible = true;
            _notify.MouseClick += OnMouseClick;
            _notify.MouseDoubleClick += OnMouseDoubleClick;

            _clickTimer = new System.Windows.Forms.Timer();
            _clickTimer.Interval = 220;
            _clickTimer.Tick += OnClickTimerTick;
        }

        private void OnMouseClick(object sender, MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            if (_popup != null && _popup.Visible)
            {
                HidePopup();
                return;
            }
            // A click on the tray icon deactivates (and hides) an open popover first; treat that click as a toggle-close.
            if (unchecked(Environment.TickCount - _lastDeactivateTick) < 350) return;
            _clickTimer.Stop();
            _clickTimer.Start();
        }

        private void OnMouseDoubleClick(object sender, MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            _clickTimer.Stop();
            HidePopup();
            var cb = _onOpenMainWindow;
            if (cb != null) cb();
        }

        private void OnClickTimerTick(object sender, EventArgs e)
        {
            _clickTimer.Stop();
            if (_popup != null && _popup.Visible) return;
            ShowPopup();
        }

        private void EnsurePopup()
        {
            if (_popup != null) return;
            _popup = new StatusPopupForm();
            _popup.OnToggleTunnel = ToggleTunnel;
            _popup.OnStartAll = StartAll;
            _popup.OnStopAll = StopAll;
            _popup.OnOpenWindow = delegate
            {
                HidePopup();
                var cb = _onOpenMainWindow;
                if (cb != null) cb();
            };
            _popup.OnQuit = delegate
            {
                var cb = _onQuit;
                if (cb != null) cb();
            };
            _popup.Deactivated += OnPopupDeactivated;
        }

        private void OnPopupDeactivated(object sender, EventArgs e)
        {
            _lastDeactivateTick = Environment.TickCount;
        }

        public void HidePopup()
        {
            try { _clickTimer.Stop(); } catch { }
            try { if (_popup != null && _popup.Visible) _popup.Hide(); } catch (Exception ex) { AppLog.Write("HidePopup: " + ex); }
        }

        private void ShowPopup()
        {
            try
            {
                EnsurePopup();
                _anchor = Cursor.Position;
                _anchorSet = true;
                Refresh(_themeMode, _osDark, true);
                PositionPopup();
                if (!_popup.Visible) _popup.Show();
                _popup.BringToFront();
                _popup.Activate();
            }
            catch (Exception ex) { AppLog.Write("ShowPopup: " + ex); }
        }

        private void PositionPopup()
        {
            if (_popup == null) return;
            var w = _popup.Width;
            var h = _popup.Height;
            if (w <= 0 || h <= 0) return;
            var pt = _anchorSet ? _anchor : Cursor.Position;
            var screen = Screen.FromPoint(pt);
            var wa = screen.WorkingArea;
            int x, y;
            NativeMethods.RECT tray;
            if (NativeMethods.TryGetTrayIconRect(out tray))
            {
                var bottomTaskbar = (tray.Top + tray.Bottom) / 2 > screen.Bounds.Top + screen.Bounds.Height / 2;
                x = tray.Right - w;
                if (bottomTaskbar)
                {
                    y = tray.Top - h - 8;
                    if (y < wa.Top) y = wa.Top;
                }
                else
                {
                    y = tray.Bottom + 8;
                    if (y + h > wa.Bottom) y = wa.Bottom - h;
                }
            }
            else
            {
                x = pt.X - w + 24;
                y = pt.Y - h - 12;
                if (y < wa.Top) y = pt.Y + 12;
            }
            if (x < wa.Left) x = wa.Left;
            if (x + w > wa.Right) x = wa.Right - w;
            if (y < wa.Top) y = wa.Top;
            if (y + h > wa.Bottom) y = wa.Bottom - h;
            _popup.Location = new Point(x, y);
        }

        /// <summary>Refresh tray tooltip and (when visible or forced) the status popover.</summary>
        public void Refresh(string themeMode, bool osDark, bool force)
        {
            if (_disposed) return;
            Snapshot snap;
            try { snap = _core.GetSnapshot(); }
            catch (Exception ex) { AppLog.Write("Tray snapshot: " + ex); return; }
            if (snap == null) return;
            UpdateTooltip(snap);

            var appearanceChanged = (themeMode != _themeMode) || (osDark != _osDark);
            _themeMode = themeMode ?? "system";
            _osDark = osDark;
            if (_popup == null) return;
            if (!force && !_popup.Visible) return;

            var busy = new HashSet<string>();
            try
            {
                if (snap.Tunnels != null)
                {
                    foreach (var t in snap.Tunnels)
                    {
                        if (_core.IsBusy(t.Id)) busy.Add(t.Id);
                    }
                }
            }
            catch (Exception ex) { AppLog.Write("Tray busy: " + ex); }

            var pendingCopy = new Dictionary<string, string>(_pending);
            var sig = MakeSignature(snap, busy, pendingCopy, _themeMode, _osDark);
            if (!force && !appearanceChanged && sig == _lastSignature) return;
            _lastSignature = sig;
            var dark = ThemeHelper.IsEffectiveDark(_themeMode, _osDark);
            try
            {
                _popup.Render(snap, busy, pendingCopy, dark);
                if (_popup.Visible) PositionPopup();
            }
            catch (Exception ex) { AppLog.Write("Popup render: " + ex); }
        }

        private void UpdateTooltip(Snapshot snap)
        {
            try
            {
                var tunnels = snap.Tunnels ?? new List<Tunnel>();
                var total = tunnels.Count;
                var running = 0;
                foreach (var t in tunnels) if (t.Status == "up") running++;
                var text = total == 0
                    ? "暗物质 · 暂无隧道"
                    : "暗物质 · " + running.ToString(CultureInfo.InvariantCulture) + "/" + total.ToString(CultureInfo.InvariantCulture) + " 条隧道运行中";
                if (text.Length > 63) text = text.Substring(0, 63);
                if (_notify.Text != text) _notify.Text = text;
            }
            catch (Exception ex) { AppLog.Write("UpdateTooltip: " + ex); }
        }

        private static string MakeSignature(Snapshot snapshot, HashSet<string> busy, Dictionary<string, string> pending, string themeMode, bool osDark)
        {
            var parts = new List<string>();
            parts.Add("theme:" + themeMode + ":" + (osDark ? "1" : "0"));
            var hosts = snapshot.Hosts ?? new List<Host>();
            var tunnels = snapshot.Tunnels ?? new List<Tunnel>();
            parts.Add("hosts:" + hosts.Count.ToString(CultureInfo.InvariantCulture));
            parts.Add("tunnels:" + tunnels.Count.ToString(CultureInfo.InvariantCulture));
            foreach (var h in hosts) parts.Add("h:" + (h.Id ?? "") + ":" + (h.Name ?? ""));
            foreach (var t in tunnels)
            {
                var hostName = "";
                foreach (var h in hosts)
                {
                    if (h.Id == t.HostId) { hostName = h.Name ?? ""; break; }
                }
                string pv;
                if (!pending.TryGetValue(t.Id, out pv)) pv = "";
                var fields = new string[]
                {
                    t.Id ?? "", hostName,
                    t.Name ?? "",
                    t.Rp.ToString(CultureInfo.InvariantCulture),
                    t.Lp.ToString(CultureInfo.InvariantCulture),
                    t.Rhost ?? "", t.Lan ? "1" : "0", t.Status ?? "", t.Probe ?? "",
                    t.Web != null ? (t.Web.Title ?? "") : "",
                    t.Ms.ToString(CultureInfo.InvariantCulture),
                    t.RetryEnabled ? "1" : "0",
                    t.LastError ?? "",
                    busy.Contains(t.Id) ? "1" : "0",
                    pv
                };
                parts.Add("t:" + string.Join("|", fields));
            }
            return string.Join("\n", parts.ToArray());
        }

        private void ReportActionError(Exception ex)
        {
            AppLog.Write("Tray action: " + ex);
            var toast = _toast;
            if (toast != null)
            {
                try { toast("操作失败：" + (ex != null ? ex.Message : "")); } catch { }
            }
        }

        private void ToggleTunnel(string id)
        {
            if (_disposed || string.IsNullOrEmpty(id)) return;
            if (_pending.ContainsKey(id)) return;
            Tunnel t;
            try { t = _core.GetTunnel(id); }
            catch (Exception ex) { AppLog.Write("GetTunnel: " + ex); return; }
            if (t == null) return;
            bool busy;
            try { busy = _core.IsBusy(id); } catch { busy = false; }
            if (busy) return;
            if (t.Status == "up")
            {
                _pending[id] = "stop";
                Refresh(_themeMode, _osDark, true);
                try { _core.StopTunnel(id, false); }
                catch (Exception ex) { ReportActionError(ex); }
                _pending.Remove(id);
                Refresh(_themeMode, _osDark, true);
                return;
            }
            _pending[id] = "start";
            Refresh(_themeMode, _osDark, true);
            StartOneAsync(id);
        }

        private async void StartOneAsync(string id)
        {
            try
            {
                await _core.StartTunnelAsync(id, false);
            }
            catch (Exception ex) { ReportActionError(ex); }
            finally
            {
                _pending.Remove(id);
                Refresh(_themeMode, _osDark, true);
            }
        }

        private void StartAll()
        {
            if (_disposed) return;
            Snapshot snap;
            try { snap = _core.GetSnapshot(); }
            catch (Exception ex) { AppLog.Write("StartAll snapshot: " + ex); return; }
            if (snap == null) return;
            var ids = new List<string>();
            foreach (var t in snap.Tunnels ?? new List<Tunnel>())
            {
                if (t.Status == "up") continue;
                bool busy;
                try { busy = _core.IsBusy(t.Id); } catch { busy = false; }
                if (busy || _pending.ContainsKey(t.Id)) continue;
                ids.Add(t.Id);
            }
            if (ids.Count == 0) return;
            _batchStartGeneration++;
            var gen = _batchStartGeneration;
            foreach (var id in ids) _pending[id] = "start";
            Refresh(_themeMode, _osDark, true);
            StartBatchAsync(ids, gen);
        }

        private async void StartBatchAsync(List<string> ids, int gen)
        {
            try
            {
                for (var i = 0; i < ids.Count; i++)
                {
                    if (_batchStartGeneration != gen) break;
                    try { await _core.StartTunnelAsync(ids[i], true); }
                    catch (Exception ex) { AppLog.Write("BatchStart: " + ex); }
                }
            }
            finally
            {
                for (var i = 0; i < ids.Count; i++)
                {
                    string pv;
                    if (_pending.TryGetValue(ids[i], out pv) && pv == "start") _pending.Remove(ids[i]);
                }
                Refresh(_themeMode, _osDark, true);
            }
        }

        private void StopAll()
        {
            if (_disposed) return;
            _batchStartGeneration++;
            Snapshot snap;
            try { snap = _core.GetSnapshot(); }
            catch (Exception ex) { AppLog.Write("StopAll snapshot: " + ex); return; }
            if (snap == null) return;
            var running = new List<string>();
            foreach (var t in snap.Tunnels ?? new List<Tunnel>())
            {
                if (t.Status != "off") running.Add(t.Id);
            }
            var starting = new List<string>();
            foreach (var kv in _pending)
            {
                if (kv.Value == "start") starting.Add(kv.Key);
            }
            var ids = new HashSet<string>();
            foreach (var id in running) ids.Add(id);
            foreach (var id in starting) ids.Add(id);
            if (ids.Count == 0) return;
            foreach (var id in ids) _pending[id] = "stop";
            Refresh(_themeMode, _osDark, true);
            foreach (var id in starting)
            {
                try { _core.StopTunnel(id, true); }
                catch (Exception ex) { AppLog.Write("StopAll starting: " + ex); }
            }
            if (running.Count > 0)
            {
                try { _core.BatchStop(); }
                catch (Exception ex) { ReportActionError(ex); }
            }
            foreach (var id in ids)
            {
                bool busy;
                try { busy = _core.IsBusy(id); } catch { busy = false; }
                if (starting.Contains(id) && busy) _pending[id] = "stop";
                else _pending.Remove(id);
            }
            Refresh(_themeMode, _osDark, true);
        }

        public void RemoveTray()
        {
            try { _clickTimer.Stop(); } catch { }
            try { _notify.Visible = false; } catch { }
        }

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            try { _clickTimer.Stop(); _clickTimer.Dispose(); } catch { }
            try
            {
                _notify.Visible = false;
                _notify.MouseClick -= OnMouseClick;
                _notify.MouseDoubleClick -= OnMouseDoubleClick;
                _notify.Dispose();
            }
            catch { }
            try { _menu.Dispose(); } catch { }
            try { _icon.Dispose(); } catch { }
            try
            {
                if (_popup != null)
                {
                    _popup.Deactivated -= OnPopupDeactivated;
                    _popup.Dispose();
                    _popup = null;
                }
            }
            catch { }
        }
    }
}
