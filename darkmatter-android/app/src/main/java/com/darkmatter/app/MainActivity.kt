package com.darkmatter.app

import android.app.Activity
import android.content.Context
import android.graphics.Color as AndroidColor
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.core.view.WindowCompat
import com.darkmatter.app.model.HB_DEFAULT
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.NetUtil
import com.darkmatter.app.ui.AddHostScreen
import com.darkmatter.app.ui.AddIntranetScreen
import com.darkmatter.app.ui.DetailScreen
import com.darkmatter.app.ui.DmTheme
import com.darkmatter.app.ui.DmText
import com.darkmatter.app.ui.DrawerPanel
import com.darkmatter.app.ui.HomeFab
import com.darkmatter.app.ui.HomeScreen
import com.darkmatter.app.ui.HostKeySheet
import com.darkmatter.app.ui.KeysScreen
import com.darkmatter.app.ui.PubKeyScreen
import com.darkmatter.app.ui.RulesScreen
import com.darkmatter.app.ui.SessionsScreen
import com.darkmatter.app.ui.SettingsScreen
import com.darkmatter.app.ui.SheetLayer
import com.darkmatter.app.ui.SidePanel
import com.darkmatter.app.ui.WebWorkspaceHost
import com.darkmatter.app.ui.dmColors
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

class MainActivity : ComponentActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val debuggable = (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
            // For test builds we also want CDP on release-signed installs; see verify flag.
            android.webkit.WebView.setWebContentsDebuggingEnabled(debuggable || VERIFY_WEBVIEW_DEBUG)
        } catch (_: Throwable) {}
        AppStore.init(applicationContext)
        AppStore.startUpdateCheck()
        try {
            if (AppStore.settings.keepAlive) {
                com.darkmatter.app.service.KeepAlive.ensureNotificationPermission(this)
            }
        } catch (_: Throwable) {}
        AppStore.online = try { NetUtil.isOnline(applicationContext) } catch (_: Throwable) { true }
        TunnelEngine.online = AppStore.online
        TunnelEngine.start()
        registerNetworkMonitor()

        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = AndroidColor.TRANSPARENT
        window.navigationBarColor = AndroidColor.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try { window.isNavigationBarContrastEnforced = false } catch (_: Throwable) {}
        }

        setContent {
            val themeMode = AppStore.settings.themeMode
            val systemDark = isSystemInDarkTheme()
            val dark = when (themeMode) {
                "light" -> false
                "dark" -> true
                else -> systemDark
            }
            DmTheme(themeMode) {
                val view = LocalView.current
                SideEffect {
                    val w = (view.context as? Activity)?.window ?: return@SideEffect
                    val ctrl = WindowCompat.getInsetsController(w, view)
                    ctrl.isAppearanceLightStatusBars = !dark
                    ctrl.isAppearanceLightNavigationBars = !dark
                }
                AppRoot()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        try { AppStore.reconcileUpdate() } catch (_: Throwable) {}
        try { TunnelEngine.resumeFromBackground() } catch (_: Throwable) {}
        try { com.darkmatter.app.ui.WebViewLifecycle.resumeAll() } catch (_: Throwable) {}
    }

    override fun onPause() {
        try { com.darkmatter.app.ui.WebViewLifecycle.pauseAll() } catch (_: Throwable) {}
        super.onPause()
    }

    private fun registerNetworkMonitor() {
        val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                mainHandler.post {
                    val online = try { NetUtil.isOnline(applicationContext) } catch (_: Throwable) { true }
                    AppStore.online = online
                    if (online) TunnelEngine.onNetworkAvailable()
                }
            }

            override fun onLost(network: Network) {
                mainHandler.post {
                    val online = try { NetUtil.isOnline(applicationContext) } catch (_: Throwable) { false }
                    AppStore.online = online
                    if (online) TunnelEngine.onNetworkAvailable() else TunnelEngine.onNetworkLost()
                }
            }
        }
        try {
            cm.registerDefaultNetworkCallback(cb)
            networkCallback = cb
        } catch (_: Throwable) {
        }
    }

    private fun unregisterNetworkMonitor() {
        val cb = networkCallback ?: return
        networkCallback = null
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.unregisterNetworkCallback(cb)
        } catch (_: Throwable) {}
    }

    override fun onDestroy() {
        unregisterNetworkMonitor()
        if (isFinishing) {
            try { com.darkmatter.app.service.KeepAlive.stop(applicationContext) } catch (_: Throwable) {}
            try { TunnelEngine.shutdown() } catch (_: Throwable) {}
        }
        super.onDestroy()
    }
}

@Composable
private fun AppRoot() {
    val c = dmColors()
    val density = LocalDensity.current
    val activity = LocalView.current.context as? ComponentActivity

    BackHandler(enabled = true) {
        when {
            AppStore.hostKeyPrompt != null -> AppStore.hostKeyPrompt = null
            AppStore.sheet.isNotEmpty() -> AppStore.closeSheet()
            !AppStore.wide && AppStore.drawerOpen -> AppStore.closeDrawer()
            AppStore.webOpen -> {
                if (AppStore.webCanBack) AppStore.requestWebNav("back") else AppStore.closeWebWorkspace()
            }
            AppStore.screen != AppStore.SCREEN_MAIN -> AppStore.back()
            else -> activity?.finish()
        }
    }

    Box(
        Modifier.fillMaxSize().background(c.bg)
            .onSizeChanged { sz ->
                val w = (sz.width / density.density).roundToInt()
                val h = (sz.height / density.density).roundToInt()
                if (w > 0 && h > 0) AppStore.updateWindow(w, h)
            }
    ) {
        Box(Modifier.fillMaxSize().systemBarsPadding()) {
            if (AppStore.webMounted && AppStore.webTabs.isNotEmpty()) {
                Box(Modifier.fillMaxSize().zIndex(if (AppStore.webOpen) 5f else -5f)) {
                    WebWorkspaceHost()
                }
            }

            Box(Modifier.fillMaxSize().zIndex(1f).background(c.bg)) {
                if (AppStore.wide) {
                    Row(Modifier.fillMaxSize()) {
                        SidePanel()
                        Box(Modifier.weight(1f).fillMaxHeight()) { ScreenRouter() }
                    }
                } else {
                    ScreenRouter()
                }
            }

            val fabVisible = !AppStore.wide &&
                AppStore.screen == AppStore.SCREEN_MAIN &&
                !AppStore.webOpen &&
                !AppStore.drawerOpen &&
                AppStore.sheet.isEmpty() &&
                AppStore.hostKeyPrompt == null &&
                (AppStore.tunnels.any { it.status == "up" && it.web != null } || AppStore.enabledIntranet().isNotEmpty())
            if (fabVisible) {
                Box(Modifier.fillMaxSize().zIndex(10f)) { HomeFab() }
            }

            if (!AppStore.wide && AppStore.drawerOpen) {
                Box(Modifier.fillMaxSize().zIndex(20f)) { DrawerPanel() }
            }

            if (AppStore.sheet.isNotEmpty()) {
                Box(Modifier.fillMaxSize().zIndex(30f)) { SheetLayer() }
            }

            if (AppStore.hostKeyPrompt != null) {
                Box(Modifier.fillMaxSize().zIndex(40f)) { HostKeySheet() }
            }

            ToastHost(Modifier.fillMaxSize().zIndex(50f))
        }
    }
}

@Composable
private fun ScreenRouter() {
    when (AppStore.screen) {
        AppStore.SCREEN_ADD_HOST -> AddHostScreen()
        AppStore.SCREEN_ADD_INTRANET -> AddIntranetScreen()
        AppStore.SCREEN_RULES -> RulesScreen()
        AppStore.SCREEN_DETAIL -> DetailScreen()
        AppStore.SCREEN_KEYS -> KeysScreen()
        AppStore.SCREEN_PUBKEY -> PubKeyScreen()
        AppStore.SCREEN_SETTINGS -> SettingsScreen()
        AppStore.SCREEN_SESSIONS -> SessionsScreen()
        else -> HomeScreen()
    }
}

@Composable
private fun ToastHost(modifier: Modifier) {
    val c = dmColors()
    val msg = AppStore.toastMsg
    val seq = AppStore.toastSeq
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(seq) {
        if (seq == 0) return@LaunchedEffect
        visible = true
        delay(3000)
        visible = false
    }
    if (!visible || msg.isEmpty()) return
    val maxW = (AppStore.windowWidth - 48).coerceAtLeast(160).dp
    Box(
        modifier.padding(start = 24.dp, end = 24.dp, bottom = 62.dp),
        contentAlignment = Alignment.BottomCenter
    ) {
        DmText(
            msg, c.toastFg, 13.5.sp,
            Modifier.widthIn(max = maxW)
                .clip(RoundedCornerShape(22.dp))
                .background(c.toastBg)
                .padding(horizontal = 18.dp, vertical = 10.dp),
            weight = FontWeight.Medium, maxLines = 3, lineHeight = 19.sp, align = TextAlign.Center
        )
    }
}

/** 仅本地验证构建临时置 true 以开放 chrome://inspect（CDP）；发布前必须为 false。 */
private const val VERIFY_WEBVIEW_DEBUG = false
