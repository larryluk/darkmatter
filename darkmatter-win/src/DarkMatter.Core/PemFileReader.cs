using System;
using System.IO;
using System.Text;

namespace DarkMatter.Core
{
    public static class PemFileReader
    {
        public const int MaxBytes = 131072;

        public static PemPickResult Read(string path)
        {
            try
            {
                if (string.IsNullOrEmpty(path) || !File.Exists(path))
                {
                    return new PemPickResult { Cancelled = false, Error = "无法读取选中的文件，请重试" };
                }
                string name = Path.GetFileName(path);
                long size;
                try { size = new FileInfo(path).Length; }
                catch { return new PemPickResult { Cancelled = false, Error = "无法读取选中的文件，请重试" }; }
                if (size <= 0) return new PemPickResult { Cancelled = false, Error = "选中的文件内容为空" };
                if (size > MaxBytes) return new PemPickResult { Cancelled = false, Error = "私钥文件过大，请选择 128 KB 以内的 PEM 文件" };
                byte[] data;
                try { data = File.ReadAllBytes(path); }
                catch { return new PemPickResult { Cancelled = false, Error = "无法读取选中的文件，请重试" }; }
                if (data.Length == 0) return new PemPickResult { Cancelled = false, Error = "选中的文件内容为空" };
                for (int i = 0; i < data.Length; i++)
                {
                    if (data[i] == 0) return new PemPickResult { Cancelled = false, Error = "选中的不是文本格式的私钥文件" };
                }
                string text;
                try { text = new UTF8Encoding(false, true).GetString(data); }
                catch { return new PemPickResult { Cancelled = false, Error = "选中的不是文本格式的私钥文件" }; }
                string trimmed = text.Trim();
                if (trimmed.Length == 0) return new PemPickResult { Cancelled = false, Error = "选中的不是文本格式的私钥文件" };
                string baseName = name;
                if (baseName.ToLowerInvariant().EndsWith(".pem", StringComparison.Ordinal))
                {
                    baseName = baseName.Substring(0, baseName.Length - 4);
                }
                return new PemPickResult { Cancelled = false, Name = baseName, Pem = trimmed };
            }
            catch
            {
                return new PemPickResult { Cancelled = false, Error = "无法读取选中的文件，请重试" };
            }
        }
    }
}
