package com.darkmatter.app.store

import com.darkmatter.app.model.Host
import com.darkmatter.app.model.IntranetService
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.model.effectiveRemoteHost
import com.jcraft.jsch.HostKey
import com.jcraft.jsch.HostKeyRepository
import com.jcraft.jsch.JSch
import com.jcraft.jsch.Session
import com.jcraft.jsch.UserInfo
import java.net.Inet4Address
import java.net.NetworkInterface
import java.security.MessageDigest
import java.util.Base64
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

/**
 * 内网模式「同步网页服务」的纯逻辑（不依赖 Android 运行时，可在 JVM 上直接验证）：
 * 展示名规则、/24 网段推导、SSH 端口集合、指纹匹配、目标规划与 upsert 计划。
 */
object IntranetSyncLogic {
    const val MSG_NO_TRUSTED_HOSTS = "没有已信任指纹的主机，请先连接一次主机确认指纹"
    const val MSG_NO_SUBNETS = "未找到可扫描的内网网段"
    const val MSG_NO_MATCH = "未发现与已保存主机指纹一致的内网设备"
    const val MSG_SCANNING_BANNER = "正在扫描内网网段，请稍候…"
    const val MSG_SYNC_FAILED = "同步失败，请重试"
    const val MSG_NO_RESULT = "还没有同步结果"

    /**
     * 同步结束后的首页横幅文案（与 macOS / Windows 逐字一致）：
     * 无匹配 / 有匹配无可访问服务 / 发现并新增或更新 / 均已在列表中。
     */
    fun syncBannerText(matched: Int, added: Int, updated: Int, discovered: Int): String {
        if (matched <= 0) return MSG_NO_MATCH
        val suffix = when {
            added > 0 && updated > 0 -> "（新增 $added · 更新 $updated）"
            added > 0 -> "（新增 $added）"
            updated > 0 -> "（更新 $updated）"
            else -> ""
        }
        if (suffix.isNotEmpty()) {
            val shown = if (discovered > 0) discovered else added + updated
            return "发现 $shown 个网页服务$suffix"
        }
        if (discovered > 0) return "发现 $discovered 个网页服务，均已在列表中"
        return "已匹配 $matched 台主机，未发现可访问的网页服务"
    }

    /**
     * 同步结果面板无匹配主机行时的空态文案（与 macOS / Windows / HarmonyOS 一致）：
     * 扫描中 → 「正在扫描内网网段，请稍候…」；失败 → 错误信息；未完成 → 「还没有同步结果」；
     * 已完成但无匹配 → 「未发现与已保存主机指纹一致的内网设备」。
     */
    fun syncResultEmptyText(state: IntranetSyncState): String = when {
        state.running -> MSG_SCANNING_BANNER
        state.error.isNotEmpty() -> state.error
        !state.finished -> MSG_NO_RESULT
        else -> MSG_NO_MATCH
    }

    /** 首页内网同步横幅：扫描中（可关闭=false）/ 失败 / 完成；与 macOS、Windows 同一套判定与文案。 */
    fun syncBannerFor(state: IntranetSyncState): String = when {
        state.running -> MSG_SCANNING_BANNER
        state.error.isNotEmpty() -> state.error
        !state.finished -> ""
        else -> syncBannerText(state.matched.size, state.added, state.updated, state.discovered)
    }

    /**
     * 同步结果面板摘要（与 macOS / Windows / HarmonyOS 逐字一致）：
     * 「发现 N 台匹配主机 · 新增 A 个网页服务 · 更新 U 个网页服务」。
     */
    fun syncSummary(matched: Int, added: Int, updated: Int): String =
        "发现 $matched 台匹配主机 · 新增 $added 个网页服务 · 更新 $updated 个网页服务"

    /**
     * 按主机汇总展示名：同一 sourceHostId 的全部内网服务，按 intranet 现有顺序，
     * 用 intranetDisplayName 解析并去重（等价 macOS servicesByHost / Windows IntranetNamesForHostLocked）。
     */
    fun intranetNamesForHost(
        hostId: String,
        services: List<IntranetService>,
        tunnels: List<Tunnel>
    ): List<String> {
        val out = ArrayList<String>()
        val seen = HashSet<String>()
        for (s in services) {
            if (s.sourceHostId != hostId) continue
            val n = intranetDisplayName(s, tunnels).trim()
            if (n.isEmpty()) continue
            if (seen.add(n)) out.add(n)
        }
        return out
    }

    /**
     * 匹配主机行副标题：「ip · 服务名1、服务名2」，无服务名时只显示 ip。
     * 行首已显示 ip，服务回退展示名「ip:port」时改写成「port 端口」，避免 ip 重复（与 macOS / Windows 同规则）。
     */
    fun matchSubtitle(ip: String, names: List<String>): String {
        val part = if (ip.isNotEmpty()) "$ip:" else ""
        val shown = names.mapNotNull { raw ->
            val n = raw.trim()
            if (n.isEmpty()) return@mapNotNull null
            if (part.isNotEmpty() && n.startsWith(part)) {
                val rest = n.substring(part.length)
                if (rest.isNotEmpty() && rest.all { it in '0'..'9' }) return@mapNotNull "$rest 端口"
            }
            n
        }
        if (ip.isEmpty()) return shown.joinToString("、")
        return if (shown.isEmpty()) ip else ip + " · " + shown.joinToString("、")
    }

    const val MAX_PORTS = 16
    const val MAX_SUBNETS = 8
    const val IPS_PER_SUBNET = 254

    data class MatchedHost(val hostId: String, val hostName: String, val ip: String)

    data class SyncTarget(
        val host: Host,
        val tunnel: Tunnel,
        val ip: String,
        val targetHost: String,
        val targetPort: Int
    )

    enum class UpsertKind { ADDED, UPDATED, UNCHANGED }

    // ------------------------------------------------------------ 展示名规则

    /** 内网服务展示名：name -> 来源隧道名 -> title -> host:port。 */
    fun intranetDisplayName(s: IntranetService, sourceTunnel: Tunnel?): String {
        val n = s.name.trim()
        if (n.isNotEmpty()) return n
        val tn = sourceTunnel?.name?.trim().orEmpty()
        if (tn.isNotEmpty()) return tn
        val title = s.title.trim()
        if (title.isNotEmpty()) return title
        return s.host + ":" + s.port
    }

    fun intranetDisplayName(s: IntranetService, tunnels: List<Tunnel>): String =
        intranetDisplayName(s, tunnels.firstOrNull { it.id == s.sourceTunnelId })

    /** 隧道展示名：name -> web.title -> fallback（现有默认显示）。 */
    fun tunnelDisplayName(t: Tunnel, fallback: String = ""): String {
        val n = t.name.trim()
        if (n.isNotEmpty()) return n
        val w = t.web?.title?.trim().orEmpty()
        if (w.isNotEmpty()) return w
        return fallback
    }

    // ------------------------------------------------------------ 搜索

    fun intranetMatchesQuery(s: IntranetService, sourceTunnel: Tunnel?, q: String): Boolean {
        val needle = q.trim().lowercase(Locale.US)
        if (needle.isEmpty()) return true
        val hay = listOf(
            s.name, s.title, s.host, s.port.toString(), s.scheme,
            sourceTunnel?.name ?: "", sourceTunnel?.web?.title ?: "",
            intranetDisplayName(s, sourceTunnel)
        )
        return hay.any { it.lowercase(Locale.US).contains(needle) }
    }

    fun tunnelMatchesQuery(t: Tunnel, host: Host?, q: String): Boolean {
        val needle = q.trim().lowercase(Locale.US)
        if (needle.isEmpty()) return true
        val hay = listOf(
            host?.name ?: "", host?.addr ?: "", host?.user ?: "",
            t.name, t.rp.toString(), t.lp.toString(), t.rhost, effectiveRemoteHost(t.rhost),
            t.web?.title ?: "", tunnelDisplayName(t)
        )
        return hay.any { it.lowercase(Locale.US).contains(needle) }
    }

    // ------------------------------------------------------------ 前置 / 网段 / 匹配

    /** 已保存主机中 hostKeyFingerprint（trim 后）非空的主机，保持主机顺序。 */
    fun trustedHosts(hosts: List<Host>): List<Host> = hosts.filter { it.hostKey.trim().isNotEmpty() }

    /**
     * SSH 端口集合：固定包含标准端口 22（外网主机经端口映射后，内网 SSH 往往在 22），
     * 再并入已信任主机的 port（去重、有效 1..65535），最多取 16 个。
     */
    fun sshPorts(hosts: List<Host>): List<Int> {
        val out = ArrayList<Int>(MAX_PORTS)
        out.add(22)
        for (h in trustedHosts(hosts)) {
            if (out.size >= MAX_PORTS) break
            val p = h.port
            if (p in 1..65535 && !out.contains(p)) out.add(p)
        }
        return out
    }

    fun parseIpv4(ip: String): IntArray? {
        val parts = ip.trim().split(".")
        if (parts.size != 4) return null
        val out = IntArray(4)
        for (i in 0 until 4) {
            val p = parts[i]
            if (p.isEmpty() || p.length > 3) return null
            if (p.length > 1 && p.startsWith("0")) return null
            val n = p.toIntOrNull() ?: return null
            if (n !in 0..255) return null
            out[i] = n
        }
        return out
    }

    fun ipToLong(ip: String): Long? {
        val o = parseIpv4(ip) ?: return null
        return (o[0].toLong() shl 24) or (o[1].toLong() shl 16) or (o[2].toLong() shl 8) or o[3].toLong()
    }

    /**
     * 本机网卡 IPv4 地址对应的 /24 前缀（a.b.c），排除 127/8、169.254/16、0/8、
     * 组播（224/4）与广播/保留（>=224）地址。不合法时返回 null。
     */
    fun subnetOf(ip: String): String? {
        val o = parseIpv4(ip) ?: return null
        if (o[0] == 0 || o[0] == 127) return null
        if (o[0] == 169 && o[1] == 254) return null
        if (o[0] >= 224) return null
        return o[0].toString() + "." + o[1] + "." + o[2]
    }

    /** 去重后按字符串排序，最多取 8 个 /24。 */
    fun subnetsFromIps(ips: List<String>): List<String> =
        ips.mapNotNull { subnetOf(it) }.distinct().sorted().take(MAX_SUBNETS)

    /** 某 /24 的扫描范围：a.b.c.1–254（包含本机 IP）。 */
    fun ipsInSubnet(prefix: String): List<String> = (1..IPS_PER_SUBNET).map { prefix + "." + it }

    /**
     * 按已保存主机顺序匹配：hostKeyFingerprint 等于任一发现的指纹即匹配；
     * 同一主机多 IP 取数值最小 IP。
     */
    fun matchHosts(hosts: List<Host>, discovered: Map<String, List<String>>): List<MatchedHost> {
        val out = ArrayList<MatchedHost>()
        for (h in hosts) {
            val fp = h.hostKey.trim()
            if (fp.isEmpty()) continue
            val ips = discovered[fp] ?: continue
            val best = ips.filter { ipToLong(it) != null }.minByOrNull { ipToLong(it) ?: 0L } ?: continue
            out.add(MatchedHost(h.id, h.name.trim().ifEmpty { h.addr }, best))
        }
        return out
    }

    /** rhost 为空 / 127.0.0.1 / localhost（忽略大小写）/ 等于 H.addr（忽略大小写）时用发现 IP，否则用 rhost。 */
    fun targetHostFor(t: Tunnel, host: Host, ip: String): String {
        val rh = t.rhost.trim()
        if (rh.isEmpty()) return ip
        if (rh.equals("127.0.0.1", ignoreCase = true)) return ip
        if (rh.equals("localhost", ignoreCase = true)) return ip
        if (rh.equals(host.addr.trim(), ignoreCase = true)) return ip
        return rh
    }

    /**
     * 按匹配主机顺序、每台主机的隧道顺序生成探测目标；
     * 本轮按 targetHost.lower + ':' + targetPort 去重，重复跳过。
     */
    fun buildTargets(
        matched: List<MatchedHost>,
        hosts: List<Host>,
        tunnels: List<Tunnel>
    ): List<SyncTarget> {
        val hostById = hosts.associateBy { it.id }
        val seen = HashSet<String>()
        val out = ArrayList<SyncTarget>()
        for (m in matched) {
            val h = hostById[m.hostId] ?: continue
            for (t in tunnels) {
                if (t.hostId != h.id) continue
                val targetHost = targetHostFor(t, h, m.ip)
                val targetPort = t.rp
                val key = targetHost.lowercase(Locale.US) + ":" + targetPort
                if (!seen.add(key)) continue
                out.add(SyncTarget(host = h, tunnel = t, ip = m.ip, targetHost = targetHost, targetPort = targetPort))
            }
        }
        return out
    }

    // ------------------------------------------------------------ upsert

    /**
     * 把一次成功的直连探测结果写入 intranet 列表；永不修改已有条目的 name。
     * 1) sourceTunnelId == T.id -> 原地更新；2) host（忽略大小写）+ port 相同 -> 采纳；
     * 3) 否则新增。只有字段变化才返回 UPDATED。
     */
    fun applyProbe(
        list: MutableList<IntranetService>,
        target: SyncTarget,
        scheme: String,
        probeTitle: String,
        newId: () -> String
    ): UpsertKind {
        val titleToUse = if (probeTitle.trim().isNotEmpty()) probeTitle else (target.tunnel.web?.title ?: "")
        val tunnelId = target.tunnel.id
        val hostId = target.host.id

        val bySource = list.indexOfFirst { it.sourceTunnelId == tunnelId && it.sourceTunnelId.isNotEmpty() }
        if (bySource >= 0) {
            val old = list[bySource]
            val next = old.copy(
                host = target.targetHost,
                port = target.targetPort,
                scheme = scheme,
                title = titleToUse,
                sourceHostId = hostId
            )
            if (next == old) return UpsertKind.UNCHANGED
            list[bySource] = next
            return UpsertKind.UPDATED
        }

        val byAddr = list.indexOfFirst {
            it.host.equals(target.targetHost, ignoreCase = true) && it.port == target.targetPort
        }
        if (byAddr >= 0) {
            val old = list[byAddr]
            val next = old.copy(
                sourceHostId = hostId,
                sourceTunnelId = tunnelId,
                scheme = scheme,
                title = titleToUse
            )
            if (next == old) return UpsertKind.UNCHANGED
            list[byAddr] = next
            return UpsertKind.UPDATED
        }

        list.add(
            IntranetService(
                id = newId(),
                host = target.targetHost,
                port = target.targetPort,
                scheme = scheme,
                title = titleToUse,
                name = "",
                sourceHostId = hostId,
                sourceTunnelId = tunnelId
            )
        )
        return UpsertKind.ADDED
    }

    /** 设备指纹：SHA256: + Base64(SHA256(raw host key blob)) 去掉 '=' 填充，与已保存 hostKeyFingerprint 一致。 */
    fun fingerprintOfHostKey(blob: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(blob)
        val b64 = Base64.getEncoder().withoutPadding().encodeToString(digest)
        return "SHA256:" + b64
    }
}

data class IntranetSyncState(
    val running: Boolean = false,
    val finished: Boolean = false,
    val error: String = "",
    val matched: List<IntranetSyncLogic.MatchedHost> = emptyList(),
    val added: Int = 0,
    val updated: Int = 0,
    val discovered: Int = 0
)

private class IntranetHandshakeAbort : RuntimeException("intranet host key probe finished") {
    override fun fillInStackTrace(): Throwable = this
}

/**
 * 内网同步的实际扫描与更新：本机网段枚举、JSch 只读握手取主机公钥、
 * 有界并发扫描、直连探测与会话结果应用。扫描不认证、不写 known_hosts、不信任任何主机。
 */
object IntranetSync {
    const val SCAN_CONCURRENCY = 48
    const val HANDSHAKE_TIMEOUT_MS = 1000

    data class ProbeOp(val target: IntranetSyncLogic.SyncTarget, val scheme: String, val title: String)

    data class Result(
        val error: String = "",
        val matched: List<IntranetSyncLogic.MatchedHost> = emptyList(),
        val ops: List<ProbeOp> = emptyList()
    )

    /** 本机所有 UP、非回环 IPv4 网卡所在 /24（排除规则见 IntranetSyncLogic.subnetOf）。 */
    fun discoverSubnets(): List<String> {
        val ips = ArrayList<String>()
        try {
            val ifaces = NetworkInterface.getNetworkInterfaces() ?: return emptyList()
            while (ifaces.hasMoreElements()) {
                val iface = ifaces.nextElement()
                try {
                    if (!iface.isUp || iface.isLoopback) continue
                    val addrs = iface.inetAddresses
                    while (addrs.hasMoreElements()) {
                        val a = addrs.nextElement()
                        if (a is Inet4Address) {
                            val host = a.hostAddress ?: continue
                            ips.add(host)
                        }
                    }
                } catch (_: Throwable) {
                }
            }
        } catch (_: Throwable) {
        }
        return IntranetSyncLogic.subnetsFromIps(ips)
    }

    /**
     * 只读 SSH 握手取主机公钥并计算指纹。不提供任何凭据、不完成认证；
     * HostKeyRepository.check() 捕获原始公钥 blob 后立即抛异常中止握手，
     * add/remove 均为 no-op，绝不写 known_hosts 或信任状态。
     */
    fun hostKeyFingerprint(host: String, port: Int, timeoutMs: Int = HANDSHAKE_TIMEOUT_MS): String? {
        var captured: ByteArray? = null
        var session: Session? = null
        try {
            val jsch = JSch()
            val s = jsch.getSession("darkmatter-probe", host, port)
            session = s
            s.setConfig("StrictHostKeyChecking", "no")
            s.setConfig("HashKnownHosts", "no")
            s.hostKeyRepository = object : HostKeyRepository {
                override fun check(host: String?, key: ByteArray?): Int {
                    if (key != null && captured == null) captured = key.copyOf()
                    throw IntranetHandshakeAbort()
                }

                override fun add(hostkey: HostKey?, ui: UserInfo?) {}
                override fun remove(host: String?, type: String?) {}
                override fun remove(host: String?, type: String?, key: ByteArray?) {}
                override fun getKnownHostsRepositoryID(): String? = null
                override fun getHostKey(): Array<HostKey> = emptyArray()
                override fun getHostKey(host: String?, type: String?): Array<HostKey> = emptyArray()
            }
            s.connect(timeoutMs)
        } catch (_: Throwable) {
        } finally {
            try {
                session?.disconnect()
            } catch (_: Throwable) {
            }
        }
        val blob = captured ?: return null
        return IntranetSyncLogic.fingerprintOfHostKey(blob)
    }

    /** 对每个 /24 的每个 IP × 每个 SSH 端口探测主机密钥指纹；只记录成功的。 */
    fun scan(subnets: List<String>, ports: List<Int>): Map<String, List<String>> {
        if (subnets.isEmpty() || ports.isEmpty()) return emptyMap()
        val targets = ArrayList<Pair<String, Int>>()
        for (prefix in subnets) {
            for (ip in IntranetSyncLogic.ipsInSubnet(prefix)) {
                for (port in ports) targets.add(ip to port)
            }
        }
        val results = HashMap<String, MutableSet<String>>()
        val latch = CountDownLatch(targets.size)
        val pool = Executors.newFixedThreadPool(SCAN_CONCURRENCY.coerceIn(1, 64)) { r ->
            Thread(r, "dm-intranet-scan").apply { isDaemon = true }
        }
        try {
            for ((ip, port) in targets) {
                pool.execute {
                    try {
                        val fp = hostKeyFingerprint(ip, port, HANDSHAKE_TIMEOUT_MS)
                        if (fp != null) {
                            synchronized(results) {
                                results.getOrPut(fp) { LinkedHashSet() }.add(ip)
                            }
                        }
                    } catch (_: Throwable) {
                    } finally {
                        latch.countDown()
                    }
                }
            }
            try {
                latch.await()
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        } finally {
            pool.shutdownNow()
        }
        return results.mapValues { it.value.toList() }
    }

    /** 阻塞执行整轮同步（在后台线程调用）：前置检查 -> 扫描 -> 匹配 -> 直连探测。 */
    fun run(hosts: List<Host>, tunnels: List<Tunnel>): Result {
        val trusted = IntranetSyncLogic.trustedHosts(hosts)
        if (trusted.isEmpty()) return Result(error = IntranetSyncLogic.MSG_NO_TRUSTED_HOSTS)
        val ports = IntranetSyncLogic.sshPorts(trusted)
        val subnets = discoverSubnets()
        if (subnets.isEmpty()) return Result(error = IntranetSyncLogic.MSG_NO_SUBNETS)
        val discovered = if (ports.isEmpty()) emptyMap() else scan(subnets, ports)
        val matched = IntranetSyncLogic.matchHosts(hosts, discovered)
        if (matched.isEmpty()) return Result(matched = emptyList())

        val targets = IntranetSyncLogic.buildTargets(matched, hosts, tunnels)
        val ops = ArrayList<ProbeOp>()
        for (target in targets) {
            val res = try {
                IntranetProbe.probe(target.targetHost, target.targetPort)
            } catch (_: Throwable) {
                IntranetProbe.Result.Fail(IntranetProbe.MSG_UNREACHABLE)
            }
            if (res is IntranetProbe.Result.Ok) {
                ops.add(ProbeOp(target, res.scheme, res.title))
            }
        }
        return Result(matched = matched, ops = ops)
    }

    /** 在主线程把探测成功的操作写入 AppStore.intranet（由调用方传入的列表），返回 (新增, 更新)。 */
    fun applyTo(
        ops: List<ProbeOp>,
        list: MutableList<IntranetService>,
        newId: () -> String
    ): Pair<Int, Int> {
        var added = 0
        var updated = 0
        for (op in ops) {
            when (IntranetSyncLogic.applyProbe(list, op.target, op.scheme, op.title, newId)) {
                IntranetSyncLogic.UpsertKind.ADDED -> added++
                IntranetSyncLogic.UpsertKind.UPDATED -> updated++
                IntranetSyncLogic.UpsertKind.UNCHANGED -> {}
            }
        }
        return added to updated
    }
}
