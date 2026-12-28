using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading.Tasks;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class AppCoreTests
    {
        private static string TestHost() { return TestUtil.Env("DM_TEST_HOST", "127.0.0.1"); }
        private static int SshPort() { return TestUtil.EnvInt("DM_TEST_SSH_PORT", 2222); }
        private static int WebPort() { return TestUtil.EnvInt("DM_TEST_WEB_PORT", 18080); }
        private static int RawPort() { return TestUtil.EnvInt("DM_TEST_RAW_PORT", 13300); }
        private static string TestUser() { return TestUtil.Env("DM_TEST_USER", "tester"); }
        private static string TestPassword() { return TestUtil.Env("DM_TEST_PASSWORD", "secret"); }
        private static string KeyUser() { return TestUtil.Env("DM_TEST_KEY_USER", "keyuser"); }

        private static HostFormData PasswordDraft(string name, string password)
        {
            return new HostFormData { Name = name, Addr = TestHost(), Port = SshPort(), User = TestUser(), Auth = "password", Password = password };
        }

        private static void CheckNoSecretLeak(MemorySecretStore secrets, string stateText, string label)
        {
            var leaked = false;
            foreach (var acct in secrets.AllAccounts())
            {
                var val = secrets.Get(acct);
                if (!string.IsNullOrEmpty(val) && val.Length >= 4 && stateText.Contains(val)) { leaked = true; break; }
            }
            Program.Check(!leaked, label + ": state.json 不包含 SecretStore 中的任何密文值");
            Program.Check(!stateText.Contains("PRIVATE KEY"), label + ": state.json 不含 PRIVATE KEY");
        }

        private static Task<bool> ConnectDraftAndTrustAsync(AppCore core, EventCollector ev, string name, string password, Action<Host> onHost, int timeoutMs = 20000)
        {
            var mark = ev.Mark();
            core.ConnectDraft(PasswordDraft(name, password));
            var prompt = ev.WaitFor<HostKeyPromptEvent>(mark, e => e.Prompt != null && e.Prompt.Purpose == "connect", 12000);
            if (prompt == null) { Program.Check(false, "ConnectDraft 触发 hostKeyPrompt (" + name + ")"); return Task.FromResult(false); }
            core.AnswerHostKey(prompt.Prompt.Id, true);
            var done = ev.WaitFor<ConnectStateEvent>(mark, e => e.State != null && e.State.Phase == "success" && e.State.HostName == name, timeoutMs);
            if (done == null) { Program.Check(false, "ConnectDraft 连接成功 (" + name + ")"); return Task.FromResult(false); }
            var ok = TestUtil.WaitUntil(() => core.GetHost(done.State.HostId) != null && core.GetHost(done.State.HostId).Up, 5000);
            Program.Check(ok, "主机 up=true (" + name + ")");
            if (ok && onHost != null) onHost(core.GetHost(done.State.HostId));
            return Task.FromResult(ok);
        }

        // ------------------------------------------------------------------
        public static async Task RunSettingsAsync()
        {
            await Task.CompletedTask;
            Program.Section("appcore settings / theme / state");
            var dir = TestUtil.TempDir("core-settings");
            var sshDir = TestUtil.TempDir("core-settings-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            try
            {
                Program.Check(core.Version == "1.2.1", "AppCore.Version 1.2.1");
                Program.Check(core.SystemDark == false, "SystemDark 初始 false");
                Program.Check(core.Hosts.Count == 0 && core.Tunnels.Count == 0 && core.Keys.Count == 0 && core.DefaultKeys.Count == 0, "空目录初始状态为空");
                Program.Check(core.Settings.ThemeMode == "system" && core.Settings.HbSeconds == 10 && core.Settings.DefaultLan == false && core.Settings.AutoReconnect == true && core.Settings.IdleMinutes == 0 && core.Settings.IntranetEnabled == false, "Settings 默认值");
                Program.Check(core.Intranet != null && core.Intranet.Count == 0 && core.GetSnapshot().Intranet.Count == 0, "Intranet 初始为空集合");
                Program.Check(!string.IsNullOrEmpty(core.LanIp), "LanIp 已初始化: " + core.LanIp);
                var snap0 = core.GetSnapshot();
                Program.Check(snap0.Meta.Version == "1.2.1" && snap0.Meta.Platform == "Windows" && snap0.Meta.LanIp == core.LanIp, "Snapshot Meta 基础字段");
                Program.Check(snap0.Sessions.Count == 0 && snap0.Events.Count == 0, "无会话无事件");

                var mark = ev.Mark();
                core.SetThemeMode("dark");
                Program.Check(core.Settings.ThemeMode == "dark", "SetThemeMode(dark) 生效");
                var se = ev.WaitFor<StateEvent>(mark, e => e.State != null && e.State.Settings.ThemeMode == "dark", 2000);
                Program.Check(se != null, "SetThemeMode 发出 StateEvent");
                core.SetThemeMode("bogus");
                Program.Check(core.Settings.ThemeMode == "dark", "非法 themeMode 被忽略");

                mark = ev.Mark();
                core.SetHbSeconds(30);
                Program.Check(core.Settings.HbSeconds == 30 && ev.WaitFor<StateEvent>(mark, null, 2000) != null, "SetHbSeconds(30) 生效并发出 StateEvent");
                core.SetHbSeconds(15);
                Program.Check(core.Settings.HbSeconds == 30, "非法心跳间隔 15 被忽略");
                core.SetHbSeconds(60);
                Program.Check(core.Settings.HbSeconds == 60, "SetHbSeconds(60) 生效");
                core.SetHbSeconds(30);

                mark = ev.Mark();
                core.SetDefaultLan(true);
                Program.Check(core.Settings.DefaultLan == true && ev.WaitFor<StateEvent>(mark, null, 2000) != null, "SetDefaultLan(true) 生效");
                core.SetAutoReconnect(false);
                Program.Check(core.Settings.AutoReconnect == false, "SetAutoReconnect(false) 生效");
                core.SetIdleMinutes(30);
                Program.Check(core.Settings.IdleMinutes == 30, "SetIdleMinutes(30) 生效");
                core.SetIdleMinutes(9999);
                Program.Check(core.Settings.IdleMinutes == 0, "SetIdleMinutes(9999) 归一化为 0");
                core.SetIdleMinutes(30);
                Program.Check(core.Settings.IdleMinutes == 30, "SetIdleMinutes 恢复 30");

                mark = ev.Mark();
                core.SetSystemDark(true);
                var te = ev.WaitFor<SystemThemeEvent>(mark, e => e.Dark == true, 2000);
                Program.Check(core.SystemDark && te != null, "SetSystemDark(true) 更新字段并发出 SystemThemeEvent");
                core.SetSystemDark(false);
                Program.Check(!core.SystemDark, "SetSystemDark(false) 恢复");

                // state.json written by settings setters
                var statePath = Path.Combine(dir, "state.json");
                Program.Check(File.Exists(statePath), "设置修改后已写入 state.json");
                var json = File.Exists(statePath) ? File.ReadAllText(statePath) : "";
                Program.Check(json.Contains("\"themeMode\"") && json.Contains("\"dark\""), "state.json 包含 themeMode=dark");
                Program.Check(json.Contains("\"hbSeconds\"") && json.Contains("30"), "state.json 包含 hbSeconds=30");
                Program.Check(json.Contains("\"idleMinutes\"") && json.Contains("30"), "state.json 包含 idleMinutes=30");
                Program.Check(json.Contains("\"defaultLan\"") && json.Contains("\"autoReconnect\""), "settings camelCase 字段");
                CheckNoSecretLeak(secrets, json, "settings");

                core.Shutdown();
                var core2 = new AppCore(dir, new MemorySecretStore(), sshDir);
                Program.Check(core2.Settings.ThemeMode == "dark" && core2.Settings.HbSeconds == 30 && core2.Settings.DefaultLan == true && core2.Settings.AutoReconnect == false && core2.Settings.IdleMinutes == 30 && core2.Settings.IntranetEnabled == false, "重启后设置从 state.json 恢复");
                core2.Shutdown();
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunKeysAsync()
        {
            Program.Section("appcore keys (create / import / delete)");
            var dir = TestUtil.TempDir("core-keys");
            var sshDir = TestUtil.TempDir("core-keys-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            try
            {
                // empty name
                var mark = ev.Mark();
                await core.CreateKeyAsync("", 2048);
                var kr = ev.WaitFor<KeyResultEvent>(mark, e => e.Result != null && !e.Result.Ok && e.Result.Error == "请填写密钥名称", 3000);
                Program.Check(kr != null, "CreateKey 空名称返回 KeyResult 失败");
                Program.Check(ev.HasToast(mark, "请填写密钥名称"), "CreateKey 空名称 toast");
                Program.Check(core.Keys.Count == 0, "空名称不创建密钥");

                // create 2048
                mark = ev.Mark();
                await core.CreateKeyAsync("测试密钥", 2048);
                Program.Check(core.Keys.Count == 1, "CreateKeyAsync(2048) 创建密钥 (count=" + core.Keys.Count + ")");
                if (core.Keys.Count == 1)
                {
                    var k = core.Keys[0];
                    Program.Check(k.Name == "测试密钥" && k.Bits == 2048, "密钥名称/位数正确");
                    Program.Check(k.Origin == "应用内创建", "origin 为 应用内创建: " + k.Origin);
                    Program.Check(k.Date.Length == 10 && k.Date[4] == '-', "date yyyy-MM-dd");
                    Program.Check(k.Fingerprint.StartsWith("SHA256:") && k.Fingerprint.Length == 50, "指纹 SHA256 格式");
                    Program.Check(k.PublicKey.StartsWith("ssh-rsa "), "公钥 ssh-rsa 格式");
                    Program.Check(k.Id.StartsWith("k") && k.Id.Length > 3, "密钥 id 前缀 k");
                    var krOk = ev.WaitFor<KeyResultEvent>(mark, e => e.Result != null && e.Result.Ok && e.Result.KeyId == k.Id, 3000);
                    Program.Check(krOk != null, "CreateKey 发出 KeyResult ok + keyId");
                    Program.Check(ev.HasToast(mark, "密钥对已创建"), "CreateKey toast 密钥对已创建");
                    Program.Check(ev.Since(mark).Any(e => e is StateEvent && ((StateEvent)e).State.Keys.Count == 1), "CreateKey 发出 StateEvent 含新密钥");
                    Program.Check(ev.Since(mark).Any(e => e is KeyResultEvent), "CreateKey 发出 KeyResult 事件");
                    Program.Check(core.GetKey(k.Id) != null && !core.IsDefaultKey(k.Id), "GetKey 找到用户密钥");
                    var pem = core.GetKeyPrivate(k.Id);
                    Program.Check(!string.IsNullOrEmpty(pem) && pem.Contains("PRIVATE KEY"), "GetKeyPrivate 返回私钥 PEM");
                    Program.Check(secrets.AllAccounts().Any(a => secrets.Get(a) == pem), "私钥保存在 SecretStore");
                }

                var json1 = File.ReadAllText(Path.Combine(dir, "state.json"));
                Program.Check(json1.Contains("\"publicKey\"") && json1.Contains("\"fingerprint\""), "state.json 保存公钥元数据");
                CheckNoSecretLeak(secrets, json1, "user key created");

                // invalid bits
                mark = ev.Mark();
                await core.CreateKeyAsync("坏长度", 1234);
                var badBits = ev.WaitFor<KeyResultEvent>(mark, e => e.Result != null && !e.Result.Ok, 5000);
                Program.Check(badBits != null && badBits.Result.Error == "密钥长度仅支持 2048、3072 或 4096 位", "非法位数错误文案: " + (badBits == null ? "null" : badBits.Result.Error));
                Program.Check(ev.HasToast(mark, "密钥长度仅支持 2048、3072 或 4096 位"), "非法位数 toast");
                Program.Check(core.Keys.Count == 1, "非法位数不新增密钥");

                // import validation
                mark = ev.Mark();
                await core.ImportKeyAsync("", "x");
                Program.Check(ev.WaitFor<KeyResultEvent>(mark, e => e.Result != null && !e.Result.Ok && e.Result.Error == "请填写密钥名称", 3000) != null, "ImportKey 空名称错误");
                mark = ev.Mark();
                await core.ImportKeyAsync("x", "   ");
                Program.Check(ev.WaitFor<KeyResultEvent>(mark, e => e.Result != null && !e.Result.Ok && e.Result.Error == "请粘贴私钥内容", 3000) != null, "ImportKey 空 PEM 错误");
                mark = ev.Mark();
                await core.ImportKeyAsync("坏密钥", "hello not a key");
                var badImp = ev.WaitFor<KeyResultEvent>(mark, e => e.Result != null && !e.Result.Ok, 5000);
                Program.Check(badImp != null && badImp.Result.Error == "私钥导入失败，请检查私钥内容", "无效私钥导入错误文案: " + (badImp == null ? "null" : badImp.Result.Error));
                Program.Check(ev.HasToast(mark, "私钥导入失败，请检查私钥内容"), "无效私钥 toast");
                Program.Check(core.Keys.Count == 1, "无效导入不新增密钥");

                // import valid
                var gen = KeyTools.Generate(2048);
                Program.Check(gen.Ok, "生成用于导入的 2048 私钥");
                mark = ev.Mark();
                await core.ImportKeyAsync("导入密钥", gen.PrivateKey);
                Program.Check(core.Keys.Count == 2, "ImportKeyAsync 成功新增密钥");
                var imp = core.Keys.FirstOrDefault(x => x.Name == "导入密钥");
                Program.Check(imp != null, "导入的密钥存在");
                if (imp != null)
                {
                    Program.Check(imp.Origin == "导入" && imp.Bits == 2048, "导入 origin=导入, bits=2048");
                    Program.Check(imp.Fingerprint == gen.Fingerprint && imp.PublicKey == gen.PublicKey, "导入指纹/公钥与归一化结果一致");
                    Program.Check(core.GetKeyPrivate(imp.Id).Contains("PRIVATE KEY"), "导入私钥存入 SecretStore");
                    Program.Check(ev.WaitFor<KeyResultEvent>(mark, e => e.Result != null && e.Result.Ok && e.Result.KeyId == imp.Id, 3000) != null, "ImportKey 发出 KeyResult ok");
                    Program.Check(ev.HasToast(mark, "已导入密钥 导入密钥"), "ImportKey toast 已导入密钥 导入密钥");

                    // delete imported key
                    mark = ev.Mark();
                    core.DeleteKey(imp.Id);
                    Program.Check(core.Keys.Count == 1 && core.GetKey(imp.Id) == null, "DeleteKey 删除用户密钥");
                    Program.Check(core.GetKeyPrivate(imp.Id) == "", "删除后 GetKeyPrivate 为空");
                    Program.Check(ev.HasToast(mark, "已删除密钥"), "DeleteKey toast 已删除密钥");
                    Program.Check(ev.Since(mark).Any(e => e is StateEvent), "DeleteKey 发出 StateEvent");
                    Program.Check(!secrets.AllAccounts().Any(a => secrets.Get(a) == gen.PrivateKey), "删除后 SecretStore 不保留该私钥");
                }

                // persisted state reload
                core.Shutdown();
                var core2 = new AppCore(dir, secrets, sshDir);
                Program.Check(core2.Keys.Count == 1 && core2.Keys[0].Name == "测试密钥", "重启后密钥元数据保留");
                Program.Check(!string.IsNullOrEmpty(core2.GetKeyPrivate(core2.Keys[0].Id)), "重启后从 SecretStore 读回用户私钥");
                core2.Shutdown();
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunLoadResetAsync()
        {
            await Task.CompletedTask;
            Program.Section("appcore load reset (restart semantics)");
            var dir = TestUtil.TempDir("core-loadreset");
            var sshDir = TestUtil.TempDir("core-loadreset-ssh");
            try
            {
                var st = new PersistedState
                {
                    Hosts = { new Host { Id = "h1", Name = "n", Addr = "1.2.3.4", Port = 22, User = "u", Auth = "password", Up = true, HostKeyFingerprint = "SHA256:abc", HostKeyType = "ssh-ed25519", HostKeyData = "AAAA" } },
                    Tunnels = { new Tunnel { Id = "t1", HostId = "h1", Name = "主库", Rp = 18080, Lp = 18081, Lan = true, RetryEnabled = true, Status = "up", Probe = "done", Hb = 7, Uptime = 123, Retries = 2, RetryIn = 8, Ms = 42, LastUp = true, LastError = "boom", Web = new WebInfo { Title = "FileBrowser", Scheme = "http", Status = 200 } } },
                    Keys = { new KeyInfo { Id = "k1", Name = "kk", Bits = 2048, Origin = "导入", Fingerprint = "SHA256:def", PublicKey = "ssh-rsa AAAA" } },
                    Settings = new Settings { ThemeMode = "dark", HbSeconds = 30, DefaultLan = true, AutoReconnect = false, IdleMinutes = 15, IntranetEnabled = true },
                    Intranet = { new IntranetService { Id = "i1", Host = "192.168.1.10", Port = 8080, Scheme = "https", Title = "路由器" } }
                };
                new StateStore(dir).Save(st);
                var core = new AppCore(dir, new MemorySecretStore(), sshDir);
                try
                {
                    Program.Check(core.Hosts.Count == 1 && core.Hosts[0].Up == false, "加载后主机 up 重置为 false");
                    Program.Check(core.Hosts[0].HostKeyFingerprint == "SHA256:abc" && core.Hosts[0].HostKeyType == "ssh-ed25519" && core.Hosts[0].HostKeyData == "AAAA", "加载后保留主机指纹与公钥数据");
                    var t = core.Tunnels.Count == 1 ? core.Tunnels[0] : null;
                    Program.Check(t != null && t.Status == "off", "加载后隧道状态归零为 off");
                    Program.Check(t != null && t.Hb == 0 && t.Uptime == 0 && t.Retries == 0 && t.RetryIn == 0 && t.Ms == 0, "加载后隧道运行计数归零");
                    Program.Check(t != null && t.Probe == "pending" && t.Web == null && t.LastError == null, "加载后探测/网页/错误清空");
                    Program.Check(t != null && t.LastUp == true, "加载后保留 lastUp 用于恢复提示");
                    Program.Check(t != null && t.Rp == 18080 && t.Lp == 18081 && t.Lan == true && t.RetryEnabled == true, "加载后隧道配置保留");
                    Program.Check(t != null && t.Name == "主库", "加载后隧道名保留");
                    Program.Check(core.Keys.Count == 1 && core.Keys[0].Id == "k1", "加载后用户密钥元数据保留");
                    Program.Check(core.Settings.ThemeMode == "dark" && core.Settings.HbSeconds == 30 && core.Settings.DefaultLan && !core.Settings.AutoReconnect && core.Settings.IdleMinutes == 15 && core.Settings.IntranetEnabled, "加载后设置保留");
                    Program.Check(core.Intranet.Count == 1 && core.Intranet[0].Id == "i1" && core.Intranet[0].Host == "192.168.1.10" && core.Intranet[0].Port == 8080 && core.Intranet[0].Scheme == "https" && core.Intranet[0].Title == "路由器", "加载后 intranet 条目保留");
                    var snapI = core.GetSnapshot();
                    Program.Check(snapI.Intranet != null && snapI.Intranet.Count == 1 && snapI.Intranet[0].Host == "192.168.1.10", "Snapshot.Intranet 含条目");
                    var snap = core.GetSnapshot();
                    Program.Check(snap.Tunnels[0].Status == "off" && snap.Sessions.Count == 0, "加载后 Snapshot 一致且无会话");
                }
                finally { try { core.Shutdown(); } catch { } }
            }
            finally
            {
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunNetworkChangeAsync()
        {
            Program.Section("appcore network change grace/debounce");
            var dir = TestUtil.TempDir("core-net");
            var sshDir = TestUtil.TempDir("core-net-ssh");
            var core = new AppCore(dir, new MemorySecretStore(), sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            try
            {
                var host = new Host { Id = "h1", Name = "n", Addr = "127.0.0.1", Port = 1, User = "u", Auth = "password" };
                var upT = new Tunnel { Id = "up1", HostId = "h1", Rp = 13300, Lp = TestUtil.FreePort(), Lan = false, RetryEnabled = false };
                upT.Status = "up"; upT.Probe = "done"; upT.Hb = 7; upT.LastUp = true;
                var downT = new Tunnel { Id = "down1", HostId = "h1", Rp = 13300, Lp = TestUtil.FreePort(), Lan = false, RetryEnabled = true };
                downT.Status = "down"; downT.RetryIn = 8; downT.Retries = 2; downT.LastUp = true;
                core.Hosts.Add(host);
                core.Tunnels.Add(upT);
                core.Tunnels.Add(downT);

                // outage within grace: up tunnel kept
                core.HandleNetworkChange(false, 1.0);
                await Task.Delay(150);
                Program.Check(core.GetTunnel("up1").Status == "up", "网络断开宽限期内不拆 up 隧道");

                // recovery cancels teardown, resets hb, resets retry countdown
                core.HandleNetworkChange(true, 1.0);
                Program.Check(core.GetTunnel("up1").Hb == 0, "网络恢复立即探测 up 隧道 (hb=0)");
                Program.Check(core.GetTunnel("down1").RetryIn == 0, "网络恢复立即重置 down+retry 隧道 retryIn=0");
                await Task.Delay(600);
                Program.Check(core.GetTunnel("up1").Status == "up", "宽限期内恢复后不拆连接");

                // grace expiry tears down up tunnels
                core.HandleNetworkChange(false, 0.15);
                await Task.Delay(500);
                var upAfter = core.GetTunnel("up1");
                Program.Check(upAfter.Status == "down" && upAfter.LastError == "网络已断开", "宽限期后仍不可用执行清理 (status=" + upAfter.Status + ", err=" + upAfter.LastError + ")");
                Program.Check(upAfter.Hb == 0, "清理后 hb 归零");
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunConnectFlowsAsync()
        {
            Program.Section("live ssh: connect password / host key prompt");
            var dir = TestUtil.TempDir("live-connect");
            var sshDir = TestUtil.TempDir("live-connect-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            try
            {
                var mark = ev.Mark();
                core.ConnectDraft(PasswordDraft("测试甲", TestPassword()));
                var prompt = ev.WaitFor<HostKeyPromptEvent>(mark, e => e.Prompt != null && e.Prompt.Purpose == "connect", 12000);
                if (prompt == null)
                {
                    Program.Check(false, "ConnectDraft 触发 hostKeyPrompt (mock SSH " + TestHost() + ":" + SshPort() + " 不可达?)");
                    return;
                }
                var p = prompt.Prompt;
                Program.Check(p.Fingerprint.StartsWith("SHA256:") && p.Fingerprint.Length == 50, "主机指纹为 SHA256 格式: " + p.Fingerprint);
                Program.Check(!p.Mismatch && string.IsNullOrEmpty(p.OldFingerprint), "首次连接 mismatch=false oldFingerprint 为空");
                Program.Check(p.HostName == "测试甲" && string.IsNullOrEmpty(p.HostId), "提示含主机名且新主机 hostId 为空");

                var mres = ev.Mark();
                core.AnswerHostKey(p.Id, true);
                var resolved = ev.WaitFor<HostKeyResolvedEvent>(mres, null, 3000);
                Program.Check(resolved != null, "AnswerHostKey 发出 hostKeyResolved");
                var success = ev.WaitFor<ConnectStateEvent>(mark, e => e.State != null && e.State.Phase == "success", 20000);
                if (success == null)
                {
                    var fail = ev.WaitFor<ConnectStateEvent>(mark, e => e.State != null && (e.State.Phase == "failed" || e.State.Phase == "cancelled"), 200);
                    Program.Check(false, "密码连接成功 (last phase=" + (fail == null ? "none" : fail.State.Phase + ", err=" + fail.State.Error) + ")");
                    return;
                }
                Program.Check(true, "密码连接 connectState success");
                Program.Check(success.State.Steps != null && success.State.Steps.Count == 3 && success.State.Steps.All(s => s == 2), "连接步骤全部完成 [2,2,2]");
                Program.Check(success.State.IsNew, "新主机连接 isNew=true");
                Program.Check(TestUtil.WaitUntil(() => core.Hosts.Count == 1 && core.Hosts[0].Up, 5000), "新主机保存且 up=true");
                var host = core.GetHost(success.State.HostId);
                if (host == null) { Program.Check(false, "成功连接后能按 hostId 找到主机"); return; }
                Program.Check(host.Name == "测试甲" && host.Addr == TestHost() && host.Port == SshPort() && host.User == TestUser() && host.Auth == "password", "主机地址/端口/用户/认证保存正确");
                Program.Check(host.HostKeyFingerprint == p.Fingerprint, "信任指纹保存为确认值");
                Program.Check(!string.IsNullOrEmpty(host.HostKeyType) && !string.IsNullOrEmpty(host.HostKeyData), "保存主机公钥类型与数据");
                Program.Check(ev.HasToast(mark, "已连接 测试甲"), "连接成功 toast 已连接 测试甲");
                Program.Check(ev.Since(mark).Any(e => e is StateEvent && ((StateEvent)e).State.Hosts.Count == 1), "发出含新主机的 StateEvent");
                Program.Check(ev.Since(mark).OfType<ConnectStateEvent>().Any(e => e.State.Phase == "connecting"), "发出 connecting 阶段 connectState");

                var snap = core.GetSnapshot();
                Program.Check(snap.Sessions.Count == 1, "Snapshot.Sessions 含 1 条控制会话");
                if (snap.Sessions.Count == 1)
                {
                    var s = snap.Sessions[0];
                    Program.Check(s.HostId == host.Id && s.HostName == "测试甲" && s.User == TestUser() && s.Addr == TestHost() && s.Port == SshPort(), "SessionInfo 主机字段正确");
                    Program.Check(s.StartedAt > 0 && s.Uptime >= 0 && s.TunnelCount == 0, "SessionInfo startedAt/uptime/tunnelCount");
                }
                Program.Check(snap.Meta.HostCount == 1 && snap.Meta.TunnelCount == 0 && snap.Meta.KeyCount == 0, "Meta 计数正确");

                var json = File.Exists(Path.Combine(dir, "state.json")) ? File.ReadAllText(Path.Combine(dir, "state.json")) : "";
                Program.Check(json.Contains("测试甲") && json.Contains(host.HostKeyFingerprint), "state.json 已保存主机与指纹");
                CheckNoSecretLeak(secrets, json, "connected host");
                Program.Check(secrets.AllAccounts().Any(a => secrets.Get(a) == TestPassword()), "密码写入 SecretStore");

                // EditHost prefill
                var med = ev.Mark();
                core.EditHost(host.Id);
                var editEv = ev.WaitFor<HostEditEvent>(med, null, 2000);
                Program.Check(editEv != null, "EditHost 发出 HostEditEvent");
                if (editEv != null)
                {
                    var f = editEv.Form;
                    Program.Check(f.EditingId == host.Id && f.Name == "测试甲" && f.Addr == TestHost() && f.Port == SshPort() && f.User == TestUser() && f.Auth == "password", "HostEdit 表单回填主机信息");
                    Program.Check(f.Password == TestPassword(), "HostEdit 表单回填已存密码");
                }

                // SaveHostEdit while connected -> stops session, renames, toast
                var ms = ev.Mark();
                var edit = new HostFormData { EditingId = host.Id, Name = "测试甲改", Addr = TestHost(), Port = SshPort(), User = TestUser(), Auth = "password", Password = TestPassword() };
                await core.SaveHostEditAsync(edit);
                Program.Check(ev.WaitFor<ToastEvent>(ms, t => t.Text == "已保存，请重新连接主机", 3000) != null, "运行中保存主机 toast 已保存，请重新连接主机");
                Program.Check(TestUtil.WaitUntil(() => !core.Hosts[0].Up && core.Hosts[0].Name == "测试甲改", 5000), "保存后断开连接并更新名称");
                Program.Check(core.GetSnapshot().Sessions.Count == 0, "保存后控制会话断开");
                ms = ev.Mark();
                await core.SaveHostEditAsync(edit);
                Program.Check(ev.WaitFor<ToastEvent>(ms, t => t.Text == "主机信息已保存", 3000) != null, "未连接保存主机 toast 主机信息已保存");

                // StartConnectExisting with trusted host key -> no prompt
                var mcx = ev.Mark();
                core.StartConnectExisting(host.Id);
                var success2 = ev.WaitFor<ConnectStateEvent>(mcx, e => e.State != null && e.State.Phase == "success", 15000);
                Program.Check(success2 != null, "StartConnectExisting 重新连接成功");
                Program.Check(TestUtil.WaitUntil(() => core.GetHost(host.Id).Up, 5000), "StartConnectExisting 后 up=true");
                Program.Check(ev.WaitFor<HostKeyPromptEvent>(mcx, null, 300) == null, "已信任指纹不再弹确认");
                Program.Check(ev.HasToast(mcx, "已连接 测试甲改"), "重连成功 toast 使用新名称");

                // duplicate host -> toast + connect existing
                var mdup = ev.Mark();
                core.ConnectDraft(new HostFormData { Name = "重复主机", Addr = TestHost(), Port = SshPort(), User = TestUser(), Auth = "password", Password = TestPassword() });
                Program.Check(ev.WaitFor<ToastEvent>(mdup, t => t.Text == "已存在相同主机，直接连接", 3000) != null, "重复主机 toast 已存在相同主机，直接连接");
                Program.Check(core.Hosts.Count == 1, "重复主机不新增");
                Program.Check(ev.WaitFor<ConnectStateEvent>(mdup, e => e.State != null && e.State.Phase == "success", 15000) != null, "重复主机直接连接成功");

                // disconnect session
                var mdc = ev.Mark();
                await core.DisconnectHostSessionAsync(host.Id);
                Program.Check(TestUtil.WaitUntil(() => !core.GetHost(host.Id).Up, 5000), "DisconnectHostSession 后 up=false");
                Program.Check(ev.WaitFor<ToastEvent>(mdc, t => t.Text == "已断开会话", 3000) != null, "断开会话 toast 已断开会话");
                Program.Check(core.GetSnapshot().Sessions.Count == 0, "断开后 Sessions 为空");
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }

            // ---- wrong password / retry / connectToEdit ----
            Program.Section("live ssh: wrong password / retry / connectToEdit");
            var dir2 = TestUtil.TempDir("live-connect-bad");
            var sshDir2 = TestUtil.TempDir("live-connect-bad-ssh");
            var core2 = new AppCore(dir2, new MemorySecretStore(), sshDir2);
            var ev2 = new EventCollector();
            core2.OnEvent += ev2.Add;
            try
            {
                var m = ev2.Mark();
                core2.ConnectDraft(PasswordDraft("测试错误", "wrongpass"));
                var pr = ev2.WaitFor<HostKeyPromptEvent>(m, e => e.Prompt != null && e.Prompt.Purpose == "connect", 12000);
                if (pr == null) { Program.Check(false, "错误密码流程触发指纹确认"); return; }
                core2.AnswerHostKey(pr.Prompt.Id, true);
                var failed = ev2.WaitFor<ConnectStateEvent>(m, e => e.State != null && e.State.Phase == "failed", 12000);
                Program.Check(failed != null, "错误密码 connectState failed");
                if (failed != null)
                {
                    Program.Check(failed.State.Error == "密码认证失败，请检查用户名和密码", "错误密码提示文案: " + failed.State.Error);
                    Program.Check(failed.State.IsNew, "失败事件 isNew=true");
                    Program.Check(core2.Hosts.Count == 0, "连接失败不保存新主机");

                    var mretry = ev2.Mark();
                    core2.RetryConnect(failed.State.SessionId);
                    var pr2 = ev2.WaitFor<HostKeyPromptEvent>(mretry, e => e.Prompt != null && e.Prompt.Purpose == "connect", 12000);
                    Program.Check(pr2 != null, "RetryConnect 重新发起并请求指纹确认");
                    if (pr2 != null)
                    {
                        core2.AnswerHostKey(pr2.Prompt.Id, true);
                        var failed2 = ev2.WaitFor<ConnectStateEvent>(mretry, e => e.State != null && e.State.Phase == "failed" && e.State.SessionId == failed.State.SessionId, 12000);
                        Program.Check(failed2 != null && failed2.State.Error == "密码认证失败，请检查用户名和密码", "RetryConnect 复用 sessionId 并再次失败");
                    }

                    var medit = ev2.Mark();
                    core2.ConnectToEdit(failed.State.SessionId);
                    var he = ev2.WaitFor<HostEditEvent>(medit, null, 3000);
                    Program.Check(he != null, "ConnectToEdit 发出 HostEditEvent");
                    if (he != null)
                    {
                        Program.Check(he.Form.Name == "测试错误" && he.Form.Addr == TestHost() && he.Form.Port == SshPort() && he.Form.User == TestUser() && he.Form.Password == "wrongpass", "ConnectToEdit 表单保留输入");
                        Program.Check(string.IsNullOrEmpty(he.Form.EditingId), "新主机失败后编辑 editingId 为空");
                    }
                }
            }
            finally
            {
                try { core2.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir2);
                TestUtil.DeleteDir(sshDir2);
            }

            // ---- key auth ----
            Program.Section("live ssh: key auth connect");
            var dir3 = TestUtil.TempDir("live-connect-key");
            var sshDir3 = TestUtil.TempDir("live-connect-key-ssh");
            var secrets3 = new MemorySecretStore();
            var core3 = new AppCore(dir3, secrets3, sshDir3);
            var ev3 = new EventCollector();
            core3.OnEvent += ev3.Add;
            try
            {
                await core3.CreateKeyAsync("keyauth", 2048);
                Program.Check(core3.Keys.Count == 1, "生成 keyauth 密钥用于密钥认证");
                if (core3.Keys.Count != 1) return;
                var keyId = core3.Keys[0].Id;
                var m = ev3.Mark();
                core3.ConnectDraft(new HostFormData { Name = "密钥主机", Addr = TestHost(), Port = SshPort(), User = KeyUser(), Auth = "key", KeyId = keyId, Password = "" });
                var pr = ev3.WaitFor<HostKeyPromptEvent>(m, e => e.Prompt != null && e.Prompt.Purpose == "connect", 12000);
                if (pr == null) { Program.Check(false, "密钥认证连接触发指纹确认"); return; }
                Program.Check(!pr.Prompt.Mismatch && pr.Prompt.Fingerprint.StartsWith("SHA256:"), "密钥认证首次指纹确认");
                core3.AnswerHostKey(pr.Prompt.Id, true);
                var ok = ev3.WaitFor<ConnectStateEvent>(m, e => e.State != null && e.State.Phase == "success", 20000);
                if (ok == null)
                {
                    var fail = ev3.WaitFor<ConnectStateEvent>(m, e => e.State != null && e.State.Phase == "failed", 200);
                    Program.Check(false, "密钥认证连接成功 (err=" + (fail == null ? "none" : fail.State.Error) + ")");
                }
                else
                {
                    Program.Check(true, "密钥认证连接 connectState success");
                    Program.Check(TestUtil.WaitUntil(() => core3.Hosts.Count == 1 && core3.Hosts[0].Up, 5000), "密钥认证主机已保存并连接");
                    var host = core3.Hosts[0];
                    Program.Check(host.Name == "密钥主机" && host.Auth == "key" && host.KeyId == keyId && host.User == KeyUser(), "主机 auth=key 且 keyId 保存正确");
                    Program.Check(ev3.HasToast(m, "已连接 密钥主机"), "密钥认证连接成功 toast");
                    var json = File.Exists(Path.Combine(dir3, "state.json")) ? File.ReadAllText(Path.Combine(dir3, "state.json")) : "";
                    CheckNoSecretLeak(secrets3, json, "key auth host");
                }
            }
            finally
            {
                try { core3.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir3);
                TestUtil.DeleteDir(sshDir3);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunTunnelFlowsAsync()
        {
            Program.Section("live tunnels: validation / conflicts / start / probe");
            var dir = TestUtil.TempDir("live-tunnels");
            var sshDir = TestUtil.TempDir("live-tunnels-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            AppCore core2 = null;
            try
            {
                if (!await ConnectDraftAndTrustAsync(core, ev, "隧道主机", TestPassword(), null)) return;
                var hostId = core.Hosts[0].Id;
                var lpWeb = TestUtil.FreePort();
                var lpRaw = TestUtil.FreePort();

                Func<string, string, int, int, bool, Task<TunnelAddedEvent>> add = async (hid, rhost, rp, lp, lan) =>
                {
                    var mm = ev.Mark();
                    var task = core.AddTunnelAsync(hid, rhost, rp, lp, lan);
                    await Task.WhenAny(task, Task.Delay(15000));
                    return ev.WaitFor<TunnelAddedEvent>(mm, null, 3000);
                };

                var r0 = await add("no-such-host", "", WebPort(), TestUtil.FreePort(), false);
                Program.Check(r0 != null && !r0.Ok && r0.Error == "映射参数无效", "未知主机 AddTunnel 失败: " + (r0 == null ? "no event" : r0.Error));
                r0 = await add(hostId, "", 0, TestUtil.FreePort(), false);
                Program.Check(r0 != null && !r0.Ok && r0.Error == "映射参数无效", "远程端口 0 校验");
                r0 = await add(hostId, "", WebPort(), 65536, false);
                Program.Check(r0 != null && !r0.Ok && r0.Error == "映射参数无效", "本地端口 65536 校验");
                var mbaddr = ev.Mark();
                r0 = await add(hostId, "bad host", WebPort(), TestUtil.FreePort(), false);
                Program.Check(r0 != null && !r0.Ok && r0.Error == "请输入有效的 IP 或域名，留空则为 127.0.0.1", "远程地址格式校验: " + (r0 == null ? "no event" : r0.Error));
                Program.Check(ev.WaitFor<ToastEvent>(mbaddr, t => t.Text == "请输入有效的 IP 或域名，留空则为 127.0.0.1", 2000) != null, "非法远程地址 toast");
                Program.Check(core.Tunnels.Count == 0, "非法映射不保存");

                // valid web tunnel
                var mw = ev.Mark();
                var twTask = core.AddTunnelAsync(hostId, "", WebPort(), lpWeb, false);
                var addedW = ev.WaitFor<TunnelAddedEvent>(mw, null, 3000);
                Program.Check(addedW != null && addedW.Ok, "合法 web 映射 TunnelAdded ok");
                Program.Check(core.Tunnels.Count == 1, "映射加入列表");
                if (core.Tunnels.Count != 1) return;
                var tWeb = core.Tunnels[0];
                await Task.WhenAny(twTask, Task.Delay(20000));
                var webUp = await TestUtil.WaitUntilAsync(() => tWeb.Status == "up" && tWeb.Probe == "done" && tWeb.Web != null, 20000);
                Program.Check(webUp, "web 隧道 up 并完成探测 (status=" + tWeb.Status + " probe=" + tWeb.Probe + " lastErr=" + tWeb.LastError + ")");
                Program.Check(tWeb.RetryEnabled == core.Settings.AutoReconnect, "新隧道继承 autoReconnect 设置");
                Program.Check(tWeb.Web != null && tWeb.Web.Title == "FileBrowser" && tWeb.Web.Scheme == "http" && tWeb.Web.Status == 200, "HTTP 探测识别网页标题 FileBrowser: " + (tWeb.Web == null ? "null" : tWeb.Web.Title + " status=" + tWeb.Web.Status));
                Program.Check(tWeb.Rp == WebPort() && tWeb.Lp == lpWeb, "端口对保存正确");
                Program.Check(ev.HasToast(mw, "隧道已开启，正在探测服务"), "添加隧道 toast 隧道已开启，正在探测服务");
                Program.Check(ev.WaitFor<ToastEvent>(mw, t => t.Text == "探测完成：网页服务", 5000) != null, "网页探测完成 toast");
                var snap = core.GetSnapshot();
                Program.Check(snap.Events.ContainsKey(tWeb.Id) && snap.Events[tWeb.Id].Count > 0, "Snapshot.Events 记录隧道事件");
                if (snap.Events.ContainsKey(tWeb.Id))
                {
                    var log = snap.Events[tWeb.Id];
                    Program.Check(log.Any(e => e.Text == "启动成功"), "事件含 启动成功");
                    Program.Check(log.Any(e => e.Text.StartsWith("服务探测结论：网页服务")), "事件含 网页服务探测结论");
                    Program.Check(log.All(e => e.Time.Length == 8 && e.Time[2] == ':'), "事件时间为 HH:mm:ss");
                }

                // conflicts
                r0 = await add(hostId, "", WebPort(), TestUtil.FreePort(), false);
                Program.Check(r0 != null && !r0.Ok && r0.Error == "远程端口 " + WebPort() + " 已有映射", "远程端口冲突校验: " + (r0 == null ? "no event" : r0.Error));
                r0 = await add(hostId, "", RawPort(), lpWeb, false);
                Program.Check(r0 != null && !r0.Ok && r0.Error == "本地端口 " + lpWeb + " 已被占用", "本地端口冲突校验: " + (r0 == null ? "no event" : r0.Error));
                Program.Check(core.Tunnels.Count == 1, "冲突映射不保存");

                var blocker = new TcpListener(IPAddress.Loopback, 0);
                blocker.Start();
                var blocked = ((IPEndPoint)blocker.LocalEndpoint).Port;
                try
                {
                    r0 = await add(hostId, "", RawPort(), blocked, false);
                    Program.Check(r0 != null && !r0.Ok && r0.Error == "本地端口已被占用，请更换本地端口", "本地端口被其他程序占用校验: " + (r0 == null ? "no event" : r0.Error));
                }
                finally { blocker.Stop(); }

                // raw tunnel
                var mr = ev.Mark();
                var trTask = core.AddTunnelAsync(hostId, "", RawPort(), lpRaw, false);
                var addedR = ev.WaitFor<TunnelAddedEvent>(mr, null, 3000);
                Program.Check(addedR != null && addedR.Ok, "raw 映射添加成功");
                await Task.WhenAny(trTask, Task.Delay(20000));
                var tRaw = core.Tunnels.FirstOrDefault(x => x.Lp == lpRaw);
                Program.Check(tRaw != null, "raw 隧道存在");
                if (tRaw == null) return;
                var rawDone = await TestUtil.WaitUntilAsync(() => tRaw.Status == "up" && tRaw.Probe == "done", 20000);
                Program.Check(rawDone, "raw 隧道 up 并探测完成 (probe=" + tRaw.Probe + " lastErr=" + tRaw.LastError + ")");
                Program.Check(tRaw.Web == null, "非网页端口探测识别为非网页 (web=null)");
                Program.Check(ev.WaitFor<ToastEvent>(mr, t => t.Text == "探测完成：非网页服务（TCP）", 5000) != null, "非网页探测完成 toast");

                // stop / start / heartbeat / retry toggle / reconnectNow
                var mstop = ev.Mark();
                core.StopTunnel(tWeb.Id, false);
                var st = core.GetTunnel(tWeb.Id);
                Program.Check(st.Status == "off", "StopTunnel 置 off");
                Program.Check(st.Hb == 0 && st.Uptime == 0 && st.Retries == 0 && st.RetryIn == 0 && st.Probe == "pending" && st.Web == null && st.LastError == null && st.LastUp == false, "StopTunnel 清除运行时字段");
                Program.Check(ev.HasToast(mstop, "隧道已停止"), "StopTunnel toast 隧道已停止");
                Program.Check(ev.Since(mstop).Any(e => e is StateEvent), "StopTunnel 发出 StateEvent");
                var started = await core.StartTunnelAsync(tWeb.Id, false);
                Program.Check(started, "StartTunnelAsync 返回 true");
                Program.Check(await TestUtil.WaitUntilAsync(() => core.GetTunnel(tWeb.Id).Status == "up" && core.GetTunnel(tWeb.Id).Probe == "done", 15000), "StartTunnel 后 up+探测完成");
                Program.Check(await core.StartTunnelAsync(tWeb.Id, true), "已 up 再 StartTunnel 返回 true");
                var mhb = ev.Mark();
                core.SendHeartbeat(tWeb.Id);
                Program.Check(ev.WaitFor<ToastEvent>(mhb, t => t.Text == "正在发送心跳", 2000) != null, "SendHeartbeat toast 正在发送心跳");
                Program.Check(ev.Since(mhb).Any(e => e is StateEvent), "SendHeartbeat 发出 StateEvent");
                core.StopTunnel(tRaw.Id, true);
                var mhb2 = ev.Mark();
                core.SendHeartbeat(tRaw.Id);
                Program.Check(ev.WaitFor<ToastEvent>(mhb2, t => t.Text == "隧道运行中才能发送心跳", 2000) != null, "停止状态心跳提示 隧道运行中才能发送心跳");
                var mre = ev.Mark();
                await core.ReconnectNowAsync(tWeb.Id);
                Program.Check(ev.WaitFor<ToastEvent>(mre, t => t.Text == "正在发送心跳", 2000) != null, "ReconnectNow(up) 触发心跳 toast");
                core.ToggleRetry(tRaw.Id, false);
                Program.Check(!core.GetTunnel(tRaw.Id).RetryEnabled, "ToggleRetry(false) 生效");
                Program.Check(TestUtil.WaitUntil(() => { var loaded = new StateStore(dir).Load(); return loaded != null && loaded.Tunnels.Any(x => x.Id == tRaw.Id && !x.RetryEnabled); }, 3000), "ToggleRetry 持久化");
                core.ToggleRetry(tRaw.Id, true);
                Program.Check(core.GetTunnel(tRaw.Id).RetryEnabled, "ToggleRetry(true) 生效");

                // batch start/stop
                var mb = ev.Mark();
                await core.BatchStartAsync();
                Program.Check(ev.WaitFor<ToastEvent>(mb, t => t.Text == "已启动 1 条隧道", 3000) != null, "BatchStart 启动 1 条 toast: " + string.Join("|", ev.Since(mb).OfType<ToastEvent>().Select(t => t.Text)));
                Program.Check(await TestUtil.WaitUntilAsync(() => core.Tunnels.All(x => x.Status == "up" && x.Probe == "done"), 20000), "BatchStart 后全部 up+done");
                var mb2 = ev.Mark();
                await core.BatchStartAsync();
                Program.Check(ev.WaitFor<ToastEvent>(mb2, t => t.Text == "所有隧道都已连接", 3000) != null, "BatchStart 全部已连接 toast");
                var mbs = ev.Mark();
                core.BatchStop();
                Program.Check(ev.WaitFor<ToastEvent>(mbs, t => t.Text == "已停止 2 条隧道", 3000) != null, "BatchStop toast 已停止 2 条隧道");
                Program.Check(core.Tunnels.All(x => x.Status == "off"), "BatchStop 全部 off");
                var mbs2 = ev.Mark();
                core.BatchStop();
                Program.Check(ev.WaitFor<ToastEvent>(mbs2, t => t.Text == "没有正在运行的隧道", 3000) != null, "BatchStop 无运行项 toast");
                var mb3 = ev.Mark();
                await core.BatchStartAsync();
                Program.Check(ev.WaitFor<ToastEvent>(mb3, t => t.Text == "已启动 2 条隧道", 3000) != null, "BatchStart 2 条 toast");
                Program.Check(await TestUtil.WaitUntilAsync(() => core.Tunnels.All(x => x.Status == "up" && x.Probe == "done"), 20000), "BatchStart 2 条全部完成");

                // restart + state reset + restore
                Program.Section("live tunnels: restart reset / restore / clear creds / delete");
                core.Shutdown();
                core2 = new AppCore(dir, secrets, sshDir);
                var ev2 = new EventCollector();
                core2.OnEvent += ev2.Add;
                Program.Check(core2.Hosts.Count == 1 && !core2.Hosts[0].Up, "重启后主机保留且 up=false");
                Program.Check(core2.Tunnels.Count == 2, "重启后隧道保留");
                Program.Check(core2.Tunnels.All(x => x.Status == "off" && x.Probe == "pending" && x.Hb == 0 && x.Uptime == 0 && x.Web == null), "重启后隧道状态归零");
                Program.Check(core2.Tunnels.All(x => x.LastUp), "重启后 lastUp 保留用于恢复提示");
                var snap2 = core2.GetSnapshot();
                Program.Check(snap2.Sessions.Count == 0 && snap2.Events.Count == 0, "重启后会话与事件为空");
                var mrestore = ev2.Mark();
                await core2.RestoreLastAsync();
                Program.Check(ev2.WaitFor<ToastEvent>(mrestore, t => t.Text == "已启动 2 条隧道", 3000) != null, "RestoreLast toast 已启动 2 条隧道");
                Program.Check(await TestUtil.WaitUntilAsync(() => core2.Hosts[0].Up && core2.Tunnels.All(x => x.Status == "up" && x.Probe == "done"), 25000), "RestoreLast 恢复连接并探测完成");
                var webAfter = core2.Tunnels.FirstOrDefault(x => x.Lp == lpWeb);
                Program.Check(webAfter != null && webAfter.Web != null && webAfter.Web.Title == "FileBrowser", "恢复后网页服务识别仍为 FileBrowser");
                Program.Check(core2.GetSnapshot().Sessions.Count == 1, "恢复后 Sessions 含 1 条会话");

                // clear credentials: keeps hosts/tunnels/settings, stops sessions, clears password
                var mclear = ev2.Mark();
                await core2.ClearCredentialsAsync();
                Program.Check(ev2.WaitFor<ToastEvent>(mclear, t => t.Text == "已清除所有凭据", 3000) != null, "ClearCredentials toast 已清除所有凭据");
                Program.Check(core2.Hosts.Count == 1 && core2.Tunnels.Count == 2, "ClearCredentials 保留主机与映射");
                Program.Check(await TestUtil.WaitUntilAsync(() => !core2.Hosts[0].Up && core2.Tunnels.All(x => x.Status == "off"), 5000), "ClearCredentials 停止会话与隧道");
                var mf = ev2.Mark();
                core2.StartConnectExisting(core2.Hosts[0].Id);
                var failedPw = ev2.WaitFor<ConnectStateEvent>(mf, e => e.State != null && e.State.Phase == "failed", 10000);
                Program.Check(failedPw != null && failedPw.State.Error == "请填写密码", "清除凭据后连接失败提示 请填写密码: " + (failedPw == null ? "no event" : failedPw.State.Error));
                Program.Check(core2.Hosts.Count == 1 && core2.Hosts[0].Up == false, "清除凭据后主机保留且未连接");

                // delete tunnel
                var remaining = core2.Tunnels.First(x => x.Lp == lpRaw);
                var mdt = ev2.Mark();
                core2.DeleteTunnel(webAfter.Id);
                Program.Check(core2.Tunnels.Count == 1 && core2.GetTunnel(webAfter.Id) == null, "DeleteTunnel 移除映射");
                Program.Check(ev2.WaitFor<ToastEvent>(mdt, t => t.Text == "已删除映射", 3000) != null, "DeleteTunnel toast 已删除映射");
                Program.Check(!core2.GetSnapshot().Events.ContainsKey(webAfter.Id), "DeleteTunnel 清理事件日志");

                // delete host
                var mdh = ev2.Mark();
                await core2.DeleteHostAsync(core2.Hosts[0].Id);
                Program.Check(core2.Hosts.Count == 0 && core2.Tunnels.Count == 0, "DeleteHost 移除主机及全部映射");
                Program.Check(ev2.WaitFor<ToastEvent>(mdh, t => t.Text == "已删除主机", 3000) != null, "DeleteHost toast 已删除主机");
                Program.Check(core2.GetSnapshot().Sessions.Count == 0, "DeleteHost 后 Sessions 为空");
                Program.Check(await TestUtil.WaitUntilAsync(() => NetUtil.IsLocalPortFree(remaining.Lp, false), 4000), "DeleteHost 后本地转发端口已释放");
                var jsonEnd = File.Exists(Path.Combine(dir, "state.json")) ? File.ReadAllText(Path.Combine(dir, "state.json")) : "";
                Program.Check(!jsonEnd.Contains("隧道主机") && !jsonEnd.Contains("PRIVATE KEY"), "state.json 不再包含已删除主机");
                Program.Check(!secrets.AllAccounts().Any(a => secrets.Get(a) == TestPassword()), "DeleteHost 清除主机密码凭据");
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                try { if (core2 != null) core2.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunHostKeyMismatchAsync()
        {
            Program.Section("live ssh: host key mismatch / cancel / replace");
            var dir = TestUtil.TempDir("live-hostkey");
            var sshDir = TestUtil.TempDir("live-hostkey-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            try
            {
                if (!await ConnectDraftAndTrustAsync(core, ev, "指纹主机", TestPassword(), null)) return;
                var hostId = core.Hosts[0].Id;
                var realFp = core.Hosts[0].HostKeyFingerprint;
                await core.DisconnectHostSessionAsync(hostId);
                Program.Check(TestUtil.WaitUntil(() => !core.Hosts[0].Up, 5000), "断开后 up=false");

                var fake = "SHA256:" + new string('A', 43);
                core.Hosts[0].HostKeyFingerprint = fake;
                int m1 = ev.Mark();
                core.StartConnectExisting(hostId);
                var pr = ev.WaitFor<HostKeyPromptEvent>(m1, e => e.Prompt != null && e.Prompt.Purpose == "connect" && e.Prompt.Mismatch, 12000);
                if (pr == null) { Program.Check(false, "指纹变更弹出 mismatch 确认"); return; }
                Program.Check(pr.Prompt.OldFingerprint == fake && pr.Prompt.Fingerprint == realFp && pr.Prompt.Fingerprint != pr.Prompt.OldFingerprint, "提示同时给出已信任指纹与当前指纹");
                Program.Check(pr.Prompt.HostName == "指纹主机" && pr.Prompt.HostId == hostId, "mismatch 提示含主机信息");

                int mc = ev.Mark();
                core.AnswerHostKey(pr.Prompt.Id, false);
                Program.Check(ev.WaitFor<HostKeyResolvedEvent>(mc, null, 3000) != null, "取消指纹确认发出 hostKeyResolved");
                var cancelled = ev.WaitFor<ConnectStateEvent>(mc, e => e.State != null && e.State.Phase == "cancelled", 5000);
                Program.Check(cancelled != null, "取消后 connectState cancelled");
                Program.Check(!core.Hosts[0].Up, "取消后主机仍未连接");
                Program.Check(core.Hosts[0].HostKeyFingerprint == fake, "取消不修改信任指纹");

                int m2 = ev.Mark();
                core.StartConnectExisting(hostId);
                var pr2 = ev.WaitFor<HostKeyPromptEvent>(m2, e => e.Prompt != null && e.Prompt.Purpose == "connect" && e.Prompt.Mismatch, 12000);
                Program.Check(pr2 != null, "再次连接仍提示 mismatch");
                if (pr2 == null) return;
                core.AnswerHostKey(pr2.Prompt.Id, true);
                var ok = ev.WaitFor<ConnectStateEvent>(m2, e => e.State != null && e.State.Phase == "success", 15000);
                Program.Check(ok != null, "替换信任后连接成功");
                Program.Check(TestUtil.WaitUntil(() => core.Hosts[0].Up, 5000), "替换信任后 up=true");
                Program.Check(core.Hosts[0].HostKeyFingerprint == realFp && realFp != fake, "替换后信任指纹更新为当前指纹");
                var json = File.ReadAllText(Path.Combine(dir, "state.json"));
                Program.Check(json.Contains(realFp) && !json.Contains(fake), "state.json 已更新为真实指纹");

                // tunnel flow: host key mismatch when starting a tunnel
                Program.Section("live ssh: tunnel host key mismatch / trust");
                await core.DisconnectHostSessionAsync(hostId);
                Program.Check(TestUtil.WaitUntil(() => !core.Hosts[0].Up, 5000), "隧道指纹测试前已断开会话");
                core.Hosts[0].HostKeyFingerprint = fake;
                var lp = TestUtil.FreePort();
                int m3 = ev.Mark();
                var addTask = core.AddTunnelAsync(hostId, "", WebPort(), lp, false);
                await Task.WhenAny(addTask, Task.Delay(15000));
                var added = ev.WaitFor<TunnelAddedEvent>(m3, null, 3000);
                Program.Check(added != null && added.Ok, "添加隧道成功（随后等待指纹确认）");
                var tpr = ev.WaitFor<HostKeyPromptEvent>(m3, e => e.Prompt != null && e.Prompt.Purpose == "tunnel" && e.Prompt.Mismatch, 12000);
                if (tpr == null) { Program.Check(false, "隧道启动触发 tunnel 用途 mismatch 确认"); return; }
                Program.Check(tpr.Prompt.OldFingerprint == fake && tpr.Prompt.Fingerprint == realFp && tpr.Prompt.HostId == hostId, "隧道 mismatch 提示指纹字段正确");
                var tun = core.Tunnels.FirstOrDefault(x => x.Lp == lp);
                if (tun == null) { Program.Check(false, "添加的隧道在列表中"); return; }
                int m4 = ev.Mark();
                core.AnswerHostKey(tpr.Prompt.Id, false);
                Program.Check(ev.WaitFor<HostKeyResolvedEvent>(m4, null, 3000) != null, "隧道指纹取消发出 hostKeyResolved");
                Program.Check(TestUtil.WaitUntil(() => tun.Status == "down" && tun.RetryIn == 0 && !core.Hosts[0].Up, 5000), "取消后隧道 down 且不自动重连 (status=" + tun.Status + " retryIn=" + tun.RetryIn + ")");
                Program.Check(core.Hosts[0].HostKeyFingerprint == fake, "隧道取消不修改信任指纹");

                int m5 = ev.Mark();
                var stTask = core.StartTunnelAsync(tun.Id, false);
                var tpr2 = ev.WaitFor<HostKeyPromptEvent>(m5, e => e.Prompt != null && e.Prompt.Purpose == "tunnel" && e.Prompt.Mismatch, 12000);
                if (tpr2 == null) { Program.Check(false, "再次启动隧道触发 mismatch 确认"); return; }
                core.AnswerHostKey(tpr2.Prompt.Id, true);
                await Task.WhenAny(stTask, Task.Delay(20000));
                Program.Check(await TestUtil.WaitUntilAsync(() => core.Hosts[0].Up && tun.Status == "up" && tun.Probe == "done", 20000), "信任隧道指纹后连接并启动隧道 (status=" + tun.Status + " probe=" + tun.Probe + " lastErr=" + tun.LastError + ")");
                Program.Check(core.Hosts[0].HostKeyFingerprint == realFp && realFp != fake, "隧道信任替换主机指纹");
                Program.Check(tun.Web != null && tun.Web.Title == "FileBrowser", "隧道恢复后仍识别 FileBrowser");
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunIdleReleaseAsync()
        {
            Program.Section("live ssh: idle session release");
            if (TestUtil.Env("DM_SKIP_IDLE", "") == "1")
            {
                Console.WriteLine("SKIP idle session release (DM_SKIP_IDLE=1)");
                return;
            }
            var dir = TestUtil.TempDir("live-idle");
            var sshDir = TestUtil.TempDir("live-idle-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            try
            {
                core.SetIdleMinutes(1);
                Program.Check(core.Settings.IdleMinutes == 1, "设置空闲释放 1 分钟");
                if (!await ConnectDraftAndTrustAsync(core, ev, "空闲主机", TestPassword(), null)) return;
                Program.Check(core.Hosts[0].Up, "空闲测试主机已连接");
                core.StartTicker();
                var mark = ev.Mark();
                var released = await TestUtil.WaitUntilAsync(() => !core.Hosts[0].Up, 80000, 200);
                Program.Check(released, "空闲 1 分钟后自动释放控制会话");
                Program.Check(ev.WaitFor<ToastEvent>(mark, t => t.Text == "已自动释放空闲会话：空闲主机", 5000) != null, "空闲释放 toast");
                Program.Check(core.GetSnapshot().Sessions.Count == 0, "空闲释放后 Sessions 为空");
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunLanForwardAsync()
        {
            Program.Section("live tunnels: LAN forwarding on 0.0.0.0");
            var dir = TestUtil.TempDir("live-lan");
            var sshDir = TestUtil.TempDir("live-lan-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            try
            {
                if (!await ConnectDraftAndTrustAsync(core, ev, "LAN主机", TestPassword(), null)) return;
                var hostId = core.Hosts[0].Id;
                var lp = TestUtil.FreePort();
                var m = ev.Mark();
                var addTask = core.AddTunnelAsync(hostId, "", WebPort(), lp, true);
                var added = ev.WaitFor<TunnelAddedEvent>(m, null, 3000);
                Program.Check(added != null && added.Ok, "LAN 映射添加成功");
                await Task.WhenAny(addTask, Task.Delay(25000));
                var t = core.Tunnels.FirstOrDefault(x => x.Lp == lp);
                Program.Check(t != null && t.Lan, "LAN 隧道 Lan=true");
                if (t == null) return;
                Program.Check(await TestUtil.WaitUntilAsync(() => t.Status == "up" && t.Probe == "done", 20000), "LAN 隧道 up 并探测完成 (status=" + t.Status + " probe=" + t.Probe + " lastErr=" + t.LastError + ")");
                Program.Check(t.Web != null && t.Web.Title == "FileBrowser", "LAN 隧道识别网页服务 FileBrowser");
                Program.Check(NetUtil.TcpCheck("127.0.0.1", lp, 3) == TCPStatus.Ok, "LAN 隧道 127.0.0.1 可达");
                Program.Check(HttpContains(lp, "127.0.0.1", "FileBrowser"), "LAN 模式 loopback 转发数据正确");
                var lanIp = core.LanIp;
                Program.Check(!string.IsNullOrEmpty(lanIp), "本机 LAN IP 可用: " + lanIp);
                if (lanIp != "127.0.0.1")
                {
                    Program.Check(NetUtil.TcpCheck(lanIp, lp, 3) == TCPStatus.Ok, "LAN 隧道经 LAN IP 可达: " + lanIp + ":" + lp);
                    Program.Check(HttpContains(lp, lanIp, "FileBrowser"), "LAN 模式经 LAN IP 转发数据正确");
                }
                core.StopTunnel(t.Id, true);
                Program.Check(await TestUtil.WaitUntilAsync(() => NetUtil.IsLocalPortFree(lp, true), 4000), "LAN 隧道停止后 0.0.0.0 端口释放");
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ------------------------------------------------------------------
        public static async Task RunIntranetAsync()
        {
            Program.Section("appcore intranet / tunnel name / save host");
            var dir = TestUtil.TempDir("core-intranet");
            var sshDir = TestUtil.TempDir("core-intranet-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            var statePath = Path.Combine(dir, "state.json");
            try
            {
                // ---- setIntranetEnabled ----
                Program.Check(core.Settings.IntranetEnabled == false, "Settings.IntranetEnabled 默认 false");
                var mark = ev.Mark();
                core.SetIntranetEnabled(true);
                Program.Check(core.Settings.IntranetEnabled == true, "SetIntranetEnabled(true) 生效");
                Program.Check(ev.WaitFor<StateEvent>(mark, e => e.State != null && e.State.Settings.IntranetEnabled, 2000) != null, "SetIntranetEnabled 发出 StateEvent");
                Program.Check(File.Exists(statePath) && File.ReadAllText(statePath).Contains("\"intranetEnabled\": true"), "intranetEnabled 持久化到 state.json");
                Program.Check(core.GetSnapshot().Settings.IntranetEnabled, "Snapshot.Settings.intranetEnabled");

                // ---- AddIntranet validation ----
                mark = ev.Mark();
                await core.AddIntranetAsync("", 8080);
                Program.Check(ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok && e.Error == "请填写远程主机 IP", 3000) != null, "空 host 错误文案");
                mark = ev.Mark();
                await core.AddIntranetAsync("http://192.168.1.5", 8080);
                Program.Check(ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok && e.Error == "请输入有效的 IP 或域名", 3000) != null, "带协议 host 非法");
                mark = ev.Mark();
                await core.AddIntranetAsync("192.168.1.5:8080", 8080);
                Program.Check(ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok && e.Error == "请输入有效的 IP 或域名", 3000) != null, "带端口 host 非法");
                mark = ev.Mark();
                await core.AddIntranetAsync("192.168.1.5", 70000);
                Program.Check(ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok && e.Error == "端口需为 1 到 65535 之间的整数", 3000) != null, "非法端口错误文案");
                mark = ev.Mark();
                await core.AddIntranetAsync("192.168.1.5", 0);
                Program.Check(ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok && e.Error == "端口需为 1 到 65535 之间的整数", 3000) != null, "端口 0 非法");
                Program.Check(core.Intranet.Count == 0, "校验失败不保存内网条目");

                // ---- AddIntranet success: direct HTTP probe (no SSH) ----
                string addedId = null;
                using (var srv = new OneShotServer("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n<html><head><title>Intranet</title></head></html>"))
                {
                    mark = ev.Mark();
                    await core.AddIntranetAsync("127.0.0.1", srv.Port);
                    var ok = ev.WaitFor<IntranetAddedEvent>(mark, e => e.Ok, 10000);
                    Program.Check(ok != null && !string.IsNullOrEmpty(ok.Id), "AddIntranetAsync 成功事件含 id");
                    Program.Check(core.Intranet.Count == 1, "成功保存内网条目");
                    if (core.Intranet.Count == 1)
                    {
                        var it = core.Intranet[0];
                        addedId = it.Id;
                        Program.Check(ok != null && ok.Id == it.Id, "事件 id 与内网条目一致");
                        Program.Check(it.Id.StartsWith("i"), "内网条目 id 前缀 i");
                        Program.Check(it.Host == "127.0.0.1" && it.Port == srv.Port, "内网条目 host/port 保存");
                        Program.Check(it.Scheme == "http" && it.Title == "Intranet", "内网条目 scheme/title: " + it.Scheme + "/" + it.Title);
                        Program.Check(core.GetSnapshot().Intranet.Count == 1, "Snapshot.Intranet 含条目");
                    }
                    if (addedId != null)
                    {
                        var json = File.ReadAllText(statePath);
                        Program.Check(json.Contains("\"intranet\"") && json.Contains("\"scheme\"") && json.Contains("\"title\"") && json.Contains("127.0.0.1"), "state.json 保存 intranet camelCase 字段");
                        Program.Check(!json.Contains("\"password\":") && !json.Contains("PRIVATE KEY"), "state.json 不含凭据");
                        mark = ev.Mark();
                        await core.AddIntranetAsync(" 127.0.0.1 ", srv.Port);
                        Program.Check(ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok && e.Error == "该内网地址已存在", 3000) != null, "重复内网地址错误");
                        Program.Check(core.Intranet.Count == 1, "重复地址不新增条目");
                    }
                }

                // ---- non-web service rejected ----
                using (var raw = new OneShotServer("HELLO FROM RAW SERVICE\r\n"))
                {
                    mark = ev.Mark();
                    await core.AddIntranetAsync("127.0.0.1", raw.Port);
                    Program.Check(ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok && e.Error == "该地址不是网页服务，无法创建", 25000) != null, "非 HTTP(S) 服务无法创建");
                    Program.Check(core.Intranet.Count == 1, "非网页服务不保存条目");
                }

                // ---- unreachable address rejected ----
                var freePort = TestUtil.FreePort();
                mark = ev.Mark();
                await core.AddIntranetAsync("127.0.0.1", freePort);
                var fail = ev.WaitFor<IntranetAddedEvent>(mark, e => !e.Ok, 30000);
                Program.Check(fail != null && (fail.Error == "无法连接该地址，请检查 IP 和端口" || fail.Error == "探测超时，请检查 IP 和端口"), "不可达地址失败文案: " + (fail == null ? "null" : fail.Error));
                Program.Check(core.Intranet.Count == 1, "不可达地址不保存条目");

                // ---- tunnel name: AddTunnelAsync overload + RenameTunnel ----
                core.Hosts.Add(new Host { Id = "hname", Name = "nh", Addr = "127.0.0.1", Port = 1, User = "u", Auth = "password" });
                var lp = TestUtil.FreePort();
                var addTask = core.AddTunnelAsync("hname", "", 8080, lp, false, "  我的隧道  ");
                var _ = addTask.ContinueWith(t => { var ignored = t.Exception; });
                Program.Check(TestUtil.WaitUntil(() => core.Tunnels.Count == 1, 5000), "AddTunnelAsync 带 name 创建隧道");
                if (core.Tunnels.Count == 1)
                {
                    var tn = core.Tunnels[0];
                    Program.Check(tn.Name == "我的隧道", "AddTunnelAsync name trim 保存: '" + tn.Name + "'");
                    mark = ev.Mark();
                    core.RenameTunnel(tn.Id, "  新名字  ");
                    Program.Check(core.Tunnels[0].Name == "新名字", "RenameTunnel trim 保存");
                    Program.Check(ev.WaitFor<StateEvent>(mark, e => e.State != null && e.State.Tunnels.Any(x => x.Name == "新名字"), 2000) != null, "RenameTunnel 发出含新名字的 StateEvent");
                    Program.Check(File.ReadAllText(statePath).Contains("\"name\": \"新名字\""), "隧道名持久化到 state.json");
                    mark = ev.Mark();
                    core.RenameTunnel(tn.Id, "   ");
                    Program.Check(core.Tunnels[0].Name == "", "RenameTunnel 允许清空名字");
                    Program.Check(ev.WaitFor<StateEvent>(mark, e => e.State != null && e.State.Tunnels.All(x => x.Name == ""), 2000) != null, "清空名字发出 StateEvent");
                    core.RenameTunnel("no-such-id", "x");
                    Program.Check(core.Tunnels.Count == 1 && core.Tunnels[0].Name == "", "RenameTunnel 未知 id 安全忽略");
                }
                // Let the quiet start attempt finish (host 127.0.0.1:1 refuses) before reloading state.
                await Task.WhenAny(addTask, Task.Delay(15000));

                // ---- reload: intranet/intranetEnabled/name restored, then delete ----
                core.Shutdown();
                var core2 = new AppCore(dir, secrets, sshDir);
                try
                {
                    Program.Check(core2.Settings.IntranetEnabled, "重启后 intranetEnabled 恢复");
                    Program.Check(core2.Intranet.Count == 1 && core2.Intranet[0].Host == "127.0.0.1" && core2.Intranet[0].Title == "Intranet", "重启后 intranet 条目恢复");
                    Program.Check(core2.Tunnels.Count == 1 && core2.Tunnels[0].Name == "", "重启后隧道名（空）恢复");
                    var ev2 = new EventCollector();
                    core2.OnEvent += ev2.Add;
                    var mark2 = ev2.Mark();
                    core2.DeleteIntranet(core2.Intranet[0].Id);
                    Program.Check(core2.Intranet.Count == 0, "DeleteIntranet 删除条目");
                    Program.Check(ev2.WaitFor<StateEvent>(mark2, e => e.State != null && e.State.Intranet.Count == 0, 2000) != null, "DeleteIntranet 发出 StateEvent");
                    Program.Check(!File.ReadAllText(statePath).Contains("\"title\": \"Intranet\""), "删除后 state.json 不再含该条目");
                    core2.SetIntranetEnabled(false);
                    Program.Check(core2.Settings.IntranetEnabled == false, "SetIntranetEnabled(false) 生效");

                    // ---- SaveHostAsync: saves without connecting ----
                    mark2 = ev2.Mark();
                    await core2.SaveHostAsync(new HostFormData { Name = " 保存主机 ", Addr = "10.1.2.3", Port = 2222, User = "root", Auth = "password", Password = "pw" });
                    var saved = core2.Hosts.FirstOrDefault(h => h.Addr == "10.1.2.3");
                    Program.Check(saved != null && saved.Name == "保存主机" && saved.Port == 2222 && saved.User == "root", "SaveHostAsync 新建主机保存并 trim");
                    Program.Check(saved != null && saved.Up == false, "SaveHostAsync 不自动连接主机");
                    Program.Check(ev2.HasToast(mark2, "主机已保存"), "SaveHostAsync toast 主机已保存");
                    Program.Check(ev2.Since(mark2).Any(e => e is StateEvent), "SaveHostAsync 发出 StateEvent");
                    Program.Check(saved != null && secrets.Get("host." + saved.Id) == "pw", "SaveHostAsync 密码写入 SecretStore");
                    var beforeCount = core2.Hosts.Count;
                    mark2 = ev2.Mark();
                    await core2.SaveHostAsync(new HostFormData { Name = "重复", Addr = "10.1.2.3", Port = 2222, User = "root", Auth = "password", Password = "pw" });
                    Program.Check(core2.Hosts.Count == beforeCount && ev2.HasToast(mark2, "已存在相同主机"), "SaveHostAsync 重复主机不新增");
                }
                finally { try { core2.Shutdown(); } catch { } }
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        private static bool HttpContains(int port, string host, string needle)
        {
            try
            {
                using (var c = new TcpClient())
                {
                    var ar = c.BeginConnect(host, port, null, null);
                    if (!ar.AsyncWaitHandle.WaitOne(4000)) return false;
                    c.EndConnect(ar);
                    c.ReceiveTimeout = 5000;
                    var req = System.Text.Encoding.ASCII.GetBytes("GET / HTTP/1.0\r\nHost: " + host + "\r\nConnection: close\r\n\r\n");
                    var s = c.GetStream();
                    s.Write(req, 0, req.Length);
                    using (var sr = new StreamReader(s, System.Text.Encoding.UTF8))
                    {
                        var body = sr.ReadToEnd();
                        return body.IndexOf(needle, StringComparison.Ordinal) >= 0;
                    }
                }
            }
            catch { return false; }
        }
    }
}
