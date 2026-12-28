using System;
using System.Globalization;
using Microsoft.Win32;

namespace DarkMatter.App
{
    internal static class ThemeHelper
    {
        private const string PersonalizeKey = @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
        private const string AppsUseLightThemeValue = "AppsUseLightTheme";

        /// <summary>Windows 10+ AppsUseLightTheme == 0 means dark. Missing key / Win7-8.1 -> light.</summary>
        public static bool IsSystemDark()
        {
            try
            {
                if (Environment.OSVersion.Version.Major < 10) return false;
                using (var key = Registry.CurrentUser.OpenSubKey(PersonalizeKey, false))
                {
                    if (key == null) return false;
                    var raw = key.GetValue(AppsUseLightThemeValue);
                    if (raw == null) return false;
                    try
                    {
                        var v = Convert.ToInt32(raw, CultureInfo.InvariantCulture);
                        return v == 0;
                    }
                    catch { return false; }
                }
            }
            catch { return false; }
        }

        public static bool IsEffectiveDark(string themeMode, bool systemDark)
        {
            if (themeMode == "dark") return true;
            if (themeMode == "light") return false;
            return systemDark;
        }

        /// <summary>Win10 1809+ immersive dark title bar; Win7/8/early Win10 keep the native frame.</summary>
        public static void ApplyTitleBar(IntPtr hwnd, bool dark)
        {
            if (hwnd == IntPtr.Zero) return;
            try
            {
                var v = Environment.OSVersion.Version;
                if (v.Major < 10) return;
                if (v.Major == 10 && v.Build < 17763) return;
                var flag = dark ? 1 : 0;
                var hr = NativeMethods.DwmSetWindowAttribute(hwnd, 20, ref flag, sizeof(int));
                if (hr != 0 && v.Build < 19041)
                {
                    // Windows 10 1809/1903 used attribute 19 before 20 was finalized.
                    var flag19 = dark ? 1 : 0;
                    NativeMethods.DwmSetWindowAttribute(hwnd, 19, ref flag19, sizeof(int));
                }
            }
            catch { }
        }
    }

    internal sealed class SystemThemeWatcher : IDisposable
    {
        private readonly Action<bool> _onChanged;
        private readonly object _gate = new object();
        private bool _lastDark;
        private bool _subscribed;

        public SystemThemeWatcher(Action<bool> onChanged)
        {
            _onChanged = onChanged;
            _lastDark = ThemeHelper.IsSystemDark();
        }

        public void Start()
        {
            if (_subscribed) return;
            try
            {
                SystemEvents.UserPreferenceChanged += OnUserPreferenceChanged;
                _subscribed = true;
            }
            catch (Exception ex) { AppLog.Write("ThemeWatcher.Start: " + ex); }
        }

        private void OnUserPreferenceChanged(object sender, UserPreferenceChangedEventArgs e)
        {
            try
            {
                var dark = ThemeHelper.IsSystemDark();
                lock (_gate)
                {
                    if (dark == _lastDark) return;
                    _lastDark = dark;
                }
                var cb = _onChanged;
                if (cb != null) cb(dark);
            }
            catch (Exception ex) { AppLog.Write("UserPreferenceChanged: " + ex); }
        }

        public void Dispose()
        {
            if (!_subscribed) return;
            _subscribed = false;
            try { SystemEvents.UserPreferenceChanged -= OnUserPreferenceChanged; } catch { }
        }
    }
}
