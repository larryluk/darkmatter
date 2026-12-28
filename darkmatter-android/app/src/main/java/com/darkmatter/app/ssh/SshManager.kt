package com.darkmatter.app.ssh

import android.os.Process
import android.util.Base64
import com.darkmatter.app.model.Host
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.model.WEB_PORTS
import com.darkmatter.app.model.friendlyConnectionError
import com.jcraft.jsch.Channel
import com.jcraft.jsch.ChannelDirectTCPIP
import com.jcraft.jsch.JSch
import com.jcraft.jsch.JSchException
import com.jcraft.jsch.KeyPair
import com.jcraft.jsch.Session
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.BindException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.security.MessageDigest
import java.util.Collections
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

data class ProbeInfo(
    val alive: Boolean = false,
    val serviceOpen: Boolean = false,
    val web: Boolean = false,
    val timedOut: Boolean = false,
    val fatal: Boolean = false,
    val webConclusive: Boolean = false,
    val scheme: String = "http",
    val title: String = "",
    val status: Int = 0,
    val latencyMs: Int = 0,
    val error: String = ""
)

data class GeneratedKeyInfo(
    val privateKey: String,
    val publicKey: String,
    val fingerprint: String,
    val bits: Int
)

class HostControl(val hostId: String) {
    @Volatile
    var session: Session? = null

    @Volatile
    var fingerprint: String = ""

    fun isAlive(): Boolean = session?.isConnected == true

    fun closeSession() {
        val s = session
        session = null
        if (s != null) {
            try {
                s.disconnect()
            } catch (_: Throwable) {
            }
        }
    }
}

class ForwardHandle(
    val tunnelId: String,
    val hostId: String,
    val localPort: Int,
    val remoteHost: String,
    val remotePort: Int,
    val lan: Boolean
) {
    @Volatile
    var closed: Boolean = false
        private set

    val server = ServerSocket()
    val clients: MutableSet<Socket> = Collections.synchronizedSet(HashSet())
    val channels: MutableSet<Channel> = Collections.synchronizedSet(HashSet())
    /** 该转发累计发送到远程的字节数（客户端 → 远端）。 */
    val sent = AtomicLong(0)
    /** 该转发累计从远程接收的字节数（远端 → 客户端）。 */
    val recv = AtomicLong(0)
    private var acceptThread: Thread? = null
    private val pool = Executors.newCachedThreadPool { r ->
        Thread(r, "dm-forward-" + tunnelId).apply { isDaemon = true }
    }

    fun isAlive(): Boolean = !closed && !server.isClosed && server.isBound

    fun startAccept(control: HostControl, manager: SshManager, waitWindowMs: Long) {
        acceptThread = Thread({
            while (!closed) {
                val client: Socket = try {
                    server.accept()
                } catch (_: Throwable) {
                    if (closed) break
                    continue
                }
                if (closed) {
                    closeQuietly(client)
                    break
                }
                clients.add(client)
                pool.execute {
                    try {
                        manager.pumpClient(this, control, client, waitWindowMs)
                    } finally {
                        clients.remove(client)
                    }
                }
            }
        }, "dm-accept-" + tunnelId).apply { isDaemon = true }
        acceptThread?.start()
    }

    fun close() {
        if (closed) return
        closed = true
        try {
            server.close()
        } catch (_: Throwable) {
        }
        val cs = synchronized(clients) { clients.toList() }
        cs.forEach { closeQuietly(it) }
        clients.clear()
        val chs = synchronized(channels) { channels.toList() }
        chs.forEach { try { it.disconnect() } catch (_: Throwable) {} }
        channels.clear()
        pool.shutdownNow()
        acceptThread?.interrupt()
    }

    private fun closeQuietly(s: Socket) {
        try {
            s.close()
        } catch (_: Throwable) {
        }
    }
}

class SshManager {
    private val jsch = JSch()

    // ---------------------------------------------------------------- connect

    /**
     * 建立 SSH 控制会话。主机指纹由本方法自行校验：
     * 未信任 -> HOSTKEY_UNKNOWN:<fp>，不一致 -> HOSTKEY_MISMATCH:<trusted>|<fp>。
     * 失败时抛出已本地化的 JSchException。
     */
    @Throws(JSchException::class)
    fun connectControl(control: HostControl, host: Host, keyPem: String = "") {
        control.closeSession()
        val localJsch = JSch()
        var session: Session? = null
        try {
            session = localJsch.getSession(host.user, host.addr, host.port)
            session.setConfig("StrictHostKeyChecking", "no")
            session.setConfig("PreferredAuthentications",
                if (host.auth == "key") "publickey" else "password,keyboard-interactive")
            if (host.auth == "key") {
                if (keyPem.isBlank()) throw JSchException("请选择登录密钥")
                try {
                    localJsch.addIdentity("darkmatter-" + host.id, keyPem.toByteArray(Charsets.UTF_8), null, null)
                } catch (e: Throwable) {
                    if (e is JSchException && e.message == "请选择登录密钥") throw e
                    throw JSchException(e.message ?: "密钥格式不正确，无法加载私钥")
                }
            } else {
                session.setPassword(host.password)
            }
            session.connect(CONNECT_TIMEOUT_MS)
            try {
                session.setServerAliveInterval(30_000)
                session.setServerAliveCountMax(3)
            } catch (_: Throwable) {
            }
            val hk = session.hostKey
            if (hk == null) {
                throw JSchException("SSH handshake failed: no host key")
            }
            var fp = try {
                hk.getFingerPrint(localJsch)
            } catch (_: Throwable) {
                ""
            }
            if (fp.startsWith("SHA256:") || fp.startsWith("sha256:")) {
                fp = "SHA256:" + fp.substring(fp.indexOf(':') + 1)
            } else if (fp.isEmpty() || fp == "???") {
                fp = hostKeyFingerprint(hk.key)
            }
            if (fp.isEmpty() || fp == "SHA256:") {
                throw JSchException("SSH handshake failed: no host key")
            }
            val trusted = host.hostKey
            if (trusted.isEmpty()) {
                throw JSchException("HOSTKEY_UNKNOWN:" + fp)
            }
            if (trusted != fp) {
                throw JSchException("HOSTKEY_MISMATCH:" + trusted + "|" + fp)
            }
            control.session = session
            control.fingerprint = fp
        } catch (e: Throwable) {
            try {
                session?.disconnect()
            } catch (_: Throwable) {
            }
            val msg = e.message ?: ""
            if (msg.startsWith("HOSTKEY_UNKNOWN:") || msg.startsWith("HOSTKEY_MISMATCH:")) {
                throw JSchException(msg)
            }
            if (e is JSchException && msg == "请选择登录密钥") throw e
            throw JSchException(friendlyConnectionError(msg, host.auth))
        }
    }

    private fun hostKeyFingerprint(raw: String?): String {
        if (raw.isNullOrEmpty()) return ""
        val blob = try {
            Base64.decode(raw, Base64.DEFAULT)
        } catch (_: Throwable) {
            raw.toByteArray(Charsets.UTF_8)
        }
        val digest = MessageDigest.getInstance("SHA-256").digest(blob)
        val b64 = Base64.encodeToString(digest, Base64.NO_WRAP or Base64.NO_PADDING)
        return "SHA256:" + b64.trimEnd('=')
    }

    // ---------------------------------------------------------------- probing

    /**
     * 严格按照鸿蒙 ssh_napi_probe.cpp 的算法探测远程端口：
     * 通过 direct-tcpip 打开通道；wantHttp 时发送 HTTP/1.1 GET 并解析响应。
     */
    fun probe(control: HostControl, remotePort: Int, remoteHost: String, wantHttp: Boolean): ProbeInfo {
        val session = control.session
        if (session == null || !session.isConnected) {
            return ProbeInfo(alive = false, fatal = true, error = "SSH 连接未建立")
        }
        val t0 = System.currentTimeMillis()
        var alive = false
        var serviceOpen = false
        var web = false
        var timedOut = false
        var fatal = false
        var webConclusive = false
        var hitDeadline = false
        var scheme = "http"
        var title = ""
        var status = 0
        var latencyMs = 0
        var error = ""
        var ch: ChannelDirectTCPIP? = null
        try {
            val lport = 40000 + (Process.myPid() % 20000)
            ch = session.openChannel("direct-tcpip") as ChannelDirectTCPIP
            ch.setHost(remoteHost)
            ch.setPort(remotePort)
            ch.setOrgIPAddress("127.0.0.1")
            ch.setOrgPort(lport)
            val channelInput = ch.getInputStream()
            var opened = false
            try {
                ch.connect(PROBE_TIMEOUT_MS)
                opened = ch.isConnected
            } catch (e: Throwable) {
                val msg = e.message ?: ""
                val elapsed = System.currentTimeMillis() - t0
                if (!session.isConnected) {
                    fatal = true
                    error = "SSH 连接已断开"
                } else if (isTimeoutMessage(msg) || (elapsed >= PROBE_TIMEOUT_MS - 250 && !isDefiniteOpenFailure(msg))) {
                    timedOut = true
                    error = "探测超时"
                } else {
                    alive = true
                    webConclusive = true
                }
                return ProbeInfo(alive, serviceOpen, web, timedOut, fatal, webConclusive, scheme, title, status, latencyMs, error)
            }
            if (!opened) {
                // channel closed without exception; 视为远端拒绝但 SSH 会话仍可用
                if (!session.isConnected) {
                    fatal = true
                    error = "SSH 连接已断开"
                } else {
                    alive = true
                    webConclusive = true
                }
                return ProbeInfo(alive, serviceOpen, web, timedOut, fatal, webConclusive, scheme, title, status, latencyMs, error)
            }
            alive = true
            serviceOpen = true
            latencyMs = (System.currentTimeMillis() - t0).toInt()
            if (!wantHttp) {
                return ProbeInfo(alive, serviceOpen, web, timedOut, fatal, webConclusive, scheme, title, status, latencyMs, error)
            }

            val req = "GET / HTTP/1.1\r\nHost: " + remoteHost + ":" + remotePort +
                "\r\nUser-Agent: Wormhole/1.0\r\nAccept: */*\r\nConnection: close\r\n\r\n"
            var writeTimedOut = false
            try {
                val out = ch.getOutputStream()
                out.write(req.toByteArray(Charsets.US_ASCII))
                out.flush()
            } catch (_: Throwable) {
                if (!session.isConnected) {
                    alive = false
                    fatal = true
                    error = "SSH 连接已断开"
                } else {
                    writeTimedOut = true
                }
            }
            if (!fatal) {
                val rr = readResponse(ch, channelInput, session, PROBE_TIMEOUT_MS)
                if (rr.fatal) {
                    alive = false
                    fatal = true
                    error = "SSH 连接已断开"
                } else {
                    val resp = rr.bytes
                    val http = parseHttp(resp)
                    if (http != null) {
                        status = http.status
                        web = http.web
                        if (web) title = http.title
                    }
                    if (web) {
                        scheme = if (remotePort == 443 || remotePort == 8443) "https" else "http"
                    } else if (serviceOpen && (remotePort == 443 || remotePort == 8443)) {
                        web = true
                        scheme = "https"
                    } else if (serviceOpen && WEB_PORTS.contains(remotePort) && resp.isEmpty()) {
                        web = true
                        scheme = "http"
                    }
                    if (rr.hitDeadline) hitDeadline = true
                    if (writeTimedOut) timedOut = true
                    webConclusive = web || (alive && !hitDeadline && !timedOut)
                    if (hitDeadline) timedOut = true
                }
            }
        } catch (e: Throwable) {
            if (!session.isConnected) {
                alive = false
                fatal = true
                error = "SSH 连接已断开"
            } else if (error.isEmpty()) {
                error = e.message ?: ""
            }
            if (error.isEmpty()) {
                alive = true
                webConclusive = true
            }
        } finally {
            try {
                ch?.disconnect()
            } catch (_: Throwable) {
            }
        }
        return ProbeInfo(alive, serviceOpen, web, timedOut, fatal, webConclusive, scheme, title, status, latencyMs, error)
    }

    private fun isTimeoutMessage(msg: String): Boolean =
        msg.contains("timeout", true) || msg.contains("timed out", true)

    private fun isDefiniteOpenFailure(msg: String): Boolean {
        val m = msg.lowercase(Locale.US)
        return m.contains("refused") || m.contains("prohibited") || m.contains("open failed") ||
            m.contains("connect failed") || m.contains("administratively")
    }

    private data class ReadResult(val bytes: ByteArray, val hitDeadline: Boolean, val fatal: Boolean)

    private fun readResponse(ch: ChannelDirectTCPIP, inp: InputStream, session: Session, timeoutMs: Int): ReadResult {
        val buf = ByteArrayOutputStream()
        val lock = Object()
        val done = booleanArrayOf(false)
        var fatal = false
        val reader = Thread({
            try {
                val b = ByteArray(4096)
                while (true) {
                    val size = synchronized(lock) { buf.size() }
                    if (size >= 16384) break
                    val n = inp.read(b)
                    if (n < 0) break
                    if (n > 0) {
                        val text: String
                        synchronized(lock) {
                            buf.write(b, 0, n)
                            text = String(buf.toByteArray(), Charsets.ISO_8859_1).lowercase(Locale.US)
                            lock.notifyAll()
                        }
                        if (text.contains("</html>")) break
                        if (buf.size() > 8192 && text.contains("\r\n\r\n")) break
                    }
                }
            } catch (_: Throwable) {
                if (!session.isConnected) fatal = true
            } finally {
                synchronized(lock) {
                    done[0] = true
                    lock.notifyAll()
                }
            }
        }, "dm-probe-read").apply { isDaemon = true }
        reader.start()
        val deadline = System.currentTimeMillis() + timeoutMs
        var hitDeadline = false
        synchronized(lock) {
            while (!done[0]) {
                val rem = deadline - System.currentTimeMillis()
                if (rem <= 0) {
                    hitDeadline = true
                    break
                }
                try {
                    lock.wait(minOf(rem, 100L))
                } catch (_: InterruptedException) {
                    break
                }
            }
        }
        if (hitDeadline) {
            try {
                ch.disconnect()
            } catch (_: Throwable) {
            }
            try {
                reader.join(300)
            } catch (_: InterruptedException) {
            }
        } else {
            try {
                reader.join(200)
            } catch (_: InterruptedException) {
            }
        }
        val bytes = synchronized(lock) { buf.toByteArray() }
        if (!session.isConnected) fatal = true
        return ReadResult(bytes, hitDeadline, fatal)
    }

    private data class HttpInfo(val web: Boolean, val status: Int, val title: String)

    private fun decodeHttp(resp: ByteArray): String {
        val head = String(resp, 0, minOf(resp.size, 4096), Charsets.ISO_8859_1)
        val sep = head.indexOf("\r\n\r\n")
        val hdr = if (sep >= 0) head.substring(0, sep) else head
        val m = Regex("(?i)charset\\s*=\\s*\\\"?([A-Za-z0-9_\\-]+)").find(hdr)
        val cs: Charset = try {
            if (m != null) Charset.forName(m.groupValues[1]) else Charsets.UTF_8
        } catch (_: Throwable) {
            Charsets.UTF_8
        }
        return try {
            cs.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(resp)).toString()
        } catch (_: Throwable) {
            String(resp, Charsets.ISO_8859_1)
        }
    }

    private fun parseHttp(resp: ByteArray): HttpInfo? {
        if (resp.isEmpty()) return null
        val text = decodeHttp(resp)
        if (!text.startsWith("HTTP/")) return null
        val nl = text.indexOf("\r\n").let { if (it < 0) text.indexOf('\n') else it }
        val first = if (nl >= 0) text.substring(0, nl) else text
        val sp = first.indexOf(' ')
        val status = if (sp >= 0) first.substring(sp + 1).trim().substringBefore(' ').toIntOrNull() ?: 0 else 0
        val ok = status in 100..599
        return HttpInfo(ok, if (ok) status else 0, if (ok) extractTitle(text) else "")
    }

    private fun extractTitle(html: String): String {
        val m = Regex("(?is)<title[^>]*>(.*?)</title>").find(html) ?: return ""
        var t = m.groupValues[1]
        t = t.replace(Regex("(?is)<[^>]+>"), " ")
        t = t.replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")
        t = Regex("&#(x?)([0-9a-fA-F]+);").replace(t) { mm ->
            try {
                val cp = if (mm.groupValues[1].isNotEmpty()) mm.groupValues[2].toInt(16) else mm.groupValues[2].toInt()
                if (cp in 0x20..0x10FFFF) String(Character.toChars(cp)) else ""
            } catch (_: Throwable) {
                ""
            }
        }
        t = t.replace(Regex("\\s+"), " ").trim()
        return if (t.length > 120) t.substring(0, 120) else t
    }

    // --------------------------------------------------------------- forward

    @Throws(JSchException::class)
    fun startForward(tunnel: Tunnel, control: HostControl): ForwardHandle {
        val handle = ForwardHandle(
            tunnelId = tunnel.id,
            hostId = tunnel.hostId,
            localPort = tunnel.lp,
            remoteHost = if (tunnel.rhost.trim().isEmpty()) "127.0.0.1" else tunnel.rhost.trim(),
            remotePort = tunnel.rp,
            lan = tunnel.lan
        )
        try {
            handle.server.reuseAddress = true
            val addr = InetAddress.getByName(if (tunnel.lan) "0.0.0.0" else "127.0.0.1")
            handle.server.bind(InetSocketAddress(addr, tunnel.lp))
        } catch (e: Throwable) {
            try {
                handle.server.close()
            } catch (_: Throwable) {
            }
            if (e is BindException || (e.message ?: "").contains("Address already in use", true) ||
                (e.message ?: "").contains("EADDRINUSE", true)) {
                throw JSchException("本地端口已被占用，请更换本地端口")
            }
            throw JSchException("创建本地端口监听失败：" + (e.message ?: "未知错误"))
        }
        handle.startAccept(control, this, HOLD_WINDOW_MS)
        return handle
    }

    internal fun pumpClient(handle: ForwardHandle, control: HostControl, client: Socket, waitWindowMs: Long) {
        var ch: ChannelDirectTCPIP? = null
        var session: Session? = null
        try {
            try {
                client.tcpNoDelay = true
            } catch (_: Throwable) {
            }
            val start = System.currentTimeMillis()
            // 90 秒窗口内等待控制会话恢复（重连期间新请求挂起）
            while (!handle.closed) {
                val s = control.session
                if (s != null && s.isConnected) {
                    session = s
                    break
                }
                if (System.currentTimeMillis() - start >= waitWindowMs) break
                try {
                    Thread.sleep(50)
                } catch (_: InterruptedException) {
                    return
                }
            }
            val s = session ?: return
            val channel = try {
                s.openChannel("direct-tcpip") as ChannelDirectTCPIP
            } catch (_: Throwable) {
                return
            }
            ch = channel
            channel.setHost(handle.remoteHost)
            channel.setPort(handle.remotePort)
            channel.setOrgIPAddress("127.0.0.1")
            channel.setOrgPort(handle.localPort)
            val chInput = try {
                channel.getInputStream()
            } catch (_: Throwable) {
                return
            }
            val chOutput = try {
                channel.getOutputStream()
            } catch (_: Throwable) {
                return
            }
            try {
                channel.connect(5000)
            } catch (_: Throwable) {
                return
            }
            if (!channel.isConnected) return
            handle.channels.add(channel)
            val readerDone = CountDownLatch(1)
            val sender = Thread({
                try {
                    copyStream(client.getInputStream(), chOutput, handle.sent)
                } catch (_: Throwable) {
                } finally {
                    try {
                        client.close()
                    } catch (_: Throwable) {
                    }
                    try {
                        channel.disconnect()
                    } catch (_: Throwable) {
                    }
                    readerDone.countDown()
                }
            }, "dm-pump-c2s-" + handle.tunnelId).apply { isDaemon = true }
            sender.start()
            try {
                copyStream(chInput, client.getOutputStream(), handle.recv)
            } catch (_: Throwable) {
            } finally {
                try {
                    client.close()
                } catch (_: Throwable) {
                }
                try {
                    channel.disconnect()
                } catch (_: Throwable) {
                }
            }
            try {
                readerDone.await(2, TimeUnit.SECONDS)
            } catch (_: InterruptedException) {
            }
        } finally {
            if (ch != null) {
                handle.channels.remove(ch)
                try {
                    ch.disconnect()
                } catch (_: Throwable) {
                }
            }
            try {
                client.close()
            } catch (_: Throwable) {
            }
        }
    }

    private fun copyStream(input: InputStream, output: OutputStream, counter: AtomicLong? = null) {
        val buf = ByteArray(8192)
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            if (n > 0) {
                output.write(buf, 0, n)
                output.flush()
                counter?.addAndGet(n.toLong())
            }
        }
    }

    // ------------------------------------------------------------------ keys

    @Throws(JSchException::class)
    fun generateRsaKey(bits: Int): GeneratedKeyInfo {
        if (bits < 2048 || bits > 8192) {
            throw JSchException("RSA 密钥长度需在 2048 到 8192 位之间")
        }
        val kp = KeyPair.genKeyPair(jsch, KeyPair.RSA, bits)
        try {
            val pubBlob = kp.publicKeyBlob
            val pub = parseRsaPublicBlob(pubBlob) ?: throw JSchException("仅支持 RSA 私钥")
            val out = ByteArrayOutputStream()
            kp.writePrivateKey(out)
            val privatePem = out.toString("UTF-8")
            val pubKey = "ssh-rsa " + Base64.encodeToString(pubBlob, Base64.NO_WRAP)
            val fingerprint = fingerprintOf(pubBlob)
            return GeneratedKeyInfo(privatePem, pubKey, fingerprint, pub.bits)
        } catch (e: Exception) {
            throw JSchException(e.message ?: "生成密钥失败")
        } finally {
            try {
                kp.dispose()
            } catch (_: Throwable) {
            }
        }
    }

    @Throws(JSchException::class)
    fun normalizeKey(pem: String): GeneratedKeyInfo {
        val text = pem.trim()
        if (text.isEmpty()) throw JSchException("请粘贴私钥内容")
        if (!text.contains("-----BEGIN") || !text.contains("PRIVATE KEY-----")) {
            throw JSchException("请提供 PEM 或 OpenSSH 格式的 RSA 私钥")
        }
        if (text.contains("ENCRYPTED", true) || text.contains("Proc-Type: 4,ENCRYPTED", true)) {
            throw JSchException("暂不支持加密的私钥，请提供未加密的 RSA 私钥")
        }
        checkOpenSshCipher(text)
        val kp = try {
            KeyPair.load(jsch, text.toByteArray(Charsets.UTF_8), null)
        } catch (e: Throwable) {
            val msg = e.message ?: ""
            if (msg.contains("encrypted", true)) {
                throw JSchException("暂不支持加密的私钥，请提供未加密的 RSA 私钥")
            }
            throw JSchException("私钥格式不正确，请提供 PEM 或 OpenSSH 格式的 RSA 私钥")
        }
        try {
            val pubBlob = kp.publicKeyBlob
            val pub = parseRsaPublicBlob(pubBlob) ?: throw JSchException("仅支持 RSA 私钥")
            if (pub.bits < 2048 || pub.bits > 8192) {
                throw JSchException("RSA 密钥长度需在 2048 到 8192 位之间")
            }
            val out = ByteArrayOutputStream()
            kp.writePrivateKey(out)
            val privatePem = out.toString("UTF-8")
            val pubKey = "ssh-rsa " + Base64.encodeToString(pubBlob, Base64.NO_WRAP)
            return GeneratedKeyInfo(privatePem, pubKey, fingerprintOf(pubBlob), pub.bits)
        } catch (e: JSchException) {
            throw e
        } catch (e: Exception) {
            throw JSchException(e.message ?: "私钥格式不正确")
        } finally {
            try {
                kp.dispose()
            } catch (_: Throwable) {
            }
        }
    }

    private fun checkOpenSshCipher(text: String) {
        val begin = "-----BEGIN OPENSSH PRIVATE KEY-----"
        if (!text.contains(begin)) return
        val start = text.indexOf(begin) + begin.length
        val end = text.indexOf("-----END OPENSSH PRIVATE KEY-----")
        if (end <= start) return
        val b64 = text.substring(start, end).filter { !it.isWhitespace() }
        val raw = try {
            Base64.decode(b64, Base64.DEFAULT)
        } catch (_: Throwable) {
            return
        }
        val magic = "openssh-key-v1\u0000"
        if (raw.size < magic.length + 4) return
        if (String(raw, 0, magic.length, Charsets.ISO_8859_1) != magic) return
        var off = magic.length
        val len = ((raw[off].toInt() and 0xff) shl 24) or ((raw[off + 1].toInt() and 0xff) shl 16) or
            ((raw[off + 2].toInt() and 0xff) shl 8) or (raw[off + 3].toInt() and 0xff)
        off += 4
        if (len < 0 || off + len > raw.size) return
        val cipher = String(raw, off, len, Charsets.ISO_8859_1)
        if (cipher != "none") {
            throw JSchException("暂不支持加密的私钥，请提供未加密的 RSA 私钥")
        }
    }

    private data class RsaPub(val bits: Int)

    private fun parseRsaPublicBlob(blob: ByteArray): RsaPub? {
        var off = 0
        fun readU32(): Int? {
            if (off + 4 > blob.size) return null
            val v = ((blob[off].toInt() and 0xff) shl 24) or ((blob[off + 1].toInt() and 0xff) shl 16) or
                ((blob[off + 2].toInt() and 0xff) shl 8) or (blob[off + 3].toInt() and 0xff)
            off += 4
            return v
        }
        fun readString(): ByteArray? {
            val len = readU32() ?: return null
            if (len < 0 || off + len > blob.size) return null
            val b = blob.copyOfRange(off, off + len)
            off += len
            return b
        }
        val type = readString() ?: return null
        if (String(type, Charsets.US_ASCII) != "ssh-rsa") return null
        val e = readString() ?: return null
        val n = readString() ?: return null
        if (e.isEmpty() || n.isEmpty()) return null
        var i = 0
        while (i < n.size && n[i] == 0.toByte()) i++
        if (i >= n.size) return RsaPub(0)
        val bits = (n.size - i - 1) * 8 + (32 - Integer.numberOfLeadingZeros(n[i].toInt() and 0xff))
        return RsaPub(bits)
    }

    private fun fingerprintOf(blob: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(blob)
        return "SHA256:" + Base64.encodeToString(digest, Base64.NO_WRAP or Base64.NO_PADDING).trimEnd('=')
    }

    companion object {
        const val CONNECT_TIMEOUT_MS = 15_000
        const val PROBE_TIMEOUT_MS = 5_000
        const val HOLD_WINDOW_MS = 90_000L
    }
}
