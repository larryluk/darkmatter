using System;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace DarkMatter.Tests
{
    internal static class Program
    {
        private static int passes = 0;
        private static int failures = 0;
        private static readonly List<string> failedNames = new List<string>();

        public static void Check(bool cond, string msg)
        {
            if (cond) { passes++; Console.WriteLine("PASS " + msg); }
            else { failures++; failedNames.Add(msg); Console.WriteLine("FAIL " + msg); }
        }

        public static void Section(string name)
        {
            Console.WriteLine();
            Console.WriteLine("== " + name + " ==");
        }

        private sealed class Group
        {
            public string Name;
            public Func<Task> Run;
            public bool Live;
        }

        private static async Task<int> Main(string[] args)
        {
            try { Console.OutputEncoding = new System.Text.UTF8Encoding(false); } catch { }
            var skipLive = Environment.GetEnvironmentVariable("DM_SKIP_LIVE") == "1";
            var only = args.Length > 0 ? args[0] : Environment.GetEnvironmentVariable("DM_TEST_ONLY");
            var groups = new List<Group>
            {
                new Group { Name = "validation", Run = () => { ValidationTests.Run(); return Task.CompletedTask; } },
                new Group { Name = "state", Run = () => { StateStoreTests.Run(); return Task.CompletedTask; } },
                new Group { Name = "secret", Run = () => { SecretStoreTests.Run(); return Task.CompletedTask; } },
                new Group { Name = "netutil", Run = () => { NetUtilTests.Run(); return Task.CompletedTask; } },
                new Group { Name = "probe", Run = ProbeTests.Run },
                new Group { Name = "keys", Run = KeyToolsTests.Run },
                new Group { Name = "pem", Run = () => { PemFileTests.Run(); return Task.CompletedTask; } },
                new Group { Name = "defaultkeys", Run = () => { DefaultKeysTests.Run(); return Task.CompletedTask; } },
                new Group { Name = "appcore-settings", Run = AppCoreTests.RunSettingsAsync },
                new Group { Name = "appcore-keys", Run = AppCoreTests.RunKeysAsync },
                new Group { Name = "appcore-loadreset", Run = AppCoreTests.RunLoadResetAsync },
                new Group { Name = "appcore-network", Run = AppCoreTests.RunNetworkChangeAsync },
                new Group { Name = "appcore-intranet", Run = AppCoreTests.RunIntranetAsync },
                new Group { Name = "appcore-intranet-sync", Run = IntranetSyncTests.RunAsync },
                new Group { Name = "live-connect", Live = true, Run = AppCoreTests.RunConnectFlowsAsync },
                new Group { Name = "live-tunnels", Live = true, Run = AppCoreTests.RunTunnelFlowsAsync },
                new Group { Name = "live-lan", Live = true, Run = AppCoreTests.RunLanForwardAsync },
                new Group { Name = "live-hostkey", Live = true, Run = AppCoreTests.RunHostKeyMismatchAsync },
                new Group { Name = "live-idle", Live = true, Run = AppCoreTests.RunIdleReleaseAsync },
            };

            Console.WriteLine("DarkMatter Windows tests: live=" + (skipLive ? "skipped (DM_SKIP_LIVE=1)" : "enabled") + (string.IsNullOrEmpty(only) ? "" : " filter=" + only));
            if (!skipLive)
            {
                Console.WriteLine("live fixture: host=" + TestUtil.Env("DM_TEST_HOST", "127.0.0.1") + " ssh=" + TestUtil.EnvInt("DM_TEST_SSH_PORT", 2222) + " web=" + TestUtil.EnvInt("DM_TEST_WEB_PORT", 18080) + " raw=" + TestUtil.EnvInt("DM_TEST_RAW_PORT", 13300));
            }

            foreach (var g in groups)
            {
                if (!string.IsNullOrEmpty(only) && g.Name.IndexOf(only, StringComparison.OrdinalIgnoreCase) < 0) continue;
                if (g.Live && skipLive)
                {
                    Section("skip " + g.Name);
                    Console.WriteLine("SKIP " + g.Name + " (DM_SKIP_LIVE=1)");
                    continue;
                }
                try
                {
                    await g.Run();
                }
                catch (Exception ex)
                {
                    failures++;
                    var name = "[" + g.Name + "] unhandled " + ex.GetType().Name + ": " + ex.Message;
                    failedNames.Add(name);
                    Console.WriteLine("FAIL " + name);
                    Console.WriteLine(ex.StackTrace ?? "");
                }
            }

            Console.WriteLine();
            if (failures > 0)
            {
                Console.WriteLine("FAILED CHECKS:");
                foreach (var f in failedNames) Console.WriteLine("  - " + f);
            }
            Console.WriteLine("RESULT passes=" + passes + " failures=" + failures);
            return failures == 0 ? 0 : 1;
        }
    }
}
