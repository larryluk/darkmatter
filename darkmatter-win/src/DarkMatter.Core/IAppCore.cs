using System;
using System.Threading.Tasks;

namespace DarkMatter.Core
{
    /// <summary>Frozen contract between the Windows shell (DarkMatter.App) and the core (DarkMatter.Core).</summary>
    public interface IAppCore
    {
        event Action<CoreEvent> OnEvent;
        string Version { get; }
        bool SystemDark { get; }
        string LanIp { get; }

        Snapshot GetSnapshot();
        Host GetHost(string id);
        Tunnel GetTunnel(string id);
        KeyInfo GetKey(string id);
        bool IsDefaultKey(string id);
        string GetKeyPrivate(string id);
        bool IsBusy(string id);
        bool RefreshDefaultKeys(bool force = false);
        PemPickResult ReadPemFile(string path);
        void SetSystemDark(bool dark);

        void ConnectDraft(HostFormData form);
        void StartConnectExisting(string hostId);
        void RetryConnect(string sessionId);
        void ConnectToEdit(string sessionId);
        void AnswerHostKey(string id, bool trust);
        void EditHost(string hostId);
        Task SaveHostEditAsync(HostFormData form);
        Task SaveHostAsync(HostFormData form);
        Task DeleteHostAsync(string hostId);
        Task CreateKeyAsync(string name, int bits);
        Task ImportKeyAsync(string name, string pem);
        void DeleteKey(string id);
        void SetThemeMode(string mode);
        void SetHbSeconds(int sec);
        void SetDefaultLan(bool on);
        void SetAutoReconnect(bool on);
        void SetIdleMinutes(int minutes);
        Task DisconnectHostSessionAsync(string hostId);
        Task<bool> StartTunnelAsync(string id, bool quiet = false);
        void StopTunnel(string id, bool quiet = false);
        Task ReconnectNowAsync(string id);
        void SendHeartbeat(string id);
        void ToggleRetry(string id, bool enabled);
        Task BatchStartAsync();
        void BatchStop();
        Task RestoreLastAsync();
        Task AddTunnelAsync(string hostId, string rhost, int rp, int lp, bool lan);
        Task AddTunnelAsync(string hostId, string rhost, int rp, int lp, bool lan, string name);
        void DeleteTunnel(string id);
        void RenameTunnel(string id, string name);
        void SetIntranetEnabled(bool on);
        Task AddIntranetAsync(string host, int port);
        Task AddIntranetAsync(string host, int port, string name);
        Task SyncIntranetAsync();
        void DeleteIntranet(string id);
        Task ClearCredentialsAsync();
        void StartTicker();
        void Shutdown();
        void HandleForeground();
        void HandleNetworkChange(bool available, double graceSeconds = 2.5);
    }
}
