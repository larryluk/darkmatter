using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Cache;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using DarkMatter.Core;
using Newtonsoft.Json.Linq;

namespace DarkMatter.App
{
    /// <summary>State pushed to the web UI as window.dmReceive({type:'updateState', state:{...}}).</summary>
    public sealed class UpdateStateSnapshot
    {
        public string CurrentVersion { get; set; }
        public bool Ready { get; set; }
        public string Version { get; set; }
        public string Notes { get; set; }
        public bool Checking { get; set; }
        public bool Downloading { get; set; }
        public string Error { get; set; }
    }

    /// <summary>Persisted in &lt;data&gt;/update-state.json (camelCase via JsonUtil).</summary>
    public sealed class UpdatePersistedState
    {
        public long LastCheckAt { get; set; }
        public string ReadyVersion { get; set; }
        public string ReadyFile { get; set; }
        public string ReadySha256 { get; set; }
        public long ReadySize { get; set; }
        public string Notes { get; set; }
    }

    /// <summary>
    /// In-app updater for the Windows client (shared contract with macOS / Android, v1.1.6).
    /// - background daily check (local calendar day) of the shared update.json manifest
    /// - silent download into &lt;data&gt;/updates with size + SHA256 verification
    /// - state persisted in &lt;data&gt;/update-state.json; ready state restored on startup
    /// - install via a hidden PowerShell helper that waits for this process, extracts the zip
    ///   (top-level DarkMatter/), mirrors it over the install directory with robocopy and restarts.
    /// </summary>
    public sealed class UpdateManager
    {
        public const string DefaultManifestUrl = "https://github.com/larryluk/darkmatter/releases/latest/download/update.json";
        public const string ManifestUrlEnv = "DM_UPDATE_MANIFEST_URL";
        public const string LatestVersionToast = "当前已是最新版本";

        private readonly string _currentVersion;
        private readonly string _dataDir;
        private readonly string _updatesDir;
        private readonly string _statePath;
        private readonly object _gate = new object();

        private UpdatePersistedState _state = new UpdatePersistedState();
        private bool _busy;
        private bool _checking;
        private bool _downloading;
        private bool _ready;
        private string _readyVersion = "";
        private string _readyFile = "";
        private string _notes = "";
        private string _error = "";

        /// <summary>Raised (possibly from a worker thread) whenever the update state changes.</summary>
        public event Action StateChanged;
        /// <summary>User-facing toast request, e.g. manual check found no update.</summary>
        public event Action<string> ToastRequested;

        public UpdateManager(string currentVersion, string dataDir = null)
        {
            _currentVersion = string.IsNullOrEmpty(currentVersion) ? "0.0.0" : currentVersion;
            if (!string.IsNullOrEmpty(dataDir))
            {
                _dataDir = dataDir;
            }
            else
            {
                var env = Environment.GetEnvironmentVariable("DM_STATE_DIR");
                if (!string.IsNullOrEmpty(env)) _dataDir = env;
                else _dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "DarkMatter");
            }
            _updatesDir = Path.Combine(_dataDir, "updates");
            _statePath = Path.Combine(_dataDir, "update-state.json");
            try { Directory.CreateDirectory(_updatesDir); } catch { }
            LoadState();
            RestoreReady();
        }

        public string CurrentVersion { get { return _currentVersion; } }
        public string DataDirectory { get { return _dataDir; } }
        public string UpdatesDirectory { get { return _updatesDir; } }
        public string StatePath { get { return _statePath; } }

        public UpdateStateSnapshot GetState()
        {
            lock (_gate)
            {
                return new UpdateStateSnapshot
                {
                    CurrentVersion = _currentVersion,
                    Ready = _ready,
                    Version = _readyVersion ?? "",
                    Notes = _notes ?? "",
                    Checking = _checking,
                    Downloading = _downloading,
                    Error = _error ?? ""
                };
            }
        }

        // ------------------------------------------------------------ persistence

        private void LoadState()
        {
            try
            {
                if (!File.Exists(_statePath)) { _state = new UpdatePersistedState(); return; }
                var text = File.ReadAllText(_statePath, Encoding.UTF8);
                if (string.IsNullOrWhiteSpace(text)) { _state = new UpdatePersistedState(); return; }
                var st = JsonUtil.FromJson<UpdatePersistedState>(text);
                _state = st ?? new UpdatePersistedState();
            }
            catch { _state = new UpdatePersistedState(); }
            if (_state.ReadyVersion == null) _state.ReadyVersion = "";
            if (_state.ReadyFile == null) _state.ReadyFile = "";
            if (_state.ReadySha256 == null) _state.ReadySha256 = "";
            if (_state.Notes == null) _state.Notes = "";
        }

        private void SaveStateLocked()
        {
            try
            {
                Directory.CreateDirectory(_dataDir);
                var json = JsonUtil.ToPrettyJson(_state);
                var tmp = _statePath + ".tmp";
                File.WriteAllText(tmp, json, new UTF8Encoding(false));
                if (File.Exists(_statePath)) File.Delete(_statePath);
                File.Move(tmp, _statePath);
            }
            catch { }
        }

        private void RestoreReady()
        {
            bool ready = false;
            string version = "";
            string notes = "";
            try
            {
                var rv = _state.ReadyVersion ?? "";
                var rf = _state.ReadyFile ?? "";
                var rh = _state.ReadySha256 ?? "";
                if (!string.IsNullOrEmpty(rv) && !string.IsNullOrEmpty(rf) && !string.IsNullOrEmpty(rh))
                {
                    if (CompareVersions(rv, _currentVersion) > 0 && File.Exists(rf)
                        && VerifyFile(rf, rh, _state.ReadySize))
                    {
                        ready = true;
                        version = rv;
                        notes = _state.Notes ?? "";
                    }
                }
            }
            catch { ready = false; }

            lock (_gate)
            {
                if (ready)
                {
                    _ready = true;
                    _readyVersion = version;
                    _readyFile = _state.ReadyFile;
                    _notes = notes;
                }
                else
                {
                    var hadState = !string.IsNullOrEmpty(_state.ReadyVersion) || !string.IsNullOrEmpty(_state.ReadyFile)
                        || !string.IsNullOrEmpty(_state.ReadySha256) || !string.IsNullOrEmpty(_state.Notes);
                    ClearReadyLocked(false);
                    if (hadState) SaveStateLocked();
                }
                _error = "";
            }
            CleanupStaleParts();
        }

        /// <summary>Clears ready state and deletes the downloaded package if it lives under updates/.</summary>
        private void ClearReadyLocked(bool persist)
        {
            var path = _state.ReadyFile;
            _ready = false;
            _readyVersion = "";
            _readyFile = "";
            _notes = "";
            _state.ReadyVersion = "";
            _state.ReadyFile = "";
            _state.ReadySha256 = "";
            _state.ReadySize = 0;
            _state.Notes = "";
            DeleteIfOurFile(path);
            if (persist) SaveStateLocked();
        }

        private void DeleteIfOurFile(string path)
        {
            try
            {
                if (string.IsNullOrEmpty(path)) return;
                var full = Path.GetFullPath(path);
                var dir = Path.GetFullPath(_updatesDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                    + Path.DirectorySeparatorChar;
                if (full.StartsWith(dir, StringComparison.OrdinalIgnoreCase) && File.Exists(full)) File.Delete(full);
            }
            catch { }
        }

        private void CleanupStaleParts()
        {
            try
            {
                if (!Directory.Exists(_updatesDir)) return;
                var files = Directory.GetFiles(_updatesDir, "*.part");
                for (int i = 0; i < files.Length; i++)
                {
                    try { File.Delete(files[i]); } catch { }
                }
            }
            catch { }
        }

        // ------------------------------------------------------------ scheduling / state

        public void StartAutoCheckIfDue()
        {
            var now = NowSeconds();
            lock (_gate)
            {
                if (_busy) return;
                if (IsSameLocalDay(_state.LastCheckAt, now)) return;
            }
            StartCheck(true);
        }

        public void CheckNow()
        {
            StartCheck(false);
        }

        private void StartCheck(bool automatic)
        {
            lock (_gate)
            {
                if (_busy) return;
                _busy = true;
                _checking = true;
                _downloading = false;
                _error = "";
            }
            RaiseState();
            var t = new Thread(delegate() { RunCheck(automatic); });
            t.IsBackground = true;
            t.Name = "DarkMatter.UpdateCheck";
            try { t.Start(); }
            catch (Exception ex)
            {
                lock (_gate)
                {
                    _busy = false;
                    _checking = false;
                    _error = ex.Message ?? "更新失败";
                }
                RaiseState();
            }
        }

        private void RaiseState()
        {
            var h = StateChanged;
            if (h == null) return;
            try { h(); } catch { }
        }

        private void RaiseToast(string text)
        {
            var h = ToastRequested;
            if (h == null) return;
            try { h(text); } catch { }
        }

        // ------------------------------------------------------------ check / download

        private sealed class ManifestInfo
        {
            public string Version;
            public string Url;
            public long Size;
            public string Sha256;
            public string Notes;
        }

        private void RunCheck(bool automatic)
        {
            string partPath = null;
            try
            {
                var manifestUrl = GetManifestUrl();
                var manifestText = HttpGetString(BuildCacheBustedUrl(manifestUrl));
                var manifest = ParseManifest(manifestText);

                if (CompareVersions(manifest.Version, _currentVersion) <= 0)
                {
                    var now = NowSeconds();
                    lock (_gate)
                    {
                        ClearReadyLocked(false);
                        _state.LastCheckAt = now;
                        SaveStateLocked();
                        _checking = false;
                        _downloading = false;
                        _busy = false;
                        _error = "";
                    }
                    CleanupStaleParts();
                    RaiseState();
                    if (!automatic) RaiseToast(LatestVersionToast);
                    return;
                }

                bool alreadyReady = false;
                lock (_gate)
                {
                    if (_ready && string.Equals(_readyVersion, manifest.Version, StringComparison.OrdinalIgnoreCase)
                        && !string.IsNullOrEmpty(_readyFile) && File.Exists(_readyFile)
                        && VerifyFile(_readyFile, _state.ReadySha256, _state.ReadySize))
                    {
                        alreadyReady = true;
                    }
                    if (!alreadyReady)
                    {
                        _downloading = true;
                        _error = "";
                    }
                }

                if (alreadyReady)
                {
                    var now2 = NowSeconds();
                    lock (_gate)
                    {
                        _state.LastCheckAt = now2;
                        SaveStateLocked();
                        _checking = false;
                        _downloading = false;
                        _busy = false;
                        _error = "";
                    }
                    RaiseState();
                    return;
                }

                RaiseState();
                if (string.IsNullOrEmpty(manifest.Sha256))
                    throw new InvalidOperationException("更新清单缺少 SHA256 校验值");

                var fileName = PickFileName(manifest.Url, manifest.Version);
                var finalPath = Path.Combine(_updatesDir, fileName);
                partPath = finalPath + ".part";
                try { Directory.CreateDirectory(_updatesDir); } catch { }
                try { if (File.Exists(partPath)) File.Delete(partPath); } catch { }

                var written = HttpDownload(manifest.Url, partPath);
                if (manifest.Size > 0 && written != manifest.Size)
                    throw new InvalidOperationException("更新包大小校验失败");
                var actualHash = ComputeSha256(partPath);
                if (!string.Equals(actualHash, manifest.Sha256.Trim(), StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("更新包 SHA256 校验失败");

                if (File.Exists(finalPath)) File.Delete(finalPath);
                File.Move(partPath, finalPath);
                partPath = null;
                var fileSize = new FileInfo(finalPath).Length;
                var now3 = NowSeconds();
                lock (_gate)
                {
                    var old = _state.ReadyFile;
                    _ready = true;
                    _readyVersion = manifest.Version;
                    _readyFile = finalPath;
                    _notes = manifest.Notes ?? "";
                    _state.ReadyVersion = manifest.Version;
                    _state.ReadyFile = finalPath;
                    _state.ReadySha256 = actualHash;
                    _state.ReadySize = fileSize;
                    _state.Notes = manifest.Notes ?? "";
                    _state.LastCheckAt = now3;
                    SaveStateLocked();
                    if (!string.Equals(old, finalPath, StringComparison.OrdinalIgnoreCase)) DeleteIfOurFile(old);
                    _checking = false;
                    _downloading = false;
                    _busy = false;
                    _error = "";
                }
                CleanupStaleParts();
                RaiseState();
            }
            catch (Exception ex)
            {
                if (!string.IsNullOrEmpty(partPath))
                {
                    try { if (File.Exists(partPath)) File.Delete(partPath); } catch { }
                }
                lock (_gate)
                {
                    _checking = false;
                    _downloading = false;
                    _busy = false;
                    _error = FriendlyError(ex);
                }
                CleanupStaleParts();
                RaiseState();
            }
        }

        private static string GetManifestUrl()
        {
            var env = Environment.GetEnvironmentVariable(ManifestUrlEnv);
            if (!string.IsNullOrEmpty(env) && env.Trim().Length > 0) return env.Trim();
            return DefaultManifestUrl;
        }

        private static string BuildCacheBustedUrl(string url)
        {
            try
            {
                var sep = url.IndexOf('?') >= 0 ? "&" : "?";
                return url + sep + "t=" + NowMillis().ToString(CultureInfo.InvariantCulture);
            }
            catch { return url; }
        }

        private static ManifestInfo ParseManifest(string text)
        {
            JObject root;
            try { root = JObject.Parse(text); }
            catch { throw new InvalidOperationException("更新清单格式无效"); }
            var platforms = root["platforms"] as JObject;
            var win = platforms != null ? platforms["windows"] as JObject : null;
            if (win == null) throw new InvalidOperationException("更新清单缺少 Windows 平台信息");
            var info = new ManifestInfo();
            info.Version = JsonString(win, "version");
            if (string.IsNullOrEmpty(info.Version)) info.Version = JsonString(root, "version");
            if (string.IsNullOrEmpty(info.Version)) throw new InvalidOperationException("更新清单缺少版本号");
            info.Url = JsonString(win, "url");
            if (string.IsNullOrEmpty(info.Url)) throw new InvalidOperationException("更新清单缺少下载地址");
            info.Size = JsonLong(win, "size");
            info.Sha256 = JsonString(win, "sha256");
            info.Notes = JsonString(win, "notes");
            if (info.Notes == null) info.Notes = JsonString(root, "notes");
            if (info.Notes == null) info.Notes = "";
            return info;
        }

        private static string JsonString(JObject o, string key)
        {
            if (o == null) return null;
            var t = o[key];
            if (t == null || t.Type == JTokenType.Null) return null;
            if (t.Type == JTokenType.String) return (string)t;
            return null;
        }

        private static long JsonLong(JObject o, string key)
        {
            if (o == null) return 0;
            var t = o[key];
            if (t == null || t.Type == JTokenType.Null) return 0;
            try
            {
                if (t.Type == JTokenType.Integer) return (long)t;
                if (t.Type == JTokenType.Float) return (long)(double)t;
                if (t.Type == JTokenType.String)
                {
                    long v;
                    if (long.TryParse((string)t, NumberStyles.Integer, CultureInfo.InvariantCulture, out v)) return v;
                }
            }
            catch { }
            return 0;
        }

        // ------------------------------------------------------------ HTTP

        private static void EnsureTls()
        {
            try { ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; } catch { }
        }

        private static HttpWebRequest CreateRequest(string url, string version, int timeoutMs, bool allowGzip)
        {
            EnsureTls();
            Uri uri;
            if (!Uri.TryCreate(url, UriKind.Absolute, out uri)) throw new InvalidOperationException("更新地址无效");
            if (!string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)
                && !string.Equals(uri.Scheme, Uri.UriSchemeHttp, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("更新地址无效");
            var req = (HttpWebRequest)WebRequest.Create(uri);
            req.Method = "GET";
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            req.AllowAutoRedirect = true;
            req.MaximumAutomaticRedirections = 10;
            req.CachePolicy = new HttpRequestCachePolicy(HttpRequestCacheLevel.NoCacheNoStore);
            req.Headers["Cache-Control"] = "no-cache";
            req.Headers["Pragma"] = "no-cache";
            req.UserAgent = "DarkMatter-Windows/" + (version ?? "");
            if (allowGzip) req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            return req;
        }

        private string HttpGetString(string url)
        {
            var req = CreateRequest(url, _currentVersion, 20000, true);
            using (var resp = (HttpWebResponse)req.GetResponse())
            {
                if (resp.StatusCode != HttpStatusCode.OK) throw new InvalidOperationException("更新服务返回 HTTP " + (int)resp.StatusCode);
                using (var stream = resp.GetResponseStream())
                using (var reader = new StreamReader(stream, Encoding.UTF8))
                {
                    return reader.ReadToEnd();
                }
            }
        }

        private long HttpDownload(string url, string partPath)
        {
            var req = CreateRequest(url, _currentVersion, 30000, false);
            using (var resp = (HttpWebResponse)req.GetResponse())
            {
                if (resp.StatusCode != HttpStatusCode.OK) throw new InvalidOperationException("更新服务返回 HTTP " + (int)resp.StatusCode);
                long total = 0;
                using (var stream = resp.GetResponseStream())
                using (var fs = new FileStream(partPath, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    var buf = new byte[65536];
                    while (true)
                    {
                        var n = stream.Read(buf, 0, buf.Length);
                        if (n <= 0) break;
                        fs.Write(buf, 0, n);
                        total += n;
                    }
                    fs.Flush();
                }
                return total;
            }
        }

        private static string FriendlyError(Exception ex)
        {
            if (ex == null) return "更新失败";
            var we = ex as WebException;
            if (we != null)
            {
                if (we.Status == WebExceptionStatus.Timeout) return "检查更新超时";
                if (we.Status == WebExceptionStatus.NameResolutionFailure || we.Status == WebExceptionStatus.ConnectFailure)
                    return "网络不可用";
                if (we.Status == WebExceptionStatus.TrustFailure || we.Status == WebExceptionStatus.SecureChannelFailure)
                    return "无法建立安全连接";
            }
            var msg = ex.Message;
            return string.IsNullOrEmpty(msg) ? "更新失败" : msg;
        }

        // ------------------------------------------------------------ file / version helpers

        private static string PickFileName(string url, string version)
        {
            string name = null;
            try
            {
                var uri = new Uri(url);
                name = Path.GetFileName(uri.LocalPath);
            }
            catch { }
            if (!string.IsNullOrEmpty(name))
            {
                var invalid = Path.GetInvalidFileNameChars();
                var sb = new StringBuilder(name.Length);
                for (int i = 0; i < name.Length; i++)
                {
                    var c = name[i];
                    var bad = c == '/' || c == '\\' || c == ':' || c == '?' || c == '*' || c == '"' || c == '<' || c == '>' || c == '|';
                    for (int j = 0; j < invalid.Length && !bad; j++) if (invalid[j] == c) bad = true;
                    sb.Append(bad ? '_' : c);
                }
                var clean = sb.ToString().Trim('.', ' ');
                if (clean.Length > 0 && clean.Length <= 120) return clean;
            }
            var v = version ?? "";
            var sv = new StringBuilder();
            for (int i = 0; i < v.Length; i++)
            {
                var c2 = v[i];
                if ((c2 >= '0' && c2 <= '9') || (c2 >= 'a' && c2 <= 'z') || (c2 >= 'A' && c2 <= 'Z') || c2 == '.' || c2 == '-' || c2 == '_') sv.Append(c2);
            }
            if (sv.Length == 0) sv.Append("update");
            return "DarkMatter-win-" + sv.ToString() + ".zip";
        }

        public static string ComputeSha256(string path)
        {
            using (var sha = SHA256.Create())
            using (var fs = File.OpenRead(path))
            {
                var hash = sha.ComputeHash(fs);
                var sb = new StringBuilder(hash.Length * 2);
                for (int i = 0; i < hash.Length; i++) sb.Append(hash[i].ToString("x2", CultureInfo.InvariantCulture));
                return sb.ToString();
            }
        }

        private static bool VerifyFile(string path, string sha256, long expectedSize)
        {
            try
            {
                var fi = new FileInfo(path);
                if (!fi.Exists) return false;
                if (expectedSize > 0 && fi.Length != expectedSize) return false;
                if (string.IsNullOrEmpty(sha256)) return false;
                var actual = ComputeSha256(path);
                return string.Equals(actual, sha256.Trim(), StringComparison.OrdinalIgnoreCase);
            }
            catch { return false; }
        }

        /// <summary>Semantic numeric comparison: 1.1.10 &gt; 1.1.9.</summary>
        public static int CompareVersions(string a, string b)
        {
            var pa = (a ?? "").Trim().Split('.');
            var pb = (b ?? "").Trim().Split('.');
            var n = Math.Max(pa.Length, pb.Length);
            for (int i = 0; i < n; i++)
            {
                var x = ParseVersionPart(i < pa.Length ? pa[i] : null);
                var y = ParseVersionPart(i < pb.Length ? pb[i] : null);
                if (x != y) return x < y ? -1 : 1;
            }
            return 0;
        }

        private static int ParseVersionPart(string s)
        {
            if (string.IsNullOrEmpty(s)) return 0;
            s = s.Trim();
            var digits = 0;
            var val = 0;
            for (int i = 0; i < s.Length; i++)
            {
                var c = s[i];
                if (c < '0' || c > '9') break;
                if (val < 100000000) val = val * 10 + (c - '0');
                digits++;
            }
            return digits > 0 ? val : 0;
        }

        internal static long NowSeconds()
        {
            return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalSeconds;
        }

        private static long NowMillis()
        {
            return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
        }

        internal static bool IsSameLocalDay(long a, long b)
        {
            if (a <= 0) return false;
            try
            {
                var da = DateTimeOffset.FromUnixTimeSeconds(a).ToLocalTime().Date;
                var db = DateTimeOffset.FromUnixTimeSeconds(b).ToLocalTime().Date;
                return da == db;
            }
            catch { return false; }
        }

        // ------------------------------------------------------------ install

        /// <summary>
        /// Spawns the hidden PowerShell helper (waits for this pid, extracts the zip, mirrors it over
        /// the install directory with robocopy and launches the new DarkMatter.exe).
        /// The caller is responsible for exiting the current process afterwards.
        /// </summary>
        public bool BeginInstall(string exePath, out string error)
        {
            error = null;
            string zipPath;
            lock (_gate)
            {
                if (!_ready || string.IsNullOrEmpty(_readyFile))
                {
                    _error = "没有可安装的更新";
                    zipPath = null;
                }
                else
                {
                    zipPath = _readyFile;
                }
            }
            if (zipPath == null)
            {
                error = "没有可安装的更新";
                RaiseState();
                return false;
            }
            if (!File.Exists(zipPath))
            {
                error = "更新包不存在，请重新检查更新";
                lock (_gate) { _error = error; }
                RaiseState();
                return false;
            }
            try
            {
                var pid = Process.GetCurrentProcess().Id;
                if (string.IsNullOrEmpty(exePath))
                {
                    exePath = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "DarkMatter.exe");
                }
                var installDir = Path.GetDirectoryName(exePath);
                var exeName = Path.GetFileName(exePath);
                if (string.IsNullOrEmpty(installDir) || string.IsNullOrEmpty(exeName))
                    throw new InvalidOperationException("无法确定安装目录");
                installDir = installDir.TrimEnd('\\', '/');

                var scriptPath = Path.Combine(Path.GetTempPath(), "DarkMatter-update-" + pid.ToString(CultureInfo.InvariantCulture) + ".ps1");
                File.WriteAllText(scriptPath, InstallScript, new UTF8Encoding(true));

                var psExe = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell\\v1.0\\powershell.exe");
                if (!File.Exists(psExe)) psExe = "powershell.exe";

                var args = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File " + QuoteArg(scriptPath)
                    + " -ParentPid " + pid.ToString(CultureInfo.InvariantCulture)
                    + " -InstallDir " + QuoteArg(installDir)
                    + " -ZipPath " + QuoteArg(zipPath)
                    + " -ExeName " + QuoteArg(exeName);

                var psi = new ProcessStartInfo
                {
                    FileName = psExe,
                    Arguments = args,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden,
                    WorkingDirectory = Path.GetTempPath()
                };
                var p = Process.Start(psi);
                if (p == null) throw new InvalidOperationException("无法启动更新程序");
                return true;
            }
            catch (Exception ex)
            {
                error = "启动更新失败：" + (ex.Message ?? "");
                lock (_gate) { _error = error; }
                RaiseState();
                return false;
            }
        }

        private static string QuoteArg(string s)
        {
            if (s == null) s = "";
            var t = s.Replace("\"", "\\\"");
            if (t.EndsWith("\\", StringComparison.Ordinal)) t = t + "\\";
            return "\"" + t + "\"";
        }

        // Hidden helper: PowerShell 2.0-compatible (Win7) where possible; falls back to Shell.Application for zip extraction.
        private const string InstallScript = @"param(
    [int]$ParentPid = 0,
    [string]$InstallDir = '',
    [string]$ZipPath = '',
    [string]$ExeName = 'DarkMatter.exe'
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $env:TEMP ('DarkMatter-update-' + $ParentPid + '.log')
function Write-Log([string]$m) {
    try { Add-Content -Path $log -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch { }
}

try {
    Write-Log ('start pid=' + $ParentPid + ' install=' + $InstallDir + ' zip=' + $ZipPath)

    # 1) wait for the running app to exit (max 60s)
    $deadline = (Get-Date).AddSeconds(60)
    while ($ParentPid -gt 0 -and (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue) -and ((Get-Date) -lt $deadline)) {
        [System.Threading.Thread]::Sleep(250)
    }
    [System.Threading.Thread]::Sleep(600)

    if (-not (Test-Path -LiteralPath $ZipPath)) { throw ('zip not found: ' + $ZipPath) }

    # 2) extract into a temp directory
    $tmp = Join-Path $env:TEMP ('DarkMatter-update-' + $ParentPid + '-' + (Get-Date).Ticks)
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null

    $extracted = $false
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
        [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $tmp)
        $extracted = $true
        Write-Log 'extracted with ZipFile'
    } catch {
        Write-Log ('ZipFile extract failed: ' + $_.Exception.Message)
    }
    if (-not $extracted) {
        try {
            # Windows 7 / PowerShell 2.0 fallback: Shell.Application copy (async; polled below)
            $shell = New-Object -ComObject Shell.Application
            $destNs = $shell.NameSpace($tmp)
            $srcNs = $shell.NameSpace($ZipPath)
            if ($null -eq $destNs -or $null -eq $srcNs) { throw 'Shell.Application namespace unavailable' }
            $destNs.CopyHere($srcNs.Items(), 0x14)
            Write-Log 'extracted with Shell.Application'
        } catch {
            Write-Log ('Shell.Application extract failed: ' + $_.Exception.Message)
        }
    }

    # 3) locate the new application root (zip top-level folder is DarkMatter/)
    $srcDir = Join-Path $tmp 'DarkMatter'
    $exeFull = Join-Path $srcDir $ExeName
    $waitUntil = (Get-Date).AddSeconds(60)
    while (-not (Test-Path -LiteralPath $exeFull) -and ((Get-Date) -lt $waitUntil)) {
        $direct = Join-Path $tmp $ExeName
        if (Test-Path -LiteralPath $direct) { $srcDir = $tmp; $exeFull = $direct; break }
        $found = Get-ChildItem -LiteralPath $tmp -Filter $ExeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { $srcDir = $found.DirectoryName; $exeFull = $found.FullName; break }
        [System.Threading.Thread]::Sleep(500)
    }
    if (-not (Test-Path -LiteralPath $exeFull)) { throw ('extracted package does not contain ' + $ExeName) }
    Write-Log ('new files at ' + $srcDir)

    # 4) mirror the new files over the install directory (retry while files are locked)
    $robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
    if (-not (Test-Path -LiteralPath $robocopy)) { $robocopy = 'robocopy.exe' }
    $copied = $false
    for ($i = 0; $i -lt 20 -and -not $copied; $i++) {
        $rc = 16
        try {
            & $robocopy $srcDir $InstallDir /MIR /R:3 /W:1 /NFL /NDL /NJH /NJS /NP /NC /NS | Out-Null
            $rc = $LASTEXITCODE
        } catch {
            Write-Log ('robocopy error: ' + $_.Exception.Message)
            $rc = 16
        }
        Write-Log ('robocopy attempt ' + ($i + 1) + ' exit=' + $rc)
        if ($rc -lt 8) { $copied = $true } else { [System.Threading.Thread]::Sleep(1000) }
    }
    if (-not $copied) { Write-Log 'robocopy did not finish cleanly; starting app anyway' }

    # 5) restart the app
    $targetExe = Join-Path $InstallDir $ExeName
    if (-not (Test-Path -LiteralPath $targetExe)) { $targetExe = $exeFull }
    if (Test-Path -LiteralPath $targetExe) {
        Start-Process -FilePath $targetExe -WorkingDirectory (Split-Path -Parent $targetExe)
        Write-Log ('started ' + $targetExe)
    } else {
        Write-Log ('exe missing after copy: ' + $targetExe)
    }

    if ($copied) {
        try { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
} catch {
    Write-Log ('FAILED: ' + $_.Exception.Message)
    try {
        $fallbackExe = Join-Path $InstallDir $ExeName
        if (Test-Path -LiteralPath $fallbackExe) {
            Start-Process -FilePath $fallbackExe -WorkingDirectory $InstallDir
        }
    } catch { }
}

try { Remove-Item -LiteralPath $MyInvocation.MyCommand.Path -Force -ErrorAction SilentlyContinue } catch { }
";
    }
}
