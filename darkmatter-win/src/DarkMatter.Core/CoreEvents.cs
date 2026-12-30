using System.Collections.Generic;

namespace DarkMatter.Core
{
    public abstract class CoreEvent { }

    public sealed class StateEvent : CoreEvent
    {
        public Snapshot State { get; set; }
    }

    public sealed class ToastEvent : CoreEvent
    {
        public string Text { get; set; }
    }

    public sealed class HostKeyPromptEvent : CoreEvent
    {
        public HostKeyPromptData Prompt { get; set; }
    }

    public sealed class HostKeyResolvedEvent : CoreEvent
    {
    }

    public sealed class ConnectStateEvent : CoreEvent
    {
        public ConnectStateData State { get; set; }
    }

    public sealed class KeyResultEvent : CoreEvent
    {
        public KeyActionResult Result { get; set; }
    }

    public sealed class HostEditEvent : CoreEvent
    {
        public HostFormData Form { get; set; }
    }

    public sealed class SystemThemeEvent : CoreEvent
    {
        public bool Dark { get; set; }
    }

    public sealed class TunnelAddedEvent : CoreEvent
    {
        public bool Ok { get; set; }
        public string Error { get; set; }
    }

    public sealed class IntranetAddedEvent : CoreEvent
    {
        public bool Ok { get; set; }
        public string Id { get; set; }
        public string Error { get; set; }
    }

    public sealed class IntranetSyncEvent : CoreEvent
    {
        /// <summary>False while the scan is running; true once the result is final.</summary>
        public bool Done { get; set; }
        public bool Ok { get; set; }
        public string Error { get; set; }
        public int Matched { get; set; }
        public int Added { get; set; }
        public int Updated { get; set; }
        public int Discovered { get; set; }
        public List<IntranetSyncMatch> Matches { get; set; } = new List<IntranetSyncMatch>();
    }
}
