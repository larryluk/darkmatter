package com.darkmatter.app.ui

import android.os.Handler
import android.os.Looper
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.darkmatter.app.model.effectiveRemoteHost
import com.darkmatter.app.model.formatFingerprint
import com.darkmatter.app.model.intranetTabId
import com.darkmatter.app.model.isIntranetTabId
import com.darkmatter.app.ssh.KeyService
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.IntranetLogic
import com.darkmatter.app.store.IntranetSyncLogic
import com.darkmatter.app.store.NetUtil

@Composable
private fun SheetBackdrop(content: @Composable () -> Unit) {
    val c = dmColors()
    Box(
        Modifier.fillMaxSize().background(c.scrim).noRippleClick(enabled = true, onClick = { AppStore.closeSheet() }),
        contentAlignment = if (AppStore.wide) Alignment.Center else Alignment.BottomCenter
    ) {
        Box(Modifier.noRippleClick(enabled = true, onClick = {})) { content() }
    }
}

@Composable
private fun SheetShell(
    title: String, subtitle: String = "",
    content: @Composable () -> Unit
) {
    val c = dmColors()
    val wide = AppStore.wide
    val shape = if (wide) RoundedCornerShape(24.dp)
    else RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)
    val maxH = (AppStore.windowHeight.toFloat() * 0.86f).dp
    val widthMod = if (wide) Modifier.width(440.dp) else Modifier.fillMaxWidth()
    val padMod = if (wide) Modifier.padding(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 20.dp)
    else Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 30.dp)
    SheetBackdrop {
        Column(
            widthMod
                .heightIn(max = maxH)
                .clip(shape)
                .background(c.surface)
                .then(if (wide) Modifier.border(1.dp, c.line, shape) else Modifier)
                .then(padMod)
        ) {
            if (!wide) {
                Box(Modifier.align(Alignment.CenterHorizontally).padding(top = 4.dp, bottom = 14.dp)) {
                    Box(Modifier.size(36.dp, 4.dp).clip(RoundedCornerShape(2.dp)).background(c.line2))
                }
            }
            DmText(title, c.text, 18.sp, Modifier.padding(horizontal = 4.dp), weight = FontWeight.Medium, maxLines = 2)
            if (subtitle.isNotEmpty()) {
                Spacer(Modifier.height(4.dp))
                DmText(subtitle, c.text3, 12.5.sp, Modifier.padding(horizontal = 4.dp).padding(bottom = 12.dp), lineHeight = 18.sp)
            } else {
                Spacer(Modifier.height(10.dp))
            }
            Column(Modifier.fillMaxWidth().weight(1f, fill = false).verticalScroll(rememberScrollState())) {
                content()
            }
        }
    }
}

@Composable
private fun SheetLink(icon: String, text: String, danger: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) {
    val c = dmColors()
    val fg = when {
        !enabled -> c.text3
        danger -> c.danger
        else -> c.text
    }
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp)
            .noRippleClick(enabled = enabled, onClick = onClick)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmIcon(icon, if (!enabled) c.text3 else if (danger) c.danger else c.text2, size = 20.dp)
        Spacer(Modifier.width(10.dp))
        DmText(text, fg, 15.sp)
    }
}

@Composable
private fun SheetCard(content: @Composable () -> Unit) {
    DmCard { Column(Modifier.fillMaxWidth()) { content() } }
}

@Composable
private fun SheetDivider() {
    val c = dmColors()
    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
}

@Composable
private fun SheetButtons(
    primaryText: String, onPrimary: () -> Unit,
    secondaryText: String = "取消", danger: Boolean = false,
    enabled: Boolean = true
) {
    Row(Modifier.fillMaxWidth().padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        PrimaryButton(secondaryText, { AppStore.closeSheet() }, Modifier.weight(1f), secondary = true)
        PrimaryButton(primaryText, onPrimary, Modifier.weight(1f), enabled = enabled, danger = danger)
    }
}

@Composable
private fun SheetField(
    label: String, value: String, onChange: (String) -> Unit,
    placeholder: String = "", labelWidth: Dp = 76.dp, numeric: Boolean = false
) {
    val c = dmColors()
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmText(label, c.text2, 14.sp, Modifier.width(labelWidth), maxLines = 1)
        Box(Modifier.weight(1f).height(44.dp), contentAlignment = Alignment.CenterStart) {
            if (value.isEmpty()) DmText(placeholder, c.text3, 15.sp, maxLines = 1)
            BasicTextField(
                value = value,
                onValueChange = { if (!numeric || it.all { ch -> ch.isDigit() }) onChange(it) },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
                textStyle = TextStyle(color = c.text, fontSize = 15.sp),
                cursorBrush = SolidColor(c.accentSolid)
            )
        }
    }
}

@Composable
fun SheetLayer() {
    when (AppStore.sheet) {
        "keys" -> KeysSheet()
        "newkey" -> NewKeySheet()
        "import" -> ImportSheet()
        "tmore" -> TunnelMoreSheet()
        "hmore" -> HostMoreSheet()
        "deltunnel" -> DeleteTunnelSheet()
        "renametunnel" -> RenameTunnelSheet()
        "wmore" -> WebMoreSheet()
        "webservices" -> WebServicesSheet()
        "exportkey" -> ExportKeySheet()
        "clearcreds" -> ClearCredsSheet()
        "delkey" -> DeleteKeySheet()
        "delhost" -> DeleteHostSheet()
        "ihmore" -> IntranetHostMoreSheet()
        "intramore" -> IntranetMoreSheet()
        "delintranet" -> DeleteIntranetSheet()
        "syncresult" -> SyncResultSheet()
    }
}

@Composable
private fun KeysSheet() {
    val c = dmColors()
    SheetShell("选择密钥", "用私钥登录远程主机") {
        DmCard {
            if (AppStore.keys.isEmpty()) {
                Box(Modifier.fillMaxWidth().padding(14.dp)) {
                    DmText("还没有密钥，请先创建或导入", c.text3, 14.sp)
                }
            } else {
                Column(
                    Modifier.fillMaxWidth().heightIn(max = 330.dp).verticalScroll(rememberScrollState())
                ) {
                    AppStore.keys.forEachIndexed { i, k ->
                        if (i > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = 56.dp)
                                .noRippleClick(enabled = true, onClick = { AppStore.formKeyId = k.id; AppStore.closeSheet() })
                                .padding(horizontal = 14.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            RadioDot(AppStore.formKeyId == k.id)
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                DmText(k.name, c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1)
                                Spacer(Modifier.height(2.dp))
                                DmText("RSA " + k.bits + " · " + k.origin, c.text3, 12.sp, maxLines = 1)
                            }
                        }
                    }
                }
            }
        }
        Spacer(Modifier.height(12.dp))
        SheetCard {
            SheetLink("plus", "创建 RSA 密钥对") { AppStore.openSheet("newkey") }
            SheetDivider()
            SheetLink("up", "导入已有私钥") { AppStore.openSheet("import") }
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun NewKeySheet() {
    val c = dmColors()
    var name by remember { mutableStateOf("") }
    var bits by remember { mutableStateOf(3072) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    SheetShell("创建 RSA 密钥对", "私钥加密保存在系统凭据库，不会离开设备") {
        SheetCard {
            SheetField("名称", name, { name = it; if (error.isNotEmpty()) error = "" }, "例如 id_rsa_harmony")
            SheetDivider()
            Row(
                Modifier.fillMaxWidth().heightIn(min = 54.dp).padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmText("长度", c.text2, 14.sp, Modifier.width(76.dp), maxLines = 1)
                SegControl(
                    options = listOf(2048, 3072, 4096), selected = bits,
                    onSelect = { bits = it }, label = { it.toString() },
                    modifier = Modifier.weight(1f)
                )
            }
        }
        if (error.isNotEmpty()) {
            DmText(error, c.danger, 12.5.sp, Modifier.padding(start = 4.dp, top = 8.dp))
        }
        SheetButtons(
            primaryText = if (busy) "创建中…" else "创建",
            onPrimary = {
                if (busy) return@SheetButtons
                if (name.trim().isEmpty()) { error = "请填写密钥名称"; return@SheetButtons }
                busy = true; error = ""
                val nm = name.trim(); val b = bits
                Thread {
                    try {
                        val info = KeyService.createKeyMaterial(nm, b)
                        Handler(Looper.getMainLooper()).post {
                            AppStore.addKey(info)
                            AppStore.formKeyId = info.id
                            AppStore.selectKey(info.id)
                            AppStore.closeSheet()
                            AppStore.go(AppStore.SCREEN_PUBKEY)
                            AppStore.toast("密钥对已创建")
                            busy = false
                        }
                    } catch (e: Throwable) {
                        Handler(Looper.getMainLooper()).post {
                            error = e.message ?: "生成密钥失败"
                            busy = false
                        }
                    }
                }.start()
            },
            enabled = !busy
        )
    }
}

@Composable
private fun ImportSheet() {
    val c = dmColors()
    val ctx = LocalContext.current
    var name by remember { mutableStateOf("") }
    var pem by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        picking = false
        if (uri != null) {
            try {
                val picked = KeyService.readPickedPem(ctx, uri)
                if (name.isBlank()) name = picked.name
                pem = picked.text
                error = ""
                AppStore.toast("已读取私钥文件")
            } catch (e: Throwable) {
                error = e.message ?: "无法读取选中的文件，请重试"
            }
        }
    }
    SheetShell("导入私钥", "粘贴或从文件选择 OpenSSH / PEM 格式的私钥") {
        SheetCard {
            SheetField("名称", name, { name = it; if (error.isNotEmpty()) error = "" }, "例如 id_rsa_backup")
        }
        Spacer(Modifier.height(10.dp))
        DmText("私钥内容", c.text2, 14.sp, Modifier.padding(start = 4.dp, bottom = 6.dp))
        Box(
            Modifier.fillMaxWidth().height(116.dp).clip(RoundedCornerShape(12.dp)).background(c.surface2)
                .padding(10.dp)
        ) {
            if (pem.isEmpty()) {
                DmText("-----BEGIN OPENSSH PRIVATE KEY-----", c.text3, 12.sp, mono = true, lineHeight = 18.sp)
            }
            BasicTextField(
                value = pem,
                onValueChange = { pem = it; if (error.isNotEmpty()) error = "" },
                modifier = Modifier.fillMaxSize(),
                textStyle = TextStyle(color = c.text, fontSize = 12.sp, fontFamily = FontFamily.Monospace, lineHeight = 18.sp),
                cursorBrush = SolidColor(c.accentSolid)
            )
        }
        Spacer(Modifier.height(8.dp))
        SheetCard {
            SheetLink("folder", if (picking) "正在读取…" else "从文件选择私钥文件") {
                if (!picking && !busy) {
                    picking = true
                    try { picker.launch(arrayOf("*/*")) } catch (_: Throwable) { picking = false; error = "无法读取选中的文件，请重试" }
                }
            }
        }
        if (error.isNotEmpty()) {
            DmText(error, c.danger, 12.5.sp, Modifier.padding(start = 4.dp, top = 8.dp))
        }
        SheetButtons(
            primaryText = if (busy) "导入中…" else "导入",
            onPrimary = {
                if (busy) return@SheetButtons
                if (name.trim().isEmpty()) { error = "请填写密钥名称"; return@SheetButtons }
                if (pem.trim().isEmpty()) { error = "请粘贴私钥内容"; return@SheetButtons }
                busy = true; error = ""
                val nm = name.trim(); val text = pem
                Thread {
                    try {
                        val info = KeyService.importKeyMaterial(nm, text)
                        Handler(Looper.getMainLooper()).post {
                            AppStore.addKey(info)
                            AppStore.formKeyId = info.id
                            AppStore.selectKey(info.id)
                            AppStore.closeSheet()
                            AppStore.go(AppStore.SCREEN_PUBKEY)
                            AppStore.toast("已导入密钥 " + info.name)
                            busy = false
                        }
                    } catch (e: Throwable) {
                        Handler(Looper.getMainLooper()).post {
                            error = e.message ?: "私钥格式不正确"
                            busy = false
                        }
                    }
                }.start()
            },
            enabled = !busy && !picking
        )
    }
}

@Composable
private fun TunnelMoreSheet() {
    val t = AppStore.tunnel(AppStore.currentTunnelId)
    if (t == null) { AppStore.closeSheet(); return }
    SheetShell("映射操作") {
        SheetCard {
            if (t.status == "up") {
                SheetLink("stop", "停止隧道") {
                    TunnelEngine.stopTunnel(t.id)
                    AppStore.closeSheet()
                    AppStore.toast("隧道已停止")
                }
            } else {
                SheetLink("play", "启动隧道") {
                    val wasDown = t.status == "down"
                    AppStore.closeSheet()
                    TunnelEngine.startTunnel(t.id) { ok, msg ->
                        if (ok) AppStore.toast(if (wasDown) "已重新连接" else "隧道已启动")
                        else AppStore.toast(msg ?: "隧道启动失败")
                    }
                }
            }
            SheetDivider()
            SheetLink("trash", "删除映射", danger = true) { AppStore.openSheet("deltunnel") }
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun HostMoreSheet() {
    val h = AppStore.currentHost() ?: AppStore.hosts.firstOrNull()
    if (h == null) { AppStore.closeSheet(); return }
    SheetShell(h.name, h.user + "@" + h.addr + ":" + h.port) {
        SheetCard {
            SheetLink("plus", "新建隧道") {
                AppStore.selectHost(h.id)
                AppStore.closeSheet()
                AppStore.go(AppStore.SCREEN_RULES)
            }
            SheetDivider()
            SheetLink("sliders", "编辑主机") {
                AppStore.editingHostId = h.id
                AppStore.closeSheet()
                AppStore.go(AppStore.SCREEN_ADD_HOST)
            }
            SheetDivider()
            SheetLink("trash", "删除主机和映射", danger = true) { AppStore.openSheet("delhost") }
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun RenameTunnelSheet() {
    val t = AppStore.tunnel(AppStore.currentTunnelId)
    if (t == null) { AppStore.closeSheet(); return }
    var name by remember(t.id) { mutableStateOf(t.name) }
    SheetShell("修改隧道名") {
        SheetCard {
            SheetField("隧道名", name, { name = it }, "选填，给这条隧道起个好记的名字")
        }
        SheetButtons("保存", {
            AppStore.renameTunnel(t.id, name)
            AppStore.closeSheet()
            AppStore.toast(if (name.trim().isEmpty()) "已清空隧道名" else "已保存隧道名")
        })
    }
}

@Composable
private fun IntranetHostMoreSheet() {
    val count = AppStore.enabledIntranet().size
    SheetShell("内网", if (count > 0) "$count 个网页服务" else "直接访问网页服务") {
        SheetCard {
            SheetLink("refresh", "同步网页服务", enabled = !AppStore.intranetSync.running) {
                AppStore.closeSheet()
                AppStore.openIntranetSync()
            }
            SheetDivider()
            SheetLink("plus", "添加网页服务") {
                AppStore.closeSheet()
                AppStore.go(AppStore.SCREEN_ADD_INTRANET)
            }
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun SyncResultSheet() {
    val c = dmColors()
    val st = AppStore.intranetSync
    val summary = if (st.finished && st.matched.isNotEmpty()) {
        IntranetSyncLogic.syncSummary(st.matched.size, st.added, st.updated)
    } else ""
    SheetShell("同步结果", summary) {
        DmCard {
            Column(Modifier.fillMaxWidth()) {
                if (st.matched.isEmpty()) {
                    Box(Modifier.fillMaxWidth().padding(14.dp)) {
                        DmText(
                            IntranetSyncLogic.syncResultEmptyText(st),
                            c.text3, 14.sp
                        )
                    }
                }
                st.matched.forEachIndexed { i, m ->
                    if (i > 0) SheetDivider()
                    val names = IntranetSyncLogic.intranetNamesForHost(m.hostId, AppStore.intranet, AppStore.tunnels)
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        DmIcon("server", c.text2, size = 20.dp)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            DmText(
                                m.hostName.trim().ifEmpty { "未知主机" },
                                c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1
                            )
                            Spacer(Modifier.height(1.dp))
                            DmText(
                                IntranetSyncLogic.matchSubtitle(m.ip, names),
                                c.text3, 12.5.sp, maxLines = 2
                            )
                        }
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            PrimaryButton("完成", { AppStore.closeSheet() }, Modifier.weight(1f), secondary = true)
            PrimaryButton("重新同步", { AppStore.openIntranetSync() }, Modifier.weight(1f))
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun IntranetMoreSheet() {
    val s = AppStore.intranet(AppStore.currentIntranetId)
    if (s == null) { AppStore.closeSheet(); return }
    val name = IntranetSyncLogic.intranetDisplayName(s, AppStore.tunnels)
    SheetShell(name, IntranetLogic.urlOf(s)) {
        SheetCard {
            SheetLink("trash", "删除", danger = true) { AppStore.openSheet("delintranet") }
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun DeleteIntranetSheet() {
    val s = AppStore.intranet(AppStore.currentIntranetId)
    if (s == null) { AppStore.closeSheet(); return }
    val name = IntranetSyncLogic.intranetDisplayName(s, AppStore.tunnels)
    SheetShell("删除内网网页？", "将删除「" + name + "」（" + IntranetLogic.urlOf(s) + "）的内网网页，且无法恢复") {
        SheetButtons("删除", {
            val id = s.id
            AppStore.closeSheet()
            AppStore.deleteIntranet(id)
            AppStore.toast("已删除内网网页")
        }, danger = true)
    }
}

@Composable
private fun DeleteTunnelSheet() {
    val t = AppStore.tunnel(AppStore.currentTunnelId)
    if (t == null) { AppStore.closeSheet(); return }
    SheetShell(
        "删除映射？",
        "远程 " + effectiveRemoteHost(t.rhost) + ":" + t.rp + " → 本地 :" + t.lp + " 的映射将被删除，且无法恢复"
    ) {
        SheetButtons("删除", {
            TunnelEngine.deleteTunnel(t.id)
            AppStore.closeSheet()
            AppStore.back()
            AppStore.toast("已删除映射")
        }, danger = true)
    }
}

private fun webUrlOf(id: String): String {
    val m = AppStore.webMeta[id]
    val live = m?.url?.trim().orEmpty()
    return if (live.isNotEmpty()) live else AppStore.webTabBaseUrl(id)
}

@Composable
private fun WebMoreSheet() {
    val ctx = LocalContext.current
    val id = if (AppStore.webActiveTab.isNotEmpty()) AppStore.webActiveTab else AppStore.currentTunnelId
    SheetShell("网页服务") {
        SheetCard {
            SheetLink("back", "后退", enabled = AppStore.webCanBack) {
                if (AppStore.webCanBack) { AppStore.requestWebNav("back"); AppStore.closeSheet() }
            }
            SheetDivider()
            SheetLink("arrow", "前进", enabled = AppStore.webCanFwd) {
                if (AppStore.webCanFwd) { AppStore.requestWebNav("fwd"); AppStore.closeSheet() }
            }
            SheetDivider()
            SheetLink("close", "关闭当前标签") {
                val target = id
                AppStore.closeSheet()
                if (target.isNotEmpty()) AppStore.closeWebTab(target)
            }
            SheetDivider()
            SheetLink("ext", "在系统浏览器中打开") {
                val url = if (id.isNotEmpty()) webUrlOf(id) else "http://127.0.0.1/"
                val ok = NetUtil.openExternal(ctx, url)
                AppStore.toast(if (ok) "已在系统浏览器中打开" else "无法打开系统浏览器")
                AppStore.closeSheet()
            }
            SheetDivider()
            SheetLink("copy", "复制链接") {
                val url = if (id.isNotEmpty()) webUrlOf(id) else "http://127.0.0.1/"
                val ok = KeyService.copyText(ctx, "链接", url)
                AppStore.toast(if (ok) "已复制链接" else "复制失败")
                AppStore.closeSheet()
            }
            SheetDivider()
            if (!isIntranetTabId(id)) {
                SheetLink("link", "查看隧道详情") {
                    AppStore.closeSheet()
                    AppStore.closeWebWorkspace()
                    if (id.isNotEmpty()) { AppStore.selectTunnel(id); AppStore.go(AppStore.SCREEN_DETAIL) }
                }
                SheetDivider()
            }
            SheetLink("back", "返回隧道列表") {
                AppStore.closeSheet()
                AppStore.closeWebWorkspace()
                AppStore.resetHome()
            }
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun WebServicesSheet() {
    val c = dmColors()
    SheetShell("网页服务", "选择要打开的服务，标签会常驻在网页工作区") {
        SheetCard {
            val list = AppStore.connectedWebTunnels()
            val intranetList = AppStore.enabledIntranet()
            if (list.isEmpty() && intranetList.isEmpty()) {
                Box(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
                    DmText("没有已连接的网页服务", c.text3, 15.sp)
                }
            } else {
                list.forEachIndexed { i, t ->
                    if (i > 0) SheetDivider()
                    val opened = AppStore.webTabs.contains(t.id)
                    val title = AppStore.webTabTitle(t.id)
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 70.dp)
                            .noRippleClick(enabled = true, onClick = { AppStore.closeSheet(); AppStore.openWebTab(t.id) })
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        WebThumb(title, "127.0.0.1:" + t.lp, opened)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            DmText(title, c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1)
                            Spacer(Modifier.height(3.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                DmText("127.0.0.1:" + t.lp, c.text3, 12.5.sp, mono = true, maxLines = 1)
                                if (opened) {
                                    Spacer(Modifier.width(8.dp))
                                    DmTag("已打开", TagKind.WEB)
                                }
                            }
                        }
                        DmIcon("chevr", c.text3, size = 18.dp)
                    }
                }
                intranetList.forEachIndexed { i, s ->
                    if (list.isNotEmpty() || i > 0) SheetDivider()
                    val tabId = intranetTabId(s.id)
                    val opened = AppStore.webTabs.contains(tabId)
                    val title = AppStore.webTabTitle(tabId)
                    val url = IntranetLogic.urlOf(s)
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 70.dp)
                            .noRippleClick(enabled = true, onClick = { AppStore.closeSheet(); AppStore.openWebTab(tabId) })
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        WebThumb(title, "内网", opened)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            DmText(title, c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1)
                            Spacer(Modifier.height(3.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                DmText(url, c.text3, 12.5.sp, mono = true, maxLines = 1)
                                if (opened) {
                                    Spacer(Modifier.width(8.dp))
                                    DmTag("已打开", TagKind.WEB)
                                }
                            }
                        }
                        DmIcon("chevr", c.text3, size = 18.dp)
                    }
                }
            }
        }
        Spacer(Modifier.height(6.dp))
    }
}

@Composable
private fun ExportKeySheet() {
    val ctx = LocalContext.current
    val key = AppStore.key(AppStore.currentKeyId)
    val saver = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/x-pem-file")) { uri ->
        if (uri == null || key == null) {
            AppStore.toast("导出失败或已取消")
        } else {
            val ok = KeyService.exportToUri(ctx, uri, key)
            AppStore.toast(if (ok) "私钥已导出" else "导出失败或已取消")
        }
        AppStore.closeSheet()
    }
    SheetShell("导出私钥？", "私钥将以明文 PEM 文件保存到你选择的位置，请妥善保管，不要分享给他人。") {
        SheetButtons("导出", {
            if (key == null) { AppStore.closeSheet(); return@SheetButtons }
            try { saver.launch(key.name + ".pem") } catch (_: Throwable) {
                AppStore.toast("导出失败或已取消"); AppStore.closeSheet()
            }
        })
    }
}

@Composable
private fun ClearCredsSheet() {
    SheetShell(
        "清除所有凭据？",
        "将删除 " + AppStore.hosts.size + " 台主机的密码和 " + AppStore.keys.size + " 把密钥的私钥，之后需要重新输入或导入。"
    ) {
        SheetButtons("清除", {
            AppStore.clearCredentials()
            AppStore.closeSheet()
            AppStore.toast("已清除所有凭据")
        }, danger = true)
    }
}

@Composable
private fun DeleteKeySheet() {
    val key = AppStore.key(AppStore.currentKeyId) ?: AppStore.keys.firstOrNull()
    if (key == null) { AppStore.closeSheet(); return }
    SheetShell("删除密钥？", "使用这把密钥的主机将无法再登录") {
        SheetButtons("删除", {
            KeyService.deleteKey(key.id)
            AppStore.closeSheet()
            AppStore.back()
            AppStore.toast("已删除密钥")
        }, danger = true)
    }
}

@Composable
private fun DeleteHostSheet() {
    val host = AppStore.currentHost() ?: AppStore.hosts.firstOrNull()
    if (host == null) { AppStore.closeSheet(); return }
    val n = AppStore.hostTunnels(host.id).size
    val sub = if (n > 0) "将同时删除该主机的所有映射（共 " + n + " 条），且无法恢复" else "删除后无法恢复"
    SheetShell("删除主机？", sub) {
        SheetButtons("删除", {
            TunnelEngine.deleteHost(host.id)
            AppStore.closeSheet()
            AppStore.resetHome()
            AppStore.toast("已删除主机")
        }, danger = true)
    }
}

@Composable
fun HostKeySheet() {
    val c = dmColors()
    val p = AppStore.hostKeyPrompt ?: return
    val mismatch = p.mismatch
    Box(
        Modifier.fillMaxSize().background(c.scrim).noRippleClick(enabled = true, onClick = {
            AppStore.hostKeyPrompt = null
        }),
        contentAlignment = Alignment.Center
    ) {
        Column(
            Modifier.fillMaxWidth(0.88f).clip(RoundedCornerShape(24.dp)).background(c.surface)
                .border(1.dp, c.line, RoundedCornerShape(24.dp))
                .noRippleClick(enabled = true, onClick = {})
                .padding(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 20.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(
                Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(if (mismatch) c.dangerSoft else c.warnSoft),
                contentAlignment = Alignment.Center
            ) { DmIcon("warn", if (mismatch) c.danger else c.warn, size = 18.dp) }
            Spacer(Modifier.height(12.dp))
            DmText(
                if (mismatch) "主机指纹已变更" else "确认主机指纹",
                if (mismatch) c.danger else c.text, 18.sp, weight = FontWeight.SemiBold
            )
            Spacer(Modifier.height(8.dp))
            DmText(
                if (mismatch) "主机「" + p.hostName + "」的密钥指纹与已信任的不同。若未经确认，可能存在中间人攻击，请先联系管理员核实。"
                else "首次连接主机「" + p.hostName + "」。请核对以下指纹，与服务器管理员确认一致后再信任。",
                c.text2, 13.sp, align = TextAlign.Center, lineHeight = 19.sp
            )
            Spacer(Modifier.height(14.dp))
            if (mismatch) {
                FingerprintBlock("已信任指纹", formatFingerprint(p.oldFingerprint), c.text3, c.text2, c.surface2, false)
                Spacer(Modifier.height(8.dp))
                FingerprintBlock("当前指纹", formatFingerprint(p.fingerprint), c.danger, c.danger, c.dangerSoft, false)
            } else {
                FingerprintBlock("SHA256 指纹", formatFingerprint(p.fingerprint), c.text3, c.text, c.surface2, false)
            }
            Spacer(Modifier.height(18.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PrimaryButton("取消", { AppStore.hostKeyPrompt = null }, Modifier.weight(1f), secondary = true)
                PrimaryButton(
                    if (mismatch) "替换信任并继续" else "信任并继续",
                    {
                        AppStore.trustHostKey(p.hostId, p.fingerprint)
                        val tid = p.retryTunnelId
                        if (tid.isNotEmpty()) TunnelEngine.retryAfterTrust(tid) else AppStore.hostKeyPrompt = null
                    },
                    Modifier.weight(1f), danger = mismatch
                )
            }
        }
    }
}

@Composable
private fun FingerprintBlock(label: String, value: String, labelColor: Color, valueColor: Color, bg: Color, topGap: Boolean) {
    val c = dmColors()
    Column(Modifier.fillMaxWidth()) {
        if (topGap) Spacer(Modifier.height(2.dp))
        DmText(label, labelColor, 11.5.sp, Modifier.padding(start = 4.dp, bottom = 4.dp))
        Box(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(bg).padding(12.dp)
        ) {
            DmText(value, valueColor, 13.sp, mono = true, lineHeight = 19.sp)
        }
    }
}
