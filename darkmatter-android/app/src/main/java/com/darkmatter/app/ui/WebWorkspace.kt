package com.darkmatter.app.ui

import android.annotation.SuppressLint
import android.app.Activity
import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.net.http.SslError
import android.os.Environment
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.webkit.CookieManager
import android.webkit.GeolocationPermissions
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.URLUtil
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.darkmatter.app.R
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.model.intranetIdOfTab
import com.darkmatter.app.model.isIntranetTabId
import com.darkmatter.app.model.webLoadError
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.NetUtil
import com.darkmatter.app.store.WebTabMeta
import org.json.JSONObject
import org.json.JSONTokener

private const val MAX_LIVE_WEBVIEWS = 3
private const val BLANK_PROBE_DELAY_MS = 2500L
private const val BLANK_CONFIRM_DELAY_MS = 2000L
internal const val WEBVIEW_MIN_RECOMMENDED_MAJOR = 119

private class WebViewHolder(val id: String) {
    var wv: WebView? = null
    var wasReady: Boolean = false
    var initialLoadDone: Boolean = false
    var loadFailed: Boolean = false
    var pendingHttpErrorUrl: String? = null
    /** 渲染进程崩溃后销毁旧 WebView 并自增，驱动 AndroidView 重建。 */
    var generation by mutableStateOf(0)
    /** <input type=file> 的待回调（见 onShowFileChooser）。 */
    var fileChooserCallback: ValueCallback<Array<Uri>>? = null
    /** 由 Compose 层注册：拉起系统文件选择器。 */
    var launchFileChooser: ((WebChromeClient.FileChooserParams) -> Unit)? = null
    /** 空白页探测的取消令牌。 */
    var probeToken: Int = 0
}

/** 登记活着的 WebView，供 Activity 前后台切换时暂停/恢复 JS 定时器。 */
internal object WebViewLifecycle {
    private val views = java.util.Collections.newSetFromMap(java.util.WeakHashMap<WebView, Boolean>())
    fun register(wv: WebView) { try { synchronized(views) { views.add(wv) } } catch (_: Throwable) {} }
    fun unregister(wv: WebView) { try { synchronized(views) { views.remove(wv) } } catch (_: Throwable) {} }
    fun pauseAll() {
        val list = try { synchronized(views) { views.toList() } } catch (_: Throwable) { emptyList() }
        list.forEach { try { it.onPause() } catch (_: Throwable) {} }
    }
    fun resumeAll() {
        val list = try { synchronized(views) { views.toList() } } catch (_: Throwable) { emptyList() }
        list.forEach { try { it.onResume() } catch (_: Throwable) {} }
    }
}

private fun destroyWebView(holder: WebViewHolder) {
    holder.probeToken++
    holder.fileChooserCallback?.let { cb ->
        holder.fileChooserCallback = null
        try { cb.onReceiveValue(null) } catch (_: Throwable) {}
    }
    val wv = holder.wv ?: return
    holder.wv = null
    WebViewLifecycle.unregister(wv)
    try {
        (wv.parent as? ViewGroup)?.removeView(wv)
        wv.stopLoading()
        wv.loadUrl("about:blank")
        wv.destroy()
    } catch (_: Throwable) {}
}

@Composable
fun WebWorkspaceHost() {
    val c = dmColors()
    val tabs = AppStore.webTabs
    val active = if (tabs.contains(AppStore.webActiveTab)) AppStore.webActiveTab else tabs.lastOrNull().orEmpty()
    val holders = remember { mutableMapOf<String, WebViewHolder>() }

    val isIntranet = isIntranetTabId(active)
    val t = if (isIntranet) null else AppStore.tunnel(active)
    val meta = AppStore.webMeta[active] ?: WebTabMeta()
    val ctx = LocalContext.current
    val webViewMajor = remember { detectWebViewMajor(ctx) }
    var kernelHintDismissed by remember { mutableStateOf(false) }

    // Drop cached WebViews of closed tabs; destroy everything when the workspace leaves composition.
    DisposableEffect(Unit) {
        onDispose {
            holders.values.forEach { destroyWebView(it) }
            holders.clear()
        }
    }
    LaunchedEffect(tabs.toList()) {
        val alive = tabs.toSet()
        val dead = holders.keys.filter { it !in alive }
        for (id in dead) holders.remove(id)?.let { destroyWebView(it) }
    }

    val everLoaded = meta.everLoaded
    val err = meta.error
    val intranetMissing = isIntranet && active.isNotEmpty() && AppStore.intranet(intranetIdOfTab(active)) == null
    val stopped = if (isIntranet) intranetMissing else (t == null || t.status == "off")
    val status = if (isIntranet) "up" else (t?.status ?: "off")
    val disconnectedFull = !isIntranet && status == "down" && !everLoaded
    val pendingProbe = !isIntranet && status == "up" && t?.web == null
    val showError = !stopped && !disconnectedFull && !pendingProbe && err.isNotEmpty()
    val showBanner = !stopped && status == "down" && everLoaded && err.isEmpty()
    val showKernelHint = !kernelHintDismissed && webViewMajor in 1 until WEBVIEW_MIN_RECOMMENDED_MAJOR &&
        !stopped && active.isNotEmpty()
    val showWebView = AppStore.webOpen && active.isNotEmpty() &&
        !stopped && !disconnectedFull && !pendingProbe && !showError

    LaunchedEffect(AppStore.webNavSeq) {
        val seq = AppStore.webNavSeq
        if (seq == 0) return@LaunchedEffect
        val id = AppStore.webActiveTab
        if (id.isEmpty()) return@LaunchedEffect
        val wv = holders[id]?.wv ?: return@LaunchedEffect
        when (AppStore.webNavDir) {
            "back" -> if (wv.canGoBack()) wv.goBack()
            "fwd" -> if (wv.canGoForward()) wv.goForward()
            "reload" -> {
                if (!isIntranetTabId(id)) {
                    val tun = AppStore.tunnel(id)
                    if (tun == null || tun.status != "up") return@LaunchedEffect
                }
                AppStore.updateWebMeta(id) {
                    it.copy(error = "", detail = "", loading = true, progress = maxOf(it.progress, 5))
                }
                val u = wv.url
                if (u.isNullOrBlank() || !u.startsWith("http")) wv.loadUrl(AppStore.webTabBaseUrl(id)) else wv.reload()
            }
        }
    }

    LaunchedEffect(active) {
        if (active.isNotEmpty()) {
            // 记录最近使用顺序（LinkedHashMap 头部是最久未用的），供 MAX_LIVE_WEBVIEWS 淘汰使用。
            holders.remove(active)?.let { holders[active] = it }
            val wv = holders[active]?.wv
            if (wv != null) {
                AppStore.updateWebMeta(active) { it.copy(url = wv.url ?: it.url) }
                updateNav(active, wv)
            }
        }
    }

    Column(Modifier.fillMaxSize().imePadding().background(c.surface)) {
        WebTopBar(active, t)
        if (tabs.size > 1) WebTabStrip(tabs, active, holders)
        if (showBanner && t != null) WebDownBanner(t)
        if (showKernelHint) WebKernelHint(active, webViewMajor) { kernelHintDismissed = true }
        Box(Modifier.fillMaxWidth().weight(1f).background(c.bg).clipToBounds()) {
            // Only the active tab owns an AndroidView: multiple WebViews in one AndroidViewsHandler
            // break touch routing and draw order. Cached WebViews stay detached and are reattached
            // when their tab becomes active again, so page state is preserved.
            if (showWebView && active.isNotEmpty()) {
                key(active) {
                    WebTabView(active, holders)
                }
            }
            if (stopped) {
                WebStoppedPage(t)
            } else if (disconnectedFull) {
                WebDisconnectedPage(t!!)
            } else if (pendingProbe) {
                WebPendingPage(t!!)
            } else if (showError) {
                WebErrorPage(active, meta, t)
            }
        }
    }
}

@Composable
private fun WebTopBar(active: String, t: Tunnel?) {
    val c = dmColors()
    val meta = AppStore.webMeta[active]
    val title = if (active.isNotEmpty()) AppStore.webTabTitle(active) else "网页服务"
    val base = if (active.isNotEmpty()) AppStore.webTabBaseUrl(active) else ""
    val rawUrl = meta?.url?.trim().orEmpty().ifEmpty { base }
    val displayUrl = rawUrl.removeSuffix("/")
    val dotColor = when {
        isIntranetTabId(active) -> c.okDot
        t?.status == "up" -> c.okDot
        t?.status == "down" -> c.warnDot
        else -> c.text3
    }
    val loading = meta?.loading == true && meta.error.isEmpty()
    val progress = meta?.progress ?: 0
    Box(Modifier.fillMaxWidth().background(c.surface)) {
        Row(
            Modifier.fillMaxWidth().height(52.dp).padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton44(
                "back",
                if (AppStore.webCanBack) "网页后退" else "返回列表",
                { if (AppStore.webCanBack) AppStore.requestWebNav("back") else AppStore.closeWebWorkspace() }
            )
            Column(Modifier.weight(1f).padding(horizontal = 2.dp)) {
                DmText(title, c.text, 14.5.sp, weight = FontWeight.Medium, maxLines = 1)
                Spacer(Modifier.height(2.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(7.dp).clip(CircleShape).background(dotColor))
                    Spacer(Modifier.width(5.dp))
                    DmText(displayUrl, c.text2, 12.sp, Modifier.weight(1f), mono = true, maxLines = 1)
                }
            }
            IconButton44("refresh", "刷新页面", { AppStore.requestWebNav("reload") })
            IconButton44("more", "更多操作", { AppStore.openSheet("wmore") })
        }
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(1.dp).background(c.line))
        if (loading) {
            Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(2.dp).background(c.surface3)) {
                Box(Modifier.fillMaxWidth((progress.coerceIn(0, 100)) / 100f).height(2.dp).background(c.accent))
            }
        }
    }
}

@Composable
private fun WebTabStrip(tabs: List<String>, active: String, holders: Map<String, WebViewHolder>) {
    val c = dmColors()
    val scroll = rememberScrollState()
    val density = LocalDensity.current
    LaunchedEffect(active, tabs.size) {
        val idx = tabs.indexOf(active)
        if (idx > 0) {
            try { scroll.animateScrollTo((idx * 110 * density.density).toInt()) } catch (_: Throwable) {}
        } else if (idx == 0) {
            try { scroll.scrollTo(0) } catch (_: Throwable) {}
        }
    }
    Row(
        Modifier.fillMaxWidth().height(44.dp).background(c.surface),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Row(
            Modifier.weight(1f).horizontalScroll(scroll).padding(start = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            tabs.forEach { id ->
                val isActive = id == active
                val tun = AppStore.tunnel(id)
                val dot = when {
                    isIntranetTabId(id) -> c.okDot
                    tun?.status == "up" -> c.okDot
                    tun?.status == "down" -> c.warnDot
                    else -> c.text3
                }
                val shape = RoundedCornerShape(10.dp)
                Row(
                    Modifier.height(32.dp).clip(shape)
                        .background(if (isActive) c.surface2 else Color.Transparent)
                        .then(if (isActive) Modifier.border(1.dp, c.line2, shape) else Modifier)
                        .noRippleClick(enabled = true, onClick = { AppStore.setWebActive(id) })
                        .padding(start = 10.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(Modifier.size(6.dp).clip(CircleShape).background(dot))
                    Spacer(Modifier.width(6.dp))
                    DmText(
                        AppStore.webTabTitle(id),
                        if (isActive) c.text else c.text2, 13.sp,
                        Modifier.widthIn(max = 112.dp),
                        weight = if (isActive) FontWeight.Medium else FontWeight.Normal,
                        maxLines = 1
                    )
                    Spacer(Modifier.width(2.dp))
                    Box(
                        Modifier.size(24.dp, 32.dp)
                            .noRippleClick(enabled = true, onClick = { AppStore.closeWebTab(id) }),
                        contentAlignment = Alignment.Center
                    ) {
                        DmIcon("close", c.text3, size = 12.dp, contentDesc = "关闭标签")
                    }
                }
            }
        }
        Box(Modifier.padding(end = 2.dp)) {
            IconButton44("plus", "打开网页服务", { AppStore.openSheet("webservices") })
        }
    }
    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
}

@Composable
private fun WebTabView(id: String, holders: MutableMap<String, WebViewHolder>) {
    val holder = remember(id) {
        // 超过存活上限时淘汰最久未用的那个（当前 tab 除外），避免多个 SPA 同时常驻。
        if (!holders.containsKey(id) && holders.size >= MAX_LIVE_WEBVIEWS) {
            val victim = holders.keys.firstOrNull { it != id && it != AppStore.webActiveTab }
                ?: holders.keys.firstOrNull { it != id }
            if (victim != null) holders.remove(victim)?.let { destroyWebView(it) }
        }
        holders.getOrPut(id) { WebViewHolder(id) }
    }
    val t = AppStore.tunnel(id)
    val ready = if (isIntranetTabId(id)) true else (t?.status == "up" && t.web != null)

    // <input type=file>：onShowFileChooser 把回调交回这里，用系统文件选择器应答。
    val filePicker = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val cb = holder.fileChooserCallback
        holder.fileChooserCallback = null
        if (cb == null) return@rememberLauncherForActivityResult
        val uris: Array<Uri>? = if (result.resultCode == Activity.RESULT_OK) {
            val data = result.data
            val clip = data?.clipData
            when {
                clip != null -> {
                    val list = ArrayList<Uri>(clip.itemCount)
                    for (i in 0 until clip.itemCount) clip.getItemAt(i)?.uri?.let { list.add(it) }
                    if (list.isNotEmpty()) list.toTypedArray() else data.data?.let { arrayOf(it) }
                }
                data?.data != null -> arrayOf(data.data!!)
                else -> null
            }
        } else null
        try { cb.onReceiveValue(uris) } catch (_: Throwable) {}
    }
    DisposableEffect(id) {
        holder.launchFileChooser = launcher@{ params ->
            val intent = try {
                val i = params.createIntent()
                if (params.mode == WebChromeClient.FileChooserParams.MODE_OPEN_MULTIPLE) {
                    i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                }
                if (i.type == null) i.type = "*/*"
                i
            } catch (_: Throwable) { null }
            if (intent == null) {
                val cb = holder.fileChooserCallback
                holder.fileChooserCallback = null
                try { cb?.onReceiveValue(null) } catch (_: Throwable) {}
                return@launcher
            }
            try {
                filePicker.launch(intent)
            } catch (_: Throwable) {
                val cb = holder.fileChooserCallback
                holder.fileChooserCallback = null
                try { cb?.onReceiveValue(null) } catch (_: Throwable) {}
            }
        }
        onDispose { holder.launchFileChooser = null }
    }

    // 渲染进程崩溃（generation 自增）后重建 AndroidView + WebView。
    key(holder.generation) {
        AndroidView(
            factory = { context ->
                // Compose's AndroidView hands the embedded view straight to its AndroidViewHolder;
                // on some WebView builds (Huawei WebView 114) that leaves Blink's viewport height at 0,
                // so 100vh and root height:100% collapse and pages render blank. Hosting the WebView
                // inside a plain FrameLayout with MATCH_PARENT params restores a normal measure/layout.
                val container = FrameLayout(context)
                container.layoutParams = ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
                )
                val wv = holder.wv ?: WebView(context).also { configureWebView(it, id, holder) }
                (wv.parent as? ViewGroup)?.removeView(wv)
                wv.visibility = View.VISIBLE
                container.addView(
                    wv,
                    FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
                    )
                )
                container
            },
            update = { _ ->
                val wv = holder.wv ?: return@AndroidView
                wv.visibility = View.VISIBLE
                val wasReady = holder.wasReady
                holder.wasReady = ready
                if (ready && !wasReady) {
                    val m = AppStore.webMeta[id]
                    val needLoad = !holder.initialLoadDone || m == null || !m.everLoaded || m.error.isNotEmpty()
                    holder.initialLoadDone = true
                    if (needLoad) {
                        val base = AppStore.webTabBaseUrl(id)
                        AppStore.updateWebMeta(id) {
                            it.copy(error = "", detail = "", loading = true, progress = 5, url = base)
                        }
                        wv.loadUrl(base)
                    }
                }
            },
            modifier = Modifier.fillMaxSize().clipToBounds()
        )
    }
}

@SuppressLint("SetJavaScriptEnabled")
private fun configureWebView(wv: WebView, id: String, holder: WebViewHolder) {
    // Web pages keep the browser's white canvas regardless of the app theme.
    wv.setBackgroundColor(android.graphics.Color.WHITE)
    wv.settings.apply {
        javaScriptEnabled = true
        domStorageEnabled = true
        useWideViewPort = true
        // 桌面式网页（无 viewport meta）按 980px 排版时自动缩到屏宽，避免只能横向拖动。
        loadWithOverviewMode = true
        mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
        allowFileAccess = false
        allowContentAccess = false
        javaScriptCanOpenWindowsAutomatically = false
        setSupportMultipleWindows(false)
        cacheMode = WebSettings.LOAD_DEFAULT
        // 只追加自己的标识，不改动真实的 Chrome/xxx 版本号（不伪装 UA）。
        userAgentString = buildUserAgent(wv.context, userAgentString)
    }
    // 跨域 iframe 中的登录/内嵌表单需要第三方 cookie，默认值随 targetSdk 而变，显式打开。
    try { CookieManager.getInstance().setAcceptThirdPartyCookies(wv, true) } catch (_: Throwable) {}
    wv.webViewClient = object : WebViewClient() {
        override fun onRenderProcessGone(view: WebView?, detail: RenderProcessGoneDetail?): Boolean {
            // 不处理（或返回 false）会让系统连同 App 进程一起杀掉。渲染进程崩溃后旧 WebView
            // 不可复用：销毁并把 generation 加一，由 WebTabView 重建一个新的 WebView。
            try {
                android.util.Log.w("DmWeb", "renderer gone (crash=" + (detail?.didCrash() ?: false) + "), recreating tab " + id)
            } catch (_: Throwable) {}
            holder.wasReady = false
            holder.initialLoadDone = false
            holder.loadFailed = false
            holder.pendingHttpErrorUrl = null
            destroyWebView(holder)
            AppStore.updateWebMeta(id) {
                it.copy(loading = true, progress = 5, error = "", detail = "", everLoaded = false)
            }
            holder.generation += 1
            return true
        }

        override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
            val uri = request?.url ?: return false
            val scheme = uri.scheme?.lowercase() ?: ""
            if (scheme == "http" || scheme == "https") return false
            return try {
                view?.context?.startActivity(Intent(Intent.ACTION_VIEW, uri))
                true
            } catch (_: Throwable) {
                true
            }
        }

        override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
            if (view == null) return
            holder.probeToken++
            val pending = holder.pendingHttpErrorUrl
            if (pending != null && url != null && pending == url) {
                // Chromium may report a main-frame HTTP error just before onPageStarted for
                // the same navigation. Keep that error and the previous title instead of
                // clearing them, otherwise the error page flashes and disappears.
                holder.pendingHttpErrorUrl = null
                holder.loadFailed = true
                AppStore.updateWebMeta(id) { it.copy(loading = false, progress = 100, url = url) }
            } else {
                holder.pendingHttpErrorUrl = null
                holder.loadFailed = false
                AppStore.updateWebMeta(id) {
                    it.copy(
                        loading = true, progress = maxOf(it.progress, 5),
                        error = "", detail = "", url = url ?: it.url
                    )
                }
            }
            updateNav(id, view)
        }

        override fun onPageFinished(view: WebView?, url: String?) {
            if (view == null) return
            holder.pendingHttpErrorUrl = null
            AppStore.updateWebMeta(id) { cur ->
                cur.copy(
                    loading = false, progress = 100, url = url ?: cur.url,
                    everLoaded = cur.everLoaded || cur.error.isEmpty()
                )
            }
            updateNav(id, view)
            scheduleBlankProbe(view, id, holder)
        }

        override fun onReceivedError(view: WebView?, request: WebResourceRequest?, error: WebResourceError?) {
            if (view == null || request == null || error == null) return
            if (!request.isForMainFrame) return
            val desc = error.description?.toString() ?: ""
            holder.loadFailed = true
            val msg = webLoadError(error.errorCode, desc)
            val detail = if (desc.isNotBlank()) desc else "错误码 " + error.errorCode
            AppStore.updateWebMeta(id) { it.copy(loading = false, error = msg, detail = detail) }
            updateNav(id, view)
        }

        override fun onReceivedHttpError(view: WebView?, request: WebResourceRequest?, errorResponse: WebResourceResponse?) {
            if (view == null || request == null || errorResponse == null) return
            if (!request.isForMainFrame) return
            val code = errorResponse.statusCode
            if (code >= 500) {
                val failedUrl = request.url?.toString()
                holder.pendingHttpErrorUrl = failedUrl
                holder.loadFailed = true
                val reason = errorResponse.reasonPhrase ?: ""
                val detail = "HTTP " + code + (if (reason.isNotBlank()) " " + reason else "")
                AppStore.updateWebMeta(id) {
                    it.copy(
                        loading = false, error = "服务器返回 HTTP " + code, detail = detail,
                        url = failedUrl ?: it.url
                    )
                }
            }
        }

        override fun onReceivedSslError(view: WebView?, handler: SslErrorHandler?, error: SslError?) {
            val host = error?.url?.let { try { Uri.parse(it).host } catch (_: Throwable) { null } } ?: ""
            // 内网网页的 HTTPS 探测按契约忽略证书校验，工作区对同一主机同样放行（自签证书可用）。
            val intranetHost = if (isIntranetTabId(id)) AppStore.intranet(intranetIdOfTab(id))?.host.orEmpty() else ""
            val allowed = host == "127.0.0.1" || host == "localhost" ||
                (intranetHost.isNotEmpty() && host.equals(intranetHost, ignoreCase = true))
            if (allowed) handler?.proceed() else handler?.cancel()
        }
    }
    wv.webChromeClient = object : WebChromeClient() {
        override fun onProgressChanged(view: WebView?, newProgress: Int) {
            AppStore.updateWebMeta(id) {
                if (newProgress < 100 && it.error.isEmpty()) it.copy(progress = newProgress, loading = true)
                else it.copy(progress = newProgress)
            }
        }

        override fun onReceivedTitle(view: WebView?, title: String?) {
            val clean = title?.trim().orEmpty()
            if (clean.isEmpty()) return
            val isErrorTitle = clean == "Webpage not available" || clean == "网页无法打开" || clean == "无法打开网页"
            if (holder.loadFailed || isErrorTitle) return
            AppStore.updateWebMeta(id) { cur ->
                if (cur.error.isEmpty()) cur.copy(title = clean) else cur
            }
        }

        override fun onShowFileChooser(
            view: WebView?,
            filePathCallback: ValueCallback<Array<Uri>>?,
            fileChooserParams: FileChooserParams?
        ): Boolean {
            if (filePathCallback == null || fileChooserParams == null) return false
            holder.fileChooserCallback?.let { old -> try { old.onReceiveValue(null) } catch (_: Throwable) {} }
            holder.fileChooserCallback = filePathCallback
            val launch = holder.launchFileChooser
            if (launch == null) {
                // 页面所在 tab 当前不在组合树里（理论上交互不会发生），立刻回 null 以免卡住后续 file input。
                holder.fileChooserCallback = null
                try { filePathCallback.onReceiveValue(null) } catch (_: Throwable) {}
                return true
            }
            try {
                launch(fileChooserParams)
            } catch (_: Throwable) {
                holder.fileChooserCallback = null
                try { filePathCallback.onReceiveValue(null) } catch (_: Throwable) {}
            }
            return true
        }

        override fun onPermissionRequest(request: PermissionRequest?) {
            // 摄像头/麦克风等权限默认拒绝：网页服务当前用不到，且必须应答否则页面会挂起等待。
            try { request?.deny() } catch (_: Throwable) {}
        }

        override fun onGeolocationPermissionsShowPrompt(origin: String?, callback: GeolocationPermissions.Callback?) {
            try { callback?.invoke(origin, false, false) } catch (_: Throwable) {}
        }
    }
    wv.setOnCreateContextMenuListener { _, _, _ -> }
    installCompatScript(wv)
    installDownloadListener(wv)
    WebViewLifecycle.register(wv)
    holder.wv = wv
    AppStore.updateWebMeta(id) {
        if (it.url.isEmpty()) it.copy(url = AppStore.webTabBaseUrl(id)) else it
    }
}

private var compatScriptCache: String? = null

private fun compatScript(context: Context): String {
    compatScriptCache?.let { return it }
    val text = try {
        context.resources.openRawResource(R.raw.web_compat).bufferedReader().use { it.readText() }
    } catch (_: Throwable) {
        ""
    }
    compatScriptCache = text
    return text
}

/**
 * Inject the compatibility shims before any page script runs (androidx.webkit document-start
 * script). Without this, sites that expect a modern browser engine throw during bootstrap on
 * devices whose WebView is older (e.g. Chromium 114 lacks Promise.withResolvers).
 */
private fun installCompatScript(wv: WebView) {
    try {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) return
        val js = compatScript(wv.context)
        if (js.isBlank()) return
        WebViewCompat.addDocumentStartJavaScript(wv, js, setOf("*"))
    } catch (_: Throwable) {
    }
}

private var cachedWebViewMajor = -1

/** 从 WebView 默认 UA 里读 Chromium 主版本，读不到返回 0。 */
private fun detectWebViewMajor(context: Context): Int {
    if (cachedWebViewMajor >= 0) return cachedWebViewMajor
    val ua = try { WebSettings.getDefaultUserAgent(context) } catch (_: Throwable) { "" }
    val major = Regex("Chrome/(\\d+)").find(ua)?.groupValues?.getOrNull(1)?.toIntOrNull() ?: 0
    cachedWebViewMajor = major
    return major
}

/** 只在默认 UA 后追加自己的标识，不改写真实的 Chrome/xxx 版本（不伪装 UA）。 */
private fun buildUserAgent(context: Context, base: String): String {
    if (base.contains("DarkMatter/")) return base
    val version = try {
        context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty()
    } catch (_: Throwable) { "" }
    return if (version.isBlank()) base else base + " DarkMatter/" + version
}

/**
 * 下载：优先交给系统 DownloadManager（带上 WebView 的 cookie 与 UA，否则带登录态的下载会 401/403），
 * 失败再退到系统浏览器。注意：下载走的是 App 内隧道，App 被系统回收后下载会中断。
 */
private fun installDownloadListener(wv: WebView) {
    wv.setDownloadListener { url, userAgent, contentDisposition, mimetype, _ ->
        val ctx = wv.context
        try {
            val cookies = try { CookieManager.getInstance().getCookie(url) } catch (_: Throwable) { null }
            val guessed = try { URLUtil.guessFileName(url, contentDisposition, mimetype) } catch (_: Throwable) { "" }
            val name = if (guessed.isBlank()) "download" else guessed
            val request = DownloadManager.Request(Uri.parse(url))
                .setTitle(name)
                .setMimeType(mimetype)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
            if (!cookies.isNullOrEmpty()) request.addRequestHeader("Cookie", cookies)
            if (!userAgent.isNullOrEmpty()) request.addRequestHeader("User-Agent", userAgent)
            val dm = ctx.getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager
            if (dm == null) throw IllegalStateException("no DownloadManager")
            dm.enqueue(request)
            AppStore.toast("已开始下载：" + name)
        } catch (_: Throwable) {
            val ok = NetUtil.openExternal(ctx, url)
            AppStore.toast(if (ok) "已交给系统浏览器下载" else "无法下载该文件")
        }
    }
}

private const val BLANK_PROBE_JS = """(function(){
  var vhok = true;
  try { vhok = window.matchMedia('(min-height:1px)').matches; } catch (e) { vhok = true; }
  if (!vhok) {
    var apply = function () {
      document.documentElement.style.setProperty('height', window.innerHeight + 'px', 'important');
    };
    try { apply(); window.addEventListener('resize', apply); } catch (e2) {}
  }
  var text = document.body ? (document.body.innerText || '').replace(/\s+/g, '') : '';
  var count = document.body ? document.body.querySelectorAll('*').length : 0;
  var media = document.querySelectorAll('img,video,canvas,iframe,svg,object,embed').length;
  return JSON.stringify({ vhok: vhok, text: text.length, count: count, media: media });
})()"""

/**
 * 页面加载完成后的兜底探测：
 *  - 视口高度为 0 时（老内核/特定宿主下 vh、根元素 height:100% 会塌陷）：把根元素高度固定为
 *    视口像素高度，让依赖 height:100% 的站点恢复绘制（仅此场景的止血，不触碰正常页面）；
 *  - 页面完全没有可见内容（无文本、几乎无节点、无媒体）且连续两次探测都为空：转为可解释的
 *    错误页，用户可重试或改用系统浏览器打开。
 */
private fun scheduleBlankProbe(view: WebView, id: String, holder: WebViewHolder, attempt: Int = 0) {
    holder.probeToken++
    val token = holder.probeToken
    val delay = if (attempt == 0) BLANK_PROBE_DELAY_MS else BLANK_CONFIRM_DELAY_MS
    view.postDelayed({
        if (holder.probeToken != token || holder.wv !== view) return@postDelayed
        try {
            view.evaluateJavascript(BLANK_PROBE_JS) { raw ->
                if (raw.isNullOrBlank()) return@evaluateJavascript
                if (holder.probeToken != token || holder.wv !== view) return@evaluateJavascript
                val payload = try {
                    val unquoted = JSONTokener(raw).nextValue() as? String ?: return@evaluateJavascript
                    JSONObject(unquoted)
                } catch (_: Throwable) { return@evaluateJavascript }
                // 视口兜底已在页面里执行；仅在页面确实空无一物（连续两次探测都空）时才提示。
                val text = payload.optInt("text", 0)
                val count = payload.optInt("count", 0)
                val media = payload.optInt("media", 0)
                if (text > 1 || count > 3 || media > 0) return@evaluateJavascript
                if (holder.loadFailed) return@evaluateJavascript
                if (attempt == 0) {
                    scheduleBlankProbe(view, id, holder, 1)
                    return@evaluateJavascript
                }
                val cur = AppStore.webMeta[id]
                if (cur == null || cur.error.isNotEmpty()) return@evaluateJavascript
                AppStore.updateWebMeta(id) {
                    it.copy(
                        loading = false,
                        error = "页面没有可见内容",
                        detail = "当前系统 WebView 内核可能不兼容该页面，可重试或在系统浏览器打开。"
                    )
                }
            }
        } catch (_: Throwable) {}
    }, delay)
}

private fun updateNav(id: String, wv: WebView) {
    val canBack = try { wv.canGoBack() } catch (_: Throwable) { false }
    val canFwd = try { wv.canGoForward() } catch (_: Throwable) { false }
    val url = try { wv.url } catch (_: Throwable) { null }
    AppStore.updateWebMeta(id) {
        it.copy(
            canBack = canBack, canFwd = canFwd,
            url = if (!url.isNullOrBlank() && url.startsWith("http")) url else it.url
        )
    }
}

@Composable
private fun WebCenterPage(
    icon: String, iconColor: Color, iconBg: Color,
    title: String, desc: String,
    content: @Composable () -> Unit
) {
    val c = dmColors()
    Column(
        Modifier.fillMaxSize().background(c.bg).padding(horizontal = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Box(
            Modifier.size(68.dp).clip(RoundedCornerShape(22.dp)).background(iconBg).border(1.dp, c.line, RoundedCornerShape(22.dp)),
            contentAlignment = Alignment.Center
        ) { DmIcon(icon, iconColor, size = 34.dp) }
        Spacer(Modifier.height(16.dp))
        DmText(title, c.text, 17.sp, weight = FontWeight.Medium, maxLines = 2, align = TextAlign.Center)
        if (desc.isNotEmpty()) {
            Spacer(Modifier.height(6.dp))
            DmText(desc, c.text2, 13.5.sp, lineHeight = 20.sp, align = TextAlign.Center)
        }
        Spacer(Modifier.height(20.dp))
        content()
    }
}

@Composable
private fun WebStoppedPage(t: Tunnel?) {
    WebCenterPage("warn", dmColors().text3, dmColors().surface, "隧道已停止", "启动隧道后自动加载页面。") {
        if (t != null) {
            PrimaryButton("启动隧道", {
                TunnelEngine.startTunnel(t.id) { ok, msg ->
                    AppStore.toast(if (ok) "隧道已启动" else (msg ?: "隧道启动失败"))
                }
            }, Modifier.widthIn(min = 200.dp), height = 42.dp)
        }
    }
}

@Composable
private fun WebDisconnectedPage(t: Tunnel) {
    val c = dmColors()
    val n = t.retries.coerceAtLeast(1)
    val desc = when {
        t.retryPaused -> "已暂停自动重试，确认主机指纹后点击立即重试重新连接隧道。"
        t.retryEnabled -> "正在自动重连（第 " + n + " 次），恢复后自动加载页面。"
        else -> "自动重连已关闭，点击立即重试重新连接隧道。"
    }
    WebCenterPage("warn", c.warn, c.warnSoft, "隧道已断开", desc) {
        PrimaryButton("立即重试", {
            if (t.status == "down") TunnelEngine.reconnectNow(t.id)
            else TunnelEngine.startTunnel(t.id) { ok, msg ->
                AppStore.toast(if (ok) "隧道已启动" else (msg ?: "隧道启动失败"))
            }
        }, Modifier.widthIn(min = 200.dp), height = 42.dp)
    }
}

@Composable
private fun WebPendingPage(t: Tunnel) {
    val c = dmColors()
    Column(
        Modifier.fillMaxSize().background(c.bg),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        if (t.probe == "done") {
            DmIcon("server", c.text3, size = 34.dp)
            Spacer(Modifier.height(12.dp))
            DmText("该隧道不是网页服务", c.text2, 14.sp)
        } else {
            DmSpinner(c.accent, size = 26.dp)
            Spacer(Modifier.height(12.dp))
            DmText("正在探测服务类型", c.text2, 14.sp)
        }
    }
}

@Composable
private fun WebErrorPage(id: String, meta: WebTabMeta, t: Tunnel?) {
    val c = dmColors()
    val ctx = LocalContext.current
    val url = meta.url.trim().ifEmpty { AppStore.webTabBaseUrl(id) }
    WebCenterPage("warn", c.warn, c.warnSoft, "页面加载失败", meta.error) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            if (meta.detail.isNotBlank()) {
                DmText(
                    meta.detail.take(300), c.text3, 11.5.sp,
                    Modifier.widthIn(max = 420.dp).padding(bottom = 14.dp),
                    mono = true, lineHeight = 17.sp, align = TextAlign.Center
                )
            }
            PrimaryButton("重试", {
                if (t == null) {
                    AppStore.requestWebNav("reload")
                } else if (t.status == "up") {
                    AppStore.requestWebNav("reload")
                } else if (t.status == "down") {
                    TunnelEngine.reconnectNow(t.id)
                } else {
                    TunnelEngine.startTunnel(t.id) { ok, msg ->
                        AppStore.toast(if (ok) "隧道已启动" else (msg ?: "隧道启动失败"))
                    }
                }
            }, Modifier.widthIn(min = 200.dp), height = 42.dp)
            Spacer(Modifier.height(10.dp))
            PrimaryButton("在系统浏览器打开", {
                val ok = NetUtil.openExternal(ctx, url)
                AppStore.toast(if (ok) "已在系统浏览器中打开" else "无法打开系统浏览器")
            }, Modifier.widthIn(min = 200.dp), height = 42.dp, secondary = true)
        }
    }
}

@Composable
private fun WebDownBanner(t: Tunnel) {
    val c = dmColors()
    val n = t.retries.coerceAtLeast(1)
    val msg = if (t.retryEnabled && !t.retryPaused) "隧道重连中（第 " + n + " 次），页面可继续使用"
    else "隧道已断开，页面可继续使用"
    Row(
        Modifier.fillMaxWidth().background(c.warnSoft)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmText(msg, c.text, 12.5.sp, Modifier.weight(1f), maxLines = 2)
        Spacer(Modifier.width(8.dp))
        DmText(
            "立即重试", c.accent, 12.5.sp,
            Modifier.clip(RoundedCornerShape(8.dp))
                .noRippleClick(enabled = true, onClick = { TunnelEngine.reconnectNow(t.id) })
                .padding(horizontal = 6.dp, vertical = 4.dp),
            weight = FontWeight.Medium
        )
    }
}
@Composable
private fun WebKernelHint(active: String, major: Int, onDismiss: () -> Unit) {
    val c = dmColors()
    val ctx = LocalContext.current
    Row(
        Modifier.fillMaxWidth().background(c.warnSoft).padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmText(
            "系统 WebView 内核 Chromium " + major + " 偏旧，个别新版网页可能显示异常",
            c.text, 12.5.sp, Modifier.weight(1f), maxLines = 2
        )
        Spacer(Modifier.width(8.dp))
        DmText(
            "系统浏览器打开", c.accent, 12.5.sp,
            Modifier.clip(RoundedCornerShape(8.dp))
                .noRippleClick(enabled = true, onClick = {
                    val url = AppStore.webMeta[active]?.url?.trim().orEmpty()
                        .ifEmpty { AppStore.webTabBaseUrl(active) }
                    val ok = NetUtil.openExternal(ctx, url)
                    AppStore.toast(if (ok) "已在系统浏览器中打开" else "无法打开系统浏览器")
                })
                .padding(horizontal = 6.dp, vertical = 4.dp),
            weight = FontWeight.Medium
        )
        Spacer(Modifier.width(4.dp))
        DmText(
            "知道了", c.text2, 12.5.sp,
            Modifier.clip(RoundedCornerShape(8.dp))
                .noRippleClick(enabled = true, onClick = onDismiss)
                .padding(horizontal = 6.dp, vertical = 4.dp),
            weight = FontWeight.Medium
        )
    }
}
