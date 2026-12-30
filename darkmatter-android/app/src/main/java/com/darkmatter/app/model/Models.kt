package com.darkmatter.app.model

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

const val HB_DEFAULT = 10
val HB_OPTIONS = listOf(10, 30, 60)
val WEB_PORTS = setOf(80, 443, 3000, 5000, 8000, 8080, 8443, 8888, 9000, 9090)

data class Host(
    val id: String,
    val name: String,
    val addr: String,
    val port: Int,
    val user: String,
    val auth: String = "password",
    val password: String = "",
    val keyId: String = "",
    val up: Boolean = false,
    val hostKey: String = ""
)

data class WebInfo(val title: String, val scheme: String, val status: Int)

data class Tunnel(
    val id: String,
    val hostId: String,
    val rp: Int,
    val lp: Int,
    val rhost: String = "",
    val lan: Boolean = false,
    val status: String = "off",
    val probe: String = "pending",
    val web: WebInfo? = null,
    val ms: Int = 0,
    val hb: Int = 0,
    val uptime: Int = 0,
    val retryEnabled: Boolean = true,
    val retryPaused: Boolean = false,
    val retryIn: Int = 0,
    val retries: Int = 0,
    val reconnected: Int = 0,
    val lastUp: Boolean = false,
    /** 隧道名（选填，默认空串）。 */
    val name: String = ""
)

/** 内网模式条目：直接访问内网 HTTP(S) 网页服务，不建立 SSH 连接。 */
data class IntranetService(
    val id: String,
    val host: String,
    val port: Int,
    val scheme: String = "http",
    val title: String = "",
    /** 用户填写的服务名（只保存用户输入，绝不写入网页标题）。 */
    val name: String = "",
    /** 同步来源的已保存主机 id。 */
    val sourceHostId: String = "",
    /** 同步来源的隧道 id。 */
    val sourceTunnelId: String = ""
)

const val INTRANET_HOST_ID = "__intranet__"
const val INTRANET_TAB_PREFIX = "intranet:"

fun intranetTabId(id: String): String = INTRANET_TAB_PREFIX + id
fun isIntranetTabId(tabId: String): Boolean = tabId.startsWith(INTRANET_TAB_PREFIX)
fun intranetIdOfTab(tabId: String): String = tabId.removePrefix(INTRANET_TAB_PREFIX)

data class KeyInfo(
    val id: String,
    val name: String,
    val bits: Int,
    val origin: String,
    val date: String,
    val fingerprint: String,
    val publicKey: String,
    val privateKey: String = ""
)

data class Settings(
    val themeMode: String = "system",
    val hbSeconds: Int = HB_DEFAULT,
    val defaultLan: Boolean = false,
    val autoReconnect: Boolean = true,
    val keepAlive: Boolean = true,
    val keepAwake: Boolean = false,
    /** 0 = 一直不释放；1..1440 = 空闲多少分钟后自动断开无隧道主机的 SSH 控制会话 */
    val idleMinutes: Int = 0,
    /** 启用内网模式：在侧边栏显示固定主机「内网」，直接访问内网网页服务。 */
    val intranetEnabled: Boolean = false
)

/** 每条隧道的内存事件（不持久化，重启清空，删除隧道清理），最多保留 50 条。 */
data class TunnelEvent(val time: String, val text: String)

data class HostKeyPrompt(
    val hostId: String,
    val hostName: String,
    val fingerprint: String,
    val oldFingerprint: String = "",
    val mismatch: Boolean = false,
    val retryTunnelId: String = ""
)

data class WebNavRequest(val seq: Int, val dir: String)

fun effectiveRemoteHost(rhost: String): String {
    val t = rhost.trim()
    return if (t.isEmpty()) "127.0.0.1" else t
}

fun today(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

fun backoffFor(retries: Int): Int = when {
    retries <= 1 -> 2
    retries == 2 -> 4
    else -> 8
}

fun isWebPort(port: Int): Boolean = WEB_PORTS.contains(port)

/** 归一化空闲释放分钟数：仅 1..1440 有效，其余一律视为 0（一直不释放）。 */
fun normalizeIdleMinutes(v: Int): Int = if (v in 1..1440) v else 0

/** 字节数格式化，用于活动会话流量展示。 */
fun fmtBytes(bytes: Long): String {
    if (bytes < 0) return "0 B"
    if (bytes < 1024) return "$bytes B"
    val kb = bytes / 1024.0
    if (kb < 1024.0) return String.format(Locale.US, "%.1f KB", kb)
    val mb = kb / 1024.0
    if (mb < 1024.0) return String.format(Locale.US, "%.1f MB", mb)
    return String.format(Locale.US, "%.2f GB", mb / 1024.0)
}

fun fmtDuration(totalSeconds: Int): String {
    val s = totalSeconds.coerceAtLeast(0)
    if (s < 60) return "${s / 60} 分 ${s % 60} 秒"
    val m = s / 60
    return if (m < 60) "${m} 分 ${s % 60} 秒" else "${m / 60} 小时 ${m % 60} 分"
}

fun isValidRemoteHost(input: String): Boolean {
    if (input.isEmpty()) return true
    if (input.length > 253) return false
    val parts = input.split(".")
    if (parts.all { it.isNotEmpty() && it.all { c -> c.isDigit() } }) {
        if (parts.size != 4) return false
        return parts.all { p ->
            if (p.length > 3 || (p.length > 1 && p.startsWith("0"))) return false
            val n = p.toIntOrNull() ?: return false
            n in 0..255
        }
    }
    if (!input.all { it.isLetterOrDigit() || it == '-' || it == '.' || it == '_' }) return false
    return parts.all { p ->
        p.isNotEmpty() && p.length <= 63 && !p.startsWith("-") && !p.endsWith("-")
    }
}

fun friendlyConnectionError(raw: String?, auth: String): String {
    val msg = raw ?: ""
    return when {
        msg.startsWith("HOSTKEY_UNKNOWN:") || msg.startsWith("HOSTKEY_MISMATCH:") -> msg
        msg.contains("Password authentication failed", true) ||
            msg.contains("Auth fail", true) || msg.contains("USERAUTH fail", true) ||
            msg.contains("Auth cancel", true) -> {
            if (auth == "key") "密钥认证失败，请确认公钥已加入远程主机的 authorized_keys"
            else "密码认证失败，请检查用户名和密码"
        }
        msg.contains("Key authentication failed", true) ||
            msg.contains("invalid privatekey", true) ||
            msg.contains("key is invalid", true) -> "密钥认证失败，请确认公钥已加入远程主机的 authorized_keys"
        msg.contains("UnknownHost", true) || msg.contains("DNS resolve failed", true) ||
            msg.contains("Name or service not known", true) || msg.contains("nodename nor servname", true) ->
            "无法解析主机地址，请检查服务器地址"
        msg.contains("timeout", true) || msg.contains("timed out", true) || msg.contains("超时") ->
            "连接超时，请检查网络后重试"
        msg.contains("本地端口已被占用", true) || msg.contains("Address already in use", true) ||
            msg.contains("BindException", true) -> "本地端口已被占用，请更换本地端口"
        msg.contains("handshake", true) || msg.contains("Invalid key exchange", true) ->
            "SSH 握手失败，无法建立安全连接"
        msg.contains("Connection refused", true) || msg.contains("ConnectException", true) ||
            msg.contains("No route to host", true) || msg.contains("Network is unreachable", true) ||
            msg.contains("Cannot connect", true) || msg.contains("SocketException", true) ->
            "无法连接到主机，请检查地址、端口与网络"
        msg.isBlank() -> "无法连接到主机，请检查地址、端口与网络"
        else -> msg.take(160)
    }
}

fun formatFingerprint(fp: String): String {
    val s = fp.trim()
    if (s.isEmpty()) return ""
    return if (s.startsWith("SHA256:")) s else "SHA256:" + s
}

fun webLoadError(code: Int, description: String?): String {
    val d = description ?: ""
    return when {
        d.contains("ERR_CONNECTION_REFUSED", true) -> "无法连接本地端口（连接被拒绝）"
        d.contains("ERR_CONNECTION_RESET", true) -> "连接被重置"
        d.contains("ERR_CONNECTION_TIMED_OUT", true) || d.contains("ERR_TIMED_OUT", true) -> "连接超时"
        d.contains("ERR_NAME_NOT_RESOLVED", true) -> "无法解析地址"
        d.contains("ERR_INTERNET_DISCONNECTED", true) -> "网络已断开"
        d.isNotBlank() -> d
        else -> "无法加载页面"
    }
}
