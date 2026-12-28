using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using Renci.SshNet;
using Renci.SshNet.Security;

namespace DarkMatter.Core
{
    public static class DefaultKeys
    {
        public const string Origin = "默认密钥";
        private const int MaxBytes = 131072;

        private sealed class Entry
        {
            public string Name;
            public string FullPath;
            public long Size;
            public long MtimeTicks;
            public string Attr;
            public bool IsDir;
            public bool IsLink;
        }

        private static string NormalizeDirectory(string directory)
        {
            if (string.IsNullOrEmpty(directory)) return null;
            try
            {
                string full = Path.GetFullPath(directory);
                if (full.Length > 1)
                {
                    char last = full[full.Length - 1];
                    if (last == Path.DirectorySeparatorChar || last == Path.AltDirectorySeparatorChar)
                    {
                        string trimmed = full.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
                        if (trimmed.Length > 0) full = trimmed;
                    }
                }
                return full;
            }
            catch
            {
                return directory;
            }
        }

        private static List<Entry> ListEntries(string directory)
        {
            var entries = new List<Entry>();
            string[] paths;
            try { paths = Directory.GetFileSystemEntries(directory); }
            catch { return entries; }
            foreach (var p in paths)
            {
                string name;
                try { name = Path.GetFileName(p); } catch { continue; }
                if (string.IsNullOrEmpty(name)) continue;
                if (name.StartsWith(".", StringComparison.Ordinal)) continue;
                FileAttributes attrs;
                try { attrs = File.GetAttributes(p); } catch { continue; }
                // Windows adaptation of Swift's dot-only skip: ignore Windows hidden/system files too.
                if ((attrs & (FileAttributes.Hidden | FileAttributes.System)) != 0) continue;
                var e = new Entry();
                e.Name = name;
                e.FullPath = p;
                e.IsDir = (attrs & FileAttributes.Directory) != 0;
                e.IsLink = (attrs & FileAttributes.ReparsePoint) != 0;
                e.Attr = ((int)attrs).ToString(CultureInfo.InvariantCulture);
                if (!e.IsDir)
                {
                    try
                    {
                        var fi = new FileInfo(p);
                        e.Size = fi.Length;
                        e.MtimeTicks = fi.LastWriteTimeUtc.Ticks;
                    }
                    catch { }
                }
                entries.Add(e);
            }
            entries.Sort(delegate(Entry a, Entry b) { return string.CompareOrdinal(a.Name, b.Name); });
            return entries;
        }

        /// <summary>Cheap signature of the ~/.ssh directory contents (used for change detection).</summary>
        public static string Signature(string directory)
        {
            string dir = NormalizeDirectory(directory);
            if (dir == null) return "missing:" + (directory ?? "");
            if (!Directory.Exists(dir)) return "missing:" + dir;
            var entries = ListEntries(dir);
            var sb = new StringBuilder();
            for (int i = 0; i < entries.Count; i++)
            {
                if (i > 0) sb.Append('\n');
                var e = entries[i];
                sb.Append(e.Name).Append('|').Append(e.Size).Append('|').Append(e.MtimeTicks).Append('|').Append(e.Attr);
            }
            return sb.ToString();
        }

        private static string KeyId(string absolutePath)
        {
            using (var sha = SHA256.Create())
            {
                var digest = sha.ComputeHash(Encoding.UTF8.GetBytes(absolutePath));
                var sb = new StringBuilder(digest.Length * 2);
                for (int i = 0; i < digest.Length; i++) sb.Append(digest[i].ToString("x2", CultureInfo.InvariantCulture));
                return "dk_" + sb.ToString(0, 24);
            }
        }

        private static bool IsAllowedKeyType(string name)
        {
            if (string.IsNullOrEmpty(name)) return false;
            return name == "ssh-rsa" || name == "ssh-ed25519" || name.StartsWith("ecdsa-sha2-", StringComparison.Ordinal) ||
                   name.StartsWith("sk-ssh-", StringComparison.Ordinal) || name.StartsWith("sk-ecdsa-", StringComparison.Ordinal);
        }

        private static KeyInfo ScanEntry(Entry e)
        {
            if (e.IsDir || e.IsLink) return null;
            if (e.Name.EndsWith(".pub", StringComparison.Ordinal)) return null;
            if (e.Name == "config" || e.Name == "known_hosts") return null;
            if (e.Size <= 0 || e.Size > MaxBytes) return null;
            byte[] data;
            try { data = File.ReadAllBytes(e.FullPath); }
            catch { return null; }
            if (data.Length == 0 || data.Length > MaxBytes) return null;
            for (int i = 0; i < data.Length; i++)
            {
                if (data[i] == 0) return null;
            }
            string text;
            try { text = new UTF8Encoding(false, true).GetString(data); }
            catch { return null; }
            if (!text.Contains("PRIVATE KEY")) return null;
            if (text.Contains("Proc-Type: 4,ENCRYPTED")) return null;
            try
            {
                using (var ms = new MemoryStream(data))
                using (var pkf = new PrivateKeyFile(ms))
                {
                    if (pkf.Key == null) return null;
                    var algos = pkf.HostKeyAlgorithms;
                    if (algos == null || algos.Count == 0) return null;
                    HostAlgorithm chosen = null;
                    foreach (var a in algos)
                    {
                        if (IsAllowedKeyType(a.Name)) { chosen = a; break; }
                    }
                    if (chosen == null) return null;
                    byte[] blob = chosen.Data;
                    if (blob == null || blob.Length == 0) return null;
                    string pub = chosen.Name + " " + Convert.ToBase64String(blob);
                    string fp = KeyTools.Fingerprint(blob);
                    int bits = pkf.Key.KeyLength;
                    string date = new DateTime(e.MtimeTicks, DateTimeKind.Utc).ToLocalTime().ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                    return new KeyInfo
                    {
                        Id = KeyId(e.FullPath),
                        Name = e.Name,
                        Bits = bits,
                        Origin = Origin,
                        Date = date,
                        Fingerprint = fp,
                        PublicKey = pub,
                        Path = e.FullPath
                    };
                }
            }
            catch
            {
                return null;
            }
        }

        /// <summary>Read-only scan of ~/.ssh for private keys usable as default keys.</summary>
        public static List<KeyInfo> Scan(string directory)
        {
            var result = new List<KeyInfo>();
            string dir = NormalizeDirectory(directory);
            if (dir == null || !Directory.Exists(dir)) return result;
            var entries = ListEntries(dir);
            var seen = new HashSet<string>(StringComparer.Ordinal);
            foreach (var e in entries)
            {
                KeyInfo info = ScanEntry(e);
                if (info == null) continue;
                if (seen.Add(info.Fingerprint)) result.Add(info);
            }
            result.Sort(delegate(KeyInfo a, KeyInfo b) { return string.CompareOrdinal(a.Name, b.Name); });
            return result;
        }
    }
}
