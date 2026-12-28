using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using Org.BouncyCastle.Asn1;
using Org.BouncyCastle.Crypto;
using Org.BouncyCastle.Crypto.Generators;
using Org.BouncyCastle.Crypto.Parameters;
using Org.BouncyCastle.Security;
using Renci.SshNet;
using Renci.SshNet.Security;
using BCBig = Org.BouncyCastle.Math.BigInteger;
using SNBig = System.Numerics.BigInteger;

namespace DarkMatter.Core
{
    public sealed class KeyMaterial
    {
        public string PrivateKey { get; set; }
        public string PublicKey { get; set; }
        public string Fingerprint { get; set; }
        public int Bits { get; set; }
    }

    public sealed class KeyToolResult
    {
        public bool Ok { get; set; }
        public string Error { get; set; }
        public string PrivateKey { get; set; }
        public string PublicKey { get; set; }
        public string Fingerprint { get; set; }
        public int Bits { get; set; }
        public KeyMaterial Material { get; set; }
    }

    /// <summary>RSA key generation / normalization with the exact messages of KeyTools.swift.</summary>
    public static class KeyTools
    {
        private static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

        private static KeyToolResult Fail(string message)
        {
            return new KeyToolResult { Ok = false, Error = message };
        }

        private static KeyToolResult Success(string privateKey, string publicKey, string fingerprint, int bits)
        {
            return new KeyToolResult
            {
                Ok = true,
                PrivateKey = privateKey,
                PublicKey = publicKey,
                Fingerprint = fingerprint,
                Bits = bits,
                Material = new KeyMaterial { PrivateKey = privateKey, PublicKey = publicKey, Fingerprint = fingerprint, Bits = bits }
            };
        }

        public static KeyToolResult Generate(int bits)
        {
            if (bits != 2048 && bits != 3072 && bits != 4096)
            {
                return Fail("密钥长度仅支持 2048、3072 或 4096 位");
            }
            try
            {
                var gen = new RsaKeyPairGenerator();
                gen.Init(new RsaKeyGenerationParameters(BCBig.ValueOf(65537), new SecureRandom(), bits, 100));
                var kp = gen.GenerateKeyPair();
                var priv = kp.Private as RsaPrivateCrtKeyParameters;
                if (priv == null) return Fail("密钥生成失败，请重试");
                var der = new DerSequence(new Asn1Encodable[]
                {
                    new DerInteger(BCBig.Zero),
                    new DerInteger(priv.Modulus),
                    new DerInteger(priv.PublicExponent),
                    new DerInteger(priv.Exponent),
                    new DerInteger(priv.P),
                    new DerInteger(priv.Q),
                    new DerInteger(priv.DP),
                    new DerInteger(priv.DQ),
                    new DerInteger(priv.QInv)
                }).GetDerEncoded();
                string pem = PemWrap("RSA PRIVATE KEY", der);
                byte[] blob = RsaPublicBlob(priv.PublicExponent.ToByteArrayUnsigned(), priv.Modulus.ToByteArrayUnsigned());
                string pub = "ssh-rsa " + Convert.ToBase64String(blob);
                string fp = Fingerprint(blob);
                int actualBits = priv.Modulus.BitLength;
                return Success(pem.Trim() + "\n", pub, fp, actualBits);
            }
            catch
            {
                return Fail("密钥生成失败，请重试");
            }
        }

        public static Task<KeyToolResult> GenerateAsync(int bits)
        {
            return Task.Run(() => Generate(bits));
        }

        public static KeyToolResult Normalize(string pem)
        {
            string trimmed = (pem ?? "").Trim();
            if (trimmed.Length == 0) return Fail("请粘贴私钥内容");
            if (!trimmed.Contains("PRIVATE KEY")) return Fail("私钥导入失败，请检查私钥内容");

            SNBig modulus = SNBig.Zero;
            SNBig exponent = SNBig.Zero;
            int status = TryReadRsaPrivateKey(trimmed, out modulus, out exponent);
            // status: 1 = RSA parsed, 0 = invalid/unreadable, -1 = parsed but not RSA
            if (status == 0) return Fail("私钥导入失败，请检查私钥内容");
            if (status < 0) return Fail("私钥导入失败，请使用 RSA 私钥");
            try
            {
                byte[] blob = RsaPublicBlob(SnToUnsignedBigEndian(exponent), SnToUnsignedBigEndian(modulus));
                string pub = "ssh-rsa " + Convert.ToBase64String(blob);
                string fp = Fingerprint(blob);
                int bits = SnBitLength(modulus);
                return Success(trimmed + "\n", pub, fp, bits);
            }
            catch
            {
                return Fail("私钥导入失败，请检查私钥内容");
            }
        }

        public static Task<KeyToolResult> NormalizeAsync(string pem)
        {
            return Task.Run(() => Normalize(pem));
        }

        private static int TryReadRsaPrivateKey(string pem, out SNBig modulus, out SNBig exponent)
        {
            modulus = SNBig.Zero;
            exponent = SNBig.Zero;
            byte[] bytes = Utf8NoBom.GetBytes(pem);
            try
            {
                using (var ms = new MemoryStream(bytes))
                using (var pkf = new PrivateKeyFile(ms))
                {
                    var rsa = pkf.Key as RsaKey;
                    if (rsa != null)
                    {
                        modulus = rsa.Modulus;
                        exponent = rsa.Exponent;
                        return 1;
                    }
                    return -1;
                }
            }
            catch
            {
                // Fall through to BouncyCastle for PEM formats SSH.NET may not have accepted.
            }
            try
            {
                using (var sr = new StringReader(pem))
                {
                    var reader = new Org.BouncyCastle.OpenSsl.PemReader(sr);
                    object obj = reader.ReadObject();
                    var rsaPriv = obj as RsaPrivateCrtKeyParameters;
                    if (rsaPriv != null)
                    {
                        modulus = new SNBig(rsaPriv.Modulus.ToByteArrayUnsigned());
                        exponent = new SNBig(rsaPriv.PublicExponent.ToByteArrayUnsigned());
                        return 1;
                    }
                    if (obj is AsymmetricKeyParameter) return -1;
                    if (obj is Org.BouncyCastle.Asn1.Pkcs.PrivateKeyInfo)
                    {
                        // PKCS#8 recognized but not decoded; let SSH.NET failure stand as invalid.
                        return 0;
                    }
                    return 0;
                }
            }
            catch
            {
                return 0;
            }
        }

        private static string PemWrap(string type, byte[] der)
        {
            string b64 = Convert.ToBase64String(der);
            var sb = new StringBuilder();
            sb.Append("-----BEGIN ").Append(type).Append("-----\n");
            for (int i = 0; i < b64.Length; i += 64)
            {
                sb.Append(b64, i, Math.Min(64, b64.Length - i));
                sb.Append("\n");
            }
            sb.Append("-----END ").Append(type).Append("-----\n");
            return sb.ToString();
        }

        internal static string Fingerprint(byte[] publicBlob)
        {
            using (var sha = SHA256.Create())
            {
                return "SHA256:" + Convert.ToBase64String(sha.ComputeHash(publicBlob)).TrimEnd('=');
            }
        }

        private static byte[] Int4(int value)
        {
            return new[] { (byte)(value >> 24), (byte)(value >> 16), (byte)(value >> 8), (byte)value };
        }

        internal static byte[] SshString(string value)
        {
            byte[] b = Encoding.ASCII.GetBytes(value);
            byte[] len = Int4(b.Length);
            var outBytes = new byte[len.Length + b.Length];
            Buffer.BlockCopy(len, 0, outBytes, 0, len.Length);
            Buffer.BlockCopy(b, 0, outBytes, len.Length, b.Length);
            return outBytes;
        }

        internal static byte[] Mpint(byte[] magnitude)
        {
            int start = 0;
            while (start < magnitude.Length - 1 && magnitude[start] == 0) start++;
            int len = magnitude.Length - start;
            byte[] mag;
            if (len <= 0)
            {
                mag = new byte[] { 0 };
            }
            else
            {
                mag = new byte[len];
                Buffer.BlockCopy(magnitude, start, mag, 0, len);
                if ((mag[0] & 0x80) != 0)
                {
                    var padded = new byte[mag.Length + 1];
                    padded[0] = 0;
                    Buffer.BlockCopy(mag, 0, padded, 1, mag.Length);
                    mag = padded;
                }
            }
            byte[] lenBytes = Int4(mag.Length);
            var result = new byte[lenBytes.Length + mag.Length];
            Buffer.BlockCopy(lenBytes, 0, result, 0, lenBytes.Length);
            Buffer.BlockCopy(mag, 0, result, lenBytes.Length, mag.Length);
            return result;
        }

        internal static byte[] RsaPublicBlob(byte[] exponentUnsignedBigEndian, byte[] modulusUnsignedBigEndian)
        {
            byte[] typeStr = SshString("ssh-rsa");
            byte[] e = Mpint(exponentUnsignedBigEndian);
            byte[] n = Mpint(modulusUnsignedBigEndian);
            var blob = new byte[typeStr.Length + e.Length + n.Length];
            int p = 0;
            Buffer.BlockCopy(typeStr, 0, blob, p, typeStr.Length); p += typeStr.Length;
            Buffer.BlockCopy(e, 0, blob, p, e.Length); p += e.Length;
            Buffer.BlockCopy(n, 0, blob, p, n.Length);
            return blob;
        }

        internal static byte[] SnToUnsignedBigEndian(SNBig value)
        {
            if (value.Sign < 0) value = SNBig.Negate(value);
            byte[] le = value.ToByteArray();
            int len = le.Length;
            while (len > 1 && le[len - 1] == 0) len--;
            var be = new byte[len];
            for (int i = 0; i < len; i++) be[i] = le[len - 1 - i];
            if (be.Length == 0) be = new byte[] { 0 };
            return be;
        }

        internal static int SnBitLength(SNBig value)
        {
            if (value.Sign <= 0) return 0;
            byte[] le = value.ToByteArray();
            int len = le.Length;
            while (len > 1 && le[len - 1] == 0) len--;
            int bits = (len - 1) * 8;
            int top = le[len - 1];
            while (top > 0) { bits++; top >>= 1; }
            return bits;
        }
    }
}
