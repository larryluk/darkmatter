using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace DarkMatter.Core
{
    public partial class AppCore
    {
        public virtual Task CreateKeyAsync(string name, int bits)
        {
            return Task.Run(async delegate
            {
                string clean = (name ?? "").Trim();
                if (clean.Length == 0)
                {
                    Locked(delegate
                    {
                        Toast("请填写密钥名称");
                        Emit(new KeyResultEvent { Result = new KeyActionResult { Ok = false, Error = "请填写密钥名称" } });
                    });
                    return;
                }
                KeyToolResult res;
                try { res = await KeyTools.GenerateAsync(bits).ConfigureAwait(false); }
                catch (Exception) { res = new KeyToolResult { Ok = false, Error = "密钥创建失败，请重试" }; }
                if (res == null || !res.Ok)
                {
                    string msg = (res != null && !string.IsNullOrEmpty(res.Error)) ? res.Error : "密钥创建失败，请重试";
                    Locked(delegate
                    {
                        Toast(msg);
                        Emit(new KeyResultEvent { Result = new KeyActionResult { Ok = false, Error = msg } });
                    });
                    return;
                }
                Locked(delegate
                {
                    var k = new KeyInfo
                    {
                        Id = DMValidation.NewId("k"),
                        Name = clean,
                        Bits = res.Bits,
                        Origin = "应用内创建",
                        Date = DMValidation.TodayString(),
                        Fingerprint = res.Fingerprint,
                        PublicKey = res.PublicKey
                    };
                    Keys.Insert(0, k);
                    SetKeyPrivateLocked(k.Id, res.PrivateKey);
                    PersistLocked();
                    EmitState();
                    Toast("密钥对已创建");
                    Emit(new KeyResultEvent { Result = new KeyActionResult { Ok = true, KeyId = k.Id, Created = true } });
                });
            });
        }

        public virtual Task ImportKeyAsync(string name, string pem)
        {
            return Task.Run(async delegate
            {
                string clean = (name ?? "").Trim();
                if (clean.Length == 0)
                {
                    Locked(delegate
                    {
                        Toast("请填写密钥名称");
                        Emit(new KeyResultEvent { Result = new KeyActionResult { Ok = false, Error = "请填写密钥名称" } });
                    });
                    return;
                }
                if (string.IsNullOrEmpty((pem ?? "").Trim()))
                {
                    Locked(delegate
                    {
                        Toast("请粘贴私钥内容");
                        Emit(new KeyResultEvent { Result = new KeyActionResult { Ok = false, Error = "请粘贴私钥内容" } });
                    });
                    return;
                }
                KeyToolResult res;
                try { res = await KeyTools.NormalizeAsync(pem).ConfigureAwait(false); }
                catch (Exception) { res = new KeyToolResult { Ok = false, Error = "私钥导入失败，请检查私钥内容" }; }
                if (res == null || !res.Ok)
                {
                    string msg = (res != null && !string.IsNullOrEmpty(res.Error)) ? res.Error : "私钥导入失败";
                    Locked(delegate
                    {
                        Toast(msg);
                        Emit(new KeyResultEvent { Result = new KeyActionResult { Ok = false, Error = msg } });
                    });
                    return;
                }
                Locked(delegate
                {
                    var k = new KeyInfo
                    {
                        Id = DMValidation.NewId("k"),
                        Name = clean,
                        Bits = res.Bits,
                        Origin = "导入",
                        Date = DMValidation.TodayString(),
                        Fingerprint = res.Fingerprint,
                        PublicKey = res.PublicKey
                    };
                    Keys.Insert(0, k);
                    SetKeyPrivateLocked(k.Id, res.PrivateKey);
                    PersistLocked();
                    EmitState();
                    Toast("已导入密钥 " + clean);
                    Emit(new KeyResultEvent { Result = new KeyActionResult { Ok = true, KeyId = k.Id, Created = true } });
                });
            });
        }

        public virtual void DeleteKey(string id)
        {
            Locked(delegate
            {
                if (DefaultKeys.Any(delegate(KeyInfo k) { return k.Id == id; }))
                {
                    Toast("默认密钥由 ~/.ssh 管理，无法在应用内删除");
                    return;
                }
                Keys.RemoveAll(delegate(KeyInfo k) { return k.Id == id; });
                Secrets.Delete("key." + id);
                PersistLocked();
                EmitState();
                Toast("已删除密钥");
            });
        }

        public virtual Task ClearCredentialsAsync()
        {
            return Task.Run(async delegate
            {
                var hostIds = new List<string>();
                Locked(delegate
                {
                    for (int i = 0; i < Hosts.Count; i++) Secrets.Delete("host." + Hosts[i].Id);
                    for (int i = 0; i < Keys.Count; i++) Secrets.Delete("key." + Keys[i].Id);
                    hostIds = Hosts.Select(delegate(Host h) { return h.Id; }).ToList();
                });
                for (int i = 0; i < hostIds.Count; i++)
                {
                    string hid = hostIds[i];
                    Locked(delegate { StopAllTunnelsForHostLocked(hid); });
                    await StopControlForHostAsync(hid).ConfigureAwait(false);
                }
                Locked(delegate
                {
                    Keys.Clear();
                    PersistLocked();
                    EmitState();
                    Toast("已清除所有凭据");
                });
            });
        }
    }
}
