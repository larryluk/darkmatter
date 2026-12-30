using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using DarkMatter.Core;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Newtonsoft.Json.Linq;

namespace DarkMatter.App
{
    public sealed class MainForm : Form
    {
        private const string ShimScript =
            "window.webkit = {messageHandlers:{dm:{postMessage:function(m){window.chrome.webview.postMessage(JSON.stringify(m));}}}};";
        private const int WM_SETTINGCHANGE = 0x001A;

        private sealed class WindowBoundsData
        {
            public int X { get; set; }
            public int Y { get; set; }
            public int Width { get; set; }
            public int Height { get; set; }
            public bool Maximized { get; set; }
        }

        private readonly IAppCore _core;
        private readonly int _uiThreadId;
        private readonly WebView2 _webView;
        private CoreWebView2 _coreWeb;
        private SystemThemeWatcher _themeWatcher;
        private NetworkMonitor _network;
        private TrayController _tray;
        private UpdateManager _update;
        private System.Windows.Forms.Timer _e2eQuitTimer;
        private string _themeMode = "system";
        private bool _uiReady;
        private bool _exiting;
        private bool _hooksAttached;
        private bool _boundsRestored;
        private int _shutdownFlag;

        public MainForm(IAppCore core)
        {
            if (core == null) throw new ArgumentNullException("core");
            _core = core;
            _uiThreadId = Thread.CurrentThread.ManagedThreadId;
            try
            {
                _update = new UpdateManager(_core.Version);
                _update.StateChanged += OnUpdateStateChanged;
                _update.ToastRequested += OnUpdateToast;
            }
            catch (Exception ex) { AppLog.Write("UpdateManager init: " + ex); }

            SuspendLayout();
            AutoScaleDimensions = new SizeF(96F, 96F);
            AutoScaleMode = AutoScaleMode.Dpi;
            Text = "暗物质";
            BackColor = Color.White;
            ClientSize = new Size(1180, 800);
            MinimumSize = new Size(420, 620);
            StartPosition = FormStartPosition.CenterScreen;
            try { Icon = AppIconProvider.LoadIcon(); } catch { }

            _webView = new WebView2();
            _webView.Dock = DockStyle.Fill;
            _webView.TabStop = false;
            Controls.Add(_webView);
            ResumeLayout(false);
            PerformLayout();
        }

        // ---------------------------------------------------------------- lifecycle

        protected override void OnLoad(EventArgs e)
        {
            base.OnLoad(e);
            AttachHooks();

            try { _tray = new TrayController(_core, this, ShowMainWindow, QuitApplication, SendToastSafe); }
            catch (Exception ex) { AppLog.Write("Tray init: " + ex); }

            try
            {
                var snap = _core.GetSnapshot();
                if (snap != null && snap.Settings != null && !string.IsNullOrEmpty(snap.Settings.ThemeMode)) _themeMode = snap.Settings.ThemeMode;
            }
            catch (Exception ex) { AppLog.Write("Snapshot: " + ex); }

            try
            {
                var dark = ThemeHelper.IsSystemDark();
                if (dark != _core.SystemDark) _core.SetSystemDark(dark);
            }
            catch (Exception ex) { AppLog.Write("Initial system theme: " + ex); }

            try
            {
                _themeWatcher = new SystemThemeWatcher(OnSystemDarkChanged);
                _themeWatcher.Start();
            }
            catch (Exception ex) { AppLog.Write("Theme watcher: " + ex); }

            ApplyTitleBar();
            try { if (_tray != null) _tray.Refresh(_themeMode, _core.SystemDark, false); } catch (Exception ex) { AppLog.Write(ex); }

            try
            {
                _network = new NetworkMonitor(_core, RunOnUi);
                _network.Start();
            }
            catch (Exception ex) { AppLog.Write("Network monitor: " + ex); }

            try { _core.StartTicker(); }
            catch (Exception ex) { AppLog.Write("StartTicker: " + ex); }

            try { if (_update != null) _update.StartAutoCheckIfDue(); }
            catch (Exception ex) { AppLog.Write("Update auto check: " + ex); }

            InitializeWebViewAsync();
        }

        private void AttachHooks()
        {
            if (_hooksAttached) return;
            _hooksAttached = true;
            _core.OnEvent += OnCoreEvent;
            Application.ApplicationExit += OnApplicationExit;
            try { Microsoft.Win32.SystemEvents.SessionEnding += OnSessionEnding; }
            catch (Exception ex) { AppLog.Write("SessionEnding hook: " + ex); }
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            RestoreSavedBoundsOnce();
            SafeCoreCall(delegate { _core.HandleForeground(); });
            SendState();
            SendSystemTheme();
        }

        protected override void OnActivated(EventArgs e)
        {
            base.OnActivated(e);
            if (_exiting) return;
            SafeCoreCall(delegate { _core.HandleForeground(); });
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            ApplyTitleBar();
        }

        protected override void WndProc(ref Message m)
        {
            base.WndProc(ref m);
            if (m.Msg == WM_SETTINGCHANGE) HandleSettingChange();
        }

        private void HandleSettingChange()
        {
            try
            {
                if (_core == null || _exiting || IsDisposed) return;
                var dark = ThemeHelper.IsSystemDark();
                if (dark == _core.SystemDark) return;
                _core.SetSystemDark(dark);
                ApplyTitleBar();
                if (_tray != null) _tray.Refresh(_themeMode, _core.SystemDark, false);
            }
            catch (Exception ex) { AppLog.Write("WM_SETTINGCHANGE: " + ex); }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            var hideToTray = false;
            try
            {
                // Any user-style close of the main window hides to the tray; only OS shutdown,
                // Application.Exit (tray quit / E2E quit) and explicit exit paths terminate.
                // External WM_CLOSE / Task Manager close requests arrive as TaskManagerClosing and
                // are treated the same as the title-bar close (macOS windowShouldClose).
                if (!_exiting && (e.CloseReason == CloseReason.UserClosing || e.CloseReason == CloseReason.TaskManagerClosing))
                {
                    e.Cancel = true;
                    hideToTray = true;
                }
                else
                {
                    if (e.CloseReason == CloseReason.WindowsShutDown ||
                        e.CloseReason == CloseReason.TaskManagerClosing ||
                        e.CloseReason == CloseReason.ApplicationExitCall)
                    {
                        _exiting = true;
                        ShutdownCoreOnce();
                    }
                    SaveWindowBounds();
                }
            }
            catch (Exception ex) { AppLog.Write("OnFormClosing: " + ex); }

            base.OnFormClosing(e);

            if (hideToTray)
            {
                try
                {
                    SaveWindowBounds();
                    Hide();
                }
                catch (Exception ex) { AppLog.Write("Hide to tray: " + ex); }
            }
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            base.OnFormClosed(e);
            try
            {
                if (_e2eQuitTimer != null)
                {
                    try { _e2eQuitTimer.Stop(); _e2eQuitTimer.Dispose(); } catch { }
                    _e2eQuitTimer = null;
                }
                if (_tray != null)
                {
                    try { _tray.Dispose(); } catch { }
                    _tray = null;
                }
                if (_network != null)
                {
                    try { _network.Dispose(); } catch { }
                    _network = null;
                }
                if (_themeWatcher != null)
                {
                    try { _themeWatcher.Dispose(); } catch { }
                    _themeWatcher = null;
                }
                var cw = _coreWeb;
                _coreWeb = null;
                if (cw != null)
                {
                    try { cw.WebMessageReceived -= OnWebMessageReceived; } catch { }
                    try { cw.NewWindowRequested -= OnNewWindowRequested; } catch { }
                }
                _uiReady = false;
                if (_update != null)
                {
                    try { _update.StateChanged -= OnUpdateStateChanged; } catch { }
                    try { _update.ToastRequested -= OnUpdateToast; } catch { }
                }
                ShutdownCoreOnce();
                try { _core.OnEvent -= OnCoreEvent; } catch { }
                try { Application.ApplicationExit -= OnApplicationExit; } catch { }
                try { Microsoft.Win32.SystemEvents.SessionEnding -= OnSessionEnding; } catch { }
                SaveWindowBounds();
            }
            catch (Exception ex) { AppLog.Write("OnFormClosed: " + ex); }
        }

        private void OnApplicationExit(object sender, EventArgs e)
        {
            ShutdownCoreOnce();
        }

        private void OnSessionEnding(object sender, Microsoft.Win32.SessionEndingEventArgs e)
        {
            try
            {
                _exiting = true;
                ShutdownCoreOnce();
            }
            catch (Exception ex) { AppLog.Write("SessionEnding: " + ex); }
        }

        private void ShutdownCoreOnce()
        {
            if (Interlocked.Exchange(ref _shutdownFlag, 1) != 0) return;
            try { _core.Shutdown(); }
            catch (Exception ex) { AppLog.Write("Shutdown: " + ex); }
        }

        // ---------------------------------------------------------------- window helpers

        private static string WindowBoundsPath()
        {
            var appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            if (string.IsNullOrEmpty(appData)) appData = Path.GetTempPath();
            return Path.Combine(appData, "DarkMatter", "window.json");
        }

        private static bool WindowBoundsPersistenceEnabled()
        {
            // E2E / isolated-state runs must keep the stock 1180x800 window so the responsive UI is deterministic.
            if (!string.IsNullOrEmpty(Environment.GetEnvironmentVariable("DM_STATE_DIR"))) return false;
            if (!string.IsNullOrEmpty(Environment.GetEnvironmentVariable("DM_E2E_SCRIPT"))) return false;
            if (!string.IsNullOrEmpty(Environment.GetEnvironmentVariable("DM_E2E_OUT"))) return false;
            return true;
        }

        private void SaveWindowBounds()
        {
            try
            {
                if (!WindowBoundsPersistenceEnabled()) return;
                if (!IsHandleCreated || !Visible) return;
                var b = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
                if (b.Width <= 0 || b.Height <= 0) return;
                var data = new WindowBoundsData
                {
                    X = b.X, Y = b.Y, Width = b.Width, Height = b.Height,
                    Maximized = WindowState == FormWindowState.Maximized
                };
                var path = WindowBoundsPath();
                var dir = Path.GetDirectoryName(path);
                if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                File.WriteAllText(path, JsonUtil.ToPrettyJson(data), new UTF8Encoding(false));
            }
            catch (Exception ex) { AppLog.Write("SaveWindowBounds: " + ex); }
        }

        private void RestoreSavedBoundsOnce()
        {
            if (_boundsRestored) return;
            _boundsRestored = true;
            try
            {
                if (!WindowBoundsPersistenceEnabled()) return;
                var path = WindowBoundsPath();
                if (!File.Exists(path)) return;
                var b = JsonUtil.FromJson<WindowBoundsData>(File.ReadAllText(path, Encoding.UTF8));
                if (b == null || b.Width < 420 || b.Height < 620) return;
                var rect = new Rectangle(b.X, b.Y, b.Width, b.Height);
                var wa = Screen.FromRectangle(rect).WorkingArea;
                var inter = Rectangle.Intersect(rect, wa);
                if (inter.Width < 100 || inter.Height < 80) return;
                Bounds = rect;
                if (b.Maximized) WindowState = FormWindowState.Maximized;
            }
            catch (Exception ex) { AppLog.Write("RestoreSavedBounds: " + ex); }
        }

        internal void ShowMainWindow()
        {
            RunOnUi(delegate
            {
                if (IsDisposed || _exiting) return;
                try { if (_tray != null) _tray.HidePopup(); } catch { }
                if (!Visible) Show();
                if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
                try { Activate(); BringToFront(); } catch { }
                SendState();
                SendSystemTheme();
            });
        }

        internal void QuitApplication()
        {
            RunOnUi(delegate
            {
                _exiting = true;
                try
                {
                    if (_tray != null)
                    {
                        _tray.HidePopup();
                        _tray.RemoveTray();
                    }
                }
                catch (Exception ex) { AppLog.Write("Quit tray: " + ex); }
                ShutdownCoreOnce();
                try { Application.Exit(); }
                catch (Exception ex) { AppLog.Write("Quit exit: " + ex); }
            });
        }

        // ---------------------------------------------------------------- core events

        private void OnCoreEvent(CoreEvent ev)
        {
            if (ev == null) return;
            if (Thread.CurrentThread.ManagedThreadId != _uiThreadId)
            {
                RunOnUi(delegate { DispatchCoreEvent(ev); });
                return;
            }
            DispatchCoreEvent(ev);
        }

        private void DispatchCoreEvent(CoreEvent ev)
        {
            try
            {
                var stateEvent = ev as StateEvent;
                if (stateEvent != null)
                {
                    SendState();
                    var mode = "system";
                    if (stateEvent.State != null && stateEvent.State.Settings != null && !string.IsNullOrEmpty(stateEvent.State.Settings.ThemeMode))
                    {
                        mode = stateEvent.State.Settings.ThemeMode;
                    }
                    ApplyAppearanceForMode(mode);
                    if (_tray != null) _tray.Refresh(_themeMode, _core.SystemDark, false);
                    return;
                }
                var toastEvent = ev as ToastEvent;
                if (toastEvent != null)
                {
                    SendToast(toastEvent.Text);
                    return;
                }
                var themeEvent = ev as SystemThemeEvent;
                if (themeEvent != null)
                {
                    SendEventObject(new { type = "systemTheme", dark = themeEvent.Dark });
                    ApplyTitleBar();
                    if (_tray != null) _tray.Refresh(_themeMode, _core.SystemDark, false);
                    return;
                }
                var promptEvent = ev as HostKeyPromptEvent;
                if (promptEvent != null)
                {
                    ShowMainWindow();
                    SendEventObject(new { type = "hostKeyPrompt", prompt = promptEvent.Prompt });
                    return;
                }
                if (ev is HostKeyResolvedEvent)
                {
                    SendEventObject(new { type = "hostKeyResolved" });
                    return;
                }
                var connectEvent = ev as ConnectStateEvent;
                if (connectEvent != null)
                {
                    SendEventObject(new { type = "connectState", state = connectEvent.State });
                    return;
                }
                var keyEvent = ev as KeyResultEvent;
                if (keyEvent != null)
                {
                    SendEventObject(new { type = "keyResult", result = keyEvent.Result });
                    return;
                }
                var hostEditEvent = ev as HostEditEvent;
                if (hostEditEvent != null)
                {
                    SendEventObject(new { type = "hostEdit", form = hostEditEvent.Form });
                    return;
                }
                var addedEvent = ev as TunnelAddedEvent;
                if (addedEvent != null)
                {
                    SendEventObject(new { type = "tunnelAdded", ok = addedEvent.Ok, error = addedEvent.Error });
                    return;
                }
                var intranetEvent = ev as IntranetAddedEvent;
                if (intranetEvent != null)
                {
                    SendEventObject(new { type = "intranetAdded", ok = intranetEvent.Ok, id = intranetEvent.Id ?? "", error = intranetEvent.Error ?? "" });
                    return;
                }
                var syncEvent = ev as IntranetSyncEvent;
                if (syncEvent != null)
                {
                    SendEventObject(new
                    {
                        type = "intranetSync",
                        done = syncEvent.Done,
                        ok = syncEvent.Ok,
                        error = syncEvent.Error ?? "",
                        matched = syncEvent.Matched,
                        added = syncEvent.Added,
                        updated = syncEvent.Updated,
                        discovered = syncEvent.Discovered,
                        matches = syncEvent.Matches ?? new System.Collections.Generic.List<IntranetSyncMatch>()
                    });
                    return;
                }
            }
            catch (Exception ex) { AppLog.Write("CoreEvent: " + ex); }
        }

        private void OnSystemDarkChanged(bool dark)
        {
            RunOnUi(delegate
            {
                if (_exiting || IsDisposed) return;
                try
                {
                    if (dark != _core.SystemDark) _core.SetSystemDark(dark);
                }
                catch (Exception ex) { AppLog.Write("SetSystemDark: " + ex); }
                ApplyTitleBar();
                if (_tray != null)
                {
                    try { _tray.Refresh(_themeMode, _core.SystemDark, false); }
                    catch (Exception ex) { AppLog.Write(ex); }
                }
            });
        }

        private void ApplyAppearanceForMode(string mode)
        {
            if (mode != "light" && mode != "dark") mode = "system";
            _themeMode = mode;
            if (mode == "system")
            {
                try
                {
                    var dark = ThemeHelper.IsSystemDark();
                    if (dark != _core.SystemDark) _core.SetSystemDark(dark);
                }
                catch (Exception ex) { AppLog.Write("ApplyAppearance: " + ex); }
            }
            ApplyTitleBar();
            try { if (_tray != null) _tray.Refresh(_themeMode, _core.SystemDark, false); }
            catch (Exception ex) { AppLog.Write(ex); }
        }

        private void ApplyTitleBar()
        {
            try
            {
                if (!IsHandleCreated) return;
                var dark = ThemeHelper.IsEffectiveDark(_themeMode, _core.SystemDark);
                ThemeHelper.ApplyTitleBar(Handle, dark);
            }
            catch (Exception ex) { AppLog.Write("ApplyTitleBar: " + ex); }
        }

        // ---------------------------------------------------------------- WebView2 host

        private async void InitializeWebViewAsync()
        {
            try
            {
                var userData = ResolveWebViewUserDataFolder();
                try { if (!string.IsNullOrEmpty(userData)) Directory.CreateDirectory(userData); } catch { }
                var runtimeFolder = ResolveFixedRuntimeFolder();

                CoreWebView2Environment env;
                try
                {
                    env = await CoreWebView2Environment.CreateAsync(runtimeFolder, userData, null);
                }
                catch (Exception ex)
                {
                    AppLog.Write("WebView2 environment: " + ex);
                    ShowWebViewRuntimeError(ex);
                    return;
                }
                if (IsDisposed || Disposing) return;

                try
                {
                    await _webView.EnsureCoreWebView2Async(env);
                }
                catch (Exception ex)
                {
                    AppLog.Write("EnsureCoreWebView2Async: " + ex);
                    ShowWebViewRuntimeError(ex);
                    return;
                }
                if (IsDisposed || Disposing || _webView.IsDisposed) return;

                _coreWeb = _webView.CoreWebView2;
                if (_coreWeb == null)
                {
                    ShowWebViewRuntimeError(null);
                    return;
                }
                ConfigureCoreWebView(_coreWeb);

                await _coreWeb.AddScriptToExecuteOnDocumentCreatedAsync(ShimScript);
                await InjectE2EScriptAsync(_coreWeb);
                if (IsDisposed || Disposing) return;

                var uiIndex = ResolveUiIndexPath();
                if (!string.IsNullOrEmpty(uiIndex))
                {
                    _coreWeb.Navigate(new Uri(uiIndex).AbsoluteUri);
                }
                else
                {
                    _coreWeb.NavigateToString("<html><body style=\"font-family:Microsoft YaHei,sans-serif;padding:40px\">界面资源缺失，请重新构建应用。</body></html>");
                }
            }
            catch (Exception ex)
            {
                AppLog.Write("InitializeWebViewAsync: " + ex);
                try { SendToast("界面初始化失败"); } catch { }
            }
        }

        private async Task InjectE2EScriptAsync(CoreWebView2 cw)
        {
            try
            {
                var path = Environment.GetEnvironmentVariable("DM_E2E_SCRIPT");
                if (string.IsNullOrEmpty(path)) return;
                if (!File.Exists(path)) return;
                var src = File.ReadAllText(path, Encoding.UTF8);
                if (string.IsNullOrEmpty(src)) return;
                await cw.AddScriptToExecuteOnDocumentCreatedAsync(src);
            }
            catch (Exception ex) { AppLog.Write("E2E script injection: " + ex); }
        }

        private void ConfigureCoreWebView(CoreWebView2 cw)
        {
            try { cw.Settings.IsStatusBarEnabled = false; } catch { }
            try { cw.Settings.IsZoomControlEnabled = false; } catch { }
            cw.WebMessageReceived += OnWebMessageReceived;
            cw.NewWindowRequested += OnNewWindowRequested;
        }

        private void OnNewWindowRequested(object sender, CoreWebView2NewWindowRequestedEventArgs e)
        {
            // Mirrors javaScriptCanOpenWindowsAutomatically = false: the page never opens extra windows.
            try { e.Handled = true; } catch { }
        }

        private static string ResolveWebViewUserDataFolder()
        {
            var env = Environment.GetEnvironmentVariable("DM_WEBVIEW_DIR");
            if (!string.IsNullOrEmpty(env)) return env;
            var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (string.IsNullOrEmpty(local)) local = Path.GetTempPath();
            return Path.Combine(local, "DarkMatter", "WebView2");
        }

        private static string ResolveFixedRuntimeFolder()
        {
            try
            {
                var baseDir = AppDomain.CurrentDomain.BaseDirectory;
                var fixedDir = Path.Combine(baseDir, "WebView2Runtime");
                if (!Directory.Exists(fixedDir)) return null;
                if (File.Exists(Path.Combine(fixedDir, "msedgewebview2.exe"))) return fixedDir;
                foreach (var sub in Directory.GetDirectories(fixedDir))
                {
                    if (File.Exists(Path.Combine(sub, "msedgewebview2.exe"))) return sub;
                }
            }
            catch { }
            return null;
        }

        private static string ResolveUiIndexPath()
        {
            var candidates = new List<string>();
            try
            {
                var baseDir = AppDomain.CurrentDomain.BaseDirectory;
                candidates.Add(Path.Combine(baseDir, "ui", "index.html"));
                candidates.Add(Path.Combine(baseDir, "Resources", "ui", "index.html"));
            }
            catch { }
            try
            {
                var exeDir = Path.GetDirectoryName(Application.ExecutablePath);
                if (!string.IsNullOrEmpty(exeDir))
                {
                    candidates.Add(Path.Combine(exeDir, "ui", "index.html"));
                    candidates.Add(Path.Combine(exeDir, "Resources", "ui", "index.html"));
                }
            }
            catch { }
            foreach (var c in candidates)
            {
                try { if (File.Exists(c)) return c; } catch { }
            }
            return null;
        }

        private void ShowWebViewRuntimeError(Exception ex)
        {
            AppLog.Write("WebView2 runtime unavailable" + (ex != null ? ": " + ex.Message : ""));
            var msg = "未检测到 Microsoft Edge WebView2 运行时，无法显示暗物质界面。\n\n请安装 WebView2 Runtime 后重新启动（Windows 7 请安装支持该系统的 WebView2 Runtime 109）。";
            try
            {
                if (IsHandleCreated) MessageBox.Show(this, msg, "暗物质", MessageBoxButtons.OK, MessageBoxIcon.Error);
                else MessageBox.Show(msg, "暗物质", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            catch { }
            _exiting = true;
            ShutdownCoreOnce();
            try
            {
                if (IsHandleCreated) BeginInvoke(new Action(delegate { try { Application.Exit(); } catch { } }));
                else Application.Exit();
            }
            catch { }
        }

        // ---------------------------------------------------------------- JS -> native

        private void OnWebMessageReceived(object sender, CoreWebView2WebMessageReceivedEventArgs e)
        {
            try
            {
                string raw = null;
                try { raw = e.TryGetWebMessageAsString(); } catch { }
                if (string.IsNullOrEmpty(raw))
                {
                    try { raw = e.WebMessageAsJson; } catch { }
                }
                if (string.IsNullOrEmpty(raw)) return;
                JToken tok;
                try { tok = JToken.Parse(raw); } catch { return; }
                if (tok.Type == JTokenType.String)
                {
                    try { tok = JToken.Parse((string)tok); } catch { return; }
                }
                var body = tok as JObject;
                if (body == null) return;
                var cmd = Str(body, "cmd");
                if (string.IsNullOrEmpty(cmd)) return;
                HandleCommand(cmd, body);
            }
            catch (Exception ex)
            {
                AppLog.Write("WebMessage: " + ex);
                try { SendToast("操作失败：" + ex.Message); } catch { }
            }
        }

        private void HandleCommand(string cmd, JObject body)
        {
            switch (cmd)
            {
                case "e2eLog":
                    {
                        var text = Str(body, "text");
                        if (text != null) AppendE2ELog(text);
                        break;
                    }
                case "e2eDone":
                    {
                        var ok = Bool(body, "ok") ?? false;
                        var summary = Str(body, "summary") ?? "";
                        FinishE2E(ok, summary);
                        break;
                    }
                case "ready":
                    {
                        _uiReady = true;
                        SendState();
                        SendSystemTheme();
                        SendUpdateState();
                        break;
                    }
                case "checkUpdate":
                    {
                        if (_update != null) _update.CheckNow();
                        break;
                    }
                case "installUpdate":
                    {
                        InstallUpdate();
                        break;
                    }
                case "connectDraft":
                    {
                        var form = ParseForm(body["form"]);
                        if (form != null) SafeCoreCall(delegate { _core.ConnectDraft(form); });
                        break;
                    }
                case "connectHost":
                    {
                        var id = Str(body, "hostId");
                        if (id != null) SafeCoreCall(delegate { _core.StartConnectExisting(id); });
                        break;
                    }
                case "retryConnect":
                    {
                        var sid = Str(body, "sessionId");
                        if (sid != null) SafeCoreCall(delegate { _core.RetryConnect(sid); });
                        break;
                    }
                case "connectToEdit":
                    {
                        var sid = Str(body, "sessionId");
                        if (sid != null) SafeCoreCall(delegate { _core.ConnectToEdit(sid); });
                        break;
                    }
                case "answerHostKey":
                    {
                        var id = Str(body, "id");
                        var trust = Bool(body, "trust");
                        if (id != null && trust.HasValue) SafeCoreCall(delegate { _core.AnswerHostKey(id, trust.Value); });
                        break;
                    }
                case "editHost":
                    {
                        var id = Str(body, "hostId");
                        if (id != null) SafeCoreCall(delegate { _core.EditHost(id); });
                        break;
                    }
                case "saveHostEdit":
                    {
                        var form = ParseForm(body["form"]);
                        if (form != null) RunCoreTask(delegate { return _core.SaveHostEditAsync(form); });
                        break;
                    }
                case "saveHost":
                    {
                        var form = ParseForm(body["form"]);
                        if (form != null) RunCoreTask(delegate { return _core.SaveHostAsync(form); });
                        break;
                    }
                case "deleteHost":
                    {
                        var id = Str(body, "hostId");
                        if (id != null) RunCoreTask(delegate { return _core.DeleteHostAsync(id); });
                        break;
                    }
                case "createKey":
                    {
                        var name = Str(body, "name");
                        var bits = Int(body, "bits");
                        if (name != null && bits.HasValue) RunCoreTask(delegate { return _core.CreateKeyAsync(name, bits.Value); });
                        break;
                    }
                case "importKey":
                    {
                        var name = Str(body, "name");
                        var pem = Str(body, "pem");
                        if (name != null && pem != null) RunCoreTask(delegate { return _core.ImportKeyAsync(name, pem); });
                        break;
                    }
                case "deleteKey":
                    {
                        var id = Str(body, "keyId");
                        if (id != null) SafeCoreCall(delegate { _core.DeleteKey(id); });
                        break;
                    }
                case "exportKey":
                    {
                        var id = Str(body, "keyId");
                        if (id != null) ExportKey(id);
                        break;
                    }
                case "pickPem":
                    PickPem();
                    break;
                case "copyText":
                    {
                        var text = Str(body, "text");
                        if (text != null)
                        {
                            var toast = Str(body, "toast");
                            CopyText(text, toast ?? "已复制");
                        }
                        break;
                    }
                case "openExternal":
                    {
                        var url = Str(body, "url");
                        if (url != null) OpenExternal(url);
                        break;
                    }
                case "setThemeMode":
                    {
                        var mode = Str(body, "mode");
                        if (mode != null) SafeCoreCall(delegate { _core.SetThemeMode(mode); });
                        break;
                    }
                case "setHbSeconds":
                    {
                        var seconds = Int(body, "seconds");
                        if (seconds.HasValue) SafeCoreCall(delegate { _core.SetHbSeconds(seconds.Value); });
                        break;
                    }
                case "setDefaultLan":
                    {
                        var on = Bool(body, "on");
                        if (on.HasValue) SafeCoreCall(delegate { _core.SetDefaultLan(on.Value); });
                        break;
                    }
                case "setAutoReconnect":
                    {
                        var on = Bool(body, "on");
                        if (on.HasValue) SafeCoreCall(delegate { _core.SetAutoReconnect(on.Value); });
                        break;
                    }
                case "setIdleMinutes":
                    {
                        var minutes = Int(body, "minutes");
                        if (minutes.HasValue) SafeCoreCall(delegate { _core.SetIdleMinutes(minutes.Value); });
                        break;
                    }
                case "disconnectHostSession":
                    {
                        var id = Str(body, "hostId");
                        if (id != null) RunCoreTask(delegate { return _core.DisconnectHostSessionAsync(id); });
                        break;
                    }
                case "startTunnel":
                    {
                        var id = Str(body, "id");
                        if (id != null) RunCoreTask(delegate { return _core.StartTunnelAsync(id, false); });
                        break;
                    }
                case "stopTunnel":
                    {
                        var id = Str(body, "id");
                        if (id != null) SafeCoreCall(delegate { _core.StopTunnel(id, false); });
                        break;
                    }
                case "reconnectNow":
                    {
                        var id = Str(body, "id");
                        if (id != null) RunCoreTask(delegate { return _core.ReconnectNowAsync(id); });
                        break;
                    }
                case "sendHeartbeat":
                    {
                        var id = Str(body, "id");
                        if (id != null) SafeCoreCall(delegate { _core.SendHeartbeat(id); });
                        break;
                    }
                case "toggleRetry":
                    {
                        var id = Str(body, "id");
                        var enabled = Bool(body, "enabled");
                        if (id != null && enabled.HasValue) SafeCoreCall(delegate { _core.ToggleRetry(id, enabled.Value); });
                        break;
                    }
                case "batchStart":
                    RunCoreTask(delegate { return _core.BatchStartAsync(); });
                    break;
                case "batchStop":
                    SafeCoreCall(delegate { _core.BatchStop(); });
                    break;
                case "restoreLast":
                    RunCoreTask(delegate { return _core.RestoreLastAsync(); });
                    break;
                case "addTunnel":
                    {
                        var hostId = Str(body, "hostId");
                        var rp = Int(body, "rp");
                        var lp = Int(body, "lp");
                        if (hostId != null && rp.HasValue && lp.HasValue)
                        {
                            var rhost = Str(body, "rhost") ?? "";
                            var lan = Bool(body, "lan") ?? false;
                            var name = Str(body, "name") ?? "";
                            var rpv = rp.Value;
                            var lpv = lp.Value;
                            RunCoreTask(delegate { return _core.AddTunnelAsync(hostId, rhost, rpv, lpv, lan, name); });
                        }
                        break;
                    }
                case "deleteTunnel":
                    {
                        var id = Str(body, "id");
                        if (id != null) SafeCoreCall(delegate { _core.DeleteTunnel(id); });
                        break;
                    }
                case "renameTunnel":
                    {
                        var id = Str(body, "id");
                        if (id != null) SafeCoreCall(delegate { _core.RenameTunnel(id, Str(body, "name") ?? ""); });
                        break;
                    }
                case "setIntranetEnabled":
                    {
                        var on = Bool(body, "on");
                        if (on.HasValue) SafeCoreCall(delegate { _core.SetIntranetEnabled(on.Value); });
                        break;
                    }
                case "addIntranet":
                    {
                        var host = Str(body, "host") ?? "";
                        var port = Int(body, "port") ?? 0;
                        var name = Str(body, "name") ?? "";
                        RunCoreTask(delegate { return _core.AddIntranetAsync(host, port, name); });
                        break;
                    }
                case "syncIntranet":
                    {
                        RunCoreTask(delegate { return _core.SyncIntranetAsync(); });
                        break;
                    }
                case "deleteIntranet":
                    {
                        var id = Str(body, "id");
                        if (id != null) SafeCoreCall(delegate { _core.DeleteIntranet(id); });
                        break;
                    }
                case "clearCredentials":
                    RunCoreTask(delegate { return _core.ClearCredentialsAsync(); });
                    break;
                default:
                    break;
            }
        }

        // ---------------------------------------------------------------- native -> JS

        private void SendJS(string script)
        {
            if (string.IsNullOrEmpty(script)) return;
            var cw = _coreWeb;
            if (cw == null || !_uiReady) return;
            if (Thread.CurrentThread.ManagedThreadId != _uiThreadId)
            {
                RunOnUi(delegate { SendJS(script); });
                return;
            }
            try
            {
                var t = cw.ExecuteScriptAsync(script);
                if (t != null)
                {
                    t.ContinueWith(delegate(Task<string> x)
                    {
                        if (x.IsFaulted && x.Exception != null) AppLog.Write("ExecuteScriptAsync: " + x.Exception.GetBaseException().Message);
                    }, TaskScheduler.Default);
                }
            }
            catch (Exception ex) { AppLog.Write("SendJS: " + ex); }
        }

        private void SendEventObject(object payload)
        {
            try
            {
                var json = JsonUtil.ToJson(payload);
                SendJS("window.dmReceive(" + json + ")");
            }
            catch (Exception ex) { AppLog.Write("SendEventObject: " + ex); }
        }

        private void SendState()
        {
            if (!_uiReady || _coreWeb == null) return;
            try
            {
                var snap = _core.GetSnapshot();
                SendEventObject(new { type = "state", state = snap });
            }
            catch (Exception ex) { AppLog.Write("SendState: " + ex); }
        }

        private void SendSystemTheme()
        {
            if (!_uiReady || _coreWeb == null) return;
            try
            {
                SendEventObject(new { type = "systemTheme", dark = _core.SystemDark });
            }
            catch (Exception ex) { AppLog.Write("SendSystemTheme: " + ex); }
        }

        private void SendUpdateState()
        {
            if (_update == null || !_uiReady || _coreWeb == null) return;
            try
            {
                SendEventObject(new { type = "updateState", state = _update.GetState() });
            }
            catch (Exception ex) { AppLog.Write("SendUpdateState: " + ex); }
        }

        private void OnUpdateStateChanged()
        {
            RunOnUi(delegate { SendUpdateState(); });
        }

        private void OnUpdateToast(string text)
        {
            if (!string.IsNullOrEmpty(text)) SendToastSafe(text);
        }

        private void InstallUpdate()
        {
            if (_update == null) return;
            string exePath = null;
            try { exePath = Application.ExecutablePath; } catch { }
            string error = null;
            var started = false;
            try { started = _update.BeginInstall(exePath, out error); }
            catch (Exception ex) { error = ex.Message; }
            if (!started)
            {
                SendToastSafe(string.IsNullOrEmpty(error) ? "启动更新失败" : error);
                return;
            }
            _exiting = true;
            try
            {
                if (_tray != null)
                {
                    _tray.HidePopup();
                    _tray.RemoveTray();
                }
            }
            catch (Exception ex) { AppLog.Write("Install quit tray: " + ex); }
            ShutdownCoreOnce();
            try { Application.Exit(); } catch { }
            // Failsafe: make sure this process exits so the helper script can replace the files.
            var guard = new Thread(delegate()
            {
                try { Thread.Sleep(1500); } catch { }
                try { Environment.Exit(0); } catch { }
            });
            guard.IsBackground = true;
            guard.Start();
        }

        internal void SendToast(string text)
        {
            if (text == null) return;
            if (Thread.CurrentThread.ManagedThreadId != _uiThreadId)
            {
                RunOnUi(delegate { SendToast(text); });
                return;
            }
            SendEventObject(new { type = "toast", text = text });
        }

        internal void SendToastSafe(string text)
        {
            try { SendToast(text); }
            catch (Exception ex) { AppLog.Write("SendToastSafe: " + ex); }
        }

        // ---------------------------------------------------------------- error handling helpers

        private void RunOnUi(Action action)
        {
            if (action == null) return;
            try
            {
                if (IsDisposed || Disposing) return;
                if (Thread.CurrentThread.ManagedThreadId != _uiThreadId)
                {
                    if (!IsHandleCreated) return;
                    BeginInvoke(new Action(delegate
                    {
                        try { action(); } catch (Exception ex) { AppLog.Write(ex); }
                    }));
                    return;
                }
                action();
            }
            catch (ObjectDisposedException) { }
            catch (InvalidOperationException) { }
            catch (Exception ex) { AppLog.Write(ex); }
        }

        private void ReportCoreError(Exception ex)
        {
            if (ex == null) return;
            AppLog.Write("Core error: " + ex);
            var message = ex.Message ?? "";
            RunOnUi(delegate { SendToast("操作失败：" + message); });
        }

        private void SafeCoreCall(Action action)
        {
            try { action(); }
            catch (Exception ex) { ReportCoreError(ex); }
        }

        private void RunCoreTask(Func<Task> start)
        {
            try
            {
                var t = start();
                if (t == null) return;
                t.ContinueWith(delegate(Task completed)
                {
                    if (completed.IsFaulted)
                    {
                        var ex = completed.Exception != null ? completed.Exception.GetBaseException() : null;
                        ReportCoreError(ex);
                    }
                }, TaskScheduler.Default);
            }
            catch (Exception ex) { ReportCoreError(ex); }
        }

        // ---------------------------------------------------------------- JSON helpers

        private static string Str(JObject o, string key)
        {
            if (o == null) return null;
            var t = o[key];
            if (t == null || t.Type != JTokenType.String) return null;
            return (string)t;
        }

        private static bool? Bool(JObject o, string key)
        {
            if (o == null) return null;
            var t = o[key];
            if (t == null || t.Type == JTokenType.Null) return null;
            if (t.Type == JTokenType.Boolean)
            {
                try { return (bool)t; } catch { return null; }
            }
            if (t.Type == JTokenType.String)
            {
                bool b;
                if (bool.TryParse((string)t, out b)) return b;
            }
            return null;
        }

        private static int? Int(JObject o, string key)
        {
            if (o == null) return null;
            var t = o[key];
            if (t == null || t.Type == JTokenType.Null) return null;
            try
            {
                if (t.Type == JTokenType.Integer)
                {
                    var v = (long)t;
                    if (v >= int.MinValue && v <= int.MaxValue) return (int)v;
                    return null;
                }
                if (t.Type == JTokenType.Float)
                {
                    var d = (double)t;
                    if (double.IsNaN(d) || double.IsInfinity(d)) return null;
                    if (d < int.MinValue || d > int.MaxValue) return null;
                    if (Math.Floor(d) != d) return null;
                    return (int)d;
                }
                if (t.Type == JTokenType.String)
                {
                    int n;
                    if (int.TryParse((string)t, NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) return n;
                    return null;
                }
            }
            catch { return null; }
            return null;
        }

        private static HostFormData ParseForm(JToken token)
        {
            var d = token as JObject;
            if (d == null) return null;
            var name = Str(d, "name");
            var addr = Str(d, "addr");
            var user = Str(d, "user");
            var auth = Str(d, "auth");
            if (name == null || addr == null || user == null || auth == null) return null;
            var port = 22;
            var p = Int(d, "port");
            if (p.HasValue) port = p.Value;
            var editing = Str(d, "editingId");
            var password = Str(d, "password") ?? "";
            var keyId = Str(d, "keyId") ?? "";
            var form = new HostFormData();
            form.EditingId = string.IsNullOrEmpty(editing) ? null : editing;
            form.Name = name;
            form.Addr = addr;
            form.Port = port;
            form.User = user;
            form.Auth = auth;
            form.Password = password;
            form.KeyId = keyId;
            return form;
        }

        // ---------------------------------------------------------------- shell actions

        private static bool TrySetClipboard(string text)
        {
            for (var i = 0; i < 3; i++)
            {
                try
                {
                    if (string.IsNullOrEmpty(text)) Clipboard.Clear();
                    else Clipboard.SetText(text);
                    return true;
                }
                catch (Exception)
                {
                    try { Thread.Sleep(30); } catch { }
                }
            }
            return false;
        }

        private void CopyText(string text, string toast)
        {
            var ok = TrySetClipboard(text);
            if (ok) SendToast(string.IsNullOrEmpty(toast) ? "已复制" : toast);
            else SendToast("复制失败");
        }

        private void OpenExternal(string url)
        {
            Uri uri;
            if (string.IsNullOrEmpty(url) ||
                !Uri.TryCreate(url, UriKind.Absolute, out uri) ||
                (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
            {
                SendToast("无法打开系统浏览器");
                return;
            }
            try
            {
                var psi = new System.Diagnostics.ProcessStartInfo(uri.AbsoluteUri);
                psi.UseShellExecute = true;
                System.Diagnostics.Process.Start(psi);
                SendToast("已在系统浏览器中打开");
            }
            catch (Exception ex)
            {
                AppLog.Write("OpenExternal: " + ex);
                SendToast("无法打开系统浏览器");
            }
        }

        private void PickPem()
        {
            try
            {
                using (var dlg = new OpenFileDialog())
                {
                    dlg.Title = "选择私钥文件";
                    dlg.Filter = "私钥文件 (*.pem;*.key;id_rsa;id_ed25519;id_ecdsa)|*.pem;*.key;id_rsa*;id_ed25519*;id_ecdsa*|所有文件 (*.*)|*.*";
                    dlg.Multiselect = false;
                    dlg.CheckFileExists = true;
                    dlg.RestoreDirectory = true;
                    var result = Visible ? dlg.ShowDialog(this) : dlg.ShowDialog();
                    if (result == DialogResult.OK && !string.IsNullOrEmpty(dlg.FileName))
                    {
                        PemPickResult pick;
                        try { pick = _core.ReadPemFile(dlg.FileName); }
                        catch (Exception ex)
                        {
                            AppLog.Write("ReadPemFile: " + ex);
                            pick = new PemPickResult { Cancelled = false, Error = "无法读取私钥文件：" + ex.Message };
                        }
                        if (pick == null) pick = new PemPickResult { Cancelled = true };
                        SendEventObject(new { type = "pemPicked", result = pick });
                    }
                    else
                    {
                        SendEventObject(new { type = "pemPicked", result = new PemPickResult { Cancelled = true } });
                    }
                }
            }
            catch (Exception ex)
            {
                AppLog.Write("PickPem: " + ex);
                SendToast("读取私钥文件失败");
            }
        }

        private void ExportKey(string keyId)
        {
            try
            {
                if (_core.IsDefaultKey(keyId))
                {
                    SendToast("默认密钥由 ~/.ssh 管理，无法在应用内导出");
                    return;
                }
                var key = _core.GetKey(keyId);
                var name = key != null && !string.IsNullOrEmpty(key.Name) ? key.Name : "key";
                using (var dlg = new SaveFileDialog())
                {
                    dlg.Title = "导出私钥";
                    dlg.FileName = name + ".pem";
                    dlg.Filter = "PEM 私钥 (*.pem)|*.pem|所有文件 (*.*)|*.*";
                    dlg.OverwritePrompt = true;
                    dlg.AddExtension = true;
                    dlg.RestoreDirectory = true;
                    var result = Visible ? dlg.ShowDialog(this) : dlg.ShowDialog();
                    if (result != DialogResult.OK || string.IsNullOrEmpty(dlg.FileName))
                    {
                        SendToast("导出失败或已取消");
                        return;
                    }
                    try
                    {
                        var pem = _core.GetKeyPrivate(keyId) ?? "";
                        File.WriteAllText(dlg.FileName, pem, new UTF8Encoding(false));
                        SendToast("私钥已导出");
                    }
                    catch (Exception ex)
                    {
                        AppLog.Write("ExportKey write: " + ex);
                        SendToast("导出失败或已取消");
                    }
                }
            }
            catch (Exception ex)
            {
                AppLog.Write("ExportKey: " + ex);
                SendToast("导出失败或已取消");
            }
        }

        // ---------------------------------------------------------------- E2E hooks

        private void AppendE2ELog(string text)
        {
            try
            {
                var outPath = Environment.GetEnvironmentVariable("DM_E2E_OUT");
                if (string.IsNullOrEmpty(outPath)) return;
                var path = outPath + ".log";
                var dir = Path.GetDirectoryName(path);
                if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                File.AppendAllText(path, (text ?? "") + "\n", new UTF8Encoding(false));
            }
            catch (Exception ex) { AppLog.Write("E2E log: " + ex); }
        }

        private void FinishE2E(bool ok, string summary)
        {
            try
            {
                var outPath = Environment.GetEnvironmentVariable("DM_E2E_OUT");
                if (!string.IsNullOrEmpty(outPath))
                {
                    var dir = Path.GetDirectoryName(outPath);
                    if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                    var json = JsonUtil.ToPrettyJson(new { ok = ok, summary = summary ?? "" });
                    File.WriteAllText(outPath, json, new UTF8Encoding(false));
                }
            }
            catch (Exception ex) { AppLog.Write("E2E result: " + ex); }

            if (Environment.GetEnvironmentVariable("DM_E2E_QUIT") == "1")
            {
                try
                {
                    if (_e2eQuitTimer != null) { _e2eQuitTimer.Stop(); _e2eQuitTimer.Dispose(); }
                    var timer = new System.Windows.Forms.Timer();
                    _e2eQuitTimer = timer;
                    timer.Interval = 400;
                    timer.Tick += delegate
                    {
                        try { timer.Stop(); } catch { }
                        _exiting = true;
                        ShutdownCoreOnce();
                        try { if (_tray != null) _tray.RemoveTray(); } catch { }
                        try { Application.Exit(); } catch { }
                    };
                    timer.Start();
                }
                catch (Exception ex) { AppLog.Write("E2E quit: " + ex); }
            }
        }
    }
}
