using System;

namespace DarkMatter.Core
{
    public enum SSHErrorKind
    {
        Dns,
        ConnectFailed,
        Timeout,
        AuthPassword,
        AuthKey,
        HostKeyUnknown,
        HostKeyMismatch,
        KeyMissing,
        KeyInvalid,
        PasswordMissing,
        PortInUse,
        Handshake,
        HostKeyRejected,
        Other
    }

    public sealed class HostKeyInfo
    {
        public string Fingerprint { get; private set; }
        public string KeyType { get; private set; }
        public string KeyData { get; private set; }

        public HostKeyInfo(string fingerprint, string keyType, string keyData)
        {
            Fingerprint = fingerprint ?? "";
            KeyType = keyType ?? "";
            KeyData = keyData ?? "";
        }

        public bool SameAs(HostKeyInfo other)
        {
            if (other == null) return false;
            return Fingerprint == other.Fingerprint && KeyType == other.KeyType && KeyData == other.KeyData;
        }
    }

    /// <summary>SSH errors with the exact user-visible messages of ../darkmatter-macos SSHService.swift.</summary>
    public sealed class SSHError : Exception
    {
        public SSHErrorKind Kind { get; private set; }
        public string ErrorMessage { get; private set; }
        public string Fingerprint { get; private set; }
        public string KeyType { get; private set; }
        public string KeyData { get; private set; }
        public string OldFingerprint { get; private set; }

        public override string Message { get { return ErrorMessage; } }

        private SSHError(SSHErrorKind kind, string message, string fingerprint = null, string keyType = null, string keyData = null, string oldFingerprint = null)
            : base(message)
        {
            Kind = kind;
            ErrorMessage = message;
            Fingerprint = fingerprint ?? "";
            KeyType = keyType ?? "";
            KeyData = keyData ?? "";
            OldFingerprint = oldFingerprint ?? "";
        }

        public static SSHError Dns() { return new SSHError(SSHErrorKind.Dns, "无法解析主机地址，请检查服务器地址"); }
        public static SSHError ConnectFailed() { return new SSHError(SSHErrorKind.ConnectFailed, "无法连接到主机，请检查地址、端口与网络"); }
        public static SSHError Timeout() { return new SSHError(SSHErrorKind.Timeout, "连接超时，请检查网络后重试"); }
        public static SSHError AuthPassword() { return new SSHError(SSHErrorKind.AuthPassword, "密码认证失败，请检查用户名和密码"); }
        public static SSHError AuthKey() { return new SSHError(SSHErrorKind.AuthKey, "密钥认证失败，请确认公钥已加入远程主机的 authorized_keys"); }
        public static SSHError KeyMissing() { return new SSHError(SSHErrorKind.KeyMissing, "密钥不存在，请重新选择密钥"); }
        public static SSHError KeyInvalid() { return new SSHError(SSHErrorKind.KeyInvalid, "密钥无效，请重新导入"); }
        public static SSHError PasswordMissing() { return new SSHError(SSHErrorKind.PasswordMissing, "请重新输入主机密码"); }
        public static SSHError PortInUse() { return new SSHError(SSHErrorKind.PortInUse, "本地端口已被占用，请更换本地端口"); }
        public static SSHError Handshake() { return new SSHError(SSHErrorKind.Handshake, "SSH 握手失败，无法建立安全连接"); }
        public static SSHError HostKeyRejected() { return new SSHError(SSHErrorKind.HostKeyRejected, "主机指纹校验失败，请重试"); }
        public static SSHError Other(string message) { return new SSHError(SSHErrorKind.Other, string.IsNullOrEmpty(message) ? "SSH 连接失败，请重试" : message); }

        public static SSHError HostKeyUnknown(HostKeyInfo info)
        {
            return new SSHError(SSHErrorKind.HostKeyUnknown, "请确认主机指纹后继续", info == null ? "" : info.Fingerprint, info == null ? "" : info.KeyType, info == null ? "" : info.KeyData);
        }

        public static SSHError HostKeyMismatch(string oldFingerprint, HostKeyInfo info)
        {
            return new SSHError(SSHErrorKind.HostKeyMismatch, "主机指纹已变更，请确认后重试", info == null ? "" : info.Fingerprint, info == null ? "" : info.KeyType, info == null ? "" : info.KeyData, oldFingerprint ?? "");
        }
    }
}
