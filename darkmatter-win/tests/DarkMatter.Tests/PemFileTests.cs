using System;
using System.IO;
using System.Text;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class PemFileTests
    {
        private static string Write(string dir, string name, byte[] bytes)
        {
            var p = Path.Combine(dir, name);
            File.WriteAllBytes(p, bytes);
            return p;
        }

        public static void Run()
        {
            Program.Section("pem file validation");
            Program.Check(PemFileReader.MaxBytes == 131072, "PemFileReader.MaxBytes == 128 KB");
            var dir = TestUtil.TempDir("pem");
            try
            {
                var empty = Write(dir, "empty.pem", new byte[0]);
                var re = PemFileReader.Read(empty);
                Program.Check(re.Error == "选中的文件内容为空", "空文件提示: " + re.Error);
                Program.Check(!re.Cancelled && string.IsNullOrEmpty(re.Pem), "空文件未取消且无内容");

                var big = Write(dir, "big.pem", Encoding.UTF8.GetBytes(new string('A', 131073)));
                var rb = PemFileReader.Read(big);
                Program.Check(rb.Error == "私钥文件过大，请选择 128 KB 以内的 PEM 文件", "大文件提示: " + rb.Error);

                var maxOk = Write(dir, "max.pem", Encoding.UTF8.GetBytes(new string('A', 131072)));
                var rmax = PemFileReader.Read(maxOk);
                Program.Check(rmax.Error == null && rmax.Name == "max", "恰好 128 KB 不报过大");

                var bin = Write(dir, "bin.pem", new byte[] { 0, 1, 2, 3 });
                var rbin = PemFileReader.Read(bin);
                Program.Check(rbin.Error == "选中的不是文本格式的私钥文件", "非文本提示(NUL): " + rbin.Error);

                var badUtf8 = Write(dir, "badutf8.pem", new byte[] { 0xFF, 0xFE, 0xC3, 0x28, 0xA0, 0xA1 });
                var rbad = PemFileReader.Read(badUtf8);
                Program.Check(!string.IsNullOrEmpty(rbad.Error), "非法 UTF-8 报错: " + rbad.Error);

                var spaces = Write(dir, "spaces.pem", Encoding.UTF8.GetBytes("   \r\n\t  "));
                var rsp = PemFileReader.Read(spaces);
                Program.Check(rsp.Error == "选中的不是文本格式的私钥文件", "纯空白文本提示: " + rsp.Error);

                var okText = "-----BEGIN OPENSSH PRIVATE KEY-----\nkeydata\n-----END OPENSSH PRIVATE KEY-----\n";
                var ok = Write(dir, "id_rsa_ok.pem", Encoding.UTF8.GetBytes(okText));
                var r = PemFileReader.Read(ok);
                Program.Check(r.Error == null && !r.Cancelled, "读取有效私钥文件成功");
                Program.Check(r.Name == "id_rsa_ok", "读取私钥文件并取名称: " + r.Name);
                Program.Check(r.Pem == okText.Trim(), "读取内容去除首尾空白");

                var upper = Write(dir, "ID_ED25519.PEM", Encoding.UTF8.GetBytes(okText));
                var ru = PemFileReader.Read(upper);
                Program.Check(ru.Name == "ID_ED25519", "大写 .PEM 扩展名同样去除: " + ru.Name);

                var plain = Write(dir, "mykey", Encoding.UTF8.GetBytes(okText));
                var rp = PemFileReader.Read(plain);
                Program.Check(rp.Name == "mykey", "无扩展名保留文件名: " + rp.Name);

                var missing = Path.Combine(dir, "does-not-exist.pem");
                var rmiss = PemFileReader.Read(missing);
                Program.Check(rmiss.Error == "无法读取选中的文件，请重试", "缺失文件提示: " + rmiss.Error);
            }
            finally { TestUtil.DeleteDir(dir); }
        }
    }
}
