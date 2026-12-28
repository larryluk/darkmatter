package com.darkmatter.app.service

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.darkmatter.app.MainActivity
import com.darkmatter.app.R
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.AppStore

/**
 * Termux 风格的后台保活：
 * 只要存在已连接 / 重连中 / 连接中的隧道，就在应用进程里挂一个常驻、静默的前台服务通知；
 * 通知里可以一键持有 / 释放唤醒锁（PARTIAL_WAKE_LOCK + Wi-Fi Lock），或者“全部停止”强制断开。
 */
object KeepAlive {
    const val ACTION_SYNC = "com.darkmatter.app.action.KEEPALIVE_SYNC"
    const val ACTION_TOGGLE_WAKE = "com.darkmatter.app.action.KEEPALIVE_TOGGLE_WAKE"
    const val ACTION_STOP_ALL = "com.darkmatter.app.action.KEEPALIVE_STOP_ALL"

    const val CHANNEL_ID = "dm_keepalive"
    const val NOTIFICATION_ID = 4401

    private var lastKey: String = ""
    private var retryAt: Long = 0L

    fun activeTunnels(): List<Tunnel> {
        val busy = try { TunnelEngine.busyIds() } catch (_: Throwable) { emptySet() }
        return AppStore.tunnels.filter { t ->
            t.status == "up" ||
                (t.status == "down" && t.retryEnabled && !t.retryPaused) ||
                busy.contains(t.id)
        }
    }

    fun summary(active: List<Tunnel>, wake: Boolean): String {
        val up = active.count { it.status == "up" }
        val down = active.count { it.status == "down" }
        val starting = (active.size - up - down).coerceAtLeast(0)
        val parts = ArrayList<String>(3)
        if (up > 0) parts.add(up.toString() + " 条已连接")
        if (down > 0) parts.add(down.toString() + " 条重连中")
        if (starting > 0) parts.add(starting.toString() + " 条连接中")
        if (parts.isEmpty()) parts.add(active.size.toString() + " 条隧道运行中")
        val base = parts.joinToString(" · ")
        return if (wake) base + " · 保持唤醒" else base
    }

    /**
     * 同步前台服务状态。由主线程在隧道状态 / 设置变化时调用，
     * 内部按 “启用开关 + 活跃隧道数 + 已连接数 + 唤醒锁开关” 去重，不会每次都拉起服务。
     */
    @Synchronized
    fun sync() {
        val ctx = AppStore.contextOrNull() ?: return
        val svc = KeepAliveService.current
        val active = activeTunnels()
        val enabled = AppStore.settings.keepAlive
        val shouldRun = enabled && active.isNotEmpty()
        if (!shouldRun) {
            lastKey = ""
            retryAt = 0L
            svc?.refreshFromState()
            return
        }
        val key = active.size.toString() + ":" +
            active.count { it.status == "up" } + ":" +
            active.count { it.status == "down" } + ":" +
            AppStore.settings.keepAwake
        if (svc != null) {
            if (key == lastKey) return
            lastKey = key
            svc.refreshFromState()
            return
        }
        val now = System.currentTimeMillis()
        if (key == lastKey && now < retryAt) return
        lastKey = key
        retryAt = 0L
        try {
            ContextCompat.startForegroundService(
                ctx,
                Intent(ctx, KeepAliveService::class.java).setAction(ACTION_SYNC)
            )
        } catch (_: Throwable) {
            // Android 12+ 在后台启动前台服务可能被系统拒绝：保留 key 并 10 秒后再试。
            retryAt = now + 10_000L
        }
    }

    @Synchronized
    fun onServiceDestroyed() {
        lastKey = ""
        retryAt = 0L
    }

    /** 用户主动退出应用（Activity finish）时关闭常驻通知，下一轮进程内再需要时会重新拉起。 */
    @Synchronized
    fun stop(context: Context) {
        lastKey = ""
        retryAt = 0L
        try {
            context.stopService(Intent(context, KeepAliveService::class.java))
        } catch (_: Throwable) {
        }
    }

    fun ensureNotificationPermission(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        try {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            ) return
            (context as? Activity)?.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS), 9001
            )
        } catch (_: Throwable) {
        }
    }

    /**
     * 引导用户把本应用加入电池优化白名单（Termux 同样在持有唤醒锁时提示）。
     * 用户拒绝或系统不支持时静默忽略。
     */
    fun requestBatteryExemption(context: Context) {
        try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
            if (pm.isIgnoringBatteryOptimizations(context.packageName)) return
            val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
            i.data = Uri.parse("package:" + context.packageName)
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(i)
        } catch (_: Throwable) {
        }
    }
}

/**
 * 常驻前台服务（specialUse 类型）。生命周期与活跃隧道对齐：
 * 有隧道时启动/刷新通知，没有隧道、关闭保活开关或用户点“全部停止”时退出并释放唤醒锁。
 */
class KeepAliveService : Service() {

    companion object {
        @Volatile
        var current: KeepAliveService? = null
            private set

        private const val WAKE_TAG = "darkmatter:keepalive-wakelock"
        private const val WIFI_TAG = "darkmatter:keepalive-wifi"
        private var batteryPrompted = false
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var foregroundShown = false
    private var mustShowForeground = false
    private var stopping = false

    override fun onCreate() {
        super.onCreate()
        current = this
        AppStore.init(applicationContext)
        ensureChannel()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == KeepAlive.ACTION_SYNC) {
            mustShowForeground = true
            stopping = false
        }
        when (action) {
            KeepAlive.ACTION_TOGGLE_WAKE -> toggleWake()
            KeepAlive.ACTION_STOP_ALL -> {
                stopAllTunnels()
                shutdownInternal()
                return START_NOT_STICKY
            }
        }
        refreshFromState()
        return START_NOT_STICKY
    }

    /** 应用内状态变化（隧道 / 设置）时在主线程调用。 */
    fun refreshFromState() {
        if (stopping) return
        val active = KeepAlive.activeTunnels()
        if (!AppStore.settings.keepAlive || active.isEmpty()) {
            shutdownInternal()
            return
        }
        val wake = AppStore.settings.keepAwake
        applyWakeLocks(wake)
        if (wake) maybeRequestBatteryExemption()
        if (!postForeground(active, wake)) {
            shutdownInternal()
        }
    }

    private fun toggleWake() {
        val next = !AppStore.settings.keepAwake
        AppStore.updateSettings(AppStore.settings.copy(keepAwake = next))
        if (next) maybeRequestBatteryExemption()
    }

    private fun stopAllTunnels() {
        try { TunnelEngine.stopAllActive() } catch (_: Throwable) {}
        if (AppStore.settings.keepAwake) {
            AppStore.updateSettings(AppStore.settings.copy(keepAwake = false))
        }
    }

    private fun postForeground(active: List<Tunnel>, wake: Boolean): Boolean {
        val notification = buildNotification(active, wake, "")
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    KeepAlive.NOTIFICATION_ID, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(KeepAlive.NOTIFICATION_ID, notification)
            }
            foregroundShown = true
            mustShowForeground = false
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun shutdownInternal() {
        stopping = true
        applyWakeLocks(false)
        if (mustShowForeground && !foregroundShown) {
            // 以 startForegroundService 启动的服务必须先调用 startForeground 才能安全退出。
            try {
                val n = buildNotification(emptyList(), false, "正在停止后台保活")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    startForeground(
                        KeepAlive.NOTIFICATION_ID, n,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                    )
                } else {
                    startForeground(KeepAlive.NOTIFICATION_ID, n)
                }
                foregroundShown = true
            } catch (_: Throwable) {
            }
            mustShowForeground = false
        }
        if (foregroundShown) {
            try { stopForeground(STOP_FOREGROUND_REMOVE) } catch (_: Throwable) {}
            foregroundShown = false
        }
        stopSelf()
    }

    private fun ensureChannel() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(KeepAlive.CHANNEL_ID) != null) return
        val ch = NotificationChannel(
            KeepAlive.CHANNEL_ID,
            "后台保活",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "隧道运行期间保持连接的前台服务通知"
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        nm.createNotificationChannel(ch)
    }

    private fun buildNotification(active: List<Tunnel>, wake: Boolean, overrideText: String): Notification {
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val wakePi = PendingIntent.getService(
            this, 1,
            Intent(this, KeepAliveService::class.java).setAction(KeepAlive.ACTION_TOGGLE_WAKE),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopPi = PendingIntent.getService(
            this, 2,
            Intent(this, KeepAliveService::class.java).setAction(KeepAlive.ACTION_STOP_ALL),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val text = if (overrideText.isNotEmpty()) overrideText else KeepAlive.summary(active, wake)
        val b = NotificationCompat.Builder(this, KeepAlive.CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_dm_pulse)
            .setColor(0xFF2F6FF0.toInt())
            .setContentTitle("暗物质")
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setShowWhen(false)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(if (wake) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_LOW)
            .addAction(R.drawable.ic_dm_pulse, if (wake) "释放唤醒" else "保持唤醒", wakePi)
            .addAction(R.drawable.ic_dm_stop, "全部停止", stopPi)
        if (active.isNotEmpty()) {
            b.setStyle(NotificationCompat.BigTextStyle().bigText(text))
        }
        return b.build()
    }

    @SuppressLint("WakelockTimeout")
    @Suppress("DEPRECATION")
    private fun applyWakeLocks(hold: Boolean) {
        if (hold) {
            try {
                var wl = wakeLock
                if (wl == null) {
                    val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                    wl = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_TAG)
                    wl?.setReferenceCounted(false)
                    wakeLock = wl
                }
                if (wl != null && !wl.isHeld) wl.acquire()
            } catch (_: Throwable) {
            }
            try {
                var l = wifiLock
                if (l == null) {
                    val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                    l = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, WIFI_TAG)
                    l?.setReferenceCounted(false)
                    wifiLock = l
                }
                if (l != null && !l.isHeld) l.acquire()
            } catch (_: Throwable) {
            }
        } else {
            try { wakeLock?.let { if (it.isHeld) it.release() } } catch (_: Throwable) {}
            try { wifiLock?.let { if (it.isHeld) it.release() } } catch (_: Throwable) {}
        }
    }

    private fun maybeRequestBatteryExemption() {
        if (batteryPrompted) return
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null && pm.isIgnoringBatteryOptimizations(packageName)) return
            batteryPrompted = true
            val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
            i.data = Uri.parse("package:" + packageName)
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(i)
        } catch (_: Throwable) {
            batteryPrompted = true
        }
    }

    override fun onDestroy() {
        applyWakeLocks(false)
        if (current === this) current = null
        KeepAlive.onServiceDestroyed()
        super.onDestroy()
    }
}
