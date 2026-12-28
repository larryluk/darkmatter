using System;
using System.Threading;
using System.Windows.Forms;
using DarkMatter.Core;

namespace DarkMatter.App
{
    internal static class Program
    {
        [STAThread]
        private static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try
            {
                Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
                Application.ThreadException += OnThreadException;
                AppDomain.CurrentDomain.UnhandledException += OnUnhandledException;

                var stateDir = Environment.GetEnvironmentVariable("DM_STATE_DIR");
                var core = string.IsNullOrEmpty(stateDir) ? new AppCore() : new AppCore(stateDir);
                var form = new MainForm(core);
                Application.Run(form);
            }
            catch (Exception ex)
            {
                AppLog.Write("Fatal: " + ex);
                try
                {
                    MessageBox.Show("暗物质启动失败：" + ex.Message, "暗物质", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                catch { }
            }
        }

        private static void OnThreadException(object sender, ThreadExceptionEventArgs e)
        {
            AppLog.Write("ThreadException: " + e.Exception);
            try
            {
                var ex = e.Exception;
                MessageBox.Show("发生错误：" + (ex != null ? ex.Message : ""), "暗物质", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            catch { }
        }

        private static void OnUnhandledException(object sender, UnhandledExceptionEventArgs e)
        {
            AppLog.Write("UnhandledException: " + e.ExceptionObject);
        }
    }
}
