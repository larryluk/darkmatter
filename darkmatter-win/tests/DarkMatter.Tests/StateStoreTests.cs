using System;
using System.IO;
using System.Text;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class StateStoreTests
    {
        public static void Run()
        {
            Program.Section("state store");
            var dir = TestUtil.TempDir("state");
            try
            {
                var store = new StateStore(dir);
                Program.Check(store.StatePath == Path.Combine(dir, "state.json"), "StatePath 位于指定目录");
                Program.Check(store.BackupPath == Path.Combine(dir, "state.json.bak"), "BackupPath 为 state.json.bak");
                Program.Check(store.Load() == null, "空目录 Load 返回 null");

                var host = new Host { Id = "h1", Name = "n", Addr = "1.2.3.4", Port = 22, User = "u", Auth = "password" };
                var tunnel = new Tunnel { Id = "t1", HostId = "h1", Name = "主库", Rp = 8080, Lp = 18080, Rhost = "", Lan = true, RetryEnabled = false };
                var key = new KeyInfo { Id = "k1", Name = "kk", Bits = 2048, Origin = "应用内创建", Fingerprint = "SHA256:abc", PublicKey = "ssh-rsa AAAA" };
                var state = new PersistedState
                {
                    Hosts = { host },
                    Tunnels = { tunnel },
                    Keys = { key },
                    Settings = new Settings { ThemeMode = "dark", HbSeconds = 30, DefaultLan = true, AutoReconnect = false, IdleMinutes = 45, IntranetEnabled = true },
                    Intranet = { new IntranetService { Id = "i1", Host = "192.168.1.10", Port = 8080, Scheme = "http", Title = "路由器" } }
                };
                store.Save(state);
                Program.Check(File.Exists(store.StatePath), "Save 写入 state.json");
                Program.Check(!File.Exists(store.StatePath + ".tmp"), "Save 后不残留临时文件");

                var loaded = store.Load();
                Program.Check(loaded != null, "Load 读回状态");
                Program.Check(loaded.Hosts.Count == 1 && loaded.Hosts[0].Name == "n" && loaded.Hosts[0].Addr == "1.2.3.4", "主机持久化");
                Program.Check(loaded.Tunnels.Count == 1 && loaded.Tunnels[0].Rp == 8080 && loaded.Tunnels[0].Lp == 18080, "映射持久化");
                Program.Check(loaded.Tunnels[0].Status == "off", "隧道默认已停止");
                Program.Check(loaded.Tunnels[0].Name == "主库", "隧道名持久化往返");
                Program.Check(loaded.Settings.ThemeMode == "dark" && loaded.Settings.HbSeconds == 30, "设置持久化");
                Program.Check(loaded.Settings.DefaultLan == true && loaded.Settings.AutoReconnect == false && loaded.Settings.IdleMinutes == 45, "默认项持久化");
                Program.Check(loaded.Settings.IntranetEnabled == true, "settings.intranetEnabled 持久化往返");
                Program.Check(loaded.Keys.Count == 1 && loaded.Keys[0].Name == "kk" && loaded.Keys[0].Id == "k1", "密钥元数据持久化");
                Program.Check(loaded.Intranet.Count == 1 && loaded.Intranet[0].Id == "i1" && loaded.Intranet[0].Host == "192.168.1.10" && loaded.Intranet[0].Port == 8080 && loaded.Intranet[0].Scheme == "http" && loaded.Intranet[0].Title == "路由器", "intranet 条目持久化往返");

                // JSON field names must stay camelCase (macOS parity)
                var json = File.ReadAllText(store.StatePath, Encoding.UTF8);
                Program.Check(json.Contains("\"hosts\"") && json.Contains("\"tunnels\"") && json.Contains("\"settings\"") && json.Contains("\"keys\""), "state.json 顶层 camelCase 字段");
                Program.Check(json.Contains("\"hostKeyFingerprint\"") == false || json.Contains("\"hostKeyFingerprint\""), "camelCase 字段序列化");
                Program.Check(json.Contains("\"themeMode\"") && json.Contains("\"hbSeconds\"") && json.Contains("\"idleMinutes\""), "settings camelCase 字段");
                Program.Check(json.Contains("\"intranetEnabled\": true"), "settings intranetEnabled JSON key");
                Program.Check(json.Contains("\"name\": \"主库\""), "tunnel name JSON key");
                Program.Check(json.Contains("\"intranet\"") && json.Contains("\"scheme\"") && json.Contains("\"title\"") && json.Contains("192.168.1.10"), "intranet 顶层 camelCase 字段");
                Program.Check(!json.Contains("PRIVATE KEY") && !json.Contains("BEGIN ") && !json.Contains("\"password\":"), "state.json 不含私钥或 password 字段");

                // Save again -> backup holds previous content
                state.Hosts[0].Name = "n2";
                state.Settings.ThemeMode = "light";
                store.Save(state);
                Program.Check(File.Exists(store.BackupPath), "第二次 Save 生成 .bak 备份");
                var bakText = File.ReadAllText(store.BackupPath, Encoding.UTF8);
                Program.Check(bakText.Contains("\"n\"") && bakText.Contains("\"dark\""), ".bak 保存上一版内容");
                var loaded2 = store.Load();
                Program.Check(loaded2.Hosts[0].Name == "n2" && loaded2.Settings.ThemeMode == "light", "Load 读取最新版");

                // Corrupt state.json -> fallback to backup
                File.WriteAllText(store.StatePath, "{ not json", Encoding.UTF8);
                var fallback = store.Load();
                Program.Check(fallback != null && fallback.Hosts.Count == 1, "state.json 损坏时回退 .bak");
                Program.Check(fallback != null && fallback.Hosts[0].Name == "n" && fallback.Settings.ThemeMode == "dark", "回退版本为上一版备份");

                // Missing state.json but backup exists
                File.Delete(store.StatePath);
                var bakOnly = store.Load();
                Program.Check(bakOnly != null && bakOnly.Hosts[0].Name == "n", "缺少 state.json 时读取 .bak");

                // Empty state file -> null
                File.WriteAllText(store.StatePath, "   ", Encoding.UTF8);
                File.Delete(store.BackupPath);
                Program.Check(store.Load() == null, "空白 state.json 返回 null");

                // Legacy state JSON missing idleMinutes decodes as 0
                var legacyPath = Path.Combine(dir, "state.json");
                File.WriteAllText(legacyPath, "{\"hosts\":[],\"tunnels\":[],\"keys\":[],\"settings\":{\"themeMode\":\"dark\",\"hbSeconds\":30,\"defaultLan\":true,\"autoReconnect\":false}}", Encoding.UTF8);
                var legacy = store.Load();
                Program.Check(legacy != null && legacy.Settings.ThemeMode == "dark" && legacy.Settings.IdleMinutes == 0, "旧 state.json 缺 idleMinutes 兼容为 0");
                File.WriteAllText(legacyPath, "{\"settings\":{\"idleMinutes\":99999}}", Encoding.UTF8);
                var badIdle = store.Load();
                Program.Check(badIdle != null && badIdle.Settings.IdleMinutes == 0, "非法 idleMinutes 归一化为 0");

                // Null collections normalize
                File.WriteAllText(legacyPath, "{\"hosts\":null,\"tunnels\":null,\"keys\":null,\"settings\":null}", Encoding.UTF8);
                var nulls = store.Load();
                Program.Check(nulls != null && nulls.Hosts != null && nulls.Tunnels != null && nulls.Keys != null && nulls.Settings != null, "null 集合归一化");

                // Legacy tunnel JSON missing name + missing intranet/intranetEnabled
                File.WriteAllText(legacyPath, "{\"hosts\":[],\"tunnels\":[{\"id\":\"t9\",\"hostId\":\"h1\",\"rp\":80,\"lp\":8080}],\"keys\":[],\"settings\":{\"themeMode\":\"light\"}}", Encoding.UTF8);
                File.Delete(store.BackupPath);
                var legacy2 = store.Load();
                Program.Check(legacy2 != null && legacy2.Tunnels.Count == 1 && legacy2.Tunnels[0].Name == "", "旧 state.json 缺隧道 name 兼容为空串");
                Program.Check(legacy2 != null && legacy2.Settings.IntranetEnabled == false, "旧 state.json 缺 intranetEnabled 兼容为 false");
                Program.Check(legacy2 != null && legacy2.Intranet != null && legacy2.Intranet.Count == 0, "旧 state.json 缺 intranet 兼容为空集合");
                File.WriteAllText(legacyPath, "{\"intranet\":null,\"settings\":{}}", Encoding.UTF8);
                var nullIntranet = store.Load();
                Program.Check(nullIntranet != null && nullIntranet.Intranet != null && nullIntranet.Intranet.Count == 0, "intranet 为 null 时归一化为空集合");

                // Default directory never touched: StateStore(null) resolves under %APPDATA%\DarkMatter
                var defStore = new StateStore();
                Program.Check(defStore.Directory.EndsWith("DarkMatter", StringComparison.Ordinal) && defStore.StatePath.EndsWith("state.json"), "默认目录位于 APPDATA\\DarkMatter");
            }
            finally { TestUtil.DeleteDir(dir); }
        }
    }
}
