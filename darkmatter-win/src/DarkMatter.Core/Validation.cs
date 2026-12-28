using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;

namespace DarkMatter.Core
{
    public static class DMValidation
    {
        public static readonly int[] WebPorts = { 80, 443, 3000, 5000, 8000, 8080, 8443, 8888, 9000, 9090 };
        public static readonly int[] HbOptions = { 10, 30, 60 };

        public static int? ParsePort(string raw)
        {
            if (raw == null) return null;
            var s = raw.Trim();
            if (s.Length == 0) return null;
            for (var i = 0; i < s.Length; i++)
            {
                if (s[i] < '0' || s[i] > '9') return null;
            }
            int n;
            if (!int.TryParse(s, NumberStyles.None, CultureInfo.InvariantCulture, out n)) return null;
            if (n < 1 || n > 65535) return null;
            return n;
        }

        public static string EffectiveRemoteHost(string raw)
        {
            var s = (raw ?? "").Trim();
            return s.Length == 0 ? "127.0.0.1" : s;
        }

        private static bool IsAsciiDigit(char c) { return c >= '0' && c <= '9'; }
        private static bool IsAsciiLetter(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }

        private static bool IsIPv4Strict(string s)
        {
            var parts = s.Split('.');
            if (parts.Length != 4) return false;
            foreach (var p in parts)
            {
                if (p.Length == 0 || p.Length > 3) return false;
                if (p.Length > 1 && p[0] == '0') return false;
                foreach (var c in p) if (!IsAsciiDigit(c)) return false;
                int v;
                if (!int.TryParse(p, NumberStyles.None, CultureInfo.InvariantCulture, out v) || v > 255) return false;
            }
            return true;
        }

        private static bool IsIPv6Strict(string s)
        {
            if (s.IndexOf(':') < 0 || s.IndexOf('%') >= 0 || s.IndexOf(' ') >= 0) return false;
            IPAddress addr;
            return IPAddress.TryParse(s, out addr) && addr.AddressFamily == AddressFamily.InterNetworkV6;
        }

        public static bool IsValidRemoteHost(string raw)
        {
            var s = (raw ?? "").Trim();
            if (s.Length == 0) return true;
            if (s.Length > 253) return false;
            if (IsIPv4Strict(s)) return true;
            if (IsIPv6Strict(s)) return true;
            var labels = s.Split('.');
            if (labels.Length < 2) return false;
            var allNumeric = true;
            foreach (var label in labels)
            {
                if (label.Length == 0 || label.Length > 63) return false;
                if (label[0] == '-' || label[label.Length - 1] == '-') return false;
                foreach (var ch in label)
                {
                    if (!(IsAsciiLetter(ch) || IsAsciiDigit(ch) || ch == '-')) return false;
                }
                if (!label.All(IsAsciiDigit)) allNumeric = false;
            }
            if (allNumeric) return false;
            return true;
        }

        public static bool IsWebPort(int p)
        {
            return WebPorts.Contains(p);
        }

        /// <summary>
        /// Intranet web host: required, no scheme / path / port / whitespace, otherwise the same
        /// IP-or-domain rules as the tunnel remote host.
        /// </summary>
        public static bool IsValidIntranetHost(string raw)
        {
            var s = (raw ?? "").Trim();
            if (s.Length == 0) return false;
            if (s.IndexOf("://", StringComparison.Ordinal) >= 0) return false;
            if (s.IndexOf('/') >= 0 || s.IndexOf('\\') >= 0) return false;
            if (s.IndexOf(':') >= 0) return false;
            for (var i = 0; i < s.Length; i++)
            {
                if (char.IsWhiteSpace(s[i])) return false;
            }
            return IsValidRemoteHost(s);
        }

        public static string DefaultScheme(int p)
        {
            return (p == 443 || p == 8443) ? "https" : "http";
        }

        public static int BackoffFor(int attempts)
        {
            var arr = new[] { 2, 4, 8 };
            var idx = Math.Min(Math.Max(attempts - 1, 0), arr.Length - 1);
            return arr[idx];
        }

        private static string ToBase36(long value)
        {
            const string digits = "0123456789abcdefghijklmnopqrstuvwxyz";
            if (value == 0) return "0";
            var sb = new StringBuilder();
            var v = value;
            while (v > 0)
            {
                sb.Insert(0, digits[(int)(v % 36)]);
                v /= 36;
            }
            return sb.ToString();
        }

        public static string NewId(string prefix)
        {
            var ms = (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
            int r;
            lock (IdLock)
            {
                r = IdRandom.Next(100, 1000);
            }
            return prefix + ToBase36(ms) + ToBase36(r);
        }

        private static readonly object IdLock = new object();
        private static readonly Random IdRandom = new Random();

        public static string TodayString()
        {
            return DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        }

        public static string FormatDuration(int seconds)
        {
            var m = seconds / 60;
            if (m < 60) return m.ToString(CultureInfo.InvariantCulture) + " 分 " + (seconds % 60).ToString(CultureInfo.InvariantCulture) + " 秒";
            return (m / 60).ToString(CultureInfo.InvariantCulture) + " 小时 " + (m % 60).ToString(CultureInfo.InvariantCulture) + " 分";
        }

        public static string FormatFingerprint(string fp)
        {
            var raw = (fp ?? "").StartsWith("SHA256:") ? fp.Substring(7) : (fp ?? "");
            var parts = new List<string>();
            for (var i = 0; i < raw.Length; i += 4)
            {
                parts.Add(raw.Substring(i, Math.Min(4, raw.Length - i)));
            }
            return string.Join(" ", parts);
        }

        public static int NormalizeIdleMinutes(int raw)
        {
            if (raw <= 0) return 0;
            if (raw > 1440) return 0;
            return raw;
        }

        public static string ClockTime(DateTime? date = null)
        {
            return (date ?? DateTime.Now).ToString("HH:mm:ss", CultureInfo.InvariantCulture);
        }
    }
}
