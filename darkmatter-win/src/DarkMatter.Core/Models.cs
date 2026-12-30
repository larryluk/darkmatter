using System.Collections.Generic;

namespace DarkMatter.Core
{
    public class WebInfo
    {
        public string Title { get; set; } = "";
        public string Scheme { get; set; } = "";
        public int Status { get; set; }
    }

    public class Host
    {
        public string Id { get; set; } = DMValidation.NewId("h");
        public string Name { get; set; } = "";
        public string Addr { get; set; } = "";
        public int Port { get; set; } = 22;
        public string User { get; set; } = "";
        public string Auth { get; set; } = "password";
        public string KeyId { get; set; } = "";
        public string HostKeyFingerprint { get; set; }
        public string HostKeyType { get; set; }
        public string HostKeyData { get; set; }
        public bool Up { get; set; }
    }

    public class Tunnel
    {
        public string Id { get; set; } = DMValidation.NewId("t");
        public string HostId { get; set; } = "";
        public string Name { get; set; } = "";
        public int Rp { get; set; }
        public int Lp { get; set; }
        public string Rhost { get; set; } = "";
        public bool Lan { get; set; }
        public bool RetryEnabled { get; set; } = true;
        public string Status { get; set; } = "off";
        public string Probe { get; set; } = "pending";
        public WebInfo Web { get; set; }
        public int Ms { get; set; }
        public int Hb { get; set; }
        public int Uptime { get; set; }
        public int Retries { get; set; }
        public int RetryIn { get; set; }
        public int Reconnected { get; set; }
        public bool LastUp { get; set; }
        public string LastError { get; set; }
    }

    public class KeyInfo
    {
        public string Id { get; set; } = DMValidation.NewId("k");
        public string Name { get; set; } = "";
        public int Bits { get; set; }
        public string Origin { get; set; } = "";
        public string Date { get; set; } = "";
        public string Fingerprint { get; set; } = "";
        public string PublicKey { get; set; } = "";
        public string Path { get; set; }
    }

    public class Settings
    {
        public string ThemeMode { get; set; } = "system";
        public int HbSeconds { get; set; } = 10;
        public bool DefaultLan { get; set; }
        public bool AutoReconnect { get; set; } = true;
        public int IdleMinutes { get; set; }
        public bool IntranetEnabled { get; set; }

        public void Normalize()
        {
            if (ThemeMode != "system" && ThemeMode != "light" && ThemeMode != "dark") ThemeMode = "system";
            if (HbSeconds != 10 && HbSeconds != 30 && HbSeconds != 60) HbSeconds = 10;
            IdleMinutes = DMValidation.NormalizeIdleMinutes(IdleMinutes);
        }
    }

    public class SessionInfo
    {
        public string HostId { get; set; } = "";
        public string HostName { get; set; } = "";
        public string User { get; set; } = "";
        public string Addr { get; set; } = "";
        public int Port { get; set; }
        public long StartedAt { get; set; }
        public int Uptime { get; set; }
        public int TunnelCount { get; set; }
        public long? Sent { get; set; }
        public long? Read { get; set; }
    }

    public class TunnelEvent
    {
        public string Time { get; set; } = "";
        public string Text { get; set; } = "";
    }

    /// <summary>Intranet web service reached directly by HTTP(S); no SSH, no credentials.</summary>
    public class IntranetService
    {
        public string Id { get; set; } = DMValidation.NewId("i");
        public string Host { get; set; } = "";
        public int Port { get; set; }
        public string Scheme { get; set; } = "http";
        public string Title { get; set; } = "";
        /// <summary>User-entered service name only; never overwritten with a probed page title.</summary>
        public string Name { get; set; } = "";
        /// <summary>Saved host id the service was synced from (empty for manually added services).</summary>
        public string SourceHostId { get; set; } = "";
        /// <summary>Saved tunnel id the service was synced from (empty for manually added services).</summary>
        public string SourceTunnelId { get; set; } = "";
    }

    public class PersistedState
    {
        public List<Host> Hosts { get; set; } = new List<Host>();
        public List<Tunnel> Tunnels { get; set; } = new List<Tunnel>();
        public List<KeyInfo> Keys { get; set; } = new List<KeyInfo>();
        public Settings Settings { get; set; } = new Settings();
        public List<IntranetService> Intranet { get; set; } = new List<IntranetService>();

        public void Normalize()
        {
            if (Hosts == null) Hosts = new List<Host>();
            if (Tunnels == null) Tunnels = new List<Tunnel>();
            if (Keys == null) Keys = new List<KeyInfo>();
            if (Settings == null) Settings = new Settings();
            if (Intranet == null) Intranet = new List<IntranetService>();
            foreach (var item in Intranet)
            {
                if (item == null) continue;
                if (item.Host == null) item.Host = "";
                if (item.Scheme == null) item.Scheme = "http";
                if (item.Title == null) item.Title = "";
                if (item.Name == null) item.Name = "";
                if (item.SourceHostId == null) item.SourceHostId = "";
                if (item.SourceTunnelId == null) item.SourceTunnelId = "";
                if (item.Scheme != "https" && item.Scheme != "http") item.Scheme = "http";
            }
            Intranet.RemoveAll(delegate(IntranetService x) { return x == null; });
            Settings.Normalize();
        }
    }

    public class Meta
    {
        public string Version { get; set; } = "";
        public string LanIp { get; set; } = "127.0.0.1";
        public string Platform { get; set; } = "Windows";
        public int HostCount { get; set; }
        public int TunnelCount { get; set; }
        public int KeyCount { get; set; }
    }

    public class Snapshot
    {
        public List<Host> Hosts { get; set; } = new List<Host>();
        public List<Tunnel> Tunnels { get; set; } = new List<Tunnel>();
        public List<KeyInfo> Keys { get; set; } = new List<KeyInfo>();
        public Settings Settings { get; set; } = new Settings();
        public Meta Meta { get; set; } = new Meta();
        public List<KeyInfo> DefaultKeys { get; set; } = new List<KeyInfo>();
        public List<SessionInfo> Sessions { get; set; } = new List<SessionInfo>();
        public Dictionary<string, List<TunnelEvent>> Events { get; set; } = new Dictionary<string, List<TunnelEvent>>();
        public List<IntranetService> Intranet { get; set; } = new List<IntranetService>();
    }

    public class HostFormData
    {
        public string EditingId { get; set; }
        public string Name { get; set; } = "";
        public string Addr { get; set; } = "";
        public int Port { get; set; } = 22;
        public string User { get; set; } = "";
        public string Auth { get; set; } = "password";
        public string Password { get; set; } = "";
        public string KeyId { get; set; } = "";
    }

    public class HostKeyPromptData
    {
        public string Id { get; set; } = "";
        public string HostId { get; set; } = "";
        public string HostName { get; set; } = "";
        public string Fingerprint { get; set; } = "";
        public string OldFingerprint { get; set; } = "";
        public bool Mismatch { get; set; }
        public string Purpose { get; set; } = "connect";
    }

    public class ConnectStateData
    {
        public string SessionId { get; set; } = "";
        public string HostId { get; set; }
        public string HostName { get; set; } = "";
        public string Addr { get; set; } = "";
        public int Port { get; set; }
        public string User { get; set; } = "";
        public string Auth { get; set; } = "password";
        public List<int> Steps { get; set; } = new List<int>();
        public string Phase { get; set; } = "connecting";
        public string Error { get; set; }
        public bool IsNew { get; set; }
        public bool Editing { get; set; }
    }

    public class KeyActionResult
    {
        public bool Ok { get; set; }
        public string KeyId { get; set; }
        public string Error { get; set; }
        public bool Created { get; set; } = true;
    }

    public class PemPickResult
    {
        public bool Cancelled { get; set; }
        public string Name { get; set; }
        public string Pem { get; set; }
        public string Error { get; set; }
    }
}
