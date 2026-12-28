package com.darkmatter.app.store

import org.json.JSONObject

/**
 * 应用内更新的纯逻辑（不依赖 Android 运行时，可在 JVM 上直接验证）：
 * 版本号比较与发布清单（update.json）解析。
 */
object UpdateLogic {
    /** update.json 中 platforms.android 的解析结果。 */
    data class RemoteInfo(
        val version: String,
        val versionCode: Int,
        val url: String,
        val sha256: String,
        val size: Long,
        val notes: String
    )

    @JvmStatic
    fun parseVersionName(v: String): List<Int> {
        val cleaned = v.trim().removePrefix("v").removePrefix("V")
        val parts = ArrayList<Int>()
        for (seg in cleaned.split(Regex("[^0-9]+"))) {
            if (seg.isEmpty()) continue
            val n = seg.toIntOrNull() ?: continue
            parts.add(n)
        }
        return parts
    }

    /** 语义化数字比较：1.1.10 > 1.1.9，缺位补 0（1.2 == 1.2.0）。返回正数表示 a 更新。 */
    @JvmStatic
    fun compareVersionNames(a: String, b: String): Int {
        val pa = parseVersionName(a)
        val pb = parseVersionName(b)
        val n = maxOf(pa.size, pb.size)
        for (i in 0 until n) {
            val va = if (i < pa.size) pa[i] else 0
            val vb = if (i < pb.size) pb[i] else 0
            if (va != vb) return if (va > vb) 1 else -1
        }
        return 0
    }

    /**
     * 是否有更新：versionCode 优先（双方都有且不同时以它为准），
     * 否则按版本名做语义化数字比较。
     */
    @JvmStatic
    fun isNewer(remoteVersion: String, remoteVersionCode: Int, currentVersion: String, currentVersionCode: Int): Boolean {
        if (remoteVersionCode > 0 && currentVersionCode > 0 && remoteVersionCode != currentVersionCode) {
            return remoteVersionCode > currentVersionCode
        }
        return compareVersionNames(remoteVersion, currentVersion) > 0
    }

    private fun str(o: JSONObject, key: String): String {
        val v = o.opt(key) ?: return ""
        if (v === JSONObject.NULL) return ""
        return v.toString().trim()
    }

    private fun longOf(o: JSONObject, key: String, fallback: Long): Long {
        val v = o.opt(key) ?: return fallback
        if (v === JSONObject.NULL) return fallback
        return when (v) {
            is Number -> v.toLong()
            else -> v.toString().trim().toLongOrNull() ?: fallback
        }
    }

    private fun intOf(o: JSONObject, key: String, fallback: Int): Int {
        val v = o.opt(key) ?: return fallback
        if (v === JSONObject.NULL) return fallback
        return when (v) {
            is Number -> v.toInt()
            else -> v.toString().trim().toIntOrNull() ?: fallback
        }
    }

    /**
     * 解析 update.json，取 platforms.android。
     * 必填：version（platforms.android.version 优先，回退顶层 version）、url、sha256（64 位 hex）、size > 0；
     * versionCode 与 notes 可缺省。
     */
    @JvmStatic
    fun parseManifest(json: String): RemoteInfo? {
        return try {
            val root = JSONObject(json)
            val platforms = root.optJSONObject("platforms") ?: return null
            val a = platforms.optJSONObject("android") ?: return null
            val version = str(a, "version").ifEmpty { str(root, "version") }
            val url = str(a, "url")
            val sha = str(a, "sha256").lowercase()
            val size = longOf(a, "size", -1L)
            val code = intOf(a, "versionCode", 0)
            val notes = str(a, "notes").ifEmpty { str(root, "notes") }
            if (version.isEmpty() || url.isEmpty() || size <= 0L) return null
            if (!Regex("^[0-9a-f]{64}$").matches(sha)) return null
            RemoteInfo(version, code, url, sha, size, notes)
        } catch (_: Throwable) {
            null
        }
    }
}
