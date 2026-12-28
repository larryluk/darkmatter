using System;
using System.Net.NetworkInformation;
using DarkMatter.Core;

namespace DarkMatter.App
{
    /// <summary>
    /// Mirrors the macOS NWPathMonitor usage: the first event establishes the baseline and is not
    /// forwarded; later, different values notify the core (deduped).
    /// </summary>
    internal sealed class NetworkMonitor : IDisposable
    {
        private readonly IAppCore _core;
        private readonly Action<Action> _runOnUi;
        private readonly object _gate = new object();
        private bool? _lastAvailable;
        private bool _started;

        public NetworkMonitor(IAppCore core, Action<Action> runOnUi)
        {
            _core = core;
            _runOnUi = runOnUi;
        }

        public void Start()
        {
            if (_started) return;
            _started = true;
            NetworkChange.NetworkAvailabilityChanged += OnAvailabilityChanged;
            NetworkChange.NetworkAddressChanged += OnAddressChanged;
        }

        private void OnAvailabilityChanged(object sender, NetworkAvailabilityEventArgs e)
        {
            bool available;
            try { available = e.IsAvailable; } catch { return; }
            Handle(available);
        }

        private void OnAddressChanged(object sender, EventArgs e)
        {
            bool available;
            try { available = NetworkInterface.GetIsNetworkAvailable(); } catch { available = false; }
            Handle(available);
        }

        private void Handle(bool available)
        {
            bool forward = false;
            lock (_gate)
            {
                if (_lastAvailable.HasValue)
                {
                    if (_lastAvailable.Value == available) return;
                    forward = true;
                }
                _lastAvailable = available;
            }
            if (!forward) return;
            var ok = available;
            _runOnUi(delegate
            {
                try { _core.HandleNetworkChange(ok); }
                catch (Exception ex) { AppLog.Write("HandleNetworkChange: " + ex); }
            });
        }

        public void Dispose()
        {
            if (!_started) return;
            _started = false;
            try { NetworkChange.NetworkAvailabilityChanged -= OnAvailabilityChanged; } catch { }
            try { NetworkChange.NetworkAddressChanged -= OnAddressChanged; } catch { }
        }
    }
}
