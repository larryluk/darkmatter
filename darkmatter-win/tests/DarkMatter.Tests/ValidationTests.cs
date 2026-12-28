using System;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class ValidationTests
    {
        public static void Run()
        {
            Program.Section("validation");
            // port parsing
            Program.Check(DMValidation.ParsePort("22") == 22, "端口 22 合法");
            Program.Check(DMValidation.ParsePort(" 65535 ") == 65535, "端口 65535 合法");
            Program.Check(DMValidation.ParsePort("1") == 1, "端口 1 合法");
            Program.Check(DMValidation.ParsePort("0") == null, "端口 0 非法");
            Program.Check(DMValidation.ParsePort("65536") == null, "端口 65536 非法");
            Program.Check(DMValidation.ParsePort("abc") == null, "端口字母非法");
            Program.Check(DMValidation.ParsePort("") == null, "端口空非法");
            Program.Check(DMValidation.ParsePort("-1") == null, "端口负数非法");
            Program.Check(DMValidation.ParsePort("22a") == null, "端口混合字符非法");
            Program.Check(DMValidation.ParsePort(null) == null, "端口 null 非法");

            // remote host
            Program.Check(DMValidation.IsValidRemoteHost("") == true, "远程主机留空合法");
            Program.Check(DMValidation.IsValidRemoteHost("   ") == true, "远程主机空白合法");
            Program.Check(DMValidation.IsValidRemoteHost("127.0.0.1") == true, "IPv4 合法");
            Program.Check(DMValidation.IsValidRemoteHost("10.0.0.5") == true, "IPv4 内网地址合法");
            Program.Check(DMValidation.IsValidRemoteHost("example.com") == true, "域名合法");
            Program.Check(DMValidation.IsValidRemoteHost("my-host.example.com") == true, "带连字符域名合法");
            Program.Check(DMValidation.IsValidRemoteHost("::1") == true, "IPv6 环回合法");
            Program.Check(DMValidation.IsValidRemoteHost("abc") == false, "单段 abc 非法");
            Program.Check(DMValidation.IsValidRemoteHost("999.1.1.1") == false, "999.1.1.1 非法");
            Program.Check(DMValidation.IsValidRemoteHost("01.2.3.4") == false, "前导零 IPv4 非法");
            Program.Check(DMValidation.IsValidRemoteHost("bad host") == false, "空格非法");
            Program.Check(DMValidation.IsValidRemoteHost("a..b") == false, "空标签非法");
            Program.Check(DMValidation.IsValidRemoteHost("-a.com") == false, "标签连字符开头非法");
            Program.Check(DMValidation.IsValidRemoteHost("a-.com") == false, "标签连字符结尾非法");
            Program.Check(DMValidation.EffectiveRemoteHost("  ") == "127.0.0.1", "远程主机默认 127.0.0.1");
            Program.Check(DMValidation.EffectiveRemoteHost(" 10.0.0.5 ") == "10.0.0.5", "远程主机去空白保留");

            // intranet host (required, no scheme/path/port/whitespace)
            Program.Check(DMValidation.IsValidIntranetHost("127.0.0.1") == true, "内网 host IPv4 合法");
            Program.Check(DMValidation.IsValidIntranetHost("192.168.1.10") == true, "内网 host 内网 IPv4 合法");
            Program.Check(DMValidation.IsValidIntranetHost("nas.example.com") == true, "内网 host 域名合法");
            Program.Check(DMValidation.IsValidIntranetHost(" 10.0.0.5 ") == true, "内网 host 去空白后合法");
            Program.Check(DMValidation.IsValidIntranetHost("") == false, "内网 host 空非法");
            Program.Check(DMValidation.IsValidIntranetHost("   ") == false, "内网 host 空白非法");
            Program.Check(DMValidation.IsValidIntranetHost("http://192.168.1.10") == false, "内网 host 带协议非法");
            Program.Check(DMValidation.IsValidIntranetHost("192.168.1.10:8080") == false, "内网 host 带端口非法");
            Program.Check(DMValidation.IsValidIntranetHost("192.168.1.10/web") == false, "内网 host 带路径非法");
            Program.Check(DMValidation.IsValidIntranetHost("bad host") == false, "内网 host 含空格非法");
            Program.Check(DMValidation.IsValidIntranetHost("localhost") == false, "内网 host 单段非法");
            Program.Check(DMValidation.IsValidIntranetHost("::1") == false, "内网 host 含冒号非法");
            Program.Check(DMValidation.IsValidIntranetHost("999.1.1.1") == false, "内网 host 非法 IPv4");

            // backoff / scheme / web ports
            Program.Check(DMValidation.BackoffFor(1) == 2 && DMValidation.BackoffFor(2) == 4 && DMValidation.BackoffFor(3) == 8 && DMValidation.BackoffFor(9) == 8, "退避 2/4/8/8");
            Program.Check(DMValidation.BackoffFor(0) == 2, "退避起始下限 2");
            Program.Check(DMValidation.DefaultScheme(443) == "https" && DMValidation.DefaultScheme(8443) == "https" && DMValidation.DefaultScheme(8080) == "http", "默认协议");
            Program.Check(DMValidation.IsWebPort(80) && DMValidation.IsWebPort(3000) && DMValidation.IsWebPort(9000), "常见网页端口识别");
            Program.Check(!DMValidation.IsWebPort(22) && !DMValidation.IsWebPort(13300), "非网页端口识别");
            Program.Check(DMValidation.WebPorts.Length == 10 && DMValidation.HbOptions.Length == 3, "网页端口与心跳选项常量");
            Program.Check(DMValidation.FormatDuration(738) == "12 分 18 秒", "运行时长格式");
            Program.Check(DMValidation.FormatDuration(3600) == "1 小时 0 分", "运行时长小时格式");

            // fingerprint / idle / ids / time
            Program.Check(DMValidation.FormatFingerprint("SHA256:abcdefgh") == "abcd efgh", "指纹分组格式化");
            Program.Check(DMValidation.FormatFingerprint("abcdefghij") == "abcd efgh ij", "指纹分组尾部");
            Program.Check(DMValidation.NormalizeIdleMinutes(0) == 0 && DMValidation.NormalizeIdleMinutes(-3) == 0, "idleMinutes 0/负数归一化为 0");
            Program.Check(DMValidation.NormalizeIdleMinutes(30) == 30 && DMValidation.NormalizeIdleMinutes(1440) == 1440, "idleMinutes 1...1440 保留");
            Program.Check(DMValidation.NormalizeIdleMinutes(1441) == 0, "idleMinutes 超上限归一化为 0");
            var id1 = DMValidation.NewId("h");
            var id2 = DMValidation.NewId("h");
            Program.Check(id1.StartsWith("h") && id1.Length > 3, "NewId 带前缀");
            Program.Check(id1 != id2, "NewId 唯一");
            Program.Check(DMValidation.NewId("t").StartsWith("t"), "NewId 隧道前缀");
            Program.Check(DMValidation.TodayString().Length == 10 && DMValidation.TodayString().Contains("-"), "TodayString yyyy-MM-dd");
            Program.Check(DMValidation.ClockTime().Length == 8 && DMValidation.ClockTime().Contains(":"), "ClockTime HH:mm:ss");

            // Settings / PersistedState normalize (legacy-compatible)
            var st = new Settings { ThemeMode = "bogus", HbSeconds = 15, IdleMinutes = 99999 };
            st.Normalize();
            Program.Check(st.ThemeMode == "system", "非法 themeMode 归一化为 system");
            Program.Check(st.HbSeconds == 10, "非法心跳间隔归一化为 10");
            Program.Check(st.IdleMinutes == 0, "非法 idleMinutes 归一化为 0");
            var ps = new PersistedState { Hosts = null, Tunnels = null, Keys = null, Settings = null };
            ps.Normalize();
            Program.Check(ps.Hosts != null && ps.Tunnels != null && ps.Keys != null && ps.Settings != null, "PersistedState.Normalize 补齐空集合");
            var defaultSettings = new Settings();
            Program.Check(defaultSettings.ThemeMode == "system" && defaultSettings.HbSeconds == 10 && defaultSettings.DefaultLan == false && defaultSettings.AutoReconnect == true && defaultSettings.IdleMinutes == 0, "Settings 默认值");
            Program.Check(defaultSettings.IntranetEnabled == false, "Settings.IntranetEnabled 默认 false");
            var intranetDefault = new PersistedState();
            intranetDefault.Normalize();
            Program.Check(intranetDefault.Intranet != null && intranetDefault.Intranet.Count == 0, "PersistedState.Normalize 补齐 intranet 空集合");
        }
    }
}
