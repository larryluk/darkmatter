using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class DefaultKeysTests
    {
        // Test-only fixtures (not real credentials).
        private static readonly string[] Ed25519PrivateLines = {
            "-----BEGIN OPENSSH PRIVATE KEY-----",
            "b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW",
            "QyNTUxOQAAACB6k0faRea6+vZZynNcwRwyS7+BcVDG4xQC/l3/TuIAGQAAAIhng4uqZ4OL",
            "qgAAAAtzc2gtZWQyNTUxOQAAACB6k0faRea6+vZZynNcwRwyS7+BcVDG4xQC/l3/TuIAGQ",
            "AAAEArkHzjimntg2F6YHiEu+GwgFQ4z3BhWPjkQj+z/plzunqTR9pF5rr69lnKc1zBHDJL",
            "v4FxUMbjFAL+Xf9O4gAZAAAAAAECAwQF",
            "-----END OPENSSH PRIVATE KEY-----"
        };
        private static readonly string Ed25519PublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHqTR9pF5rr69lnKc1zBHDJLv4FxUMbjFAL+Xf9O4gAZ";
        private static readonly string[] EncryptedRsaLines = {
            "-----BEGIN RSA PRIVATE KEY-----",
            "Proc-Type: 4,ENCRYPTED",
            "DEK-Info: AES-128-CBC,0123456789ABCDEF0123456789ABCDEF",
            "",
            "C4fK8XIuhYa0s1p/WsW+IGFMqPA29RdzolJfNcX2BHLZnr8KDzVgJHsSN3CoEqqX",
            "-----END RSA PRIVATE KEY-----"
        };
        private static readonly string[] OtherSshText = { "Host example", "  HostName example.com" };

        internal static string Sha256Hex(string text)
        {
            using (var sha = SHA256.Create())
            {
                var hash = sha.ComputeHash(Encoding.UTF8.GetBytes(text));
                var sb = new StringBuilder(hash.Length * 2);
                foreach (var b in hash) sb.Append(b.ToString("x2"));
                return sb.ToString();
            }
        }

        internal static string FingerprintOfPublicKey(string publicKey)
        {
            var parts = (publicKey ?? "").Trim().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 2) return null;
            try
            {
                using (var sha = SHA256.Create())
                {
                    var hash = sha.ComputeHash(Convert.FromBase64String(parts[1]));
                    return "SHA256:" + Convert.ToBase64String(hash).TrimEnd('=');
                }
            }
            catch { return null; }
        }

        private static void WriteKey(string dir, string name, string priv, string pub)
        {
            File.WriteAllText(Path.Combine(dir, name), priv, new UTF8Encoding(false));
            if (pub != null) File.WriteAllText(Path.Combine(dir, name + ".pub"), pub + "\n", new UTF8Encoding(false));
        }

        public static void Run()
        {
            Program.Section("default keys");
            Program.Check(DefaultKeys.Origin == "默认密钥", "DefaultKeys.Origin 为 默认密钥");
            var dir = TestUtil.TempDir("dk-scan");
            var coreDir = TestUtil.TempDir("dk-core-ssh");
            var stateDir = TestUtil.TempDir("dk-core-state");
            try
            {
                var rsa = KeyTools.Generate(2048);
                Program.Check(rsa.Ok, "生成 RSA 2048 测试密钥用于默认密钥扫描");
                if (!rsa.Ok) return;
                var edPriv = string.Join("\n", Ed25519PrivateLines) + "\n";
                WriteKey(dir, "a_ed25519", edPriv, Ed25519PublicKey);
                WriteKey(dir, "b_rsa", rsa.PrivateKey, rsa.PublicKey);

                var scan1 = DefaultKeys.Scan(dir);
                Program.Check(scan1.Count == 2, "scan 仅返回 2 个可用的未加密私钥 (got=" + scan1.Count + ")");
                if (scan1.Count != 2) { Console.WriteLine("WARN scan names: " + string.Join(",", scan1.Select(k => k.Name))); return; }
                Program.Check(string.Join(",", scan1.Select(k => k.Name)) == "a_ed25519,b_rsa", "scan 按文件名排序");
                Program.Check(scan1.All(k => k.Id.StartsWith("dk_") && k.Id.Length == 27 && k.Id.Substring(3).All(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))), "id 为 dk_ + 24 位十六进制");
                Program.Check(scan1.All(k => k.Origin == DefaultKeys.Origin), "origin 为 默认密钥");
                foreach (var k in scan1)
                {
                    var full = Path.GetFullPath(Path.Combine(dir, k.Name));
                    Program.Check(k.Path == full, k.Name + " path 为绝对路径");
                    Program.Check(k.Id == "dk_" + Sha256Hex(full).Substring(0, 24), k.Name + " id 由完整路径 SHA256 前 24 位决定");
                    Program.Check(k.Date.Length == 10 && k.Date[4] == '-' && k.Date[7] == '-', k.Name + " date 为 yyyy-MM-dd");
                    Program.Check(!string.IsNullOrEmpty(k.Fingerprint) && k.Fingerprint.StartsWith("SHA256:") && k.Fingerprint.Length == 7 + 43, k.Name + " 指纹为 SHA256 格式");
                    Program.Check(k.Fingerprint == FingerprintOfPublicKey(k.PublicKey), k.Name + " 指纹与公钥 blob 一致");
                }
                var scan2 = DefaultKeys.Scan(dir);
                Program.Check(scan2.Count == scan1.Count && scan2.Select(k => k.Id).SequenceEqual(scan1.Select(k => k.Id)) && scan2.Select(k => k.Fingerprint).SequenceEqual(scan1.Select(k => k.Fingerprint)), "两次 scan 结果与 id 稳定");

                var ed = scan1.FirstOrDefault(k => k.Name == "a_ed25519");
                if (ed != null)
                {
                    Program.Check(ed.PublicKey == Ed25519PublicKey, "ED25519 派生公钥与 .pub 一致");
                    Program.Check(ed.Bits == 256, "ED25519 bits=256 (got=" + ed.Bits + ")");
                    Program.Check(ed.Fingerprint == FingerprintOfPublicKey(Ed25519PublicKey), "ED25519 指纹匹配公钥");
                    Program.Check(ed.PublicKey.StartsWith("ssh-ed25519 "), "ED25519 公钥前缀");
                    var pubText = File.ReadAllText(Path.Combine(dir, "a_ed25519.pub")).Trim();
                    Program.Check(pubText.StartsWith(ed.PublicKey), "ED25519 公钥与 .pub 文件一致");
                }
                else Program.Check(false, "scan 含 a_ed25519");

                var rsaK = scan1.FirstOrDefault(k => k.Name == "b_rsa");
                if (rsaK != null)
                {
                    Program.Check(rsaK.Bits == 2048, "RSA bits=2048 (got=" + rsaK.Bits + ")");
                    Program.Check(rsaK.PublicKey == rsa.PublicKey, "RSA 派生公钥与生成结果一致");
                    Program.Check(rsaK.Fingerprint == rsa.Fingerprint, "RSA 指纹与生成结果一致");
                    Program.Check(rsaK.PublicKey.StartsWith("ssh-rsa "), "RSA 公钥前缀");
                }
                else Program.Check(false, "scan 含 b_rsa");

                // snapshot for AppCore integration (only the 2 clean keys + .pub files)
                foreach (var f in new[] { "a_ed25519", "a_ed25519.pub", "b_rsa", "b_rsa.pub" })
                    File.Copy(Path.Combine(dir, f), Path.Combine(coreDir, f));

                var sigBase = DefaultKeys.Signature(dir);
                Program.Check(sigBase == DefaultKeys.Signature(dir), "signature 稳定");
                Program.Check(sigBase.Contains("a_ed25519") && sigBase.Contains("b_rsa"), "signature 包含密钥文件名");

                // skipped entries
                var dNew = KeyTools.Generate(2048);
                Program.Check(dNew.Ok, "生成新增密钥 d_new");
                WriteKey(dir, "d_new", dNew.PrivateKey, dNew.PublicKey);
                var sigAfterNew = DefaultKeys.Signature(dir);
                Program.Check(sigAfterNew != sigBase, "signature 在新增密钥后变化");

                var hiddenDotKey = KeyTools.Generate(2048);
                var hiddenAttrKey = KeyTools.Generate(2048);
                Program.Check(hiddenDotKey.Ok && hiddenAttrKey.Ok, "生成隐藏文件测试密钥");
                if (hiddenDotKey.Ok && hiddenAttrKey.Ok)
                {
                    WriteKey(dir, ".hidden_key", hiddenDotKey.PrivateKey, null);
                    var hiddenPath = Path.Combine(dir, "win_hidden_key");
                    WriteKey(dir, "win_hidden_key", hiddenAttrKey.PrivateKey, null);
                    File.SetAttributes(hiddenPath, FileAttributes.Hidden);
                }
                WriteKey(dir, "encrypted", string.Join("\n", EncryptedRsaLines) + "\n", null);
                WriteKey(dir, "c_copy_rsa", rsa.PrivateKey, null);
                WriteKey(dir, "notes", "hello world, not a key\n", null);
                WriteKey(dir, "config", string.Join("\n", OtherSshText) + "\n", null);
                WriteKey(dir, "known_hosts", "example.com ssh-ed25519 AAAA\n", null);
                WriteKey(dir, "orphan.pub", null, null);
                File.WriteAllText(Path.Combine(dir, "orphan.pub"), "ssh-ed25519 AAAA orphan\n");
                File.WriteAllText(Path.Combine(dir, "empty_key"), "");

                // reparse point (symlink) - may require privileges on Windows
                var symlinkPath = Path.Combine(dir, "symlink_key");
                var targetPath = Path.Combine(dir, "win_hidden_key");
                var linkMade = false;
                try
                {
                    var psi = new System.Diagnostics.ProcessStartInfo("cmd.exe", "/c mklink \"" + symlinkPath + "\" \"" + targetPath + "\"");
                    psi.UseShellExecute = false;
                    psi.CreateNoWindow = true;
                    psi.RedirectStandardOutput = true;
                    psi.RedirectStandardError = true;
                    using (var p = System.Diagnostics.Process.Start(psi))
                    {
                        p.WaitForExit(5000);
                        linkMade = p.ExitCode == 0 && File.Exists(symlinkPath);
                    }
                }
                catch { linkMade = false; }
                if (!linkMade) Console.WriteLine("WARN 无法创建符号链接（权限不足），跳过 reparse 断言");

                var scan3 = DefaultKeys.Scan(dir);
                var names3 = string.Join(",", scan3.Select(k => k.Name));
                Program.Check(scan3.Count == 3, "跳过隐藏/加密/重复/非密钥/config/known_hosts/orphan pub/空文件 (got=" + scan3.Count + ": " + names3 + ")");
                Program.Check(names3 == "a_ed25519,b_rsa,d_new", "重复指纹去重并保持文件名排序 (got=" + names3 + ")");
                Program.Check(scan3.Any(k => k.Name == "b_rsa") && !scan3.Any(k => k.Name == "c_copy_rsa"), "去重保留 b_rsa 而非 c_copy_rsa");
                Program.Check(!scan3.Any(k => k.Name == "win_hidden_key" || k.Name == ".hidden_key"), "隐藏文件被跳过");
                if (linkMade) Program.Check(!scan3.Any(k => k.Name == "symlink_key"), "reparse 符号链接被跳过");
                Program.Check(DefaultKeys.Signature(dir) != sigAfterNew, "signature 在文件变化后不同");
                var sigNow = DefaultKeys.Signature(dir);
                Program.Check(DefaultKeys.Signature(dir) == sigNow, "signature 在文件变化后稳定");

                var missingDir = Path.Combine(dir, "does-not-exist");
                var missingFull = Path.GetFullPath(missingDir);
                var missingSig = DefaultKeys.Signature(missingDir);
                Program.Check(missingSig == "missing:" + missingFull, "缺失目录 signature 含 missing 标记: " + missingSig);
                Program.Check(DefaultKeys.Scan(missingDir).Count == 0, "缺失目录 scan 返回空");
                Program.Check(DefaultKeys.Signature(missingDir) == missingSig, "缺失目录 signature 稳定");

                // AppCore integration
                RunAppCore(coreDir, stateDir, dNew.PrivateKey, dNew.PublicKey);
            }
            finally
            {
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(coreDir);
                TestUtil.DeleteDir(stateDir);
            }
        }

        private static void RunAppCore(string sshDir, string stateDir, string newKeyPem, string newKeyPub)
        {
            Program.Section("default keys (AppCore)");
            var secrets = new MemorySecretStore();
            var core = new AppCore(stateDir, secrets, sshDir);
            try
            {
                Program.Check(core.DefaultKeys.Count == 2, "AppCore 加载默认密钥 scan 结果 (count=" + core.DefaultKeys.Count + ")");
                var dk = core.DefaultKeys.FirstOrDefault(k => k.Name == "a_ed25519");
                if (dk == null) { Program.Check(false, "默认密钥含 a_ed25519"); return; }
                Program.Check(core.GetKey(dk.Id) != null && core.GetKey(dk.Id).Id == dk.Id, "GetKey 解析默认密钥");
                Program.Check(core.IsDefaultKey(dk.Id), "IsDefaultKey 识别默认密钥");
                var rsaK = core.DefaultKeys.FirstOrDefault(k => k.Name == "b_rsa");
                Program.Check(rsaK != null && !core.IsDefaultKey("no-such-id"), "非默认 id 返回 false");
                var pem = core.GetKeyPrivate(dk.Id);
                Program.Check(!string.IsNullOrEmpty(pem) && pem.Contains("PRIVATE KEY"), "GetKeyPrivate 读取默认私钥 PEM");
                var fileText = File.ReadAllText(dk.Path);
                Program.Check(pem == fileText, "GetKeyPrivate 返回文件原文");
                Program.Check(secrets.AllAccounts().Count == 0, "默认私钥不写入 SecretStore (accounts=" + secrets.AllAccounts().Count + ")");
                var snap = core.GetSnapshot();
                Program.Check(snap.DefaultKeys.Count == 2 && snap.Keys.Count == 0, "Snapshot 含 defaultKeys 且 keys 为空");
                Program.Check(snap.Meta.KeyCount == snap.Keys.Count + snap.DefaultKeys.Count, "snapshot meta.keyCount 包含默认密钥");
                Program.Check(snap.Meta.Version == core.Version && core.Version == "1.2.2", "Snapshot meta.version 为 1.2.2");
                Program.Check(snap.Meta.Platform == "Windows", "Snapshot meta.platform 为 Windows");
                Program.Check(core.GetKeyPrivate("no-such-id") == "", "未知 id 私钥为空");
                Program.Check(core.GetKey("no-such-id") == null, "未知 id GetKey 为 null");

                core.Shutdown();
                var stateText = File.Exists(core.Store.StatePath) ? File.ReadAllText(core.Store.StatePath) : "";
                Program.Check(!string.IsNullOrEmpty(stateText), "state.json 已写入");
                Program.Check(!stateText.Contains("PRIVATE KEY"), "state.json 不含私钥内容");
                Program.Check(!stateText.Contains(dk.Id), "state.json 不含默认密钥 id");

                Program.Check(core.RefreshDefaultKeys() == false, "无变化时 RefreshDefaultKeys 返回 false");
                WriteKey(sshDir, "id_new", newKeyPem, newKeyPub);
                Program.Check(core.RefreshDefaultKeys() == true, "新增密钥文件后 RefreshDefaultKeys 返回 true");
                Program.Check(core.DefaultKeys.Count == 3, "refresh 更新 DefaultKeys (count=" + core.DefaultKeys.Count + ")");
                Program.Check(core.RefreshDefaultKeys() == false, "再次 refresh 无变化返回 false");

                var toasts = new List<string>();
                Action<CoreEvent> handler = ev =>
                {
                    var t = ev as ToastEvent;
                    if (t != null) { lock (toasts) toasts.Add(t.Text); }
                };
                core.OnEvent += handler;
                core.DeleteKey(dk.Id);
                core.OnEvent -= handler;
                Program.Check(core.IsDefaultKey(dk.Id) && core.DefaultKeys.Count == 3, "DeleteKey 不删除默认密钥");
                Program.Check(toasts.Contains("默认密钥由 ~/.ssh 管理，无法在应用内删除"), "DeleteKey(default) 发出提示 toast");

                // create a user key, then clear credentials
                var createTask = core.CreateKeyAsync("临时密钥", 2048);
                createTask.Wait(60000);
                Program.Check(core.Keys.Count == 1, "CreateKeyAsync 创建用户密钥");
                Program.Check(secrets.AllAccounts().Count >= 1 && secrets.AllAccounts().All(a => !a.Contains(dk.Id)), "默认密钥 id 未进入 SecretStore");
                var clearTask = core.ClearCredentialsAsync();
                clearTask.Wait(30000);
                Program.Check(core.Keys.Count == 0, "ClearCredentials 清空用户密钥");
                Program.Check(core.DefaultKeys.Count == 3, "ClearCredentials 保留默认密钥");
                Program.Check(core.GetKey(dk.Id) != null && !string.IsNullOrEmpty(core.GetKeyPrivate(dk.Id)), "ClearCredentials 后默认密钥仍可用");
                Program.Check(secrets.AllAccounts().All(a => !a.Contains(dk.Id)), "ClearCredentials 后默认密钥仍未写入 SecretStore");
            }
            finally { try { core.Shutdown(); } catch { } }
        }
    }
}
