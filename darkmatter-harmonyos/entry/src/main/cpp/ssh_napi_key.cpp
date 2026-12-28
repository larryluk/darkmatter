/**
 * ssh_napi_key.cpp — RSA key generation, OpenSSH/PEM normalization, public key
 *                    derivation and SHA-256 fingerprinting with OpenSSL 3.
 */
#include "napi_helpers.h"

#include <openssl/bio.h>
#include <openssl/bn.h>
#include <openssl/core_names.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/opensslv.h>
#include <openssl/param_build.h>
#include <openssl/pem.h>
#include <openssl/rsa.h>
#include <openssl/sha.h>

#include <cctype>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace {

std::string JsonEscape(const std::string &s) {
    std::string out;
    out.reserve(s.size() + 16);
    for (unsigned char c : s) {
        switch (c) {
            case '\"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    snprintf(buf, sizeof(buf), "\\u%04x", (unsigned int)c);
                    out += buf;
                } else {
                    out += (char)c;
                }
        }
    }
    return out;
}

std::string B64Encode(const unsigned char *data, size_t len) {
    if (!data || len == 0) return "";
    std::string out(4 * ((len + 2) / 3) + 1, '\0');
    int n = EVP_EncodeBlock(reinterpret_cast<unsigned char *>(&out[0]), data, (int)len);
    if (n < 0) return "";
    out.resize((size_t)n);
    return out;
}

std::vector<unsigned char> B64Decode(const std::string &in) {
    std::string clean;
    clean.reserve(in.size());
    for (unsigned char c : in) {
        if (!std::isspace(c)) clean.push_back((char)c);
    }
    if (clean.empty()) return {};
    while (clean.size() % 4 != 0) clean.push_back('=');
    std::vector<unsigned char> out(clean.size() / 4 * 3);
    int n = EVP_DecodeBlock(out.data(), reinterpret_cast<const unsigned char *>(clean.data()), (int)clean.size());
    if (n < 0) return {};
    size_t pad = 0;
    for (size_t i = clean.size(); i > 0 && clean[i - 1] == '='; --i) ++pad;
    if ((size_t)n >= pad) out.resize((size_t)n - pad);
    return out;
}

void AppendU32(std::vector<unsigned char> &v, uint32_t x) {
    v.push_back((unsigned char)((x >> 24) & 0xff));
    v.push_back((unsigned char)((x >> 16) & 0xff));
    v.push_back((unsigned char)((x >> 8) & 0xff));
    v.push_back((unsigned char)(x & 0xff));
}

void AppendBytes(std::vector<unsigned char> &v, const unsigned char *d, uint32_t len) {
    AppendU32(v, len);
    v.insert(v.end(), d, d + len);
}

void AppendString(std::vector<unsigned char> &v, const char *s) {
    AppendBytes(v, reinterpret_cast<const unsigned char *>(s), (uint32_t)strlen(s));
}

void AppendMpint(std::vector<unsigned char> &v, const BIGNUM *bn) {
    if (!bn) {
        AppendU32(v, 0);
        return;
    }
    int bytes = BN_num_bytes(bn);
    std::vector<unsigned char> buf((size_t)(bytes > 0 ? bytes : 1), 0);
    if (bytes > 0) BN_bn2bin(bn, buf.data());
    if (buf[0] & 0x80) buf.insert(buf.begin(), 0);
    AppendBytes(v, buf.data(), (uint32_t)buf.size());
}

bool ReadU32(const std::vector<unsigned char> &v, size_t &off, uint32_t &out) {
    if (off + 4 > v.size()) return false;
    out = ((uint32_t)v[off] << 24) | ((uint32_t)v[off + 1] << 16) |
          ((uint32_t)v[off + 2] << 8) | (uint32_t)v[off + 3];
    off += 4;
    return true;
}

bool ReadString(const std::vector<unsigned char> &v, size_t &off,
                const unsigned char *&ptr, uint32_t &len) {
    if (!ReadU32(v, off, len)) return false;
    if ((size_t)len > v.size() - off) return false;
    ptr = v.data() + off;
    off += len;
    return true;
}

BIGNUM *ReadMpint(const std::vector<unsigned char> &v, size_t &off) {
    const unsigned char *p = nullptr;
    uint32_t len = 0;
    if (!ReadString(v, off, p, len)) return nullptr;
    if (len == 0) return BN_new();
    return BN_bin2bn(p, (int)len, nullptr);
}

std::vector<unsigned char> BuildPubBlob(const BIGNUM *e, const BIGNUM *n) {
    std::vector<unsigned char> blob;
    AppendString(blob, "ssh-rsa");
    AppendMpint(blob, e);
    AppendMpint(blob, n);
    return blob;
}

std::string MakeFingerprint(const std::vector<unsigned char> &blob) {
    unsigned char hash[SHA256_DIGEST_LENGTH];
    SHA256(blob.data(), blob.size(), hash);
    std::string fp = B64Encode(hash, SHA256_DIGEST_LENGTH);
    while (!fp.empty() && fp.back() == '=') fp.pop_back();
    return "SHA256:" + fp;
}

std::string BuildResultJson(EVP_PKEY *pkey, std::string &err) {
    BIGNUM *n = nullptr;
    BIGNUM *e = nullptr;
    if (EVP_PKEY_get_bn_param(pkey, OSSL_PKEY_PARAM_RSA_N, &n) <= 0 ||
        EVP_PKEY_get_bn_param(pkey, OSSL_PKEY_PARAM_RSA_E, &e) <= 0 || !n || !e) {
        if (n) BN_free(n);
        if (e) BN_free(e);
        err = "无法读取 RSA 公钥参数";
        return "";
    }
    auto blob = BuildPubBlob(e, n);
    std::string pub = "ssh-rsa " + B64Encode(blob.data(), blob.size());
    std::string fp = MakeFingerprint(blob);
    int bits = BN_num_bits(n);

    RSA *rsa = EVP_PKEY_get1_RSA(pkey);
    if (!rsa) {
        BN_free(n);
        BN_free(e);
        err = "无法导出 RSA 私钥";
        return "";
    }
    BIO *bio = BIO_new(BIO_s_mem());
    bool ok = bio && PEM_write_bio_RSAPrivateKey(bio, rsa, nullptr, nullptr, 0, nullptr, nullptr) == 1;
    std::string pem;
    if (ok) {
        char *data = nullptr;
        long len = BIO_get_mem_data(bio, &data);
        if (data && len > 0) pem.assign(data, (size_t)len);
    }
    if (bio) BIO_free(bio);
    RSA_free(rsa);
    BN_free(n);
    BN_free(e);
    if (!ok || pem.empty()) {
        err = "无法导出 RSA 私钥";
        return "";
    }

    std::string json = "{\"privateKey\":\"" + JsonEscape(pem) +
                       "\",\"publicKey\":\"" + JsonEscape(pub) +
                       "\",\"fingerprint\":\"" + JsonEscape(fp) +
                       "\",\"bits\":" + std::to_string(bits) + "}";
    return json;
}

bool ParseOpenSshPrivate(const std::string &input, std::string &result, std::string &err) {
    const std::string beginMark = "-----BEGIN OPENSSH PRIVATE KEY-----";
    const std::string endMark = "-----END OPENSSH PRIVATE KEY-----";
    size_t b = input.find(beginMark);
    size_t endPos = input.find(endMark);
    if (b == std::string::npos || endPos == std::string::npos || endPos <= b) {
        err = "OpenSSH 私钥格式不完整";
        return false;
    }
    std::string body = input.substr(b + beginMark.size(), endPos - (b + beginMark.size()));
    auto data = B64Decode(body);
    static const char magic[] = "openssh-key-v1";
    if (data.size() < 15 || memcmp(data.data(), magic, 14) != 0 || data[14] != 0) {
        err = "无法解析 OpenSSH 私钥";
        return false;
    }
    size_t off = 15;
    const unsigned char *s = nullptr;
    uint32_t slen = 0;
    if (!ReadString(data, off, s, slen)) { err = "OpenSSH 私钥数据损坏"; return false; }
    std::string cipher(reinterpret_cast<const char *>(s), slen);
    if (!ReadString(data, off, s, slen)) { err = "OpenSSH 私钥数据损坏"; return false; }
    std::string kdf(reinterpret_cast<const char *>(s), slen);
    (void)kdf;
    if (!ReadString(data, off, s, slen)) { err = "OpenSSH 私钥数据损坏"; return false; }
    uint32_t nkeys = 0;
    if (!ReadU32(data, off, nkeys) || nkeys != 1) { err = "仅支持单把 RSA 私钥"; return false; }
    if (cipher != "none") {
        err = "暂不支持加密的私钥，请提供未加密的 RSA 私钥";
        return false;
    }
    if (!ReadString(data, off, s, slen)) { err = "OpenSSH 私钥数据损坏"; return false; }
    std::vector<unsigned char> pubBlob(s, s + slen);
    if (!ReadString(data, off, s, slen)) { err = "OpenSSH 私钥数据损坏"; return false; }
    std::vector<unsigned char> priv(s, s + slen);

    // Validate the public blob and remember e/n for verification.
    size_t po = 0;
    const unsigned char *kp = nullptr;
    uint32_t klen = 0;
    if (!ReadString(pubBlob, po, kp, klen) || klen != 7 || memcmp(kp, "ssh-rsa", 7) != 0) {
        err = "仅支持 RSA 私钥";
        return false;
    }
    BIGNUM *pubE = ReadMpint(pubBlob, po);
    BIGNUM *pubN = ReadMpint(pubBlob, po);
    if (!pubE || !pubN) {
        if (pubE) BN_free(pubE);
        if (pubN) BN_free(pubN);
        err = "无法解析 RSA 公钥";
        return false;
    }

    size_t p = 0;
    uint32_t c1 = 0, c2 = 0;
    if (!ReadU32(priv, p, c1) || !ReadU32(priv, p, c2) || c1 != c2) {
        BN_free(pubE);
        BN_free(pubN);
        err = "OpenSSH 私钥校验失败，可能已加密";
        return false;
    }
    if (!ReadString(priv, p, kp, klen) || klen != 7 || memcmp(kp, "ssh-rsa", 7) != 0) {
        BN_free(pubE);
        BN_free(pubN);
        err = "仅支持 RSA 私钥";
        return false;
    }
    BIGNUM *n = ReadMpint(priv, p);
    BIGNUM *e = ReadMpint(priv, p);
    BIGNUM *d = ReadMpint(priv, p);
    BIGNUM *iqmp = ReadMpint(priv, p);
    BIGNUM *primeP = ReadMpint(priv, p);
    BIGNUM *primeQ = ReadMpint(priv, p);
    if (!n || !e || !d || !iqmp || !primeP || !primeQ || BN_cmp(n, pubN) != 0) {
        BN_free(pubE); BN_free(pubN);
        BN_free(n); BN_free(e); BN_free(d); BN_free(iqmp); BN_free(primeP); BN_free(primeQ);
        err = "OpenSSH 私钥参数不完整";
        return false;
    }
    BN_free(pubE);
    BN_free(pubN);

    BN_CTX *bnctx = BN_CTX_new();
    BIGNUM *pm1 = BN_dup(primeP);
    BIGNUM *qm1 = BN_dup(primeQ);
    BIGNUM *dmp1 = BN_new();
    BIGNUM *dmq1 = BN_new();
    BN_sub_word(pm1, 1);
    BN_sub_word(qm1, 1);
    BN_mod(dmp1, d, pm1, bnctx);
    BN_mod(dmq1, d, qm1, bnctx);

    OSSL_PARAM_BLD *bld = OSSL_PARAM_BLD_new();
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_N, n);
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_E, e);
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_D, d);
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_FACTOR1, primeP);
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_FACTOR2, primeQ);
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_EXPONENT1, dmp1);
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_EXPONENT2, dmq1);
    OSSL_PARAM_BLD_push_BN(bld, OSSL_PKEY_PARAM_RSA_COEFFICIENT1, iqmp);
    OSSL_PARAM *params = OSSL_PARAM_BLD_to_param(bld);
    EVP_PKEY_CTX *ctx = EVP_PKEY_CTX_new_from_name(nullptr, "RSA", nullptr);
    EVP_PKEY *pkey = nullptr;
    bool ok = ctx && params && EVP_PKEY_fromdata_init(ctx) > 0 &&
              EVP_PKEY_fromdata(ctx, &pkey, EVP_PKEY_KEYPAIR, params) > 0 && pkey;
    if (ctx) EVP_PKEY_CTX_free(ctx);
    if (params) OSSL_PARAM_free(params);
    OSSL_PARAM_BLD_free(bld);
    BN_free(pm1); BN_free(qm1); BN_free(dmp1); BN_free(dmq1);
    BN_free(n); BN_free(e); BN_free(d); BN_free(iqmp); BN_free(primeP); BN_free(primeQ);
    BN_CTX_free(bnctx);
    if (!ok) {
        err = "无法还原 RSA 私钥";
        return false;
    }
    err.clear();
    result = BuildResultJson(pkey, err);
    EVP_PKEY_free(pkey);
    return err.empty() && !result.empty();
}

std::string NormalizeKeyString(const std::string &raw, std::string &err) {
    // Trim outer whitespace.
    size_t a = 0;
    while (a < raw.size() && std::isspace((unsigned char)raw[a])) ++a;
    size_t b = raw.size();
    while (b > a && std::isspace((unsigned char)raw[b - 1])) --b;
    std::string input = raw.substr(a, b - a);
    if (input.empty()) {
        err = "私钥内容不能为空";
        return "";
    }
    if (input.find("-----BEGIN OPENSSH PRIVATE KEY-----") != std::string::npos) {
        std::string result;
        if (ParseOpenSshPrivate(input, result, err)) return result;
        return "";
    }
    BIO *bio = BIO_new_mem_buf(input.data(), (int)input.size());
    EVP_PKEY *pkey = bio ? PEM_read_bio_PrivateKey(
        bio, nullptr, [](char *, int, int, void *) -> int { return 0; }, nullptr) : nullptr;
    if (bio) BIO_free(bio);
    if (!pkey) {
        if (input.find("ENCRYPTED") != std::string::npos ||
            input.find("Proc-Type: 4,ENCRYPTED") != std::string::npos) {
            err = "暂不支持加密的私钥，请提供未加密的 RSA 私钥";
        } else {
            err = "无法解析私钥，请粘贴 PEM 或 OpenSSH 格式的 RSA 私钥";
        }
        return "";
    }
    if (EVP_PKEY_get_base_id(pkey) != EVP_PKEY_RSA) {
        EVP_PKEY_free(pkey);
        err = "仅支持 RSA 私钥";
        return "";
    }
    BIGNUM *d = nullptr;
    bool hasPrivate = EVP_PKEY_get_bn_param(pkey, OSSL_PKEY_PARAM_RSA_D, &d) > 0 && d != nullptr;
    if (d) BN_free(d);
    if (!hasPrivate) {
        EVP_PKEY_free(pkey);
        err = "请提供 RSA 私钥，而不是公钥";
        return "";
    }
    std::string result = BuildResultJson(pkey, err);
    EVP_PKEY_free(pkey);
    return result;
}

std::string GenerateRsaKeyString(int bits, std::string &err) {
    if (bits < 2048 || bits > 8192) {
        err = "RSA 密钥长度必须在 2048 到 8192 位之间";
        return "";
    }
    EVP_PKEY_CTX *ctx = EVP_PKEY_CTX_new_id(EVP_PKEY_RSA, nullptr);
    EVP_PKEY *pkey = nullptr;
    bool ok = ctx && EVP_PKEY_keygen_init(ctx) > 0 &&
              EVP_PKEY_CTX_set_rsa_keygen_bits(ctx, bits) > 0 &&
              EVP_PKEY_keygen(ctx, &pkey) > 0 && pkey;
    if (ctx) EVP_PKEY_CTX_free(ctx);
    if (!ok) {
        if (pkey) EVP_PKEY_free(pkey);
        err = "生成 RSA 密钥对失败";
        return "";
    }
    std::string result = BuildResultJson(pkey, err);
    EVP_PKEY_free(pkey);
    return result;
}

struct KeyWorkData {
    int bits = 2048;
    std::string input;
    std::string result;
    std::string error;
    bool isGenerate = false;
    napi_deferred deferred = nullptr;
    napi_async_work work = nullptr;
};

void KeyWorkExecute(napi_env env, void *data) {
    auto *d = static_cast<KeyWorkData *>(data);
    if (d->isGenerate) {
        d->result = GenerateRsaKeyString(d->bits, d->error);
    } else {
        d->result = NormalizeKeyString(d->input, d->error);
    }
}

void KeyWorkComplete(napi_env env, napi_status status, void *data) {
    auto *d = static_cast<KeyWorkData *>(data);
    if (status != napi_ok) {
        NapiRejectWithError(env, d->deferred, "密钥任务执行失败");
    } else if (!d->error.empty() || d->result.empty()) {
        NapiRejectWithError(env, d->deferred, d->error.empty() ? "密钥任务失败" : d->error);
    } else {
        NapiResolveString(env, d->deferred, d->result);
    }
    napi_delete_async_work(env, d->work);
    delete d;
}

} // namespace

// generateRsaKey(bits) -> Promise<json string>
napi_value NapiGenerateRsaKey(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    auto *d = new KeyWorkData();
    d->isGenerate = true;
    if (argc >= 1) d->bits = NapiGetOptionalInt(env, args[0], 2048);
    return NapiCreatePromiseWork(env, d, "ssh_generate_rsa", KeyWorkExecute, KeyWorkComplete,
                                 &d->deferred, &d->work);
}

// normalizeKey(privateKey) -> Promise<json string>
napi_value NapiNormalizeKey(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return ThrowError(env, "normalizeKey requires 1 argument: privateKey");
    auto *d = new KeyWorkData();
    d->isGenerate = false;
    d->input = NapiGetString(env, args[0]);
    return NapiCreatePromiseWork(env, d, "ssh_normalize_key", KeyWorkExecute, KeyWorkComplete,
                                 &d->deferred, &d->work);
}
