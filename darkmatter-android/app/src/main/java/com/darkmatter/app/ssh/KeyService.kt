package com.darkmatter.app.ssh

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import com.darkmatter.app.model.KeyInfo
import com.darkmatter.app.model.today
import com.darkmatter.app.store.AppStore

class KeyException(message: String) : Exception(message)

object KeyService {
    private const val MAX_PEM_BYTES = 131072
    private val manager = SshManager()

    fun createKeyMaterial(name: String, bits: Int): KeyInfo {
        val n = name.trim()
        if (n.isEmpty()) throw KeyException("请填写密钥名称")
        val gen = try {
            manager.generateRsaKey(bits)
        } catch (e: Throwable) {
            throw KeyException(e.message ?: "生成密钥失败")
        }
        val info = KeyInfo(
            id = AppStore.newKeyId(), name = n, bits = gen.bits, origin = "应用内创建",
            date = today(), fingerprint = gen.fingerprint, publicKey = gen.publicKey,
            privateKey = gen.privateKey
        )
        return info
    }

    fun importKeyMaterial(name: String, pem: String): KeyInfo {
        val n = name.trim()
        if (n.isEmpty()) throw KeyException("请填写密钥名称")
        if (pem.trim().isEmpty()) throw KeyException("请粘贴私钥内容")
        val gen = try {
            manager.normalizeKey(pem)
        } catch (e: Throwable) {
            throw KeyException(e.message ?: "私钥格式不正确")
        }
        val info = KeyInfo(
            id = AppStore.newKeyId(), name = n, bits = gen.bits, origin = "导入",
            date = today(), fingerprint = gen.fingerprint, publicKey = gen.publicKey,
            privateKey = gen.privateKey
        )
        return info
    }

    fun deleteKey(id: String) {
        AppStore.removeKey(id)
    }

    fun copyPublic(context: Context, key: KeyInfo): Boolean {
        return try {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("公钥", key.publicKey))
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun copyText(context: Context, label: String, text: String): Boolean {
        return try {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText(label, text))
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun exportToUri(context: Context, uri: Uri, key: KeyInfo): Boolean {
        return try {
            context.contentResolver.openOutputStream(uri)?.use { out ->
                out.write(key.privateKey.toByteArray(Charsets.UTF_8))
                out.flush()
            } ?: return false
            true
        } catch (_: Throwable) {
            false
        }
    }

    data class PickedPem(val name: String, val text: String)

    fun readPickedPem(context: Context, uri: Uri): PickedPem {
        var display = ""
        try {
            context.contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0 && c.moveToFirst()) display = c.getString(idx) ?: ""
            }
        } catch (_: Throwable) {
        }
        val bytes = try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                val buf = java.io.ByteArrayOutputStream()
                val tmp = ByteArray(8192)
                var total = 0
                while (true) {
                    val n = input.read(tmp)
                    if (n < 0) break
                    total += n
                    if (total > MAX_PEM_BYTES) throw KeyException("私钥文件过大，请选择 128 KB 以内的 PEM 文件")
                    buf.write(tmp, 0, n)
                }
                buf.toByteArray()
            } ?: throw KeyException("无法读取选中的文件，请重试")
        } catch (e: KeyException) {
            throw e
        } catch (_: Throwable) {
            throw KeyException("无法读取选中的文件，请重试")
        }
        if (bytes.isEmpty()) throw KeyException("选中的文件内容为空")
        if (bytes.size > MAX_PEM_BYTES) throw KeyException("私钥文件过大，请选择 128 KB 以内的 PEM 文件")
        if (bytes.any { it == 0.toByte() }) throw KeyException("选中的不是文本格式的私钥文件")
        val text = String(bytes, Charsets.UTF_8).trim()
        if (text.isEmpty()) throw KeyException("选中的文件内容为空")
        val name = display.removeSuffix(".pem").removeSuffix(".PEM").trim()
        return PickedPem(name, text)
    }
}
