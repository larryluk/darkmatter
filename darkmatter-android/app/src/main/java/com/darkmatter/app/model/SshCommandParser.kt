package com.darkmatter.app.model

import java.util.Locale

/** 从 `ssh -L ...` 命令解析出的本地端口转发参数。 */
data class ParsedSshL(
    val bind: String,
    val lport: Int,
    val rhost: String,
    val rport: Int,
    val targetUser: String,
    val targetHost: String,
    val targetPort: Int?,
    val destDisplay: String,
    val lan: Boolean
)

data class SshParseResult(
    val value: ParsedSshL? = null,
    val error: String = "",
    val notes: List<String> = emptyList()
)

private const val SSH_USAGE = "请输入 ssh 命令，例如：ssh -L 3306:127.0.0.1:3306 user@host"
private val NO_ARG_FLAGS = setOf("-N", "-f", "-C", "-q", "-v", "-T", "-4", "-6")

/** 纯函数解析器：解析粘贴的 `ssh -L` 命令，返回映射参数或中文错误。 */
fun parseSshCommand(raw: String): SshParseResult {
    val tokens = raw.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
    if (tokens.isEmpty()) return SshParseResult(error = SSH_USAGE)
    val first = tokens[0]
    if (first != "ssh" && !first.endsWith("/ssh")) return SshParseResult(error = SSH_USAGE)

    val lValues = ArrayList<String>()
    var destToken = ""
    var i = 1
    while (i < tokens.size) {
        val tk = tokens[i]
        when {
            tk == "-L" -> {
                if (i + 1 >= tokens.size) return SshParseResult(error = "-L 参数缺少端口映射")
                lValues.add(tokens[i + 1])
                i += 2
                continue
            }
            tk.startsWith("-L") && tk.length > 2 -> {
                lValues.add(tk.substring(2))
            }
            tk == "-R" || tk.startsWith("-R") || tk == "-D" || tk.startsWith("-D") -> {
                return SshParseResult(error = "仅支持本地转发 -L")
            }
            tk == "-p" || tk == "-i" || tk == "-l" || tk == "-o" -> {
                if (i + 1 >= tokens.size) return SshParseResult(error = "$tk 缺少参数")
                i += 2
                continue
            }
            NO_ARG_FLAGS.contains(tk) -> {
            }
            tk.startsWith("-") -> {
                // 未知开关：忽略
            }
            else -> {
                if (destToken.isEmpty()) destToken = tk
            }
        }
        i++
    }

    if (lValues.isEmpty()) return SshParseResult(error = "命令中没有 -L 本地转发参数")
    val notes = ArrayList<String>()
    if (lValues.size > 1) notes.add("检测到多个 -L，已使用第一条")

    val rawL = lValues[0].trim()
    var bind = ""
    var lportStr = ""
    var rhost = ""
    var rportStr = ""
    if (rawL.startsWith(":::")) {
        // IPv6 通配绑定：:::lport:rhost:rport
        bind = "::"
        val rest = rawL.substring(3).split(":")
        if (rest.size != 3) return SshParseResult(error = "映射格式无效，应为 [绑定地址:]本地端口:远程主机:远程端口")
        lportStr = rest[0]; rhost = rest[1]; rportStr = rest[2]
    } else {
        val segs = rawL.split(":")
        when (segs.size) {
            4 -> { bind = segs[0]; lportStr = segs[1]; rhost = segs[2]; rportStr = segs[3] }
            3 -> { lportStr = segs[0]; rhost = segs[1]; rportStr = segs[2] }
            else -> return SshParseResult(error = "映射格式无效，应为 [绑定地址:]本地端口:远程主机:远程端口")
        }
    }
    val lport = lportStr.trim().toIntOrNull()
    if (lport == null || lport !in 1..65535) return SshParseResult(error = "本地端口需在 1 到 65535 之间")
    val rport = rportStr.trim().toIntOrNull()
    if (rport == null || rport !in 1..65535) return SshParseResult(error = "远程端口需在 1 到 65535 之间")
    val remote = rhost.trim()
    if (remote.isEmpty()) return SshParseResult(error = "远程主机不能为空")

    var targetUser = ""
    var targetHost = ""
    var targetPort: Int? = null
    var destDisplay = ""
    if (destToken.isNotEmpty()) {
        var rest = destToken
        val at = rest.lastIndexOf('@')
        if (at > 0) {
            targetUser = rest.substring(0, at)
            rest = rest.substring(at + 1)
        }
        if (rest.startsWith("[")) {
            val close = rest.indexOf(']')
            if (close < 0) return SshParseResult(error = "目标主机格式无效")
            targetHost = rest.substring(1, close)
            val tail = rest.substring(close + 1)
            if (tail.startsWith(":")) {
                val p = tail.substring(1).toIntOrNull()
                if (p == null || p !in 1..65535) return SshParseResult(error = "端口需为 1 到 65535 的整数")
                targetPort = p
            }
        } else {
            val colon = rest.lastIndexOf(':')
            if (colon > 0) {
                targetHost = rest.substring(0, colon)
                val p = rest.substring(colon + 1).toIntOrNull()
                if (p == null || p !in 1..65535) return SshParseResult(error = "端口需为 1 到 65535 的整数")
                targetPort = p
            } else {
                targetHost = rest
            }
        }
        if (targetHost.isEmpty()) return SshParseResult(error = "目标主机格式无效")
        destDisplay = (if (targetUser.isNotEmpty()) targetUser + "@" else "") + targetHost + (targetPort?.let { ":$it" } ?: "")
    }

    val wildcard = bind == "0.0.0.0" || bind == "::" || bind == "*"
    return SshParseResult(
        value = ParsedSshL(
            bind = bind,
            lport = lport,
            rhost = remote,
            rport = rport,
            targetUser = targetUser,
            targetHost = targetHost,
            targetPort = targetPort,
            destDisplay = destDisplay,
            lan = wildcard
        ),
        notes = notes
    )
}

/** 用于演示/校验的格式化（保留工具方法，避免 Locale 警告）。 */
fun ParsedSshL.describe(): String = String.format(
    Locale.US, "%s%s:%d → 远程 %s:%d", if (lan) "0.0.0.0" else "127.0.0.1", "", lport, rhost, rport
)
