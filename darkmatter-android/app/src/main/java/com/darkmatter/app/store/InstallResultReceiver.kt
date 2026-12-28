package com.darkmatter.app.store

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.widget.Toast

/**
 * 接收 PackageInstaller session 的安装结果广播（manifest 中静态声明，exported=false）。
 * 成功：清理 ready 并尝试重新拉起应用；失败：清理 session 并 toast「安装失败：…」。
 */
class InstallResultReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_INSTALL_RESULT = "com.darkmatter.app.action.INSTALL_RESULT"
        const val EXTRA_SESSION_ID = "com.darkmatter.app.extra.SESSION_ID"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        if (intent.action != ACTION_INSTALL_RESULT) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE).orEmpty()
        val sessionId = intent.getIntExtra(
            PackageInstaller.EXTRA_SESSION_ID,
            intent.getIntExtra(EXTRA_SESSION_ID, -1)
        )
        when (status) {
            PackageInstaller.STATUS_SUCCESS -> {
                UpdateManager.onInstallSuccess(app)
                try { Toast.makeText(app, "安装完成", Toast.LENGTH_SHORT).show() } catch (_: Throwable) {}
            }
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                // 需求了用户操作（极端情况下系统仍要求二次确认）：拉起系统确认界面
                val confirm: Intent? = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm != null) {
                    try {
                        confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        app.startActivity(confirm)
                    } catch (_: Throwable) {
                        try { Toast.makeText(app, "安装失败：无法打开安装确认", Toast.LENGTH_LONG).show() } catch (_: Throwable) {}
                    }
                }
            }
            else -> {
                UpdateManager.onInstallFailure(app, sessionId, message)
                val reason = message.trim().take(80).ifEmpty { statusLabel(status) }
                Handler(Looper.getMainLooper()).post {
                    try { Toast.makeText(app, "安装失败：" + reason, Toast.LENGTH_LONG).show() } catch (_: Throwable) {}
                }
            }
        }
    }

    private fun statusLabel(status: Int): String = when (status) {
        PackageInstaller.STATUS_FAILURE_BLOCKED -> "安装被阻止"
        PackageInstaller.STATUS_FAILURE_ABORTED -> "安装被中止"
        PackageInstaller.STATUS_FAILURE_INVALID -> "安装包无效"
        PackageInstaller.STATUS_FAILURE_CONFLICT -> "与已安装版本冲突"
        PackageInstaller.STATUS_FAILURE_STORAGE -> "存储空间不足"
        PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "与当前系统不兼容"
        else -> "安装被取消或失败"
    }
}
