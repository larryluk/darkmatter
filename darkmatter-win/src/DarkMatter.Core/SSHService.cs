using System;
using System.Diagnostics;
using System.IO;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using Renci.SshNet;
using Renci.SshNet.Common;
using Renci.SshNet.Security;

namespace DarkMatter.Core
{
    /// <summary>
    /// In-process SSH transport built on SSH.NET: one SshClient per connected host and one
    /// ForwardedPortLocal per tunnel, matching ../darkmatter-macos/Sources/DarkMatterKit/SSHService*.swift.
    /// </summary>
    public class SSHService
    {
        private sealed class HostKeyCheck
        {
            public HostKeyInfo Info;
            public string Expected = "";
            public bool Mismatch;
        }

        public static HostKeyInfo HostKeyInfoFrom(byte[] rawHostKey, string keyType)
        {
            if (rawHostKey == null) return null;
            string fp;
            using (var sha = SHA256.Create())
            {
                fp = "SHA256:" + Convert.ToBase64String(sha.ComputeHash(rawHostKey)).TrimEnd('=');
            }
            return new HostKeyInfo(fp, keyType ?? "", Convert.ToBase64String(rawHostKey));
        }

        public static string ForwardSpec(Tunnel tunnel)
        {
            string bind = tunnel.Lan ? "0.0.0.0" : "127.0.0.1";
            string rhost = DMValidation.EffectiveRemoteHost(tunnel.Rhost);
            return bind + ":" + tunnel.Lp + ":" + rhost + ":" + tunnel.Rp;
        }

        public bool CheckControl(SshClient client)
        {
            try { return client != null && client.IsConnected; }
            catch { return false; }
        }

        public void StopControl(SshClient client)
        {
            if (client == null) return;
            try { if (client.IsConnected) client.Disconnect(); } catch { }
            try { client.Dispose(); } catch { }
        }

        /// <summary>Fetches the server host key via a real SSH handshake that is aborted at key verification.</summary>
        public HostKeyInfo FetchHostKey(string addr, int port)
        {
            return FetchHostKey(addr, port, 8.0);
        }

        /// <summary>
        /// Fetches the server host key with a bounded connect + handshake timeout (seconds).
        /// Never authenticates and never touches trust state / known_hosts.
        /// </summary>
        public HostKeyInfo FetchHostKey(string addr, int port, double timeoutSeconds)
        {
            double timeout = timeoutSeconds;
            if (timeout <= 0) timeout = 8.0;
            if (timeout > 30) timeout = 30;
            int timeoutMs = (int)Math.Max(100, timeout * 1000.0);
            var chk = NetUtil.TcpCheck(addr, port, timeout);
            if (chk == TCPStatus.DnsFailure) throw SSHError.Dns();
            if (chk == TCPStatus.Refused) throw SSHError.ConnectFailed();
            if (chk == TCPStatus.Timeout) throw SSHError.Timeout();
            if (chk == TCPStatus.Other) throw SSHError.ConnectFailed();

            HostKeyInfo captured = null;
            ConnectionInfo ci;
            try
            {
                var auth = new AuthenticationMethod[] { new NoneAuthenticationMethod("dm") };
                ci = new ConnectionInfo(addr, port, "dm", auth);
                ci.Timeout = TimeSpan.FromMilliseconds(timeoutMs);
                ci.RetryAttempts = 0;
            }
            catch (Exception)
            {
                throw SSHError.Handshake();
            }
            using (var client = new SshClient(ci))
            {
                client.HostKeyReceived += delegate(object sender, HostKeyEventArgs e)
                {
                    try { captured = HostKeyInfoFrom(e.HostKey, e.HostKeyName); }
                    catch { captured = null; }
                    e.CanTrust = false;
                };
                try
                {
                    client.Connect();
                }
                catch (SshOperationTimeoutException)
                {
                    if (captured != null) return captured;
                    throw SSHError.Timeout();
                }
                catch (TimeoutException)
                {
                    if (captured != null) return captured;
                    throw SSHError.Timeout();
                }
                catch (SshException ex)
                {
                    if (captured != null) return captured;
                    string m = (ex.Message ?? "").ToLowerInvariant();
                    if (m.Contains("timed out") || m.Contains("timeout")) throw SSHError.Timeout();
                    throw SSHError.Handshake();
                }
                catch (SocketException sex)
                {
                    if (captured != null) return captured;
                    throw MapSocket(sex);
                }
                catch (IOException ioex)
                {
                    if (captured != null) return captured;
                    string m = (ioex.Message ?? "").ToLowerInvariant();
                    if (m.Contains("timed out") || m.Contains("timeout")) throw SSHError.Timeout();
                    throw SSHError.Handshake();
                }
                catch (Exception)
                {
                    if (captured != null) return captured;
                    throw SSHError.Handshake();
                }
                if (captured != null) return captured;
                throw SSHError.Handshake();
            }
        }

        private static SSHError MapSocket(SocketException sex)
        {
            switch (sex.SocketErrorCode)
            {
                case SocketError.HostNotFound:
                case SocketError.NoData:
                case SocketError.TryAgain:
                    return SSHError.Dns();
                case SocketError.ConnectionRefused:
                    return SSHError.ConnectFailed();
                case SocketError.TimedOut:
                    return SSHError.Timeout();
                case SocketError.NetworkUnreachable:
                case SocketError.HostUnreachable:
                case SocketError.NetworkDown:
                    return SSHError.ConnectFailed();
                default:
                    return SSHError.ConnectFailed();
            }
        }

        /// <summary>Opens a live SSH control connection for the host (auth by password or in-memory private key).</summary>
        public SshClient StartControl(Host host, string password, string privateKey, string expectedFingerprint)
        {
            bool keyAuth = host.Auth == "key";
            AuthenticationMethod[] methods;
            if (keyAuth)
            {
                if (string.IsNullOrEmpty(privateKey)) throw SSHError.KeyMissing();
                PrivateKeyFile pkf = null;
                try
                {
                    var ms = new MemoryStream(Encoding.UTF8.GetBytes(privateKey));
                    pkf = new PrivateKeyFile(ms);
                }
                catch (Exception)
                {
                    throw SSHError.AuthKey();
                }
                try
                {
                    methods = new AuthenticationMethod[] { new PrivateKeyAuthenticationMethod(host.User, new IPrivateKeySource[] { pkf }) };
                }
                catch (Exception)
                {
                    throw SSHError.AuthKey();
                }
            }
            else
            {
                if (string.IsNullOrEmpty(password)) throw SSHError.PasswordMissing();
                // Swift prefers password,keyboard-interactive; answer kbd prompts with the same password.
                var pwMethod = new PasswordAuthenticationMethod(host.User, password);
                var kbdMethod = new KeyboardInteractiveAuthenticationMethod(host.User);
                string pwCopy = password;
                kbdMethod.AuthenticationPrompt += delegate(object sender, AuthenticationPromptEventArgs e)
                {
                    if (e == null || e.Prompts == null) return;
                    for (int i = 0; i < e.Prompts.Count; i++)
                    {
                        try { e.Prompts[i].Response = pwCopy; } catch { }
                    }
                };
                methods = new AuthenticationMethod[] { pwMethod, kbdMethod };
            }

            ConnectionInfo ci;
            SshClient client = null;
            try
            {
                ci = new ConnectionInfo(host.Addr, host.Port, host.User, methods);
                ci.Timeout = TimeSpan.FromSeconds(15);
                ci.RetryAttempts = 0;
                client = new SshClient(ci);
                client.KeepAliveInterval = TimeSpan.FromSeconds(15);
            }
            catch (Exception)
            {
                if (client != null) { try { client.Dispose(); } catch { } }
                throw SSHError.Other("SSH 连接失败，请重试");
            }

            var check = new HostKeyCheck();
            check.Expected = expectedFingerprint ?? "";
            client.HostKeyReceived += delegate(object sender, HostKeyEventArgs e)
            {
                HostKeyInfo info;
                try { info = HostKeyInfoFrom(e.HostKey, e.HostKeyName); }
                catch { info = null; }
                if (info == null)
                {
                    e.CanTrust = false;
                    return;
                }
                if (check.Expected.Length > 0 && info.Fingerprint == check.Expected)
                {
                    e.CanTrust = true;
                    return;
                }
                check.Info = info;
                check.Mismatch = check.Expected.Length > 0 && info.Fingerprint != check.Expected;
                e.CanTrust = false;
            };

            try
            {
                client.Connect();
                if (!client.IsConnected)
                {
                    try { client.Dispose(); } catch { }
                    throw SSHError.ConnectFailed();
                }
                return client;
            }
            catch (SshAuthenticationException ex)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                string m = (ex.Message ?? "").ToLowerInvariant();
                if (m.Contains("permission denied") || m.Length == 0) throw AuthFailure(keyAuth);
                throw AuthFailure(keyAuth);
            }
            catch (SshOperationTimeoutException)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                throw SSHError.Timeout();
            }
            catch (TimeoutException)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                throw SSHError.Timeout();
            }
            catch (SshPassPhraseNullOrEmptyException)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                throw SSHError.AuthKey();
            }
            catch (SshConnectionException ex)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                throw ClassifySshText(ex.Message, keyAuth);
            }
            catch (SshException ex)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                throw ClassifySshText(ex.Message, keyAuth);
            }
            catch (SocketException sex)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                throw MapSocket(sex);
            }
            catch (IOException ioex)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                var inner = ioex.InnerException as SocketException;
                if (inner != null) throw MapSocket(inner);
                throw ClassifySshText(ioex.Message, keyAuth);
            }
            catch (SSHError)
            {
                SafeDispose(client);
                throw;
            }
            catch (Exception ex)
            {
                SafeDispose(client);
                if (check.Info != null) throw HostKeyFailure(check);
                throw ClassifySshText(ex.Message, keyAuth);
            }
        }

        private static void SafeDispose(SshClient client)
        {
            if (client == null) return;
            try { if (client.IsConnected) client.Disconnect(); } catch { }
            try { client.Dispose(); } catch { }
        }

        private static SSHError HostKeyFailure(HostKeyCheck check)
        {
            if (check.Mismatch)
            {
                return SSHError.HostKeyMismatch(check.Expected, check.Info);
            }
            return SSHError.HostKeyUnknown(check.Info);
        }

        private static SSHError AuthFailure(bool keyAuth)
        {
            return keyAuth ? SSHError.AuthKey() : SSHError.AuthPassword();
        }

        private static SSHError ClassifySshText(string raw, bool keyAuth)
        {
            string low = (raw ?? "").ToLowerInvariant();
            if (low.Contains("permission denied")) return AuthFailure(keyAuth);
            if (low.Contains("could not resolve hostname") || low.Contains("name or service not known") || low.Contains("nodename nor servname")) return SSHError.Dns();
            if (low.Contains("connection refused")) return SSHError.ConnectFailed();
            if (low.Contains("timed out") || low.Contains("timeout")) return SSHError.Timeout();
            if (low.Contains("no route to host") || low.Contains("network is unreachable")) return SSHError.ConnectFailed();
            if (low.Contains("host key verification failed") || low.Contains("remote host identification has changed") || low.Contains("host key")) return SSHError.HostKeyRejected();
            if (low.Contains("no matching host key type") || low.Contains("no matching key exchange") || low.Contains("kex_exchange_identification") ||
                low.Contains("key exchange") || low.Contains("negotiation") || low.Contains("identification") || low.Contains("handshake"))
                return SSHError.Handshake();
            if (low.Contains("connection reset") || low.Contains("broken pipe") || low.Contains("closed by remote host") ||
                low.Contains("connection was closed") || low.Contains("disconnected"))
                return SSHError.Other("与主机的连接已断开，请重试");
            return SSHError.Other("SSH 连接失败，请重试");
        }

        /// <summary>Starts a local forward on an existing control connection; verifies the local listener is reachable.</summary>
        public ForwardedPortLocal AddForward(SshClient client, Tunnel tunnel)
        {
            if (!NetUtil.IsLocalPortFree(tunnel.Lp, tunnel.Lan)) throw SSHError.PortInUse();
            if (client == null || !client.IsConnected) throw SSHError.Other("SSH 连接已断开，请重试");
            string rhost = DMValidation.EffectiveRemoteHost(tunnel.Rhost);
            ForwardedPortLocal port;
            try
            {
                // DmForwardedPortLocal works around .NET Framework Dns.GetHostAddresses rejecting 0.0.0.0.
                port = new DmForwardedPortLocal(tunnel.Lan, tunnel.Lp, rhost, tunnel.Rp);
            }
            catch (Exception)
            {
                throw SSHError.Other("隧道启动失败，请重试");
            }
            try
            {
                client.AddForwardedPort(port);
            }
            catch (Exception ex)
            {
                throw MapForwardException(ex);
            }
            try
            {
                port.Start();
            }
            catch (Exception ex)
            {
                SafeRemoveForward(client, port);
                throw MapForwardException(ex);
            }
            var sw = Stopwatch.StartNew();
            while (sw.ElapsedMilliseconds < 4000)
            {
                if (!client.IsConnected)
                {
                    SafeRemoveForward(client, port);
                    throw SSHError.Other("SSH 连接已断开，请重试");
                }
                if (NetUtil.TcpCheck("127.0.0.1", tunnel.Lp, 0.2) == TCPStatus.Ok)
                {
                    return port;
                }
                Thread.Sleep(80);
            }
            SafeRemoveForward(client, port);
            throw SSHError.Other("隧道启动超时，请重试");
        }

        public void CancelForward(SshClient client, ForwardedPortLocal port)
        {
            if (port == null) return;
            try { if (port.IsStarted) port.Stop(); } catch { }
            SafeRemoveForward(client, port);
        }

        private static void SafeRemoveForward(SshClient client, ForwardedPortLocal port)
        {
            if (client != null && port != null)
            {
                try { client.RemoveForwardedPort(port); } catch { }
            }
            if (port != null)
            {
                try { port.Dispose(); } catch { }
            }
        }

        private static SSHError MapForwardException(Exception ex)
        {
            var se = ex as SocketException;
            if (se != null)
            {
                if (se.SocketErrorCode == SocketError.AddressAlreadyInUse || se.SocketErrorCode == SocketError.AccessDenied)
                    return SSHError.PortInUse();
                return SSHError.Other("隧道启动失败，请重试");
            }
            if (ex is SshConnectionException || ex is ObjectDisposedException)
                return SSHError.Other("SSH 连接已断开，请重试");
            string low = ((ex == null ? "" : ex.Message) ?? "").ToLowerInvariant();
            if (low.Contains("address already in use") || low.Contains("cannot listen to port") || low.Contains("only one usage of each socket"))
                return SSHError.PortInUse();
            if (low.Contains("not connected") || low.Contains("disconnected") || low.Contains("connection was closed") || low.Contains("control socket") || low.Contains("mux"))
                return SSHError.Other("SSH 连接已断开，请重试");
            return SSHError.Other("隧道启动失败，请重试");
        }
    }
}
