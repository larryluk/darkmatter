using System;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;

namespace DarkMatter.Core
{
    public enum TCPStatus
    {
        Ok,
        DnsFailure,
        Refused,
        Timeout,
        Other
    }

    public static class NetUtil
    {
        public static TCPStatus TcpCheck(string host, int port, double timeout = 5.0)
        {
            if (string.IsNullOrEmpty(host)) return TCPStatus.DnsFailure;
            IPAddress[] addrs;
            IPAddress literal;
            if (IPAddress.TryParse(host, out literal))
            {
                addrs = new[] { literal };
            }
            else
            {
                try { addrs = Dns.GetHostAddresses(host); }
                catch (SocketException) { return TCPStatus.DnsFailure; }
                catch (ArgumentException) { return TCPStatus.DnsFailure; }
                catch (Exception) { return TCPStatus.DnsFailure; }
            }
            if (addrs == null || addrs.Length == 0) return TCPStatus.DnsFailure;

            double t = timeout;
            if (t <= 0) t = 0.001;
            if (t > 30) t = 30;
            int ms = (int)Math.Max(1, t * 1000);
            bool anyTimeout = false;
            foreach (var addr in addrs)
            {
                Socket sock = null;
                try
                {
                    sock = new Socket(addr.AddressFamily, SocketType.Stream, ProtocolType.Tcp);
                    var ar = sock.BeginConnect(addr, port, null, null);
                    if (!ar.AsyncWaitHandle.WaitOne(ms))
                    {
                        anyTimeout = true;
                        continue;
                    }
                    try
                    {
                        sock.EndConnect(ar);
                        return TCPStatus.Ok;
                    }
                    catch (SocketException se)
                    {
                        if (se.SocketErrorCode == SocketError.ConnectionRefused) return TCPStatus.Refused;
                        if (se.SocketErrorCode == SocketError.TimedOut) anyTimeout = true;
                        if (se.SocketErrorCode == SocketError.HostNotFound || se.SocketErrorCode == SocketError.NoData || se.SocketErrorCode == SocketError.TryAgain) return TCPStatus.DnsFailure;
                    }
                }
                catch (SocketException se)
                {
                    if (se.SocketErrorCode == SocketError.ConnectionRefused) return TCPStatus.Refused;
                    if (se.SocketErrorCode == SocketError.TimedOut) anyTimeout = true;
                }
                catch (Exception)
                {
                }
                finally
                {
                    if (sock != null) { try { sock.Close(); } catch { } }
                }
            }
            return anyTimeout ? TCPStatus.Timeout : TCPStatus.Refused;
        }

        public static bool IsLocalPortFree(int port, bool allowLan)
        {
            if (TcpCheck("127.0.0.1", port, 0.25) == TCPStatus.Ok) return false;
            if (PortHasListener(port, allowLan)) return false;
            Socket sock = null;
            try
            {
                sock = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp);
                sock.Bind(new IPEndPoint(allowLan ? IPAddress.Any : IPAddress.Loopback, port));
                return true;
            }
            catch
            {
                return false;
            }
            finally
            {
                if (sock != null) { try { sock.Close(); } catch { } }
            }
        }

        // Windows lets a wildcard bind coexist with a specific-address listener, so inspect active
        // listeners in addition to the bind probe (Swift's INADDR_ANY bind fails in that case).
        private static bool PortHasListener(int port, bool allowLan)
        {
            try
            {
                var listeners = IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners();
                if (listeners == null) return false;
                for (int i = 0; i < listeners.Length; i++)
                {
                    var ep = listeners[i];
                    if (ep == null || ep.Port != port) continue;
                    if (allowLan) return true;
                    if (IPAddress.IsLoopback(ep.Address) || ep.Address.Equals(IPAddress.Any) || ep.Address.Equals(IPAddress.IPv6Any)) return true;
                }
            }
            catch { }
            return false;
        }

        public static string LanIpAddress()
        {
            string fallback = "127.0.0.1";
            try
            {
                NetworkInterface[] nics;
                try { nics = NetworkInterface.GetAllNetworkInterfaces(); }
                catch { return "127.0.0.1"; }
                if (nics == null) return "127.0.0.1";
                foreach (var nic in nics)
                {
                    try
                    {
                        if (nic.OperationalStatus != OperationalStatus.Up) continue;
                        if (nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                        if (nic.NetworkInterfaceType != NetworkInterfaceType.Ethernet && nic.NetworkInterfaceType != NetworkInterfaceType.Wireless80211) continue;
                        var ip = FirstIPv4(nic);
                        if (ip != null) return ip;
                    }
                    catch { }
                }
                foreach (var nic in nics)
                {
                    try
                    {
                        if (nic.OperationalStatus != OperationalStatus.Up) continue;
                        if (nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                        var ip = FirstIPv4(nic);
                        if (ip != null) { fallback = ip; break; }
                    }
                    catch { }
                }
            }
            catch { }
            return fallback;
        }

        private static string FirstIPv4(NetworkInterface nic)
        {
            IPInterfaceProperties props;
            try { props = nic.GetIPProperties(); } catch { return null; }
            if (props == null) return null;
            foreach (var ua in props.UnicastAddresses)
            {
                if (ua == null || ua.Address == null) continue;
                if (ua.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                var ip = ua.Address.ToString();
                if (ip.StartsWith("127.")) continue;
                return ip;
            }
            return null;
        }

        public static string LanIPAddress() { return LanIpAddress(); }

        public static string Sha256Fingerprint(string keyDataBase64)
        {
            if (string.IsNullOrEmpty(keyDataBase64)) return null;
            byte[] data;
            try { data = Convert.FromBase64String(keyDataBase64); }
            catch { return null; }
            using (var sha = SHA256.Create())
            {
                var digest = sha.ComputeHash(data);
                return "SHA256:" + Convert.ToBase64String(digest).TrimEnd('=');
            }
        }
    }
}
