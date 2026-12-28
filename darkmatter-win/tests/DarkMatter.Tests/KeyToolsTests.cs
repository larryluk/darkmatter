using System;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class KeyToolsTests
    {
        private static string FingerprintOfPublicKey(string publicKey)
        {
            var parts = (publicKey ?? "").Trim().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 2) return null;
            try
            {
                var blob = Convert.FromBase64String(parts[1]);
                using (var sha = SHA256.Create())
                {
                    var hash = sha.ComputeHash(blob);
                    return "SHA256:" + Convert.ToBase64String(hash).TrimEnd('=');
                }
            }
            catch { return null; }
        }

        public static async Task Run()
        {
            Program.Section("keys (KeyTools)");
            foreach (var bits in new[] { 2048, 3072, 4096 })
            {
                var res = KeyTools.Generate(bits);
                Program.Check(res.Ok, "生成 " + bits + " 位 RSA 密钥" + (res.Ok ? "" : ": " + res.Error));
                if (!res.Ok) continue;
                Program.Check(res.Material != null, bits + " 位结果包含 Material");
                var m = res.Material ?? new KeyMaterial();
                Program.Check(res.Bits == bits && m.Bits == bits, "生成 " + bits + " 位 bits 字段正确");
                Program.Check(res.PrivateKey == m.PrivateKey && !string.IsNullOrEmpty(m.PrivateKey) && m.PrivateKey.Contains("PRIVATE KEY"), "私钥为 PEM 文本");
                Program.Check(m.PrivateKey.StartsWith("-----BEGIN RSA PRIVATE KEY-----"), bits + " 私钥为 PKCS#1 RSA PEM");
                Program.Check(m.PublicKey.StartsWith("ssh-rsa "), bits + " 公钥为 OpenSSH ssh-rsa 格式");
                Program.Check(m.PublicKey.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries).Length == 2, "公钥无多余字段/注释");
                Program.Check(m.Fingerprint.StartsWith("SHA256:") && m.Fingerprint.Length == 7 + 43 && !m.Fingerprint.Contains("="), "指纹 SHA256: + 43 字符无填充");
                var fp = FingerprintOfPublicKey(m.PublicKey);
                Program.Check(fp == m.Fingerprint, "指纹与公钥 blob SHA256 一致");
                Program.Check(res.Fingerprint == m.Fingerprint && res.PublicKey == m.PublicKey, "结果字段与 Material 一致");

                var imp = KeyTools.Normalize(m.PrivateKey);
                Program.Check(imp.Ok, bits + " 私钥 normalize 成功" + (imp.Ok ? "" : ": " + imp.Error));
                if (imp.Ok)
                {
                    Program.Check(imp.Fingerprint == m.Fingerprint, bits + " 导入同一私钥指纹一致");
                    Program.Check(imp.PublicKey == m.PublicKey, bits + " 导入公钥一致");
                    Program.Check(imp.Bits == bits, bits + " 导入 bits 一致");
                }
            }

            // whitespace tolerant normalize
            var sample = KeyTools.Generate(2048);
            if (sample.Ok)
            {
                var padded = "\n\n  " + sample.PrivateKey.Trim() + "  \n\n";
                var norm = KeyTools.Normalize(padded);
                Program.Check(norm.Ok && norm.Fingerprint == sample.Fingerprint, "normalize 容忍首尾空白");
            }
            else Program.Check(false, "生成 2048 位样本密钥用于 normalize 测试");

            // invalid bit lengths
            foreach (var bad in new[] { 0, 512, 1024, 1234, 2047, 8192 })
            {
                var r = KeyTools.Generate(bad);
                Program.Check(!r.Ok, "非法长度 " + bad + " 被拒绝");
                Program.Check(r.Error == "密钥长度仅支持 2048、3072 或 4096 位", "非法长度 " + bad + " 错误文案: " + r.Error);
                Program.Check(string.IsNullOrEmpty(r.PrivateKey) && r.Material == null, "非法长度 " + bad + " 不返回密钥");
            }

            // invalid pem inputs
            var emptyRes = KeyTools.Normalize("   ");
            Program.Check(!emptyRes.Ok && emptyRes.Error == "请粘贴私钥内容", "空私钥错误文案: " + emptyRes.Error);
            var nullRes = KeyTools.Normalize(null);
            Program.Check(!nullRes.Ok && nullRes.Error == "请粘贴私钥内容", "null 私钥报请粘贴");
            var junk = KeyTools.Normalize("hello world");
            Program.Check(!junk.Ok && junk.Error == "私钥导入失败，请检查私钥内容", "无效文本导入错误文案: " + junk.Error);
            var pubOnly = KeyTools.Normalize("ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQ== test");
            Program.Check(!pubOnly.Ok && !string.IsNullOrEmpty(pubOnly.Error), "公钥文本不能作为私钥导入");
            var fakePem = KeyTools.Normalize("-----BEGIN RSA PRIVATE KEY-----\nAAAA\n-----END RSA PRIVATE KEY-----");
            Program.Check(!fakePem.Ok, "伪造 PEM 头导入失败");

            // async API
            var asyncGen = await KeyTools.GenerateAsync(2048);
            Program.Check(asyncGen.Ok && asyncGen.Bits == 2048, "GenerateAsync 2048 成功");
            if (asyncGen.Ok)
            {
                var asyncNorm = await KeyTools.NormalizeAsync(asyncGen.PrivateKey);
                Program.Check(asyncNorm.Ok && asyncNorm.Fingerprint == asyncGen.Fingerprint, "NormalizeAsync 指纹一致");
            }
        }
    }
}
