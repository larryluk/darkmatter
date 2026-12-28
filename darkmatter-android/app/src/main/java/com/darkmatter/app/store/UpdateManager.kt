package com.darkmatter.app.store

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.widget.Toast
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Calendar
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 应用内更新（Android）：
 * - 应用启动时按本地日历日最多自动检查一次（手动检查不受限制）；
 * - GET releases/latest/download/update.json（防缓存 + 跟随 302）→ 解析 platforms.android；
 * - 有更新则静默下载 APK 到 filesDir/updates/（.part → rename），校验 size + sha256 通过才置 ready；
 * - 状态持久化到 filesDir/update-state.json；安装后（或启动/返回时）发现已安装版本 >= ready 则清理；
 * - 点击“立即更新”走 PackageInstaller session（未授予未知来源安装权限时先引导到系统设置）。
 * 所有对 AppStore Compose state 的写入都 post 到主线程。
 */
object UpdateManager {
    const val MANIFEST_URL = "https://github.com/larryluk/darkmatter/releases/latest/download/update.json"
    private const val STATE_FILE = "update-state.json"
    private const val UPDATES_DIR = "updates"
    private const val MAX_REDIRECTS = 5
    private const val CONNECT_TIMEOUT_MS = 15000
    private const val READ_TIMEOUT_MS = 20000
    private const val MAX_MANIFEST_BYTES = 512 * 1024
    private const val MAX_APK_BYTES = 300L * 1024 * 1024

    private data class State(
        val lastCheckAt: Long = 0L,
        val readyVersion: String = "",
        val readyVersionCode: Int = 0,
        val readyFile: String = "",
        val readySha256: String = "",
        val notes: String = ""
    )

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor { r -> Thread(r, "dm-update").apply { isDaemon = true } }
    private val busy = AtomicBoolean(false)
    private val installing = AtomicBoolean(false)

    // ------------------------------------------------------------ entry points

    /** 应用启动：恢复已持久化的 ready，并在当天尚未检查时后台静默检查。 */
    fun onAppStart(ctx: Context) {
        val app = ctx.applicationContext
        io.execute {
            try { restoreReady(app) } catch (_: Throwable) {}
            val st = try { readState(app) } catch (_: Throwable) { State() }
            if (checkedToday(st.lastCheckAt)) return@execute
            if (!busy.compareAndSet(false, true)) return@execute
            main.post { AppStore.applyUpdateState(error = "", checking = true) }
            try {
                checkBlocking(app, manual = false)
            } catch (_: Throwable) {
                main.post { AppStore.applyUpdateState(error = "检查更新失败") }
            } finally {
                main.post { AppStore.applyUpdateState(checking = false, downloading = false) }
                busy.set(false)
            }
        }
    }

    /** 点击“检查更新”：强制检查（不受当天限制）。 */
    fun check(ctx: Context, manual: Boolean) {
        val app = ctx.applicationContext
        if (!busy.compareAndSet(false, true)) return
        main.post { AppStore.applyUpdateState(error = "", checking = true) }
        io.execute {
            try {
                checkBlocking(app, manual = manual)
            } catch (_: Throwable) {
                main.post { AppStore.applyUpdateState(error = "检查更新失败") }
            } finally {
                main.post { AppStore.applyUpdateState(checking = false, downloading = false) }
                busy.set(false)
            }
        }
    }

    /** 每次 onResume 调用：若已安装版本 >= ready 版本（例如刚安装完返回），清理 ready。 */
    fun reconcileInstalled(ctx: Context) {
        val app = ctx.applicationContext
        io.execute {
            try {
                val st = readState(app)
                if (st.readyVersion.isBlank()) return@execute
                val (curName, curCode) = installedVersion(app)
                if (!UpdateLogic.isNewer(st.readyVersion, st.readyVersionCode, curName, curCode)) {
                    clearReady(app, st)
                    main.post { AppStore.applyUpdateState(ready = false, version = "", notes = "") }
                }
            } catch (_: Throwable) {}
        }
    }

    // ------------------------------------------------------------ restore / reconcile

    private fun restoreReady(app: Context) {
        val st = readState(app)
        if (st.readyVersion.isBlank()) return
        val (curName, curCode) = installedVersion(app)
        val file = readyFileOrNull(st)
        val newer = UpdateLogic.isNewer(st.readyVersion, st.readyVersionCode, curName, curCode)
        val valid = newer && file != null && file.isFile && file.length() > 0 &&
            st.readySha256.isNotBlank() && sha256Hex(file).equals(st.readySha256, ignoreCase = true)
        if (valid && file != null) {
            main.post { AppStore.applyUpdateState(ready = true, version = st.readyVersion, notes = st.notes, error = "") }
        } else {
            clearReady(app, st)
            main.post { AppStore.applyUpdateState(ready = false, version = "", notes = "") }
        }
    }

    /** 删除已下载文件并清空 ready 字段，保留 lastCheckAt。 */
    private fun clearReady(app: Context, st: State) {
        val f = readyFileOrNull(st) ?: st.readyFile.takeIf { it.isNotBlank() }?.let { File(it) }
        try { if (f != null && f.isFile) f.delete() } catch (_: Throwable) {}
        cleanUpdatesDir(app)
        writeState(app, st.copy(readyVersion = "", readyVersionCode = 0, readyFile = "", readySha256 = "", notes = ""))
    }

    // ------------------------------------------------------------ check

    /** 必须在 io 线程调用。 */
    private fun checkBlocking(app: Context, manual: Boolean) {
        val st = readState(app)
        val now = System.currentTimeMillis() / 1000L
        val (curName, curCode) = installedVersion(app)
        val manifestUrl = MANIFEST_URL + (if (MANIFEST_URL.contains("?")) "&" else "?") + "t=" + System.currentTimeMillis()
        val json = httpGetText(manifestUrl)
        val remote = UpdateLogic.parseManifest(json) ?: throw IOException("invalid update manifest")

        if (!UpdateLogic.isNewer(remote.version, remote.versionCode, curName, curCode)) {
            // 无更新：记录 lastCheckAt，清除旧 ready
            clearReady(app, st.copy(lastCheckAt = now))
            main.post {
                AppStore.applyUpdateState(ready = false, version = "", notes = "", error = "", downloading = false)
                if (manual) AppStore.toast("当前已是最新版本")
            }
            return
        }

        // 有更新：若已下载并校验过同版本，直接复用
        val existing = readyFileOrNull(st)
        val reusable = existing != null && st.readyVersion == remote.version &&
            (st.readyVersionCode == 0 || remote.versionCode == 0 || st.readyVersionCode == remote.versionCode) &&
            existing.isFile && existing.length() == remote.size &&
            st.readySha256.isNotBlank() && st.readySha256.equals(remote.sha256, ignoreCase = true)
        val timed = st.copy(lastCheckAt = now)
        if (reusable && existing != null) {
            writeState(app, timed)
            main.post { AppStore.applyUpdateState(ready = true, version = st.readyVersion.ifBlank { remote.version }, notes = st.notes.ifBlank { remote.notes }, error = "") }
            return
        }

        // 先记录检查时间并清掉旧 ready，再静默下载新包
        writeState(app, timed.copy(readyVersion = "", readyVersionCode = 0, readyFile = "", readySha256 = "", notes = ""))
        cleanUpdatesDir(app)
        main.post { AppStore.applyUpdateState(ready = false, version = "", notes = "", downloading = true, error = "") }

        val dir = updatesDir(app)
        val safeVersion = remote.version.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val target = File(dir, "DarkMatter-" + safeVersion + "-android.apk")
        val part = File(dir, target.name + ".part")
        try {
            downloadTo(remote.url, part)
            if (part.length() != remote.size) {
                throw IOException("size mismatch: " + part.length() + " != " + remote.size)
            }
            val digest = sha256Hex(part)
            if (!digest.equals(remote.sha256, ignoreCase = true)) {
                throw IOException("sha256 mismatch")
            }
            if (target.exists() && !target.delete()) throw IOException("cannot replace old apk")
            if (!part.renameTo(target)) throw IOException("rename failed")
            val ready = readState(app).copy(
                lastCheckAt = now,
                readyVersion = remote.version,
                readyVersionCode = remote.versionCode,
                readyFile = target.absolutePath,
                readySha256 = digest,
                notes = remote.notes
            )
            writeState(app, ready)
            main.post {
                AppStore.applyUpdateState(ready = true, version = remote.version, notes = remote.notes, downloading = false, error = "")
            }
        } catch (_: Throwable) {
            // 下载/校验失败：删除临时文件，不置 ready，不提示红点
            try { part.delete() } catch (_: Throwable) {}
            try { target.delete() } catch (_: Throwable) {}
            main.post { AppStore.applyUpdateState(ready = false, version = "", notes = "", downloading = false, error = "更新下载失败，请稍后重试") }
        }
    }

    // ------------------------------------------------------------ install

    /** 点击“立即更新”：权限检查 → PackageInstaller session 安装。 */
    fun install(ctx: Context) {
        val app = ctx.applicationContext
        if (!installing.compareAndSet(false, true)) return
        io.execute {
            try {
                val st = readState(app)
                val file = readyFileOrNull(st)
                if (st.readyVersion.isBlank() || file == null || !file.isFile) {
                    main.post { AppStore.toast("请先检查更新并下载安装包") }
                    return@execute
                }
                if (st.readySha256.isNotBlank() && !sha256Hex(file).equals(st.readySha256, ignoreCase = true)) {
                    clearReady(app, st)
                    main.post {
                        AppStore.applyUpdateState(ready = false, version = "", notes = "", error = "更新文件校验失败")
                        AppStore.toast("更新文件校验失败，请重新检查更新")
                    }
                    return@execute
                }
                if (!app.packageManager.canRequestPackageInstalls()) {
                    main.post {
                        try {
                            val i = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + app.packageName))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            app.startActivity(i)
                            AppStore.toast("请开启「允许安装未知应用」，返回后再次点击「立即更新」")
                        } catch (_: Throwable) {
                            AppStore.toast("无法打开安装权限设置")
                        }
                    }
                    return@execute
                }
                startInstallSession(app, file)
            } catch (e: Throwable) {
                val msg = e.message?.trim()?.take(80)?.ifEmpty { null } ?: "未知错误"
                main.post {
                    AppStore.applyUpdateState(error = "安装失败：" + msg)
                    AppStore.toast("安装失败：" + msg)
                }
            } finally {
                installing.set(false)
            }
        }
    }

    private fun startInstallSession(app: Context, file: File) {
        val installer = app.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        try { params.setSize(file.length()) } catch (_: Throwable) {}
        val sessionId = installer.createSession(params)
        try {
            val session = installer.openSession(sessionId)
            try {
                session.openWrite("base.apk", 0, file.length()).use { out ->
                    file.inputStream().use { input -> input.copyTo(out, 64 * 1024) }
                    session.fsync(out)
                }
                val resultIntent = Intent(app, InstallResultReceiver::class.java)
                    .setAction(InstallResultReceiver.ACTION_INSTALL_RESULT)
                    .putExtra(InstallResultReceiver.EXTRA_SESSION_ID, sessionId)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
                val pending = PendingIntent.getBroadcast(app, sessionId, resultIntent, flags)
                session.commit(pending.intentSender)
            } catch (e: Throwable) {
                try { session.abandon() } catch (_: Throwable) {}
                throw e
            } finally {
                try { session.close() } catch (_: Throwable) {}
            }
        } catch (e: Throwable) {
            try { installer.abandonSession(sessionId) } catch (_: Throwable) {}
            throw e
        }
    }

    /** 安装结果广播 STATUS_SUCCESS：清 ready，并尝试重新拉起应用。 */
    fun onInstallSuccess(ctx: Context) {
        val app = ctx.applicationContext
        io.execute {
            try {
                val st = readState(app)
                clearReady(app, st)
                main.post { AppStore.applyUpdateState(ready = false, version = "", notes = "", error = "") }
            } catch (_: Throwable) {}
        }
        main.post {
            try {
                val i = app.packageManager.getLaunchIntentForPackage(app.packageName)
                if (i != null) {
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    app.startActivity(i)
                } else {
                    Toast.makeText(app, "安装完成，请重新打开应用", Toast.LENGTH_LONG).show()
                }
            } catch (_: Throwable) {
                try { Toast.makeText(app, "安装完成，请重新打开应用", Toast.LENGTH_LONG).show() } catch (_: Throwable) {}
            }
        }
    }

    /** 安装失败：清理 session；错误文案由接收器 / 调用方 toast。 */
    fun onInstallFailure(ctx: Context, sessionId: Int, message: String) {
        val app = ctx.applicationContext
        io.execute {
            if (sessionId >= 0) {
                try { app.packageManager.packageInstaller.abandonSession(sessionId) } catch (_: Throwable) {}
            }
        }
        val reason = message.trim().take(80).ifEmpty { "安装被取消或失败" }
        main.post { AppStore.applyUpdateState(error = "安装失败：" + reason) }
    }

    // ------------------------------------------------------------ state persistence

    private fun stateFile(ctx: Context): File = File(ctx.filesDir, STATE_FILE)

    private fun readState(ctx: Context): State {
        return try {
            val f = stateFile(ctx)
            if (!f.isFile) return State()
            val o = JSONObject(f.readText(Charsets.UTF_8))
            State(
                lastCheckAt = o.optLong("lastCheckAt", 0L),
                readyVersion = o.optString("readyVersion", ""),
                readyVersionCode = o.optInt("readyVersionCode", 0),
                readyFile = o.optString("readyFile", ""),
                readySha256 = o.optString("readySha256", ""),
                notes = o.optString("notes", "")
            )
        } catch (_: Throwable) {
            State()
        }
    }

    @Synchronized
    private fun writeState(ctx: Context, st: State) {
        try {
            val o = JSONObject().apply {
                put("lastCheckAt", st.lastCheckAt)
                put("readyVersion", st.readyVersion)
                put("readyVersionCode", st.readyVersionCode)
                put("readyFile", st.readyFile)
                put("readySha256", st.readySha256)
                put("notes", st.notes)
            }
            val f = stateFile(ctx)
            val tmp = File(f.parentFile, STATE_FILE + ".tmp")
            tmp.writeText(o.toString(), Charsets.UTF_8)
            if (f.exists()) f.delete()
            if (!tmp.renameTo(f)) {
                f.writeText(o.toString(), Charsets.UTF_8)
                try { tmp.delete() } catch (_: Throwable) {}
            }
        } catch (_: Throwable) {}
    }

    // ------------------------------------------------------------ helpers

    private fun updatesDir(ctx: Context): File = File(ctx.filesDir, UPDATES_DIR).apply { try { mkdirs() } catch (_: Throwable) {} }

    private fun cleanUpdatesDir(ctx: Context) {
        try {
            val dir = updatesDir(ctx)
            dir.listFiles()?.forEach { f -> try { if (f.isFile) f.delete() } catch (_: Throwable) {} }
        } catch (_: Throwable) {}
    }

    private fun readyFileOrNull(st: State): File? {
        if (st.readyFile.isBlank()) return null
        val f = File(st.readyFile)
        return if (f.isFile) f else null
    }

    private fun installedVersion(ctx: Context): Pair<String, Int> {
        return try {
            val pi = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
            val name = pi.versionName?.takeIf { it.isNotBlank() } ?: AppStore.APP_VERSION
            val code = pi.longVersionCode.toInt()
            name to code
        } catch (_: Throwable) {
            AppStore.APP_VERSION to 0
        }
    }

    private fun checkedToday(lastCheckAt: Long): Boolean {
        if (lastCheckAt <= 0L) return false
        val a = Calendar.getInstance().apply { timeInMillis = lastCheckAt * 1000L }
        val b = Calendar.getInstance()
        return a.get(Calendar.YEAR) == b.get(Calendar.YEAR) && a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR)
    }

    private fun openRemote(url: String, accept: String): HttpURLConnection {
        var current = URL(url)
        var redirects = 0
        while (true) {
            val conn = current.openConnection() as HttpURLConnection
            conn.requestMethod = "GET"
            conn.connectTimeout = CONNECT_TIMEOUT_MS
            conn.readTimeout = READ_TIMEOUT_MS
            conn.instanceFollowRedirects = false
            conn.useCaches = false
            conn.setRequestProperty("Cache-Control", "no-cache")
            conn.setRequestProperty("Pragma", "no-cache")
            conn.setRequestProperty("Accept", accept)
            conn.setRequestProperty("User-Agent", "DarkMatter-Android/" + AppStore.APP_VERSION)
            val code = conn.responseCode
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank() || redirects >= MAX_REDIRECTS) throw IOException("redirect failed (" + code + ")")
                current = URL(current, loc)
                redirects++
                continue
            }
            if (code != HttpURLConnection.HTTP_OK) {
                conn.disconnect()
                throw IOException("HTTP " + code)
            }
            return conn
        }
    }

    private fun httpGetText(url: String): String {
        val conn = openRemote(url, "application/json, */*")
        try {
            conn.inputStream.use { input ->
                val buf = ByteArrayOutputStream()
                val chunk = ByteArray(16 * 1024)
                while (true) {
                    val n = input.read(chunk)
                    if (n < 0) break
                    buf.write(chunk, 0, n)
                    if (buf.size() > MAX_MANIFEST_BYTES) throw IOException("manifest too large")
                }
                return String(buf.toByteArray(), Charsets.UTF_8)
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun downloadTo(url: String, dest: File) {
        val conn = openRemote(url, "application/octet-stream, */*")
        try {
            conn.inputStream.use { input ->
                FileOutputStream(dest).use { out ->
                    val chunk = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val n = input.read(chunk)
                        if (n < 0) break
                        out.write(chunk, 0, n)
                        total += n
                        if (total > MAX_APK_BYTES) throw IOException("apk too large")
                    }
                    out.flush()
                }
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun sha256Hex(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        val hex = "0123456789abcdef"
        val out = StringBuilder(64)
        for (b in md.digest()) {
            val v = b.toInt() and 0xFF
            out.append(hex[v ushr 4]).append(hex[v and 0x0F])
        }
        return out.toString()
    }
}
