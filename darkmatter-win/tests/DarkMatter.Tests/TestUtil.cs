using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    /// <summary>Test utilities: temp dirs, free ports, env config, one-shot TCP/HTTP servers.</summary>
    internal static class TestUtil
    {
        public static string TempDir(string tag)
        {
            var dir = Path.Combine(Path.GetTempPath(), "dm-test-" + tag + "-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            return dir;
        }

        public static void DeleteDir(string dir)
        {
            if (string.IsNullOrEmpty(dir)) return;
            try { if (Directory.Exists(dir)) Directory.Delete(dir, true); } catch { }
        }

        public static string Env(string name, string fallback = "")
        {
            var v = Environment.GetEnvironmentVariable(name);
            return string.IsNullOrEmpty(v) ? fallback : v;
        }

        public static int EnvInt(string name, int fallback)
        {
            int v;
            var raw = Environment.GetEnvironmentVariable(name);
            if (!string.IsNullOrEmpty(raw) && int.TryParse(raw.Trim(), out v) && v > 0) return v;
            return fallback;
        }

        /// <summary>Allocate an ephemeral free local TCP port.</summary>
        public static int FreePort()
        {
            var l = new TcpListener(IPAddress.Loopback, 0);
            l.Start();
            var port = ((IPEndPoint)l.LocalEndpoint).Port;
            l.Stop();
            return port;
        }

        public static bool WaitUntil(Func<bool> cond, int timeoutMs, int stepMs = 50)
        {
            var deadline = Environment.TickCount + timeoutMs;
            while (true)
            {
                try { if (cond()) return true; } catch { }
                if (Environment.TickCount >= deadline) return false;
                Thread.Sleep(stepMs);
            }
        }

        public static async Task<bool> WaitUntilAsync(Func<bool> cond, int timeoutMs, int stepMs = 50)
        {
            var deadline = Environment.TickCount + timeoutMs;
            while (true)
            {
                try { if (cond()) return true; } catch { }
                if (Environment.TickCount >= deadline) return false;
                await Task.Delay(stepMs).ConfigureAwait(false);
            }
        }
    }

    /// <summary>One-shot local HTTP/TCP responder for ProbeService tests.</summary>
    internal sealed class OneShotServer : IDisposable
    {
        private readonly TcpListener listener;
        private readonly string response;
        private readonly int stallMs;
        private readonly Task loop;
        public int Port { get; private set; }

        public OneShotServer(string response, int stallMs = 0)
        {
            this.response = response;
            this.stallMs = stallMs;
            listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            Port = ((IPEndPoint)listener.LocalEndpoint).Port;
            loop = Task.Run(() => ServeOnce());
        }

        private void ServeOnce()
        {
            try
            {
                while (true)
                {
                    using (var client = listener.AcceptTcpClient())
                    {
                        try
                        {
                            client.ReceiveTimeout = 2000;
                            var buf = new byte[4096];
                            var n = 0;
                            try { n = client.GetStream().Read(buf, 0, buf.Length); } catch { n = 0; }
                            // ProbeService first opens a TCP check connection and closes it without data.
                            if (n <= 0) continue;
                            if (response != null)
                            {
                                var bytes = Encoding.UTF8.GetBytes(response);
                                client.GetStream().Write(bytes, 0, bytes.Length);
                                client.GetStream().Flush();
                            }
                            else if (stallMs > 0)
                            {
                                Thread.Sleep(stallMs);
                            }
                            return;
                        }
                        catch { return; }
                    }
                }
            }
            catch { }
            finally { try { listener.Stop(); } catch { } }
        }

        public void Dispose()
        {
            try { listener.Stop(); } catch { }
            try { loop.Wait(50); } catch { }
        }
    }

    /// <summary>Thread-safe CoreEvent recorder for AppCore tests.</summary>
    internal sealed class EventCollector
    {
        private readonly object gate = new object();
        private readonly List<CoreEvent> events = new List<CoreEvent>();

        public void Add(CoreEvent ev)
        {
            if (ev == null) return;
            lock (gate) { events.Add(ev); }
        }

        public int Mark()
        {
            lock (gate) { return events.Count; }
        }

        public List<CoreEvent> Since(int mark)
        {
            lock (gate)
            {
                if (mark < 0) mark = 0;
                if (mark > events.Count) mark = events.Count;
                return new List<CoreEvent>(events.GetRange(mark, events.Count - mark));
            }
        }

        public T WaitFor<T>(int mark, Func<T, bool> pred, int timeoutMs) where T : CoreEvent
        {
            var deadline = Environment.TickCount + timeoutMs;
            while (true)
            {
                lock (gate)
                {
                    for (var i = Math.Max(0, mark); i < events.Count; i++)
                    {
                        var t = events[i] as T;
                        if (t != null && (pred == null || pred(t))) return t;
                    }
                }
                if (Environment.TickCount >= deadline) return null;
                System.Threading.Thread.Sleep(25);
            }
        }

        public bool HasToast(int mark, string text)
        {
            return WaitFor<ToastEvent>(mark, t => t.Text == text, 1500) != null;
        }
    }
}