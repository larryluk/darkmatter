package com.darkmatter.app.ssh

import android.os.Handler
import android.os.Looper
import com.darkmatter.app.model.HB_DEFAULT
import com.darkmatter.app.model.Host
import com.darkmatter.app.model.HostKeyPrompt
import com.darkmatter.app.model.WebInfo
import com.darkmatter.app.model.backoffFor
import com.darkmatter.app.model.effectiveRemoteHost
import com.darkmatter.app.model.isWebPort
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.ActiveSession
import java.util.ArrayDeque
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

object TunnelEngine {
    private const val PROBE_FAILS_TO_DOWN = 3
    private const val HOLD_WINDOW_MS = 90_000L
    private const val PROBE_TIMEOUT_MS = 5_000

    private val manager = SshManager()
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newCachedThreadPool { r -> Thread(r, "dm-engine").apply { isDaemon = true } }
    private val probeExec = Executors.newCachedThreadPool { r -> Thread(r, "dm-probe").apply { isDaemon = true } }
    private val lock = Any()

    private val controls = HashMap<String, HostControl>()
    private val forwards = HashMap<String, ForwardHandle>()
    private val busy = HashSet<String>()

    private data class ProbeTask(
        val tunnelId: String, val hostId: String, val remotePort: Int,
        val remoteHost: String, val wantHttp: Boolean
    )

    private val probeQueues = HashMap<String, ArrayDeque<ProbeTask>>()
    private val probeTunnelsBusy = HashSet<String>()
    private val probeLoopingHosts = HashSet<String>()
    private val probeMisses = HashMap<String, Int>()
    private val waitStart = HashMap<String, Long>()
    /** 每主机控制会话建立时间（ms），用于活动会话视图的会话时长。 */
    private val controlStart = HashMap<String, Long>()
    /** 每主机最近一次有效活动时间（ms），用于空闲会话自动释放。 */
    private val lastActive = HashMap<String, Long>()
    /** 每条隧道最近一次记录的服务探测结论，避免每秒刷屏重复记录。 */
    private val lastProbeConclusion = HashMap<String, String>()

    private var shuttingDown = false
    private var ticker: Thread? = null
    private var tickCounter = 0L

    @Volatile var online: Boolean = true

    const val BUSY_MSG = "隧道正忙，请稍后再试"

    fun busyIds(): Set<String> = synchronized(lock) { busy.toSet() }

    /** 由通知栏“全部停止”调用：停止所有已连接 / 重连中 / 连接中的隧道。 */
    fun stopAllActive() {
        AppStore.tunnels.toList().forEach { t ->
            val busyNow = synchronized(lock) { busy.contains(t.id) }
            if (t.status != "off" || busyNow) {
                try { stopTunnel(t.id) } catch (_: Throwable) {}
            }
        }
        try { AppStore.save() } catch (_: Throwable) {}
        try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
    }

    fun startTunnelBlocking(id: String): Pair<Boolean, String?> {
        val latch = java.util.concurrent.CountDownLatch(1)
        var ok = false
        var msg: String? = null
        startTunnel(id) { o, m ->
            ok = o
            msg = m
            latch.countDown()
        }
        if (!latch.await(25, java.util.concurrent.TimeUnit.SECONDS)) {
            return false to "隧道启动超时，请重试"
        }
        return ok to msg
    }

    private fun post(block: () -> Unit) {
        main.post(block)
    }

    private fun touchActive(hostId: String) {
        if (hostId.isEmpty()) return
        synchronized(lock) { lastActive[hostId] = System.currentTimeMillis() }
    }

    private fun logEvent(tunnelId: String, text: String) {
        try { AppStore.addTunnelEvent(tunnelId, text) } catch (_: Throwable) {}
    }

    fun start() {
        if (ticker != null) return
        shuttingDown = false
        ticker = Thread({
            while (!shuttingDown) {
                try {
                    Thread.sleep(1000)
                } catch (_: InterruptedException) {
                    break
                }
                if (!shuttingDown) main.post { tick() }
            }
        }, "dm-ticker").apply { isDaemon = true; start() }
    }

    fun shutdown() {
        shuttingDown = true
        ticker?.interrupt()
        ticker = null
        val fs = synchronized(lock) {
            val list = forwards.values.toList()
            forwards.clear()
            list
        }
        fs.forEach { try { it.close() } catch (_: Throwable) {} }
        val cs = synchronized(lock) {
            val list = controls.values.toList()
            controls.clear()
            list
        }
        cs.forEach { try { it.closeSession() } catch (_: Throwable) {} }
        synchronized(lock) {
            controlStart.clear()
            lastActive.clear()
            lastProbeConclusion.clear()
        }
        try { AppStore.activeSessions.clear() } catch (_: Throwable) {}
        // 进程退出 / Activity 结束时把运行态复位成“未连接”，与冷启动时 load() 看到的状态一致，
        // 避免前台服务让进程存活期间重新进入界面时仍显示已连接。
        AppStore.tunnels.toList().forEach { t ->
            if (t.status != "off" || t.retryIn != 0 || t.retryPaused) {
                AppStore.updateTunnel(
                    t.copy(
                        status = "off", hb = 0, uptime = 0, retryIn = 0, retries = 0,
                        retryPaused = false, ms = 0, probe = "pending", web = null
                    ),
                    save = false
                )
            }
        }
        try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
    }

    private fun onMain(block: () -> Unit) = main.post(block)

    private fun controlFor(hostId: String): HostControl = synchronized(lock) {
        controls.getOrPut(hostId) { HostControl(hostId) }
    }

    // --------------------------------------------------------------- connect

    fun connectHost(hostId: String, onDone: (Throwable?) -> Unit) {
        val host = AppStore.hostOrPending(hostId)
        if (host == null) {
            onDone(IllegalStateException("主机不存在"))
            return
        }
        val keyPem = if (host.auth == "key") {
            val k = AppStore.key(host.keyId)
            if (k == null || k.privateKey.isEmpty()) {
                onDone(IllegalStateException("请选择登录密钥"))
                return
            }
            k.privateKey
        } else ""
        io.execute {
            val control = controlFor(hostId)
            try {
                synchronized(control) {
                    if (!control.isAlive()) {
                        manager.connectControl(control, host, keyPem)
                    }
                }
                val now = System.currentTimeMillis()
                synchronized(lock) {
                    if (!controlStart.containsKey(hostId)) controlStart[hostId] = now
                    lastActive[hostId] = now
                }
                post {
                    AppStore.commitPendingHost()
                    AppStore.setHostUp(hostId, true)
                    onDone(null)
                }
            } catch (e: Throwable) {
                val raw = e.message ?: "无法连接到主机，请检查地址、端口与网络"
                val unknown = raw.startsWith("HOSTKEY_UNKNOWN:")
                val mismatch = raw.startsWith("HOSTKEY_MISMATCH:")
                if (unknown || mismatch) {
                    post { onDone(IllegalStateException(raw)) }
                } else {
                    val msg = if (raw.startsWith("请选择登录密钥")) raw
                    else com.darkmatter.app.model.friendlyConnectionError(raw, host.auth)
                    post { onDone(IllegalStateException(msg)) }
                }
            }
        }
    }

    private fun ensureControl(hostId: String): HostControl {
        val control = controlFor(hostId)
        synchronized(control) {
            if (control.isAlive()) return control
            val host = AppStore.hostOrPending(hostId) ?: throw IllegalStateException("主机不存在")
            val keyPem = if (host.auth == "key") {
                val k = AppStore.key(host.keyId)
                if (k == null || k.privateKey.isEmpty()) throw IllegalStateException("请选择登录密钥")
                k.privateKey
            } else ""
            manager.connectControl(control, host, keyPem)
            val now = System.currentTimeMillis()
            synchronized(lock) {
                if (!controlStart.containsKey(hostId)) controlStart[hostId] = now
                lastActive[hostId] = now
            }
            post { AppStore.setHostUp(hostId, true) }
            return control
        }
    }

    private fun openForward(tunnelId: String): ForwardHandle {
        val t = AppStore.tunnel(tunnelId) ?: throw IllegalStateException("映射不存在")
        val host = AppStore.hostOrPending(t.hostId) ?: throw IllegalStateException("主机不存在")
        if (shuttingDown) throw IllegalStateException("应用正在关闭")
        val control = ensureControl(t.hostId)
        if (shuttingDown) throw IllegalStateException("应用正在关闭")
        if (!control.isAlive()) throw IllegalStateException("SSH 连接不可用")
        val existing = synchronized(lock) { forwards[tunnelId] }
        if (existing != null && existing.isAlive() && !existing.closed) return existing
        if (existing != null) {
            try { existing.close() } catch (_: Throwable) {}
            synchronized(lock) { forwards.remove(tunnelId) }
        }
        val fresh = AppStore.tunnel(tunnelId) ?: t
        val fh = manager.startForward(fresh, control)
        synchronized(lock) { forwards[tunnelId] = fh }
        return fh
    }

    private fun cleanupForward(tunnelId: String) {
        val fh = synchronized(lock) { forwards.remove(tunnelId) }
        if (fh != null) io.execute { try { fh.close() } catch (_: Throwable) {} }
    }

    private fun openHostKeyPrompt(hostId: String, raw: String, tunnelId: String) {
        val unknown = raw.startsWith("HOSTKEY_UNKNOWN:")
        val mismatch = raw.startsWith("HOSTKEY_MISMATCH:")
        if (!unknown && !mismatch) return
        val host = AppStore.hostOrPending(hostId) ?: return
        val rest = raw.substringAfter(':')
        val (old, fp) = if (mismatch) {
            val parts = rest.split("|")
            Pair(parts.getOrNull(0) ?: "", parts.getOrNull(1) ?: "")
        } else Pair("", rest)
        AppStore.hostKeyPrompt = HostKeyPrompt(
            hostId = hostId, hostName = host.name, fingerprint = fp,
            oldFingerprint = old, mismatch = mismatch, retryTunnelId = tunnelId
        )
        if (tunnelId.isNotEmpty()) logEvent(tunnelId, "等待确认主机指纹")
    }

    // --------------------------------------------------------------- start / stop / delete

    fun startTunnel(id: String, onResult: ((Boolean, String?) -> Unit)? = null) {
        val cur = AppStore.tunnel(id)
        if (cur == null) {
            onResult?.invoke(false, "映射不存在")
            return
        }
        if (cur.status == "up") {
            onResult?.invoke(true, null)
            return
        }
        synchronized(lock) {
            if (busy.contains(id)) {
                onResult?.invoke(false, "隧道正忙，请稍后再试")
                return
            }
            busy.add(id)
        }
        try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
        io.execute {
            try {
                openForward(id)
                val now = AppStore.tunnel(id) ?: throw IllegalStateException("映射不存在")
                val fh = synchronized(lock) { forwards[id] }
                if (fh == null || !fh.isAlive() || fh.closed) throw IllegalStateException("SSH 连接不可用")
                post {
                    val t = AppStore.tunnel(id)
                    if (t == null || shuttingDown) {
                        synchronized(lock) { busy.remove(id) }
                        onResult?.invoke(false, "映射不存在")
                        return@post
                    }
                    AppStore.updateTunnel(
                        t.copy(
                            status = "up", hb = 0, uptime = 0, retryIn = 0, retries = 0,
                            retryPaused = false, probe = "pending", web = null, ms = 0, lastUp = true
                        )
                    )
                    synchronized(lock) {
                        probeMisses.remove(id)
                        waitStart.remove(id)
                    }
                    busy.remove(id)
                    touchActive(t.hostId)
                    logEvent(id, "隧道已启动")
                    probeTunnel(id)
                    onResult?.invoke(true, null)
                }
            } catch (e: Throwable) {
                val raw = e.message ?: "无法启动隧道"
                post {
                    val t = AppStore.tunnel(id)
                    if (t != null) {
                        val host = AppStore.host(t.hostId)
                        val nextRetries = maxOf(1, t.retries)
                        val isHostKey = raw.startsWith("HOSTKEY_UNKNOWN:") || raw.startsWith("HOSTKEY_MISMATCH:")
                        val retryIn = if (t.retryEnabled && !isHostKey) backoffFor(nextRetries) else 0
                        AppStore.updateTunnel(
                            t.copy(
                                status = "down", hb = 0, retries = nextRetries, retryIn = retryIn,
                                retryPaused = isHostKey
                            )
                        )
                        synchronized(lock) {
                            if (!waitStart.containsKey(id)) waitStart[id] = System.currentTimeMillis()
                            if (!t.retryEnabled) waitStart.remove(id)
                        }
                        if (!t.retryEnabled) cleanupForward(id)
                        if (isHostKey) {
                            openHostKeyPrompt(t.hostId, raw, id)
                        } else if (raw.startsWith("本地端口已被占用") || raw.contains("Address already in use", true)) {
                            if (!t.retryEnabled) cleanupForward(id)
                        } else {
                            if (!t.retryEnabled) cleanupForward(id)
                        }
                        val msg = if (isHostKey) {
                            if (raw.startsWith("HOSTKEY_MISMATCH:")) "主机指纹已变更，请确认后重试" else "请确认主机指纹后继续"
                        } else {
                            com.darkmatter.app.model.friendlyConnectionError(raw, host?.auth ?: "password")
                        }
                        synchronized(lock) { busy.remove(id) }
                        logEvent(id, "启动失败：" + msg)
                        onResult?.invoke(false, msg)
                    } else {
                        synchronized(lock) { busy.remove(id) }
                        onResult?.invoke(false, "映射不存在")
                    }
                }
            }
        }
    }

    fun stopTunnel(id: String) {
        val t = AppStore.tunnel(id) ?: return
        synchronized(lock) {
            probeQueues.values.forEach { q -> q.removeAll { it.tunnelId == id } }
            probeTunnelsBusy.remove(id)
            probeMisses.remove(id)
            waitStart.remove(id)
        }
        AppStore.updateTunnel(
            t.copy(
                status = "off", hb = 0, uptime = 0, retryIn = 0, retries = 0, retryPaused = false, ms = 0,
                probe = "pending", web = null, lastUp = false
            )
        )
        AppStore.dropWebTab(id)
        val isBusy = synchronized(lock) { busy.contains(id) }
        if (!isBusy) cleanupForward(id)
        touchActive(t.hostId)
        logEvent(id, "隧道已停止")
        synchronized(lock) { lastProbeConclusion.remove(id) }
    }

    fun disconnectHost(hostId: String) {
        val c = synchronized(lock) { controls[hostId] }
        c?.closeSession()
        AppStore.hostTunnels(hostId).forEach { t ->
            if (t.status != "off") stopTunnel(t.id)
        }
        AppStore.setHostUp(hostId, false)
        synchronized(lock) {
            controls.remove(hostId)
            controlStart.remove(hostId)
            lastActive.remove(hostId)
        }
        refreshSessions()
        AppStore.toast("已断开会话")
    }

    fun deleteTunnel(id: String) {
        stopTunnel(id)
        cleanupForward(id)
        synchronized(lock) {
            lastProbeConclusion.remove(id)
            probeMisses.remove(id)
            waitStart.remove(id)
        }
        AppStore.removeTunnel(id)
    }

    fun deleteHost(hostId: String) {
        val ts = AppStore.hostTunnels(hostId)
        ts.forEach { t ->
            try { stopTunnel(t.id) } catch (_: Throwable) {}
            cleanupForward(t.id)
        }
        val c = synchronized(lock) { controls.remove(hostId) }
        c?.closeSession()
        synchronized(lock) { controlStart.remove(hostId); lastActive.remove(hostId) }
        AppStore.removeHost(hostId)
    }

    // --------------------------------------------------------------- reconnect

    fun toggleRetry(id: String, enabled: Boolean) {
        val t = AppStore.tunnel(id) ?: return
        if (t.status == "down") {
            if (enabled) {
                val retries = if (t.retries <= 0) 1 else t.retries
                AppStore.updateTunnel(t.copy(retryEnabled = true, retryPaused = false, retries = retries, retryIn = backoffFor(retries)))
            } else {
                AppStore.updateTunnel(t.copy(retryEnabled = false, retryPaused = false, retryIn = 0))
                cleanupForward(id)
            }
        } else {
            AppStore.updateTunnel(t.copy(retryEnabled = enabled))
        }
    }

    fun reconnectNow(id: String) {
        val t = AppStore.tunnel(id) ?: return
        if (t.status == "up") {
            AppStore.updateTunnel(t.copy(hb = 0))
            probeTunnel(id)
            AppStore.toast("正在发送心跳")
        } else if (t.status == "down") {
            AppStore.updateTunnel(t.copy(retryIn = 0, retryPaused = false))
            logEvent(id, "手动重试")
            touchActive(t.hostId)
            reconnect(id)
        }
    }

    private fun reconnect(id: String) {
        val cur = AppStore.tunnel(id) ?: return
        if (cur.status != "down") return
        synchronized(lock) {
            if (busy.contains(id)) return
            if (shuttingDown) return
            busy.add(id)
        }
        logEvent(id, "自动重连尝试（第 " + maxOf(1, cur.retries) + " 次）")
        touchActive(cur.hostId)
        io.execute {
            try {
                openForward(id)
                post {
                    val t = AppStore.tunnel(id)
                    if (t == null || shuttingDown) {
                        synchronized(lock) { busy.remove(id) }
                        cleanupForward(id)
                        return@post
                    }
                    AppStore.updateTunnel(
                        t.copy(
                            status = "up", hb = 0, uptime = 0, retryIn = 0, retries = 0,
                            retryPaused = false, reconnected = t.reconnected + 1, ms = 0, lastUp = true
                        )
                    )
                    synchronized(lock) {
                        probeMisses.remove(id)
                        waitStart.remove(id)
                        busy.remove(id)
                    }
                    AppStore.toast("已自动重连")
                    touchActive(t.hostId)
                    logEvent(id, "自动重连成功")
                    probeTunnel(id)
                }
            } catch (e: Throwable) {
                val raw = e.message ?: ""
                post {
                    val t = AppStore.tunnel(id)
                    if (t == null) {
                        synchronized(lock) { busy.remove(id) }
                        return@post
                    }
                    val isHostKey = raw.startsWith("HOSTKEY_UNKNOWN:") || raw.startsWith("HOSTKEY_MISMATCH:")
                    if (isHostKey) {
                        AppStore.updateTunnel(t.copy(retryIn = 0, retryPaused = true))
                        openHostKeyPrompt(t.hostId, raw, id)
                    } else {
                        val retries = t.retries + 1
                        val retryIn = if (t.retryEnabled) backoffFor(retries) else 0
                        AppStore.updateTunnel(t.copy(retries = retries, retryIn = retryIn, retryPaused = false))
                        if (!t.retryEnabled) cleanupForward(id)
                    }
                    if (!isHostKey) {
                        val reason = com.darkmatter.app.model.friendlyConnectionError(raw, AppStore.host(t.hostId)?.auth ?: "password")
                        logEvent(id, "自动重连失败：" + reason)
                    }
                    synchronized(lock) { busy.remove(id) }
                }
            }
        }
    }

    // --------------------------------------------------------------- probing

    private fun probeTunnel(id: String) {
        val t = AppStore.tunnel(id) ?: return
        if (t.status != "up") return
        val wantHttp = t.probe == "pending" || isWebPort(t.rp)
        val task = ProbeTask(id, t.hostId, t.rp, effectiveRemoteHost(t.rhost), wantHttp)
        var startLoop = false
        synchronized(lock) {
            if (probeTunnelsBusy.contains(id)) return
            probeTunnelsBusy.add(id)
            val q = probeQueues.getOrPut(task.hostId) { ArrayDeque() }
            q.addLast(task)
            if (!probeLoopingHosts.contains(task.hostId)) {
                probeLoopingHosts.add(task.hostId)
                startLoop = true
            }
        }
        if (startLoop) probeExec.execute { probeLoop(task.hostId) }
    }

    private fun probeLoop(hostId: String) {
        while (true) {
            val task: ProbeTask = synchronized(lock) {
                val q = probeQueues[hostId]
                val t = q?.firstOrNull()?.also { q.removeFirst() }
                if (t == null) {
                    probeLoopingHosts.remove(hostId)
                    return
                }
                t
            }
            val info = try {
                val t = AppStore.tunnel(task.tunnelId)
                if (t == null || t.status != "up") null
                else {
                    val control = ensureControl(task.hostId)
                    manager.probe(control, task.remotePort, task.remoteHost, task.wantHttp)
                }
            } catch (e: Throwable) {
                ProbeInfo(alive = false, error = e.message ?: "")
            }
            val finalInfo = info
            main.post {
                if (finalInfo != null) applyProbe(task, finalInfo)
                synchronized(lock) { probeTunnelsBusy.remove(task.tunnelId) }
            }
        }
    }

    private fun applyProbe(task: ProbeTask, p: ProbeInfo) {
        val t = AppStore.tunnel(task.tunnelId) ?: return
        if (t.status != "up") return
        if (!p.alive) {
            if (p.fatal) {
                synchronized(lock) { probeMisses.remove(task.tunnelId) }
                dropControl(task.hostId, "服务探测失败，SSH 控制会话已断开")
            } else {
                val misses = (synchronized(lock) { probeMisses[task.tunnelId] } ?: 0) + 1
                if (misses >= PROBE_FAILS_TO_DOWN) {
                    synchronized(lock) { probeMisses.remove(task.tunnelId) }
                    dropControl(task.hostId, "连续探测失败，SSH 控制会话已断开")
                } else {
                    synchronized(lock) { probeMisses[task.tunnelId] = misses }
                }
            }
            return
        }
        synchronized(lock) { probeMisses.remove(task.tunnelId) }
        var next = t
        if (p.latencyMs > 0) next = next.copy(ms = p.latencyMs)
        val wasPending = t.probe == "pending"
        var newProbe = t.probe
        if (!task.wantHttp || p.webConclusive) newProbe = "done"
        var toastMsg = ""
        if (task.wantHttp) {
            if (p.web && p.webConclusive) {
                val title = p.title.ifBlank { "网页服务" }
                val scheme = if (p.scheme.isNotBlank()) p.scheme else "http"
                val status = if (p.status > 0) p.status else 200
                next = next.copy(web = WebInfo(title, scheme, status))
                if (wasPending) toastMsg = "探测完成：网页服务"
            } else if (p.webConclusive) {
                next = next.copy(web = null)
                if (wasPending) toastMsg = "探测完成：非网页服务（TCP）"
            }
        }
        next = next.copy(probe = newProbe)
        AppStore.updateTunnel(next)
        if (newProbe == "done") {
            val conclusion = when {
                !task.wantHttp -> "服务探测：端口开放（TCP）"
                next.web != null -> "服务探测：网页服务（HTTP " + next.web!!.status + "）"
                else -> "服务探测：非网页服务（TCP）"
            }
            val prev = synchronized(lock) { lastProbeConclusion[task.tunnelId] }
            if (prev != conclusion) {
                synchronized(lock) { lastProbeConclusion[task.tunnelId] = conclusion }
                logEvent(task.tunnelId, conclusion)
            }
        }
        if (toastMsg.isNotEmpty()) AppStore.toast(toastMsg)
    }

    private fun dropControl(hostId: String, reason: String = "SSH 控制会话已断开") {
        val c = synchronized(lock) { controls.remove(hostId) }
        c?.closeSession()
        synchronized(lock) { controlStart.remove(hostId) }
        AppStore.setHostUp(hostId, false)
        AppStore.hostTunnels(hostId).forEach { t ->
            if (t.status == "up") markDown(t.id, reason)
        }
    }

    private fun markDown(id: String, reason: String = "SSH 控制会话已断开") {
        val t = AppStore.tunnel(id) ?: return
        if (t.status != "up") return
        logEvent(id, "连接断开：" + reason)
        synchronized(lock) { lastProbeConclusion.remove(id) }
        synchronized(lock) {
            probeMisses.remove(id)
            if (!waitStart.containsKey(id)) waitStart[id] = System.currentTimeMillis()
        }
        if (t.retryEnabled) {
            val retries = if (t.retries <= 0) 1 else t.retries
            AppStore.updateTunnel(t.copy(status = "down", hb = 0, retries = retries, retryIn = backoffFor(retries), retryPaused = false))
        } else {
            AppStore.updateTunnel(t.copy(status = "down", hb = 0, retryIn = 0, retryPaused = false))
            cleanupForward(id)
        }
    }

    // --------------------------------------------------------------- ticks / network

    private fun tick() {
        tickCounter++
        val hbSec = AppStore.settings.hbSeconds
        val now = System.currentTimeMillis()
        val snapshot = AppStore.tunnels.toList()
        var changed = false
        snapshot.forEach { t ->
            val cur = AppStore.tunnel(t.id) ?: return@forEach
            when (cur.status) {
                "up" -> {
                    var uptime = cur.uptime + 1
                    var hb = cur.hb + 1
                    var probe = false
                    if (hb >= hbSec) {
                        hb = 0
                        if (online) probe = true
                    }
                    if (uptime != cur.uptime || hb != cur.hb) {
                        AppStore.updateTunnel(cur.copy(uptime = uptime, hb = hb), save = false)
                        changed = true
                    }
                    if (probe) probeTunnel(cur.id)
                }
                "down" -> {
                    if (cur.retryEnabled && !cur.retryPaused && AppStore.hostKeyPrompt == null && online) {
                        if (cur.retryIn > 0) {
                            val next = cur.retryIn - 1
                            AppStore.updateTunnel(cur.copy(retryIn = next), save = false)
                            changed = true
                            if (next <= 0) {
                                synchronized(lock) { if (!busy.contains(cur.id)) Unit }
                                reconnect(cur.id)
                            }
                        }
                    }
                    val ws = synchronized(lock) { waitStart[cur.id] }
                    if (ws != null && now - ws > HOLD_WINDOW_MS) {
                        synchronized(lock) {
                            waitStart.remove(cur.id)
                            probeMisses.remove(cur.id)
                        }
                        val isBusy = synchronized(lock) { busy.contains(cur.id) }
                        if (!isBusy) cleanupForward(cur.id)
                    }
                }
                else -> {
                    synchronized(lock) {
                        if (waitStart.containsKey(cur.id) || probeMisses.containsKey(cur.id)) {
                            waitStart.remove(cur.id)
                            probeMisses.remove(cur.id)
                        }
                    }
                }
            }
        }
        if (changed) AppStore.save()
        try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
        maybeAutoReleaseIdle(now)
        refreshSessions()
    }


    /** 空闲会话自动释放：主机没有运行中的隧道、没有重试中的隧道、没有待确认指纹时，空闲超时后断开 SSH 控制会话。 */
    private fun maybeAutoReleaseIdle(now: Long) {
        val mins = AppStore.settings.idleMinutes
        if (mins <= 0) return
        val timeoutMs = mins.toLong() * 60_000L
        if (AppStore.hostKeyPrompt != null) return
        val aliveHostIds = synchronized(lock) {
            controls.entries.filter { it.value.isAlive() }.map { it.key }
        }
        if (aliveHostIds.isEmpty()) return
        for (hostId in aliveHostIds) {
            val host = AppStore.host(hostId) ?: continue
            val ts = AppStore.hostTunnels(hostId)
            if (ts.any { it.status == "up" }) continue
            if (ts.any { it.status == "down" && it.retryEnabled && !it.retryPaused }) continue
            val last = synchronized(lock) { lastActive[hostId] } ?: now
            if (now - last < timeoutMs) continue
            val c = synchronized(lock) { controls.remove(hostId) }
            c?.closeSession()
            synchronized(lock) {
                controlStart.remove(hostId)
                lastActive.remove(hostId)
            }
            AppStore.setHostUp(hostId, false)
            AppStore.toast("已自动释放空闲会话：" + host.name)
            ts.forEach { t -> AppStore.addTunnelEvent(t.id, "SSH 会话因空闲已自动释放") }
        }
    }

    /** 汇总当前存活的控制会话列表，供活动会话视图每秒刷新。 */
    private fun refreshSessions() {
        val now = System.currentTimeMillis()
        val list = ArrayList<ActiveSession>()
        val cs = synchronized(lock) { controls.entries.map { it.key to it.value } }
        for ((hostId, control) in cs) {
            if (!control.isAlive()) continue
            val host = AppStore.host(hostId) ?: continue
            val start = synchronized(lock) {
                controlStart.getOrPut(hostId) { now }
            }
            val running = AppStore.hostTunnels(hostId).count { it.status == "up" }
            var sent = 0L
            var recv = 0L
            var hasForward = false
            val fs = synchronized(lock) {
                forwards.values.filter { it.hostId == hostId && it.isAlive() && !it.closed }
            }
            for (fh in fs) {
                hasForward = true
                sent += fh.sent.get()
                recv += fh.recv.get()
            }
            list.add(
                ActiveSession(
                    hostId = hostId,
                    hostName = host.name,
                    endpoint = host.user + "@" + host.addr + ":" + host.port,
                    runningTunnels = running,
                    durationSec = ((now - start) / 1000L).coerceAtLeast(0L).toInt(),
                    sent = if (hasForward) sent else null,
                    recv = if (hasForward) recv else null
                )
            )
        }
        if (AppStore.activeSessions != list) {
            AppStore.activeSessions.clear()
            AppStore.activeSessions.addAll(list)
        }
    }

    fun onNetworkAvailable() {
        online = true
        val now = System.currentTimeMillis()
        AppStore.tunnels.toList().forEach { t ->
            val cur = AppStore.tunnel(t.id) ?: return@forEach
            if (cur.status == "up") {
                synchronized(lock) { probeMisses.remove(cur.id) }
                AppStore.updateTunnel(cur.copy(hb = 0), save = false)
                probeTunnel(cur.id)
            } else if (cur.status == "down" && cur.retryEnabled && !cur.retryPaused && AppStore.hostKeyPrompt == null) {
                val isBusy = synchronized(lock) { busy.contains(cur.id) }
                if (!isBusy) {
                    AppStore.updateTunnel(cur.copy(retryIn = 0), save = false)
                    reconnect(cur.id)
                }
            }
        }
        AppStore.save()
    }

    fun onNetworkLost() {
        online = false
        // JSch does not surface a dead socket on its own. Treat all hosts as lost now so the
        // UI shows the reconnect banner while keeping forwards/tabs bound; reconnect on network return.
        AppStore.hosts.map { it.id }.forEach { hostId ->
            val c = synchronized(lock) { controls[hostId] }
            if (c != null) dropControl(hostId, "网络已断开") else {
                AppStore.hostTunnels(hostId).forEach { t ->
                    if (t.status == "up") markDown(t.id, "网络已断开")
                }
            }
        }
        AppStore.save()
    }

    fun resumeFromBackground() {
        AppStore.tunnels.toList().forEach { t ->
            val cur = AppStore.tunnel(t.id) ?: return@forEach
            if (cur.status == "up") {
                synchronized(lock) { probeMisses.remove(cur.id) }
                AppStore.updateTunnel(cur.copy(hb = 0), save = false)
                probeTunnel(cur.id)
            } else if (cur.status == "down" && cur.retryEnabled && !cur.retryPaused && AppStore.hostKeyPrompt == null) {
                val isBusy = synchronized(lock) { busy.contains(cur.id) }
                if (!isBusy) {
                    AppStore.updateTunnel(cur.copy(retryIn = 0), save = false)
                    reconnect(cur.id)
                }
            }
        }
        AppStore.save()
    }

    fun retryAfterTrust(tunnelId: String) {
        if (tunnelId.isEmpty()) return
        val t = AppStore.tunnel(tunnelId) ?: return
        AppStore.hostKeyPrompt = null
        if (t.status == "down") {
            AppStore.updateTunnel(t.copy(retryIn = 0, retryPaused = false))
            reconnect(tunnelId)
        } else {
            startTunnel(tunnelId)
        }
    }

    fun isOnline(): Boolean = online
}
