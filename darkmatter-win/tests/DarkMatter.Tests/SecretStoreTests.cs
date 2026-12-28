using System;
using System.IO;
using System.Linq;
using System.Text;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class SecretStoreTests
    {
        public static void Run()
        {
            Program.Section("secret store (MemorySecretStore)");
            var mem = new MemorySecretStore();
            Program.Check(mem.Get("missing") == null, "Memory 未设置账号返回 null");
            Program.Check(mem.Set("s3cret-value", "host.h1"), "Memory Set 返回 true");
            Program.Check(mem.Get("host.h1") == "s3cret-value", "Memory Get 读回密文值");
            Program.Check(mem.Set("updated", "host.h1"), "Memory 覆盖 Set 返回 true");
            Program.Check(mem.Get("host.h1") == "updated", "Memory 覆盖后为新值");
            Program.Check(mem.Set("keypem", "key.k1"), "Memory 保存密钥条目");
            Program.Check(mem.AllAccounts().Count == 2 && mem.AllAccounts().Contains("host.h1") && mem.AllAccounts().Contains("key.k1"), "Memory AllAccounts 列出账号");
            mem.Delete("host.h1");
            Program.Check(mem.Get("host.h1") == null, "Memory Delete 清除条目");
            mem.Delete("does-not-exist");
            Program.Check(mem.Get("key.k1") == "keypem", "Memory Delete 不存在的账号无副作用");
            var mem2 = new MemorySecretStore();
            Program.Check(mem2.Get("key.k1") == null, "不同 Memory 实例隔离");

            Program.Section("secret store (DpapiSecretStore)");
            if (Environment.OSVersion.Platform != PlatformID.Win32NT)
            {
                Console.WriteLine("SKIP dpapi (not Windows)");
                return;
            }
            var dir = TestUtil.TempDir("dpapi");
            var oldEnv = Environment.GetEnvironmentVariable("DM_SECRET_DIR");
            try
            {
                var store = new DpapiSecretStore(dir);
                Program.Check(store.Directory == dir, "Dpapi 使用显式目录");
                Program.Check(store.Get("missing") == null, "Dpapi 缺失条目返回 null");
                var plain = "p@ss w0rd 中文 9f3a";
                Program.Check(store.Set(plain, "host.h1"), "Dpapi Set 成功");
                Program.Check(store.Get("host.h1") == plain, "Dpapi 往返解密一致");
                var files = Directory.GetFiles(dir);
                Program.Check(files.Length == 1 && files[0].EndsWith(".bin"), "Dpapi 以 .bin 文件落盘");
                var raw = File.ReadAllBytes(files[0]);
                var rawText = Encoding.UTF8.GetString(raw);
                Program.Check(rawText.IndexOf("9f3a", StringComparison.Ordinal) < 0, "Dpapi 落盘不含明文字符串");
                Program.Check(raw.Length > 0 && raw.Take(16).Any(b => b > 0x7f || b < 0x20), "Dpapi 落盘为加密二进制");

                Program.Check(store.Set("v2", "host.h1"), "Dpapi 覆盖 Set 成功");
                Program.Check(store.Get("host.h1") == "v2", "Dpapi 覆盖后读到新值");
                Program.Check(store.Set("pemdata", "key.k1"), "Dpapi 保存密钥条目");
                Program.Check(store.Get("key.k1") == "pemdata", "Dpapi 读回密钥条目");

                var reopened = new DpapiSecretStore(dir);
                Program.Check(reopened.Get("host.h1") == "v2" && reopened.Get("key.k1") == "pemdata", "Dpapi 新实例读回持久化密文");

                store.Delete("host.h1");
                Program.Check(store.Get("host.h1") == null, "Dpapi Delete 后返回 null");
                store.Delete("does-not-exist");
                Program.Check(store.Get("key.k1") == "pemdata", "Dpapi Delete 不存在账号无副作用");

                // account names with path-ish characters must stay inside the directory
                Program.Check(store.Set("slash", "weird/account+name=1"), "Dpapi 特殊账号名 Set 成功");
                Program.Check(store.Get("weird/account+name=1") == "slash", "Dpapi 特殊账号名读回一致");
                var files2 = Directory.GetFiles(dir);
                Program.Check(files2.All(f => Path.GetDirectoryName(Path.GetFullPath(f)) == Path.GetFullPath(dir)), "Dpapi 文件全部位于指定目录");

                // DM_SECRET_DIR env is honored when no explicit directory
                Environment.SetEnvironmentVariable("DM_SECRET_DIR", dir);
                var envStore = new DpapiSecretStore();
                Program.Check(envStore.Directory == dir, "Dpapi 使用 DM_SECRET_DIR 环境变量");
                Program.Check(envStore.Get("key.k1") == "pemdata", "Dpapi 环境变量目录读回密文");
            }
            finally
            {
                Environment.SetEnvironmentVariable("DM_SECRET_DIR", oldEnv);
                TestUtil.DeleteDir(dir);
            }
        }
    }
}
