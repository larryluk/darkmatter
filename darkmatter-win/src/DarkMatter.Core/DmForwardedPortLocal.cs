using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
using Renci.SshNet;

namespace DarkMatter.Core
{
    /// <summary>
    /// SSH.NET's ForwardedPortLocal resolves its bound host via Dns.GetHostAddresses, which on
    /// .NET Framework rejects 0.0.0.0 (and ::) as a target address. That broke LAN mode on Windows.
    /// For LAN tunnels this subclass keeps the SSH forward on an ephemeral 127.0.0.1 port and exposes
    /// the user-facing port through a local TCP listener bound to 0.0.0.0, proxying each connection
    /// into the SSH forward. Non-LAN tunnels keep the plain 127.0.0.1:lp listener.
    /// </summary>
    internal sealed class DmForwardedPortLocal : ForwardedPortLocal
    {
        private readonly bool _lan;
        private readonly int _targetLp;
        private readonly object _sync = new object();
        private readonly List<TcpClient> _clients = new List<TcpClient>();
        private readonly List<TcpClient> _upstreams = new List<TcpClient>();
        private TcpListener _listener;
        private CancellationTokenSource _cts;
        private volatile bool _stopping;

        public DmForwardedPortLocal(bool lan, int lp, string rhost, int rp)
            : base("127.0.0.1", lan ? 0u : (uint)lp, rhost, (uint)rp)
        {
            _lan = lan;
            _targetLp = lp;
        }

        protected override void StartPort()
        {
            base.StartPort();
            if (!_lan) return;
            try
            {
                StartProxy();
            }
            catch
            {
                try { base.StopPort(TimeSpan.FromSeconds(1)); } catch { }
                throw;
            }
        }

        protected override void StopPort(TimeSpan timeout)
        {
            try { StopProxy(); } catch { }
            base.StopPort(timeout);
        }

        protected override void Dispose(bool disposing)
        {
            try { StopProxy(); } catch { }
            base.Dispose(disposing);
        }

        private void StartProxy()
        {
            _stopping = false;
            var listener = new TcpListener(IPAddress.Any, _targetLp);
            try { listener.Server.ExclusiveAddressUse = true; } catch { }
            listener.Start(64);
            _listener = listener;
            _cts = new CancellationTokenSource();
            var ct = _cts.Token;
            _ = Task.Run(delegate { return AcceptLoopAsync(listener, ct); });
        }

        private void StopProxy()
        {
            _stopping = true;
            TcpListener listener;
            CancellationTokenSource cts;
            List<TcpClient> clients;
            List<TcpClient> upstreams;
            lock (_sync)
            {
                listener = _listener;
                _listener = null;
                cts = _cts;
                _cts = null;
                clients = new List<TcpClient>(_clients);
                upstreams = new List<TcpClient>(_upstreams);
                _clients.Clear();
                _upstreams.Clear();
            }
            try { if (listener != null) listener.Stop(); } catch { }
            try { if (cts != null) cts.Cancel(); } catch { }
            for (int i = 0; i < clients.Count; i++) { try { clients[i].Close(); } catch { } }
            for (int i = 0; i < upstreams.Count; i++) { try { upstreams[i].Close(); } catch { } }
        }

        private async Task AcceptLoopAsync(TcpListener listener, CancellationToken ct)
        {
            while (!ct.IsCancellationRequested && !_stopping)
            {
                TcpClient client = null;
                try
                {
                    client = await listener.AcceptTcpClientAsync().ConfigureAwait(false);
                }
                catch (ObjectDisposedException) { break; }
                catch (InvalidOperationException) { break; }
                catch (SocketException ex)
                {
                    if (ct.IsCancellationRequested || _stopping) break;
                    try { RaiseExceptionEvent(ex); } catch { }
                    break;
                }
                if (client == null) continue;
                _ = Task.Run(delegate { return HandleClientAsync(client, ct); });
            }
        }

        private async Task HandleClientAsync(TcpClient client, CancellationToken ct)
        {
            TcpClient upstream = null;
            try
            {
                lock (_sync)
                {
                    if (_stopping) { try { client.Close(); } catch { } return; }
                    _clients.Add(client);
                }
                try { client.NoDelay = true; } catch { }
                uint upstreamPort = BoundPort;
                if (upstreamPort == 0)
                {
                    try { client.Close(); } catch { }
                    return;
                }
                upstream = new TcpClient();
                try { upstream.NoDelay = true; } catch { }
                await upstream.ConnectAsync(IPAddress.Loopback, (int)upstreamPort).ConfigureAwait(false);
                lock (_sync)
                {
                    if (_stopping)
                    {
                        try { client.Close(); } catch { }
                        try { upstream.Close(); } catch { }
                        return;
                    }
                    _upstreams.Add(upstream);
                }
                using (var linked = CancellationTokenSource.CreateLinkedTokenSource(ct))
                {
                    var a = PumpAsync(client.GetStream(), upstream.GetStream(), linked.Token);
                    var b = PumpAsync(upstream.GetStream(), client.GetStream(), linked.Token);
                    await Task.WhenAny(a, b).ConfigureAwait(false);
                    try { linked.Cancel(); } catch { }
                    try { client.Close(); } catch { }
                    try { upstream.Close(); } catch { }
                    try { await Task.WhenAll(a, b).ConfigureAwait(false); } catch { }
                }
            }
            catch
            {
                // Per-connection failures only close that connection; the listener keeps accepting.
            }
            finally
            {
                if (upstream != null)
                {
                    lock (_sync) { _upstreams.Remove(upstream); }
                    try { upstream.Close(); } catch { }
                }
                lock (_sync) { _clients.Remove(client); }
                try { client.Close(); } catch { }
            }
        }

        private static async Task PumpAsync(NetworkStream from, NetworkStream to, CancellationToken ct)
        {
            var buf = new byte[16384];
            try
            {
                while (!ct.IsCancellationRequested)
                {
                    int n = await from.ReadAsync(buf, 0, buf.Length, ct).ConfigureAwait(false);
                    if (n <= 0) break;
                    await to.WriteAsync(buf, 0, n, ct).ConfigureAwait(false);
                }
            }
            catch { }
        }
    }
}
