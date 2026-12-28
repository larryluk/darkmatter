using System;
using System.IO;
using System.Text;

namespace DarkMatter.App
{
    internal static class AppLog
    {
        private static readonly object Gate = new object();

        private static string LogPath()
        {
            try
            {
                var dir = Environment.GetEnvironmentVariable("DM_LOG_DIR");
                if (string.IsNullOrEmpty(dir))
                {
                    var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    dir = Path.Combine(local, "DarkMatter", "logs");
                }
                return Path.Combine(dir, "app.log");
            }
            catch { return null; }
        }

        public static void Write(string message)
        {
            try
            {
                var path = LogPath();
                if (string.IsNullOrEmpty(path)) return;
                lock (Gate)
                {
                    var dir = Path.GetDirectoryName(path);
                    if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                    var line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff") + " " + (message ?? "") + Environment.NewLine;
                    File.AppendAllText(path, line, new UTF8Encoding(false));
                }
            }
            catch { }
        }

        public static void Write(Exception ex)
        {
            if (ex == null) return;
            Write(ex.GetType().FullName + ": " + ex.Message + Environment.NewLine + ex.StackTrace);
        }
    }
}
