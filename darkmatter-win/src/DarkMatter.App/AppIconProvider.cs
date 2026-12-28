using System;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace DarkMatter.App
{
    internal static class AppIconProvider
    {
        private const string ResourceName = "DarkMatter.App.AppIcon.ico";

        public static Icon LoadIcon()
        {
            try
            {
                using (var s = OpenResource())
                {
                    if (s != null) return new Icon(s);
                }
            }
            catch { }
            try
            {
                var ic = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                if (ic != null) return ic;
            }
            catch { }
            return (Icon)SystemIcons.Application.Clone();
        }

        public static Icon LoadSmallIcon()
        {
            try
            {
                using (var s = OpenResource())
                {
                    if (s != null)
                    {
                        var size = SystemInformation.SmallIconSize;
                        if (size.Width <= 0 || size.Height <= 0) size = new Size(16, 16);
                        return new Icon(s, size);
                    }
                }
            }
            catch { }
            return LoadIcon();
        }

        private static Stream OpenResource()
        {
            try { return typeof(AppIconProvider).Assembly.GetManifestResourceStream(ResourceName); }
            catch { return null; }
        }
    }
}
