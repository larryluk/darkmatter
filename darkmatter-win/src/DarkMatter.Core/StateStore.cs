using System;
using System.IO;
using System.Text;

namespace DarkMatter.Core
{
    public class StateStore
    {
        public string Directory { get; private set; }
        public string StatePath { get { return Path.Combine(Directory, "state.json"); } }
        public string BackupPath { get { return Path.Combine(Directory, "state.json.bak"); } }

        public StateStore(string directory = null)
        {
            if (!string.IsNullOrEmpty(directory))
            {
                Directory = directory;
            }
            else
            {
                var appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                Directory = Path.Combine(appData, "DarkMatter");
            }
        }

        public void EnsureDirectory()
        {
            try { System.IO.Directory.CreateDirectory(Directory); } catch { }
        }

        public PersistedState Load()
        {
            var s = Read(StatePath);
            if (s != null) return s;
            return Read(BackupPath);
        }

        private PersistedState Read(string path)
        {
            try
            {
                if (!File.Exists(path)) return null;
                var text = File.ReadAllText(path, Encoding.UTF8);
                if (string.IsNullOrWhiteSpace(text)) return null;
                var state = JsonUtil.FromJson<PersistedState>(text);
                if (state == null) return null;
                state.Normalize();
                return state;
            }
            catch
            {
                return null;
            }
        }

        public void Save(PersistedState state)
        {
            EnsureDirectory();
            try
            {
                var json = JsonUtil.ToPrettyJson(state);
                if (File.Exists(StatePath))
                {
                    try { File.Copy(StatePath, BackupPath, true); } catch { }
                }
                var tmp = StatePath + ".tmp";
                File.WriteAllText(tmp, json, new UTF8Encoding(false));
                if (File.Exists(StatePath)) File.Delete(StatePath);
                File.Move(tmp, StatePath);
            }
            catch
            {
                // Keep prior state on persistence failure.
            }
        }
    }
}
