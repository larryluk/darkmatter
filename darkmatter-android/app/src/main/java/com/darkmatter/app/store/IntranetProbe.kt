package com.darkmatter.app.store

import com.darkmatter.app.model.IntranetService
import com.darkmatter.app.model.isValidRemoteHost
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException
import java.nio.charset.Charset
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.Locale
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

/**
 * 内网模式校验与直连探测的纯逻辑（不依赖 Android 运行时，可在 JVM 上直接验证）。
 * 契约 §2：校验 host/port、重复判断、直接向 host:port 发 HTTP(S) 探测，不经 SSH。
 */
object IntranetLogic {
    const val MSG_HOST_EMPTY = "请填写远程主机 IP"
    const val MSG_HOST_INVALID = "请输入有效的 IP 或域名"
    const val MSG_PORT_INVALID = "端口需为 1 到 65535 之间的整数"
    const val MSG_DUPLICATE = "该内网地址已存在"

    /** 校验远程主机（会 trim）；返回空串表示通过。 */
    fun validateHost(raw: String): String {
        val h = raw.trim()
        if (h.isEmpty()) return MSG_HOST_EMPTY
        if (h.contains("://") || h.contains("/") || h.contains(":") || h.any { it.isWhitespace() }) return MSG_HOST_INVALID
        if (!isValidRemoteHost(h)) return MSG_HOST_INVALID
        return ""
    }

    fun validatePort(port: Int?): String = if (port == null || port !in 1..65535) MSG_PORT_INVALID else ""

    fun isDuplicate(list: List<IntranetService>, host: String, port: Int): Boolean =
        list.any { it.host.equals(host.trim(), ignoreCase = true) && it.port == port }

    fun urlOf(s: IntranetService): String = s.scheme + "://" + s.host + ":" + s.port
}

object IntranetProbe {
    const val MSG_UNREACHABLE = "无法连接该地址，请检查 IP 和端口"
    const val MSG_TIMEOUT = "探测超时，请检查 IP 和端口"
    const val MSG_NOT_WEB = "该地址不是网页服务，无法创建"
    const val DEFAULT_TITLE = "网页服务"

    private const val TCP_TIMEOUT_MS = 5000
    private const val HTTP_TIMEOUT_MS = 6000
    private const val HTTPS_TIMEOUT_MS = 8000
    private const val MAX_BYTES = 96 * 1024
    private const val UA = "DarkMatter/1.2.2"

    sealed class Result {
        data class Ok(val scheme: String, val title: String) : Result()
        data class Fail(val message: String) : Result()
    }

    private enum class Kind { OK, TIMEOUT, NON_HTTP, IO }

    private data class Attempt(val kind: Kind, val body: String = "")

    private val STATUS_LINE = Regex("^HTTP/\\d(?:\\.\\d)?\\s+\\d{3}(?:\\s.*)?$")
    private val TITLE_RE = Regex("<title[^>]*>(.*?)</title>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
    private val CHARSET_RE = Regex("charset\\s*=\\s*[\"']?([A-Za-z0-9_\\-]+)", RegexOption.IGNORE_CASE)

    /**
     * 探测步骤（契约 §2.2）：
     * 1. TCP 连接检查（5 秒）；2. HTTP GET /（6 秒）收到合法状态行即网页服务；
     * 3. HTTP 不通/非 HTTP 再试 HTTPS（忽略证书校验，8 秒）；4. 两者都不行即失败。
     */
    fun probe(host: String, port: Int): Result {
        val h = host.trim()
        try {
            Socket().use { s -> s.connect(InetSocketAddress(h, port), TCP_TIMEOUT_MS) }
        } catch (_: SocketTimeoutException) {
            return Result.Fail(MSG_TIMEOUT)
        } catch (_: Throwable) {
            return Result.Fail(MSG_UNREACHABLE)
        }
        val http = attempt(h, port, tls = false, timeoutMs = HTTP_TIMEOUT_MS)
        if (http.kind == Kind.OK) return Result.Ok("http", extractTitle(http.body))
        val https = attempt(h, port, tls = true, timeoutMs = HTTPS_TIMEOUT_MS)
        if (https.kind == Kind.OK) return Result.Ok("https", extractTitle(https.body))
        val nonHttp = http.kind == Kind.NON_HTTP || https.kind == Kind.NON_HTTP
        val timeout = http.kind == Kind.TIMEOUT || https.kind == Kind.TIMEOUT
        return Result.Fail(if (nonHttp || !timeout) MSG_NOT_WEB else MSG_TIMEOUT)
    }

    private fun attempt(host: String, port: Int, tls: Boolean, timeoutMs: Int): Attempt {
        val socket: Socket = try {
            if (tls) {
                val plain = Socket()
                plain.connect(InetSocketAddress(host, port), minOf(timeoutMs, TCP_TIMEOUT_MS))
                plain.soTimeout = timeoutMs
                val ssl = trustAllFactory.createSocket(plain, host, port, true) as SSLSocket
                ssl.soTimeout = timeoutMs
                ssl.startHandshake()
                ssl
            } else {
                Socket().apply {
                    connect(InetSocketAddress(host, port), minOf(timeoutMs, TCP_TIMEOUT_MS))
                    soTimeout = timeoutMs
                }
            }
        } catch (_: SocketTimeoutException) {
            return Attempt(Kind.TIMEOUT)
        } catch (_: Throwable) {
            return Attempt(Kind.IO)
        }
        var result = Attempt(Kind.IO)
        try {
            socket.use { s ->
                val req = "GET / HTTP/1.1\r\nHost: " + host + "\r\nUser-Agent: " + UA +
                    "\r\nAccept: */*\r\nConnection: close\r\n\r\n"
                val out = s.getOutputStream()
                out.write(req.toByteArray(Charsets.US_ASCII))
                out.flush()
                val bytes = readResponse(s.getInputStream(), MAX_BYTES)
                if (bytes.isEmpty()) {
                    result = Attempt(Kind.NON_HTTP)
                } else {
                    val latin = String(bytes, Charsets.ISO_8859_1)
                    val firstLine = latin.substringBefore("\n").trim()
                    result = if (STATUS_LINE.matches(firstLine)) {
                        Attempt(Kind.OK, decodeBody(bytes, latin))
                    } else {
                        Attempt(Kind.NON_HTTP)
                    }
                }
            }
        } catch (_: SocketTimeoutException) {
            result = Attempt(Kind.TIMEOUT)
        } catch (_: IOException) {
            if (result.kind == Kind.IO) result = Attempt(Kind.IO)
        } catch (_: Throwable) {
            if (result.kind == Kind.IO) result = Attempt(Kind.IO)
        }
        return result
    }

    /** 读取响应，直到 EOF / 超时 / 达到上限；收到非 HTTP 首行或完整 <title> 即提前结束。 */
    private fun readResponse(input: InputStream, maxBytes: Int): ByteArray {
        val buf = ByteArrayOutputStream()
        val chunk = ByteArray(8192)
        var sawBytes = false
        while (buf.size() < maxBytes) {
            val n = try {
                input.read(chunk, 0, minOf(chunk.size, maxBytes - buf.size()))
            } catch (_: SocketTimeoutException) {
                if (sawBytes) break else throw SocketTimeoutException()
            } catch (_: IOException) {
                break
            }
            if (n <= 0) break
            buf.write(chunk, 0, n)
            sawBytes = true
            val text = buf.toString("ISO-8859-1")
            val nl = text.indexOf('\n')
            if (nl >= 0) {
                val firstLine = text.substring(0, nl).trim()
                if (!STATUS_LINE.matches(firstLine)) break
                val lower = text.lowercase(Locale.US)
                if (lower.contains("</title>")) break
            }
        }
        return buf.toByteArray()
    }

    private fun decodeBody(bytes: ByteArray, latin: String): String {
        val head = latin.substringBefore("\r\n\r\n").let { if (it.length > 4096) it.substring(0, 4096) else it }
        val cs = CHARSET_RE.find(head)?.groupValues?.getOrNull(1)?.trim()?.lowercase(Locale.US).orEmpty()
        val charset: Charset? = try {
            when (cs) {
                "", "utf8", "utf-8" -> Charsets.UTF_8
                "gbk", "gb2312", "gb18030" -> Charset.forName("GB18030")
                else -> if (Charset.isSupported(cs)) Charset.forName(cs) else Charsets.UTF_8
            }
        } catch (_: Throwable) {
            Charsets.UTF_8
        }
        return try { String(bytes, charset ?: Charsets.UTF_8) } catch (_: Throwable) { latin }
    }

    private fun extractTitle(response: String): String {
        val body = response.substringAfter("\r\n\r\n", "").ifEmpty {
            response.substringAfter("\n\n", "")
        }
        val source = if (body.isNotEmpty()) body else response
        val raw = TITLE_RE.find(source)?.groupValues?.getOrNull(1)?.trim().orEmpty()
        val clean = decodeEntities(raw).replace(Regex("\\s+"), " ").trim()
        return clean.ifEmpty { DEFAULT_TITLE }
    }

    private val NUM_ENTITY = Regex("&#(x?)([0-9a-fA-F]+);")

    private fun decodeEntities(s: String): String {
        var out = s
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")
            .replace("&nbsp;", " ")
        out = NUM_ENTITY.replace(out) { m ->
            val hex = m.groupValues[1] == "x"
            val code = m.groupValues[2].toIntOrNull(if (hex) 16 else 10)
            if (code != null && code > 0) String(Character.toChars(code)) else m.value
        }
        return out
    }

    private val trustAllFactory: SSLSocketFactory by lazy {
        val tm = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
            override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
        }
        val ctx = SSLContext.getInstance("TLS")
        ctx.init(null, arrayOf<TrustManager>(tm), SecureRandom())
        ctx.socketFactory
    }
}
