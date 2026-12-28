using System;
using System.Net;
using System.Net.Sockets;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class NetUtilTests
    {
        public static void Run()
        {
            Program.Section("net util");
            var port = TestUtil.FreePort();
            Program.Check(port > 0, "分配空闲本地端口");
            Program.Check(NetUtil.IsLocalPortFree(port, true), "空闲端口 allowLan=true 判定空闲");
            Program.Check(NetUtil.IsLocalPortFree(port, false), "空闲端口 allowLan=false 判定空闲");

            var any = new TcpListener(IPAddress.Any, port);
            any.Start();
            try
            {
                Program.Check(!NetUtil.IsLocalPortFree(port, true), "监听后判定占用(0.0.0.0, allowLan=true)");
                Program.Check(!NetUtil.IsLocalPortFree(port, false), "监听后判定占用(allowLan=false)");
                Program.Check(NetUtil.TcpCheck("127.0.0.1", port, 1.0) == TCPStatus.Ok, "tcpCheck 命中监听端口");
            }
            finally { any.Stop(); }
            Program.Check(NetUtil.IsLocalPortFree(port, true), "关闭后端口空闲");

            // Windows loopback refusal is observed after ~2s, so use the default 5s timeout here.
            var unused = TestUtil.FreePort();
            var refused = NetUtil.TcpCheck("127.0.0.1", unused, 5.0);
            Program.Check(refused == TCPStatus.Refused, "tcpCheck 未监听端口返回 Refused (got=" + refused + ")");

            var dns = NetUtil.TcpCheck("", 22, 1.0);
            Program.Check(dns == TCPStatus.DnsFailure, "tcpCheck 空主机返回 DnsFailure (got=" + dns + ")");

            var lan = NetUtil.LanIpAddress();
            Program.Check(NetUtil.LanIPAddress() == lan, "LanIPAddress 别名一致");
            IPAddress lanAddr;
            var lanOk = IPAddress.TryParse(lan, out lanAddr) && lanAddr.AddressFamily == AddressFamily.InterNetwork;
            Program.Check(lanOk, "LanIpAddress 返回 IPv4 地址: " + lan);
            Program.Check(lan != "0.0.0.0" && !string.IsNullOrEmpty(lan), "LanIpAddress 非 0.0.0.0");

            if (lanOk && lan != "127.0.0.1" && lan != "127.0.1.1")
            {
                TcpListener lanOnly = null;
                try
                {
                    lanOnly = new TcpListener(lanAddr, 0);
                    lanOnly.Start();
                    var lp = ((IPEndPoint)lanOnly.LocalEndpoint).Port;
                    Program.Check(!NetUtil.IsLocalPortFree(lp, true), "仅 LAN 地址监听时 allowLan=true 判定占用");
                    Program.Check(NetUtil.IsLocalPortFree(lp, false), "仅 LAN 地址监听时 allowLan=false（仅 127.0.0.1）仍空闲");
                    Program.Check(NetUtil.TcpCheck("127.0.0.1", lp, 0.5) != TCPStatus.Ok, "仅 LAN 监听时 127.0.0.1 不可达");
                }
                catch (Exception ex)
                {
                    Console.WriteLine("WARN 无法绑定 LAN 地址 " + lan + " 进行监听测试: " + ex.Message);
                }
                finally { if (lanOnly != null) try { lanOnly.Stop(); } catch { } }
            }
            else
            {
                Console.WriteLine("WARN LanIpAddress 回退为 " + lan + "，跳过仅 LAN 监听断言");
            }

            Program.Check(NetUtil.Sha256Fingerprint(null) == null, "Sha256Fingerprint(null) 返回 null");
            Program.Check(NetUtil.Sha256Fingerprint("!!!not-base64!!!") == null, "Sha256Fingerprint 非法 base64 返回 null");
            Program.Check(NetUtil.Sha256Fingerprint("aGVsbG8=") == "SHA256:LPJNul+wow4m6DsqxbninhsWHlwfp0JecwQzYpOLmCQ", "Sha256Fingerprint 与 SHA256(hello) 一致");

            // fingerprint cross-check with KeyTools output
            var gen = KeyTools.Generate(2048);
            if (gen.Ok)
            {
                var parts = gen.PublicKey.Trim().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                var fp = parts.Length >= 2 ? NetUtil.Sha256Fingerprint(parts[1]) : null;
                Program.Check(fp == gen.Fingerprint, "NetUtil.Sha256Fingerprint 与 KeyTools 指纹一致");
            }
        }
    }
}
