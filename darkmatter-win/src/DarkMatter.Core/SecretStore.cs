using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;

namespace DarkMatter.Core
{
    public interface ISecretStore
    {
        bool Set(string value, string account);
        string Get(string account);
        void Delete(string account);
    }

    public class MemorySecretStore : ISecretStore
    {
        private readonly Dictionary<string, string> map = new Dictionary<string, string>();

        public bool Set(string value, string account)
        {
            lock (map) { map[account] = value; }
            return true;
        }

        public string Get(string account)
        {
            lock (map)
            {
                string v;
                return map.TryGetValue(account, out v) ? v : null;
            }
        }

        public void Delete(string account)
        {
            lock (map) { map.Remove(account); }
        }

        public List<string> AllAccounts()
        {
            lock (map) { return new List<string>(map.Keys); }
        }
    }

    /// <summary>Windows DPAPI (CurrentUser) encrypted credential store.</summary>
    public class DpapiSecretStore : ISecretStore
    {
        private readonly string directory;
        private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("DarkMatter.Windows.Credentials.v1");

        public string Directory { get { return directory; } }

        public DpapiSecretStore(string directory = null)
        {
            if (!string.IsNullOrEmpty(directory))
            {
                this.directory = directory;
            }
            else
            {
                var env = Environment.GetEnvironmentVariable("DM_SECRET_DIR");
                if (!string.IsNullOrEmpty(env)) this.directory = env;
                else
                {
                    var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    this.directory = Path.Combine(local, "DarkMatter", "secrets");
                }
            }
        }

        private string FileFor(string account)
        {
            var bytes = Encoding.UTF8.GetBytes(account ?? "");
            var name = Convert.ToBase64String(bytes).Replace('+', '-').Replace('/', '_').TrimEnd('=');
            return Path.Combine(directory, name + ".bin");
        }

        public bool Set(string value, string account)
        {
            try
            {
                System.IO.Directory.CreateDirectory(directory);
                var plain = Encoding.UTF8.GetBytes(value ?? "");
                var enc = ProtectedData.Protect(plain, Entropy, DataProtectionScope.CurrentUser);
                var path = FileFor(account);
                var tmp = path + ".tmp";
                File.WriteAllBytes(tmp, enc);
                if (File.Exists(path)) File.Delete(path);
                File.Move(tmp, path);
                return true;
            }
            catch
            {
                return false;
            }
        }

        public string Get(string account)
        {
            try
            {
                var path = FileFor(account);
                if (!File.Exists(path)) return null;
                var enc = File.ReadAllBytes(path);
                var plain = ProtectedData.Unprotect(enc, Entropy, DataProtectionScope.CurrentUser);
                return Encoding.UTF8.GetString(plain);
            }
            catch
            {
                return null;
            }
        }

        public void Delete(string account)
        {
            try
            {
                var path = FileFor(account);
                if (File.Exists(path)) File.Delete(path);
            }
            catch { }
        }
    }
}
