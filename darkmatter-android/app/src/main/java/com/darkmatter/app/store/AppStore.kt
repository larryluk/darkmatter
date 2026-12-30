package com.darkmatter.app.store

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.darkmatter.app.model.Host
import com.darkmatter.app.model.HostKeyPrompt
import com.darkmatter.app.model.INTRANET_HOST_ID
import com.darkmatter.app.model.IntranetService
import com.darkmatter.app.model.KeyInfo
import com.darkmatter.app.model.Settings
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.model.WebInfo
import com.darkmatter.app.model.TunnelEvent
import com.darkmatter.app.model.intranetIdOfTab
import com.darkmatter.app.model.intranetTabId
import com.darkmatter.app.model.isIntranetTabId
import com.darkmatter.app.model.normalizeIdleMinutes
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class WebTabMeta(
    val title: String = "",
    val url: String = "",
    val loading: Boolean = false,
    val progress: Int = 0,
    val everLoaded: Boolean = false,
    val error: String = "",
    val detail: String = "",
    val canBack: Boolean = false,
    val canFwd: Boolean = false
)

/** 活动会话视图的一行数据：每台主机一条存活控制会话。 */
data class ActiveSession(
    val hostId: String,
    val hostName: String,
    val endpoint: String,
    val runningTunnels: Int,
    val durationSec: Int,
    val sent: Long?,
    val recv: Long?
)

object AppStore {
    const val APP_VERSION = "1.2.2"
    const val SCREEN_MAIN = "main"
    const val SCREEN_ADD_HOST = "addHost"
    const val SCREEN_ADD_INTRANET = "addIntranet"
    const val SCREEN_RULES = "rules"
    const val SCREEN_DETAIL = "detail"
    const val SCREEN_KEYS = "keys"
    const val SCREEN_PUBKEY = "pubkey"
    const val SCREEN_SETTINGS = "settings"
    const val SCREEN_SESSIONS = "sessions"

    lateinit var context: Context
    private lateinit var cred: CredentialStore
    private lateinit var stateFile: File
    private var idSeq = 0L

    val hosts = mutableStateListOf<Host>()
    val tunnels = mutableStateListOf<Tunnel>()
    /** 内网模式条目（独立于隧道：不建 SSH、不转发、不参与心跳/重连/会话）。 */
    val intranet = mutableStateListOf<IntranetService>()
    val keys = mutableStateListOf<KeyInfo>()
    /** 每条隧道的内存事件日志（不持久化，最多 50 条，按时间升序保存，UI 倒序展示）。 */
    val tunnelEvents = mutableStateMapOf<String, List<TunnelEvent>>()
    /** 由 TunnelEngine 每秒 tick 刷新：当前存活的控制会话列表。 */
    val activeSessions = mutableStateListOf<ActiveSession>()
    var settings by mutableStateOf(Settings())
        private set

    var wide by mutableStateOf(false)
    var gridCols by mutableStateOf(1)
    var windowWidth by mutableStateOf(1280)
    var windowHeight by mutableStateOf(720)

    var screen by mutableStateOf(SCREEN_MAIN)
    val navStack = mutableStateListOf<String>(SCREEN_MAIN)
    var drawerOpen by mutableStateOf(false)
    var sheet by mutableStateOf("")
    var currentHostId by mutableStateOf("")
    var currentTunnelId by mutableStateOf("")
    var currentIntranetId by mutableStateOf("")
    var currentKeyId by mutableStateOf("")
    var editingHostId by mutableStateOf("")
    var formKeyId by mutableStateOf("")
    var pendingHost by mutableStateOf<Host?>(null)
    var restoreDismissed by mutableStateOf(false)
    var hostKeyPrompt by mutableStateOf<HostKeyPrompt?>(null)
    var connectRetrySeq by mutableStateOf(0)
    var connectCancelledSeq by mutableStateOf(0)

    var webTabs = mutableStateListOf<String>()
    var webActiveTab by mutableStateOf("")
    var webOpen by mutableStateOf(false)
    var webMounted by mutableStateOf(false)
    var webCanBack by mutableStateOf(false)
    var webCanFwd by mutableStateOf(false)
    val webMeta = mutableStateMapOf<String, WebTabMeta>()
    var webNavSeq by mutableStateOf(0)
    var webNavDir by mutableStateOf("")

    var toastMsg by mutableStateOf("")
    var toastSeq by mutableStateOf(0)
    var online by mutableStateOf(true)

    /** 内网「同步网页服务」的运行状态（running / result / error），供 Compose 观察。 */
    var intranetSync by mutableStateOf(IntranetSyncState())
        private set
    /** 同步完成后的首页横幅文本（发现了N个内网服务 / 错误提示）；点击“好的”清除。 */
    var intranetSyncBanner by mutableStateOf("")
        private set

    // ------------------------------------------- 筛选（侧边栏主机点击 / 搜索区 chips 同一状态）
    /** 已选主机 id 集合（多选），可包含伪主机 id __intranet__（内网模式开启时有效）。 */
    var selectedHostIds by mutableStateOf<Set<String>>(emptySet())
    /** 已选隧道 id 集合（搜索区选择）。 */
    var selectedTunnelIds by mutableStateOf<Set<String>>(emptySet())

    // ------------------------------------------------------------ in-app update

    /** 已下载并校验通过、等待安装的更新（红点 / 设置页更新区共用）。 */
    var updateReady by mutableStateOf(false)
        private set
    var updateVersion by mutableStateOf("")
        private set
    var updateNotes by mutableStateOf("")
        private set
    var updateChecking by mutableStateOf(false)
        private set
    var updateDownloading by mutableStateOf(false)
        private set
    var updateError by mutableStateOf("")
        private set

    /** 由 UpdateManager 在主线程调用；只写入传入（非 null）的字段。 */
    internal fun applyUpdateState(
        ready: Boolean? = null,
        version: String? = null,
        notes: String? = null,
        checking: Boolean? = null,
        downloading: Boolean? = null,
        error: String? = null
    ) {
        if (ready != null) updateReady = ready
        if (version != null) updateVersion = version
        if (notes != null) updateNotes = notes
        if (checking != null) updateChecking = checking
        if (downloading != null) updateDownloading = downloading
        if (error != null) updateError = error
    }

    @Synchronized
    fun init(ctx: Context) {
        if (::context.isInitialized) return
        context = ctx.applicationContext
        cred = CredentialStore(context)
        stateFile = File(context.filesDir, "wormhole_state.json")
        load()
    }

    fun contextOrNull(): Context? = if (::context.isInitialized) context else null

    fun toast(msg: String) {
        if (msg.isBlank()) return
        toastMsg = msg
        toastSeq++
    }

    // ------------------------------------------------------------ update actions

    /** 启动时调用：恢复已持久化的 ready，并在当天未检查过时后台静默检查。 */
    fun startUpdateCheck() {
        if (!::context.isInitialized) return
        try { UpdateManager.onAppStart(context) } catch (_: Throwable) {}
    }

    /** 手动「检查更新」（不受每日一次限制）。 */
    fun checkUpdate() {
        if (!::context.isInitialized) return
        try { UpdateManager.check(context, manual = true) } catch (_: Throwable) {}
    }

    /** 点击「立即更新」：走 PackageInstaller 安装已下载的 APK。 */
    fun installUpdate(ctx: Context) {
        try { UpdateManager.install(ctx) } catch (_: Throwable) {}
    }

    /** onResume 调用：若已安装版本 >= 已下载版本（安装完成返回），清理 ready。 */
    fun reconcileUpdate() {
        if (!::context.isInitialized) return
        try { UpdateManager.reconcileInstalled(context) } catch (_: Throwable) {}
    }

    // ------------------------------------------------------------ tunnel events

    fun addTunnelEvent(tunnelId: String, text: String) {
        if (tunnelId.isEmpty() || text.isEmpty()) return
        val time = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
        val cur = tunnelEvents[tunnelId].orEmpty()
        tunnelEvents[tunnelId] = (cur + TunnelEvent(time, text)).takeLast(50)
    }

    fun tunnelEventsFor(tunnelId: String): List<TunnelEvent> = tunnelEvents[tunnelId].orEmpty()

    fun clearTunnelEvents(tunnelId: String) { tunnelEvents.remove(tunnelId) }

    fun updateWindow(wDp: Int, hDp: Int) {
        windowWidth = wDp
        windowHeight = hDp
        wide = wDp >= 840 || (wDp >= 720 && wDp > hDp * 1.25f)
        gridCols = when {
            wDp >= 900 -> 3
            wDp >= 600 -> 2
            else -> 1
        }
    }

    // ------------------------------------------------------------ lookup

    fun host(id: String): Host? = hosts.firstOrNull { it.id == id }
    fun tunnel(id: String): Tunnel? = tunnels.firstOrNull { it.id == id }
    fun intranet(id: String): IntranetService? = intranet.firstOrNull { it.id == id }
    fun key(id: String): KeyInfo? = keys.firstOrNull { it.id == id }
    fun hostTunnels(hostId: String): List<Tunnel> = tunnels.filter { it.hostId == hostId }
    fun hostOrPending(id: String): Host? = host(id) ?: pendingHost?.takeIf { it.id == id }
    fun currentHost(): Host? = hostOrPending(currentHostId)
    fun lastUpTunnels(): List<Tunnel> = tunnels.filter { it.lastUp && it.status != "up" }
    fun connectedWebTunnels(): List<Tunnel> = tunnels.filter { it.status == "up" && it.web != null }
    /** 内网模式下生效的内网条目；关闭内网模式时返回空（数据仍保留）。 */
    fun enabledIntranet(): List<IntranetService> = if (settings.intranetEnabled) intranet else emptyList()
    fun isIntranetTab(id: String): Boolean = isIntranetTabId(id)
    fun connectedHosts(): Int = hosts.count { it.up }

    // ------------------------------------------------------------ mutations

    private fun nextId(prefix: String): String {
        idSeq++
        return prefix + System.currentTimeMillis().toString(36) + idSeq.toString(36)
    }

    private fun replaceHost(updated: Host) {
        val i = hosts.indexOfFirst { it.id == updated.id }
        if (i >= 0) hosts[i] = updated
        cred.put("host_" + updated.id, updated.password)
    }

    fun makeDraftHost(
        name: String, addr: String, port: Int, user: String,
        auth: String, password: String, keyId: String
    ): Host = Host(
        id = nextId("h"), name = name, addr = addr, port = port, user = user,
        auth = auth, password = if (auth == "password") password else "",
        keyId = if (auth == "key") keyId else "", up = false, hostKey = ""
    )

    fun requestConnectRetry() { connectRetrySeq++ }
    fun requestConnectCancel() { connectCancelledSeq++ }

    fun addHost(
        name: String, addr: String, port: Int, user: String,
        auth: String, password: String, keyId: String
    ): Host {
        val h = Host(
            id = nextId("h"), name = name, addr = addr, port = port, user = user,
            auth = auth, password = if (auth == "password") password else "",
            keyId = if (auth == "key") keyId else "", up = false, hostKey = ""
        )
        hosts.add(0, h)
        cred.put("host_" + h.id, h.password)
        save()
        return h
    }

    fun updateHost(updated: Host) {
        replaceHost(updated)
        save()
    }

    fun commitPendingHost() {
        val p = pendingHost ?: return
        if (hosts.none { it.id == p.id }) {
            hosts.add(0, p)
            cred.put("host_" + p.id, p.password)
        }
        pendingHost = null
        save()
    }

    fun clearPendingHost() {
        pendingHost = null
    }

    fun setHostUp(id: String, up: Boolean) {
        val h = host(id) ?: return
        if (h.up == up) return
        replaceHost(h.copy(up = up))
        save()
    }

    // ------------------------------------------------------------ 主机筛选（多选）

    fun toggleHostFilter(id: String) {
        if (id == INTRANET_HOST_ID && !settings.intranetEnabled) return
        selectedHostIds = if (selectedHostIds.contains(id)) selectedHostIds - id else selectedHostIds + id
    }

    fun toggleTunnelFilter(id: String) {
        selectedTunnelIds = if (selectedTunnelIds.contains(id)) selectedTunnelIds - id else selectedTunnelIds + id
    }

    fun removeHostFilter(id: String) { selectedHostIds = selectedHostIds - id }
    fun removeTunnelFilter(id: String) { selectedTunnelIds = selectedTunnelIds - id }

    fun clearHostFilters() {
        selectedHostIds = emptySet()
        selectedTunnelIds = emptySet()
    }

    /** 侧边栏点击主机：切换该主机的筛选并回到首页隧道列表。 */
    fun pickHostAndShowHome(id: String) {
        toggleHostFilter(id)
        resetHome()
    }

    fun removeHost(hostId: String) {
        hosts.removeAll { it.id == hostId }
        val removed = tunnels.filter { it.hostId == hostId }
        removed.forEach { dropWebTab(it.id) }
        removed.forEach { tunnelEvents.remove(it.id) }
        tunnels.removeAll { it.hostId == hostId }
        selectedHostIds = selectedHostIds - hostId
        selectedTunnelIds = selectedTunnelIds - removed.map { it.id }.toSet()
        cred.remove("host_" + hostId)
        if (currentHostId == hostId) currentHostId = ""
        pruneWebTabs()
        save()
    }

    fun addTunnel(hostId: String, rp: Int, lp: Int, lan: Boolean, rhost: String, name: String = ""): Tunnel {
        val t = Tunnel(
            id = nextId("t"), hostId = hostId, rp = rp, lp = lp,
            rhost = rhost.trim(), lan = lan, status = "off", probe = "pending", web = null,
            ms = 0, hb = 0, uptime = 0, retryEnabled = settings.autoReconnect, retryPaused = false,
            retryIn = 0, retries = 0, reconnected = 0, lastUp = false, name = name.trim()
        )
        tunnels.add(0, t)
        save()
        return t
    }

    /** 修改隧道名：trim 后保存并持久化；允许空串（清空 = 恢复默认显示）。 */
    fun renameTunnel(id: String, name: String) {
        val t = tunnel(id) ?: return
        val n = name.trim()
        if (t.name == n) return
        updateTunnel(t.copy(name = n))
    }

    fun updateTunnel(updated: Tunnel, save: Boolean = true) {
        val i = tunnels.indexOfFirst { it.id == updated.id }
        if (i < 0) return
        tunnels[i] = updated
        if (save) save()
        if (save) {
            try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
        }
    }

    fun removeTunnel(id: String) {
        tunnels.removeAll { it.id == id }
        tunnelEvents.remove(id)
        dropWebTab(id)
        selectedTunnelIds = selectedTunnelIds - id
        if (currentTunnelId == id) currentTunnelId = ""
        save()
        try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
    }

    fun removeKey(id: String) {
        keys.removeAll { it.id == id }
        cred.remove("key_" + id)
        if (formKeyId == id) formKeyId = ""
        if (currentKeyId == id) currentKeyId = ""
        save()
    }

    fun addKey(info: KeyInfo) {
        keys.add(0, info)
        cred.put("key_" + info.id, info.privateKey)
        save()
    }

    fun newKeyId(): String = nextId("k")

    fun updateSettings(s: Settings) {
        settings = s.copy(idleMinutes = normalizeIdleMinutes(s.idleMinutes))
        save()
        try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
    }

    // ------------------------------------------------------------ 内网模式

    /** 开关内网模式：写入设置 + 持久化 + 刷新状态；关闭时从主机筛选中移除 __intranet__。 */
    fun setIntranetEnabled(on: Boolean) {
        if (settings.intranetEnabled == on) return
        settings = settings.copy(intranetEnabled = on)
        if (!on && selectedHostIds.contains(INTRANET_HOST_ID)) {
            selectedHostIds = selectedHostIds - INTRANET_HOST_ID
        }
        save()
        try { com.darkmatter.app.service.KeepAlive.sync() } catch (_: Throwable) {}
    }

    /**
     * 校验 + 直接 HTTP(S) 探测（IO 线程，不阻塞 UI）；成功才保存并回调 id。
     * 回调在主线程执行：onDone(ok, id, error)。
     */
    fun addIntranet(rawHost: String, rawPort: String, name: String = "", onDone: (Boolean, String, String) -> Unit) {
        val h = rawHost.trim()
        val hostErr = IntranetLogic.validateHost(h)
        if (hostErr.isNotEmpty()) { onDone(false, "", hostErr); return }
        val p = rawPort.trim().toIntOrNull()
        val portErr = IntranetLogic.validatePort(p)
        if (portErr.isNotEmpty() || p == null) { onDone(false, "", portErr); return }
        if (IntranetLogic.isDuplicate(intranet, h, p)) { onDone(false, "", IntranetLogic.MSG_DUPLICATE); return }
        val serviceName = name.trim()
        Thread({
            val res = try { IntranetProbe.probe(h, p) } catch (_: Throwable) { IntranetProbe.Result.Fail(IntranetProbe.MSG_UNREACHABLE) }
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                when (res) {
                    is IntranetProbe.Result.Ok -> {
                        if (IntranetLogic.isDuplicate(intranet, h, p)) {
                            onDone(false, "", IntranetLogic.MSG_DUPLICATE)
                        } else {
                            val id = nextId("i")
                            intranet.add(
                                IntranetService(
                                    id = id, host = h, port = p, scheme = res.scheme, title = res.title,
                                    name = serviceName
                                )
                            )
                            save()
                            onDone(true, id, "")
                        }
                    }
                    is IntranetProbe.Result.Fail -> onDone(false, "", res.message)
                }
            }
        }, "dm-intranet-probe").start()
    }

    /** 开始后台「同步网页服务」；不打开模态面板，不阻塞其他操作，进行中不重复触发。 */
    fun openIntranetSync() {
        sheet = ""
        // 内网操作面板从侧边抽屉打开：一并收起抽屉，否则首页横幅（扫描中/结果/错误）被抽屉遮住，点击后像没反应
        closeDrawer()
        if (intranetSync.running) return
        intranetSyncBanner = ""
        syncIntranetWebServices()
    }

    fun dismissIntranetSyncBanner() {
        intranetSyncBanner = ""
    }

    /**
     * 内网「同步网页服务」：扫描本机 /24 网段 × 已信任主机的 SSH 端口，按主机密钥指纹匹配，
     * 对匹配主机的隧道做直连探测并创建/更新内网网页服务。后台线程执行，不阻塞 UI。
     */
    fun syncIntranetWebServices() {
        if (intranetSync.running) return
        intranetSyncBanner = ""
        val hostsSnap = hosts.toList()
        val tunnelsSnap = tunnels.toList()
        if (IntranetSyncLogic.trustedHosts(hostsSnap).isEmpty()) {
            intranetSync = IntranetSyncState(
                running = false, finished = true, error = IntranetSyncLogic.MSG_NO_TRUSTED_HOSTS
            )
            intranetSyncBanner = IntranetSyncLogic.MSG_NO_TRUSTED_HOSTS
            return
        }
        intranetSync = IntranetSyncState(running = true)
        toast("正在扫描内网网段…")
        Thread({
            val res = try {
                IntranetSync.run(hostsSnap, tunnelsSnap)
            } catch (_: Throwable) {
                IntranetSync.Result(error = IntranetSyncLogic.MSG_SYNC_FAILED)
            }
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                if (res.error.isNotEmpty()) {
                    intranetSync = IntranetSyncState(
                        running = false, finished = true, error = res.error
                    )
                    intranetSyncBanner = IntranetSyncLogic.syncBannerFor(intranetSync)
                    return@post
                }
                val (added, updated) = IntranetSync.applyTo(res.ops, intranet) { nextId("i") }
                if (added + updated > 0) save()
                intranetSync = IntranetSyncState(
                    running = false, finished = true, matched = res.matched,
                    added = added, updated = updated, discovered = res.ops.size
                )
                intranetSyncBanner = IntranetSyncLogic.syncBannerFor(intranetSync)
            }
        }, "dm-intranet-sync").start()
    }

    /** 删除内网条目并持久化；对应网页工作区标签一并关闭。 */
    fun deleteIntranet(id: String) {
        intranet.removeAll { it.id == id }
        dropWebTab(intranetTabId(id))
        if (currentIntranetId == id) currentIntranetId = ""
        save()
    }

    fun clearCredentials() {
        hosts.indices.forEach { i ->
            val h = hosts[i]
            hosts[i] = h.copy(password = "")
            cred.remove("host_" + h.id)
        }
        keys.indices.forEach { i ->
            val k = keys[i]
            keys[i] = k.copy(privateKey = "")
            cred.remove("key_" + k.id)
        }
        pendingHost?.let { pendingHost = it.copy(password = "") }
        save()
    }

    fun trustHostKey(hostId: String, fp: String) {
        val h = host(hostId)
        if (h != null) {
            replaceHost(h.copy(hostKey = fp))
            save()
            return
        }
        val ph = pendingHost
        if (ph != null && ph.id == hostId) {
            pendingHost = ph.copy(hostKey = fp)
        }
    }

    fun dismissRestore() {
        restoreDismissed = true
    }

    // ------------------------------------------------------------ navigation / sheets

    fun selectHost(id: String) { currentHostId = id }
    fun selectTunnel(id: String) { currentTunnelId = id }
    fun selectKey(id: String) { currentKeyId = id }

    fun openSheet(name: String) { sheet = name }
    fun closeSheet() { sheet = "" }
    fun openDrawer() { drawerOpen = true }
    fun closeDrawer() { drawerOpen = false }

    fun go(target: String) {
        if (navStack.lastOrNull() != target) navStack.add(target)
        screen = target
        drawerOpen = false
        sheet = ""
    }

    fun back() {
        if (navStack.size > 1) {
            navStack.removeAt(navStack.lastIndex)
            screen = navStack.last()
        }
        sheet = ""
    }

    fun resetHome() {
        navStack.clear()
        navStack.add(SCREEN_MAIN)
        screen = SCREEN_MAIN
        drawerOpen = false
        sheet = ""
    }

    // ------------------------------------------------------------ web tabs

    fun webTabTitle(id: String): String {
        if (isIntranetTabId(id)) {
            val s = intranet(intranetIdOfTab(id)) ?: return "内网网页"
            return IntranetSyncLogic.intranetDisplayName(s, tunnel(s.sourceTunnelId))
        }
        val t = tunnel(id) ?: return "127.0.0.1:0"
        val display = IntranetSyncLogic.tunnelDisplayName(t)
        if (display.isNotEmpty()) return display
        val live = webMeta[id]?.title?.trim().orEmpty()
        if (live.isNotEmpty()) return live
        return "127.0.0.1:" + t.lp
    }

    fun webTabScheme(id: String): String {
        if (isIntranetTabId(id)) return intranet(intranetIdOfTab(id))?.scheme ?: "http"
        return tunnel(id)?.web?.scheme ?: "http"
    }
    fun webTabBaseUrl(id: String): String {
        if (isIntranetTabId(id)) {
            val s = intranet(intranetIdOfTab(id)) ?: return "http://127.0.0.1/"
            return s.scheme + "://" + s.host + ":" + s.port + "/"
        }
        val t = tunnel(id) ?: return "http://127.0.0.1/"
        return webTabScheme(id) + "://127.0.0.1:" + t.lp + "/"
    }

    fun openWebTab(id: String) {
        if (isIntranetTabId(id)) {
            if (intranet(intranetIdOfTab(id)) == null) return
            if (!webTabs.contains(id)) webTabs.add(id)
            webActiveTab = id
            webOpen = true
            webMounted = true
            drawerOpen = false
            sheet = ""
            refreshWebNavFlags(id)
            return
        }
        val t = tunnel(id) ?: return
        if (t.status != "up") return
        if (!webTabs.contains(id)) webTabs.add(id)
        webActiveTab = id
        currentTunnelId = id
        webOpen = true
        webMounted = true
        drawerOpen = false
        sheet = ""
        refreshWebNavFlags(id)
    }

    fun openWebWorkspace() {
        if (webTabs.isEmpty()) {
            openSheet("webservices")
            return
        }
        val active = if (webTabs.contains(webActiveTab)) webActiveTab else webTabs.last()
        webActiveTab = active
        if (!isIntranetTabId(active)) currentTunnelId = active
        webOpen = true
        webMounted = true
        refreshWebNavFlags(active)
    }

    fun closeWebWorkspace() {
        webOpen = false
        sheet = ""
    }

    fun setWebActive(id: String) {
        if (!webTabs.contains(id)) return
        webActiveTab = id
        if (!isIntranetTabId(id)) currentTunnelId = id
        refreshWebNavFlags(id)
    }

    fun closeWebTab(id: String) {
        val idx = webTabs.indexOf(id)
        if (idx < 0) return
        webTabs.removeAt(idx)
        webMeta.remove(id)
        if (webTabs.isEmpty()) {
            webActiveTab = ""
            webOpen = false
            webMounted = false
        } else {
            val next = webTabs[if (idx < webTabs.size) idx else webTabs.lastIndex]
            webActiveTab = next
            if (!isIntranetTabId(next)) currentTunnelId = next
            refreshWebNavFlags(next)
        }
    }

    fun dropWebTab(id: String) {
        val idx = webTabs.indexOf(id)
        if (idx < 0) return
        webTabs.removeAt(idx)
        webMeta.remove(id)
        if (webTabs.isEmpty()) {
            webActiveTab = ""
            if (webOpen) {
                webOpen = false
                webMounted = false
            }
        } else if (webActiveTab == id) {
            webActiveTab = webTabs.last()
            if (!isIntranetTabId(webActiveTab)) currentTunnelId = webActiveTab
            refreshWebNavFlags(webActiveTab)
        }
    }

    fun pruneWebTabs() {
        // 内网标签用 intranet: 命名空间，不随隧道状态 prune。
        val invalid = webTabs.filter { t -> !isIntranetTabId(t) && tunnel(t)?.status != "up" }
        invalid.forEach { dropWebTab(it) }
    }

    fun refreshWebNavFlags(id: String) {
        val m = webMeta[id]
        webCanBack = m?.canBack ?: false
        webCanFwd = m?.canFwd ?: false
    }

    fun updateWebMeta(id: String, transform: (WebTabMeta) -> WebTabMeta) {
        val cur = webMeta[id] ?: WebTabMeta()
        val next = transform(cur)
        webMeta[id] = next
        if (id == webActiveTab) {
            webCanBack = next.canBack
            webCanFwd = next.canFwd
        }
    }

    fun requestWebNav(dir: String) {
        webNavDir = dir
        webNavSeq++
    }

    // ------------------------------------------------------------ persistence

    private fun load() {
        try {
            if (!stateFile.exists()) return
            val root = JSONObject(stateFile.readText(Charsets.UTF_8))
            val s = root.optJSONObject("settings")
            if (s != null) {
                settings = Settings(
                    themeMode = s.optString("themeMode", "system"),
                    hbSeconds = s.optInt("hbSeconds", 10).let { if (it in listOf(10, 30, 60)) it else 10 },
                    defaultLan = s.optBoolean("defaultLan", false),
                    autoReconnect = s.optBoolean("autoReconnect", true),
                    keepAlive = s.optBoolean("keepAlive", true),
                    keepAwake = s.optBoolean("keepAwake", false)
                    ,idleMinutes = normalizeIdleMinutes(s.optInt("idleMinutes", 0)),
                    intranetEnabled = s.optBoolean("intranetEnabled", false)
                )
            }
            val hArr = root.optJSONArray("hosts") ?: JSONArray()
            val loadedHosts = ArrayList<Host>()
            for (i in 0 until hArr.length()) {
                val o = hArr.optJSONObject(i) ?: continue
                val id = o.optString("id")
                if (id.isEmpty()) continue
                loadedHosts.add(
                    Host(
                        id = id,
                        name = o.optString("name"),
                        addr = o.optString("addr"),
                        port = o.optInt("port", 22),
                        user = o.optString("user"),
                        auth = o.optString("auth", "password"),
                        password = cred.get("host_" + id),
                        keyId = o.optString("keyId"),
                        up = false,
                        hostKey = o.optString("hostKey")
                    )
                )
            }
            hosts.clear(); hosts.addAll(loadedHosts)

            val kArr = root.optJSONArray("keys") ?: JSONArray()
            val loadedKeys = ArrayList<KeyInfo>()
            for (i in 0 until kArr.length()) {
                val o = kArr.optJSONObject(i) ?: continue
                val id = o.optString("id")
                if (id.isEmpty()) continue
                loadedKeys.add(
                    KeyInfo(
                        id = id,
                        name = o.optString("name"),
                        bits = o.optInt("bits", 3072),
                        origin = o.optString("origin", "应用内创建"),
                        date = o.optString("date"),
                        fingerprint = o.optString("fingerprint"),
                        publicKey = o.optString("publicKey"),
                        privateKey = cred.get("key_" + id)
                    )
                )
            }
            keys.clear(); keys.addAll(loadedKeys)

            val tArr = root.optJSONArray("tunnels") ?: JSONArray()
            val loadedTunnels = ArrayList<Tunnel>()
            for (i in 0 until tArr.length()) {
                val o = tArr.optJSONObject(i) ?: continue
                val id = o.optString("id")
                val hostId = o.optString("hostId")
                if (id.isEmpty() || hostId.isEmpty()) continue
                if (hosts.none { it.id == hostId }) continue
                loadedTunnels.add(
                    Tunnel(
                        id = id,
                        hostId = hostId,
                        rp = o.optInt("rp"),
                        lp = o.optInt("lp"),
                        rhost = o.optString("rhost").trim(),
                        lan = o.optBoolean("lan", false),
                        status = "off",
                        probe = "pending",
                        web = null,
                        ms = 0,
                        hb = 0,
                        uptime = 0,
                        retryEnabled = o.optBoolean("retryEnabled", true),
                        retryPaused = false,
                        retryIn = 0,
                        retries = 0,
                        reconnected = 0,
                        lastUp = o.optBoolean("lastUp", false),
                        name = o.optString("name").trim()
                    )
                )
            }
            tunnels.clear(); tunnels.addAll(loadedTunnels)
            val iArr = root.optJSONArray("intranet") ?: JSONArray()
            val loadedIntranet = ArrayList<IntranetService>()
            for (i in 0 until iArr.length()) {
                val o = iArr.optJSONObject(i) ?: continue
                val id = o.optString("id")
                val host = o.optString("host").trim()
                val port = o.optInt("port", 0)
                if (id.isEmpty() || host.isEmpty() || port !in 1..65535) continue
                val scheme = o.optString("scheme", "http").let { if (it == "https") "https" else "http" }
                loadedIntranet.add(
                    IntranetService(
                        id = id,
                        host = host,
                        port = port,
                        scheme = scheme,
                        title = o.optString("title").trim(),
                        name = o.optString("name").trim(),
                        sourceHostId = o.optString("sourceHostId").trim(),
                        sourceTunnelId = o.optString("sourceTunnelId").trim()
                    )
                )
            }
            intranet.clear(); intranet.addAll(loadedIntranet)
            tunnelEvents.clear()
            webTabs.clear(); webMeta.clear()
            webOpen = false; webMounted = false; webActiveTab = ""
        } catch (_: Throwable) {
            // Corrupt config: keep whatever loaded so far, start with empty state.
        }
    }

    @Synchronized
    fun save() {
        if (!::context.isInitialized) return
        try {
            val root = JSONObject()
            val hArr = JSONArray()
            hosts.forEach { h ->
                hArr.put(JSONObject().apply {
                    put("id", h.id); put("name", h.name); put("addr", h.addr)
                    put("port", h.port); put("user", h.user); put("auth", h.auth)
                    put("keyId", h.keyId); put("hostKey", h.hostKey)
                })
            }
            root.put("hosts", hArr)
            val kArr = JSONArray()
            keys.forEach { k ->
                kArr.put(JSONObject().apply {
                    put("id", k.id); put("name", k.name); put("bits", k.bits)
                    put("origin", k.origin); put("date", k.date)
                    put("fingerprint", k.fingerprint); put("publicKey", k.publicKey)
                })
            }
            root.put("keys", kArr)
            val tArr = JSONArray()
            tunnels.forEach { t ->
                tArr.put(JSONObject().apply {
                    put("id", t.id); put("hostId", t.hostId); put("rp", t.rp)
                    put("lp", t.lp); put("rhost", t.rhost); put("lan", t.lan)
                    put("retryEnabled", t.retryEnabled); put("retryPaused", t.retryPaused)
                    put("lastUp", t.lastUp); put("name", t.name)
                })
            }
            root.put("tunnels", tArr)
            val iArr = JSONArray()
            intranet.forEach { s ->
                iArr.put(JSONObject().apply {
                    put("id", s.id); put("host", s.host); put("port", s.port)
                    put("scheme", s.scheme); put("title", s.title)
                    put("name", s.name); put("sourceHostId", s.sourceHostId)
                    put("sourceTunnelId", s.sourceTunnelId)
                })
            }
            root.put("intranet", iArr)
            root.put("settings", JSONObject().apply {
                put("themeMode", settings.themeMode)
                put("hbSeconds", settings.hbSeconds)
                put("defaultLan", settings.defaultLan)
                put("autoReconnect", settings.autoReconnect)
                put("keepAlive", settings.keepAlive)
                put("keepAwake", settings.keepAwake)
                put("idleMinutes", settings.idleMinutes)
                put("intranetEnabled", settings.intranetEnabled)
            })
            val tmp = File(stateFile.parentFile, "wormhole_state.json.tmp")
            tmp.writeText(root.toString(), Charsets.UTF_8)
            val old = File(stateFile.parentFile, "wormhole_state.json.bak")
            if (stateFile.exists()) {
                try { old.delete(); stateFile.renameTo(old) } catch (_: Throwable) {}
            }
            if (!tmp.renameTo(stateFile)) {
                stateFile.writeText(root.toString(), Charsets.UTF_8)
                tmp.delete()
            }
        } catch (_: Throwable) {
        }
    }
}
