package com.darkmatter.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.darkmatter.app.model.Host
import com.darkmatter.app.model.KeyInfo
import com.darkmatter.app.model.Settings
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.model.effectiveRemoteHost
import com.darkmatter.app.model.fmtDuration
import com.darkmatter.app.model.formatFingerprint
import com.darkmatter.app.ssh.KeyService
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.IntranetSyncLogic
import com.darkmatter.app.store.NetUtil
import com.darkmatter.app.service.KeepAlive

// ===================================================================== tunnel detail

private fun detailStatusText(t: Tunnel): String = when (t.status) {
    "up" -> "已连接"
    "down" -> if (t.retryEnabled && !t.retryPaused) "重连中 · 第 " + maxOf(1, t.retries) + " 次" else "已断开"
    else -> "已停止"
}

private fun detailStatusColor(t: Tunnel, c: DmColors): Color = when (t.status) {
    "up" -> c.ok
    "down" -> c.warn
    else -> c.text2
}

private fun detailDotColor(t: Tunnel, c: DmColors): Color = when (t.status) {
    "up" -> c.okDot
    "down" -> c.warnDot
    else -> c.text3
}

private fun detailRuntime(t: Tunnel): String = when (t.status) {
    "up" -> "已运行 " + fmtDuration(t.uptime)
    "down" -> "SSH 连接已断开"
    else -> "等待启动"
}

private fun copyWithToast(ctx: android.content.Context, label: String, text: String, okMsg: String) {
    val ok = KeyService.copyText(ctx, label, text)
    AppStore.toast(if (ok) okMsg else "复制失败")
}

@Composable
fun DetailScreen() {
    val c = dmColors()
    val t = AppStore.tunnel(AppStore.currentTunnelId)
    if (t == null) {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            if (AppStore.wide) WideHead("隧道详情", onBack = { AppStore.back() })
            else TopBar("隧道详情", onLeft = { AppStore.back() })
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                DmText("映射不存在", c.text2, 15.sp)
            }
        }
        return
    }
    val host = AppStore.host(t.hostId)
    val hbSec = AppStore.settings.hbSeconds
    val ctx = LocalContext.current

    if (AppStore.wide) {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            WideHead(
                "隧道详情", onBack = { AppStore.back() },
                trailing = {
                    IconButton44("more", "更多操作", { AppStore.openSheet("tmore") })
                }
            )
            Row(
                Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())
                    .padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 96.dp),
                horizontalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                Column(Modifier.weight(115f)) {
                    DetailHero(t, host, hbSec, card = true)
                    Spacer(Modifier.height(16.dp))
                    HeartbeatCard(t, hbSec)
                    Spacer(Modifier.height(16.dp))
                    RetryCard(t)
                    if (t.status == "up" && t.web != null) {
                        Spacer(Modifier.height(16.dp))
                        PrimaryButton(
                            "在应用内打开 " + IntranetSyncLogic.tunnelDisplayName(t, t.web.title), { AppStore.openWebTab(t.id) },
                            Modifier.fillMaxWidth(), icon = "globe"
                        )
                    }
                }
                Column(Modifier.weight(85f)) {
                    SectionTitle("映射", Modifier.padding(top = 2.dp))
                    DmCard {
                        Column(Modifier.fillMaxWidth()) {
                            MappingKvRows(t, host, ctx)
                        }
                    }
                    SectionTitle("操作")
                    DmCard {
                        ActionRowFor(t)
                    }
                    SectionTitle("事件记录")
                    DmCard {
                        EventLogList(t)
                    }
                }
            }
        }
    } else {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            TopBar(
                "隧道详情", onLeft = { AppStore.back() },
                right = { IconButton44("more", "更多操作", { AppStore.openSheet("tmore") }) }
            )
            Column(
                Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 24.dp)
            ) {
                DetailHero(t, host, hbSec, card = false)
                HeartbeatCard(t, hbSec)
                Spacer(Modifier.height(12.dp))
                RetryCard(t)
                if (t.status == "up" && t.web != null) {
                    Spacer(Modifier.height(12.dp))
                    PrimaryButton(
                        "在应用内打开 " + IntranetSyncLogic.tunnelDisplayName(t, t.web.title), { AppStore.openWebTab(t.id) },
                        Modifier.fillMaxWidth(), icon = "globe"
                    )
                }
                SectionTitle("映射")
                DmCard {
                    Column(Modifier.fillMaxWidth()) { MappingKvRows(t, host, ctx) }
                }
                SectionTitle("事件记录")
                DmCard {
                    EventLogList(t)
                }
            }
            DetailBottomBar(t)
        }
    }
}

/** 每条隧道的内存事件记录（最新在前，最多 50 条）；随每秒 tick 的 Compose state 刷新。 */
@Composable
private fun EventLogList(t: Tunnel) {
    val c = dmColors()
    val events = AppStore.tunnelEventsFor(t.id)
    Column(Modifier.fillMaxWidth()) {
        if (events.isEmpty()) {
            Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 18.dp), contentAlignment = Alignment.CenterStart) {
                DmText("暂无事件", c.text3, 13.5.sp)
            }
            return@Column
        }
        events.asReversed().take(50).forEachIndexed { i, ev ->
            if (i > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.Top
            ) {
                DmText(ev.time, c.text3, 12.sp, Modifier.width(72.dp), mono = true, maxLines = 1)
                Spacer(Modifier.width(8.dp))
                DmText(ev.text, c.text, 13.sp, Modifier.weight(1f), lineHeight = 19.sp)
            }
        }
    }
}

@Composable
private fun DetailBottomBar(t: Tunnel) {
    val c = dmColors()
    val label = when (t.status) { "up" -> "停止隧道"; "down" -> "立即重连"; else -> "启动隧道" }
    val icon = when (t.status) { "up" -> "stop"; "down" -> "refresh"; else -> "play" }
    Column(Modifier.fillMaxWidth().background(c.bg)) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
        Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 10.dp, bottom = 16.dp)) {
            PrimaryButton(label, { detailPrimaryAction(t) }, Modifier.fillMaxWidth(), icon = icon)
        }
    }
}

private fun detailPrimaryAction(t: Tunnel) {
    when (t.status) {
        "up" -> {
            TunnelEngine.stopTunnel(t.id)
            AppStore.toast("隧道已停止")
        }
        "down" -> TunnelEngine.reconnectNow(t.id)
        else -> TunnelEngine.startTunnel(t.id) { ok, msg ->
            if (ok) AppStore.toast("隧道已启动") else AppStore.toast(msg ?: "隧道启动失败")
        }
    }
}

@Composable
private fun ActionRowFor(t: Tunnel) {
    val c = dmColors()
    val label = when (t.status) { "up" -> "停止隧道"; "down" -> "立即重连"; else -> "启动隧道" }
    val icon = when (t.status) { "up" -> "stop"; "down" -> "refresh"; else -> "play" }
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp)
            .noRippleClick(enabled = true, onClick = { detailPrimaryAction(t) })
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmIcon(icon, if (t.status == "up") c.danger else c.text, size = 20.dp)
        Spacer(Modifier.width(10.dp))
        DmText(label, if (t.status == "up") c.danger else c.text, 15.sp, weight = FontWeight.Medium)
    }
}

@Composable
private fun DetailHero(t: Tunnel, host: Host?, hbSec: Int, card: Boolean) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    val baseModifier = if (card) {
        Modifier.fillMaxWidth().clip(shape).background(c.surface).border(1.dp, c.line, shape)
            .padding(start = 18.dp, end = 18.dp, top = 16.dp, bottom = 18.dp)
    } else {
        Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 8.dp, bottom = 18.dp)
    }
    Column(baseModifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(7.dp).clip(CircleShape).background(detailDotColor(t, c)))
            Spacer(Modifier.width(7.dp))
            DmText(detailStatusText(t), detailStatusColor(t, c), 14.sp, weight = FontWeight.Medium)
        }
        val displayName = IntranetSyncLogic.tunnelDisplayName(t)
        if (displayName.isNotBlank()) {
            Spacer(Modifier.height(8.dp))
            DmText(displayName, c.text, 18.sp, weight = FontWeight.SemiBold, maxLines = 1)
        }
        Spacer(Modifier.height(12.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            DmText("远程 :" + t.rp, c.text, 19.sp, weight = FontWeight.SemiBold, mono = true, maxLines = 1)
            Spacer(Modifier.width(8.dp))
            DmIcon("arrow", c.text3, size = 16.dp)
            Spacer(Modifier.width(8.dp))
            DmText("本地 :" + t.lp, c.text, 19.sp, weight = FontWeight.SemiBold, mono = true, maxLines = 1)
        }
        Spacer(Modifier.height(8.dp))
        val rh = effectiveRemoteHost(t.rhost)
        val sub = (host?.name ?: "未知主机") + (if (rh != "127.0.0.1") " · " + rh else "") + " · " + detailRuntime(t)
        DmText(sub, c.text2, 13.sp, maxLines = 1)
    }
}

@Composable
private fun HeartbeatCard(t: Tunnel, hbSec: Int) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    val up = t.status == "up"
    Row(
        Modifier.fillMaxWidth().clip(shape).background(c.surface).border(1.dp, c.line, shape)
            .padding(start = 18.dp, end = 16.dp, top = 16.dp, bottom = 16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(64.dp), contentAlignment = Alignment.Center) {
            if (up) {
                val remain = ((hbSec - t.hb).coerceIn(1, hbSec)).toFloat() / hbSec.toFloat()
                Canvas(Modifier.fillMaxSize()) {
                    drawCircle(color = c.surface3, style = Stroke(width = 3.dp.toPx()))
                    drawArc(
                        color = c.accent, startAngle = -90f, sweepAngle = 360f * remain,
                        useCenter = false, style = Stroke(width = 3.dp.toPx(), cap = StrokeCap.Round)
                    )
                }
                DmText((hbSec - t.hb).coerceAtLeast(0).toString() + "s", c.text, 17.sp, mono = true, weight = FontWeight.Medium)
            } else {
                Box(
                    Modifier.fillMaxSize().clip(CircleShape).background(c.surface2).border(3.dp, c.surface3, CircleShape),
                    contentAlignment = Alignment.Center
                ) { DmIcon("pulse", c.text3, size = 24.dp) }
            }
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            DmText("每 " + hbSec + " 秒发送一次心跳", c.text, 15.sp, weight = FontWeight.Medium)
            Spacer(Modifier.height(4.dp))
            val line1: String
            val line2: String
            if (!up) {
                line1 = "连接恢复后继续发送"
                line2 = "心跳时顺带探测服务类型"
            } else if (t.probe == "pending") {
                line1 = "正在探测服务类型"
                line2 = "启动后立即探测是否为网页服务"
            } else if (t.web != null) {
                line1 = "上次心跳 " + t.ms + " ms · 网页服务"
                line2 = "HTTP " + t.web.status + " · " + t.web.title
            } else {
                line1 = "上次心跳 " + t.ms + " ms · 非网页服务"
                line2 = "TCP 端口开放，心跳时顺带探测"
            }
            DmText(line1, c.text2, 13.sp, lineHeight = 19.sp)
            DmText(line2, c.text3, 12.5.sp, lineHeight = 18.sp)
        }
    }
}

@Composable
private fun RetryCard(t: Tunnel) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    val up = t.status == "up"
    Column(Modifier.fillMaxWidth().clip(shape).background(c.surface).border(1.dp, c.line, shape)) {
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(Modifier.weight(1f)) {
                DmText("断开后自动重连", c.text, 15.sp, weight = FontWeight.Medium)
                Spacer(Modifier.height(3.dp))
                DmText("已自动重连 " + t.reconnected + " 次 · 间隔 2 / 4 / 8 秒", c.text3, 12.5.sp)
            }
            WSwitch(t.retryEnabled, { TunnelEngine.toggleRetry(t.id, it) }, "断开后自动重连")
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
        Row(
            Modifier.fillMaxWidth().heightIn(min = 52.dp)
                .noRippleClick(enabled = true, onClick = {
                    if (up) TunnelEngine.reconnectNow(t.id)
                    else AppStore.toast("隧道运行中才能发送心跳")
                })
                .padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmIcon("pulse", if (up) c.text else c.text3, size = 20.dp)
            Spacer(Modifier.width(10.dp))
            DmText("立即发送心跳", if (up) c.text else c.text3, 15.sp, weight = if (up) FontWeight.Medium else FontWeight.Normal)
        }
        if (!up) {
            DmText(
                "隧道运行中才能发送心跳", c.text3, 12.sp,
                Modifier.padding(start = 16.dp, end = 16.dp, bottom = 12.dp)
            )
        }
    }
}

@Composable
private fun MappingKvRows(t: Tunnel, host: Host?, ctx: android.content.Context) {
    val c = dmColors()
    var expanded by remember { mutableStateOf(false) }
    KvRow("隧道名", IntranetSyncLogic.tunnelDisplayName(t).ifEmpty { "未命名" })
    KvRow(
        "本地", "127.0.0.1:" + t.lp, mono = true, icon = "copy",
        topBorder = true, onClick = { copyWithToast(ctx, "本地地址", "127.0.0.1:" + t.lp, "已复制本地地址") }
    )
    if (t.lan) {
        val lip = NetUtil.localIp()
        KvRow(
            "局域网", lip + ":" + t.lp, mono = true, icon = "copy", topBorder = true,
            onClick = { copyWithToast(ctx, "局域网地址", lip + ":" + t.lp, "已复制局域网地址") }
        )
    }
    val remote = effectiveRemoteHost(t.rhost) + ":" + t.rp
    KvRow(
        "远程", remote, mono = true, icon = "copy", topBorder = true,
        onClick = { copyWithToast(ctx, "远程地址", remote, "已复制远程地址") }
    )
    if (host != null) {
        KvRow(
            "SSH", host.user + "@" + host.addr, suffix = ":" + host.port, mono = true,
            icon = if (expanded) "down" else "chevr", topBorder = true,
            onClick = { expanded = !expanded }
        )
        if (expanded) {
            Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 2.dp, bottom = 12.dp)) {
                DmText("主机密钥指纹", c.text3, 12.sp)
                Spacer(Modifier.height(4.dp))
                DmText(
                    if (host.hostKey.isNotEmpty()) formatFingerprint(host.hostKey)
                    else "尚未信任此主机（首次连接时确认指纹）",
                    c.text2, 12.5.sp, mono = host.hostKey.isNotEmpty(), lineHeight = 19.sp
                )
            }
        }
    }
    KvRow(
        "", "修改隧道名",
        icon = "chevr", topBorder = true,
        onClick = { AppStore.openSheet("renametunnel") }
    )
}

// ===================================================================== keys

@Composable
fun KeysScreen() {
    val c = dmColors()
    if (AppStore.wide) {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            WideHead(
                "密钥管理", onBack = { AppStore.back() },
                trailing = {
                    PrimaryButton("导入私钥", { AppStore.openSheet("import") }, height = 36.dp, secondary = true, icon = "up")
                    Spacer(Modifier.width(8.dp))
                    PrimaryButton("创建密钥对", { AppStore.openSheet("newkey") }, height = 36.dp, icon = "plus")
                }
            )
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 96.dp)
            ) {
                HintText("把公钥添加到远程主机的 ~/.ssh/authorized_keys 后，即可用对应私钥登录。")
                Spacer(Modifier.height(16.dp))
                if (AppStore.keys.isEmpty()) {
                    EmptyKeys()
                } else {
                    val keys = AppStore.keys
                    val rows = keys.chunked(2)
                    rows.forEachIndexed { ri, pair ->
                        if (ri > 0) Spacer(Modifier.height(14.dp))
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                            pair.forEach { k ->
                                KeyGridCard(k, Modifier.weight(1f))
                            }
                            if (pair.size == 1) Spacer(Modifier.weight(1f))
                        }
                    }
                }
                Spacer(Modifier.height(16.dp))
                HintText("私钥加密保存在系统凭据库，不会离开设备。")
            }
        }
    } else {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            TopBar(
                "密钥管理", onLeft = { AppStore.back() },
                right = { IconButton44("plus", "创建密钥对", { AppStore.openSheet("newkey") }) }
            )
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 32.dp)
            ) {
                HintText("把公钥添加到远程主机的 ~/.ssh/authorized_keys 后，即可用对应私钥登录。")
                Spacer(Modifier.height(12.dp))
                DmCard {
                    Column(Modifier.fillMaxWidth()) {
                        if (AppStore.keys.isEmpty()) {
                            Box(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
                                DmText("还没有密钥", c.text3, 15.sp)
                            }
                        } else {
                            AppStore.keys.forEachIndexed { i, k ->
                                if (i > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                                KeyListRow(k)
                            }
                        }
                    }
                }
                Spacer(Modifier.height(12.dp))
                DmCard {
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 52.dp)
                            .noRippleClick(enabled = true, onClick = { AppStore.openSheet("import") })
                            .padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        DmIcon("up", c.text2, size = 20.dp)
                        Spacer(Modifier.width(10.dp))
                        DmText("导入私钥", c.text, 15.sp)
                    }
                }
                Spacer(Modifier.height(16.dp))
                HintText("私钥加密保存在系统凭据库，不会离开设备。")
            }
        }
    }
}

@Composable
private fun EmptyKeys() {
    val c = dmColors()
    val shape = RoundedCornerShape(22.dp)
    Column(Modifier.fillMaxWidth().padding(top = 48.dp, bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier.size(72.dp).clip(shape).background(c.surface).border(1.dp, c.line, shape),
            contentAlignment = Alignment.Center
        ) { DmIcon("key", c.text3, size = 30.dp) }
        Spacer(Modifier.height(16.dp))
        DmText("还没有密钥", c.text, 17.sp, weight = FontWeight.SemiBold)
        Spacer(Modifier.height(8.dp))
        DmText("创建 RSA 密钥对，或导入已有私钥。", c.text2, 13.5.sp, align = TextAlign.Center)
    }
}

@Composable
private fun KeyGridCard(k: KeyInfo, modifier: Modifier = Modifier) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    Row(
        modifier.fillMaxWidth().clip(shape).background(c.surface).border(1.dp, c.line, shape)
            .noRippleClick(enabled = true, onClick = { AppStore.selectKey(k.id); AppStore.go(AppStore.SCREEN_PUBKEY) })
            .padding(start = 16.dp, end = 14.dp, top = 16.dp, bottom = 14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(c.surface2), contentAlignment = Alignment.Center) {
            DmIcon("key", c.text2, size = 20.dp)
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            DmText(k.name, c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1)
            Spacer(Modifier.height(2.dp))
            DmText("RSA " + k.bits + " · " + k.origin + " · " + k.date, c.text3, 12.sp, maxLines = 1)
        }
        DmIcon("chevr", c.text3, size = 18.dp)
    }
}

@Composable
private fun KeyListRow(k: KeyInfo) {
    val c = dmColors()
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp)
            .noRippleClick(enabled = true, onClick = { AppStore.selectKey(k.id); AppStore.go(AppStore.SCREEN_PUBKEY) })
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).background(c.surface2), contentAlignment = Alignment.Center) {
            DmIcon("key", c.text2, size = 19.dp)
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            DmText(k.name, c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1)
            DmText("RSA " + k.bits + " · " + k.origin, c.text3, 12.sp, maxLines = 1)
        }
        DmIcon("chevr", c.text3, size = 18.dp)
    }
}

// ===================================================================== public key

@Composable
fun PubKeyScreen() {
    val c = dmColors()
    val k = AppStore.key(AppStore.currentKeyId)
    if (k == null) {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            if (AppStore.wide) WideHead("公钥", onBack = { AppStore.back() })
            else TopBar("公钥", onLeft = { AppStore.back() })
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                DmText("密钥不存在", c.text2, 15.sp)
            }
        }
        return
    }
    if (AppStore.wide) {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            WideHead("公钥", onBack = { AppStore.back() })
            Row(
                Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())
                    .padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 96.dp),
                horizontalArrangement = Arrangement.spacedBy(24.dp)
            ) {
                Column(Modifier.weight(115f)) {
                    PubKeyMeta(k)
                    Spacer(Modifier.height(12.dp))
                    CopyPublicButton(k)
                    Spacer(Modifier.height(16.dp))
                    KeyActionsCard()
                    Spacer(Modifier.height(12.dp))
                    HintText("把公钥追加到远程主机的 ~/.ssh/authorized_keys，权限设为 600。")
                }
                Column(Modifier.weight(85f)) {
                    SectionTitle("公钥", Modifier.padding(top = 2.dp))
                    PublicKeyBox(k.publicKey)
                    SectionTitle("指纹")
                    FingerprintCard(k.fingerprint)
                }
            }
        }
    } else {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            TopBar("公钥", onLeft = { AppStore.back() })
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 32.dp)
            ) {
                PubKeyMeta(k)
                SectionTitle("公钥")
                PublicKeyBox(k.publicKey)
                Spacer(Modifier.height(14.dp))
                CopyPublicButton(k)
                SectionTitle("指纹")
                FingerprintCard(k.fingerprint)
                Spacer(Modifier.height(16.dp))
                KeyActionsCard()
                Spacer(Modifier.height(12.dp))
                HintText("把公钥追加到远程主机的 ~/.ssh/authorized_keys，权限设为 600。")
            }
        }
    }
}

@Composable
private fun PubKeyMeta(k: KeyInfo) {
    val c = dmColors()
    Column(Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 8.dp, bottom = 16.dp)) {
        DmText(k.name, c.text, 22.sp, weight = FontWeight.Medium, maxLines = 1)
        Spacer(Modifier.height(4.dp))
        DmText("RSA " + k.bits + " · " + k.origin + " · " + k.date, c.text2, 13.sp)
    }
}

@Composable
private fun CopyPublicButton(k: KeyInfo) {
    val ctx = LocalContext.current
    PrimaryButton(
        "复制公钥",
        {
            val ok = KeyService.copyPublic(ctx, k)
            AppStore.toast(if (ok) "已复制公钥" else "复制失败")
        },
        Modifier.fillMaxWidth(), icon = "copy"
    )
}

@Composable
private fun PublicKeyBox(pub: String) {
    val c = dmColors()
    val shape = RoundedCornerShape(14.dp)
    Box(
        Modifier.fillMaxWidth().clip(shape).background(c.surface).border(1.dp, c.line, shape).padding(14.dp)
    ) {
        DmText(pub, c.text, 12.sp, mono = true, lineHeight = 19.2.sp)
    }
}

@Composable
private fun FingerprintCard(fp: String) {
    val c = dmColors()
    val shape = RoundedCornerShape(14.dp)
    val short = fp.removePrefix("SHA256:").trim().chunked(4).joinToString(" ")
    Box(
        Modifier.fillMaxWidth().clip(shape).background(c.surface).border(1.dp, c.line, shape)
    ) {
        KvRow("SHA256", short, labelWidth = 64.dp, mono = true)
    }
}

@Composable
private fun KeyActionsCard() {
    val c = dmColors()
    DmCard {
        Column(Modifier.fillMaxWidth()) {
            Row(
                Modifier.fillMaxWidth().heightIn(min = 52.dp)
                    .noRippleClick(enabled = true, onClick = { AppStore.openSheet("exportkey") })
                    .padding(horizontal = 16.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmIcon("down", c.text2, size = 20.dp)
                Spacer(Modifier.width(10.dp))
                DmText("导出私钥", c.text, 15.sp, weight = FontWeight.Medium)
            }
            Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
            Row(
                Modifier.fillMaxWidth().heightIn(min = 52.dp)
                    .noRippleClick(enabled = true, onClick = { AppStore.openSheet("delkey") })
                    .padding(horizontal = 16.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmIcon("trash", c.danger, size = 20.dp)
                Spacer(Modifier.width(10.dp))
                DmText("删除密钥", c.danger, 15.sp, weight = FontWeight.Medium)
            }
        }
    }
}

// ===================================================================== settings

@Composable
fun SettingsScreen() {
    val ctx = LocalContext.current
    val c = dmColors()
    val systemDark = isSystemInDarkTheme()
    val s = AppStore.settings
    val effective = when (s.themeMode) {
        "light" -> "白天"
        "dark" -> "黑夜"
        else -> if (systemDark) "黑夜" else "白天"
    }
    fun update(t: Settings) = AppStore.updateSettings(t)

    val body: @Composable () -> Unit = {
        Column(Modifier.fillMaxWidth()) {
            SectionTitle("外观")
            DmCard {
                Column(Modifier.fillMaxWidth()) {
                    ThemeRow("跟随系统", "当前：" + effective, s.themeMode == "system", Color(0xFFFFFFFF), Color(0xFF15181C)) {
                        update(s.copy(themeMode = "system"))
                    }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    ThemeRow("白天", "浅色主题", s.themeMode == "light", Color(0xFFFFFFFF), Color(0xFFE7EAEE)) {
                        update(s.copy(themeMode = "light"))
                    }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    ThemeRow("黑夜", "深色主题", s.themeMode == "dark", Color(0xFF15181C), Color(0xFF2A2F36)) {
                        update(s.copy(themeMode = "dark"))
                    }
                }
            }
            Spacer(Modifier.height(6.dp))
            HintText("默认跟随系统：系统切换到深色模式后，应用自动变为黑夜主题。手动选择后不再跟随系统。")

            SectionTitle("连接")
            DmCard {
                Column(Modifier.fillMaxWidth()) {
                    Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 12.dp)) {
                        DmText("心跳间隔", c.text, 15.sp, weight = FontWeight.Medium)
                        Spacer(Modifier.height(3.dp))
                        DmText("隧道连接期间每隔这么久发送一次心跳，并顺带探测服务类型", c.text3, 12.5.sp, lineHeight = 18.sp)
                    }
                    Box(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 14.dp)) {
                        SegControl(
                            options = com.darkmatter.app.model.HB_OPTIONS,
                            selected = s.hbSeconds,
                            onSelect = { update(s.copy(hbSeconds = it)) },
                            label = { it.toString() + " 秒" },
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    SettingsToggleRow(
                        "启用内网模式",
                        "在侧边栏显示「内网」主机，直接访问内网网页服务，无需创建隧道",
                        s.intranetEnabled
                    ) { AppStore.setIntranetEnabled(it) }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    SettingsToggleRow(
                        "默认允许局域网访问",
                        if (s.defaultLan) "新建映射默认对局域网开放，可在映射里单独关闭"
                        else "新建映射默认仅本机可访问，可在映射里单独开启",
                        s.defaultLan
                    ) { update(s.copy(defaultLan = it)) }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    SettingsToggleRow(
                        "新隧道自动重连", "连接意外断开后自动按 2 / 4 / 8 秒退避重连", s.autoReconnect
                    ) { update(s.copy(autoReconnect = it)) }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    SettingsToggleRow(
                        "后台保活通知",
                        "隧道运行时显示常驻通知，尽量保持后台连接（可关闭）",
                        s.keepAlive
                    ) {
                        update(s.copy(keepAlive = it))
                        if (it) {
                            KeepAlive.ensureNotificationPermission(ctx)
                            if (s.keepAwake) KeepAlive.requestBatteryExemption(ctx)
                        }
                    }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    SettingsToggleRow(
                        "保持唤醒",
                        "同时持有 CPU 与 Wi-Fi 唤醒锁，后台更稳但更耗电",
                        s.keepAwake
                    ) {
                        update(s.copy(keepAwake = it, keepAlive = if (it) true else s.keepAlive))
                        if (it) {
                            KeepAlive.ensureNotificationPermission(ctx)
                            KeepAlive.requestBatteryExemption(ctx)
                        }
                    }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    IdleReleaseSetting(s.idleMinutes) { mins -> update(s.copy(idleMinutes = mins)) }
                }
            }
            Spacer(Modifier.height(6.dp))
            HintText("开启后台保活后，应用运行期间会在通知栏常驻一条静默通知，可在通知里切换唤醒锁或全部停止。部分系统仍会限制后台运行，实际时长受运行环境影响。")

            SectionTitle("安全")
            DmCard {
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 16.dp, end = 16.dp, top = 10.dp, bottom = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(Modifier.weight(1f)) {
                        DmText("清除所有凭据", c.danger, 15.sp, weight = FontWeight.Medium)
                        Spacer(Modifier.height(3.dp))
                        DmText("删除已保存的主机密码与私钥，配置保留", c.text3, 12.5.sp, lineHeight = 18.sp)
                    }
                    Spacer(Modifier.width(12.dp))
                    Box(
                        Modifier.clip(RoundedCornerShape(17.dp)).background(c.dangerSoft)
                            .noRippleClick(enabled = true, onClick = { AppStore.openSheet("clearcreds") })
                            .padding(horizontal = 14.dp, vertical = 8.dp)
                    ) { DmText("清除", c.danger, 14.sp, weight = FontWeight.Medium) }
                }
            }
            Spacer(Modifier.height(6.dp))
            HintText("主机密码与私钥保存在系统凭据库（Android Keystore）中，不会以明文写入应用数据文件。")

            SectionTitle("更新")
            DmCard {
                Column(Modifier.fillMaxWidth()) {
                    if (AppStore.updateReady) {
                        Row(
                            Modifier.fillMaxWidth().padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(Modifier.weight(1f)) {
                                DmText("发现新版本 v${AppStore.updateVersion}", c.text, 15.sp, weight = FontWeight.Medium)
                                Spacer(Modifier.height(3.dp))
                                DmText("已下载完成", c.text3, 12.5.sp, lineHeight = 18.sp)
                                if (AppStore.updateNotes.isNotBlank()) {
                                    Spacer(Modifier.height(2.dp))
                                    DmText(AppStore.updateNotes, c.text3, 12.sp, maxLines = 3, lineHeight = 17.sp)
                                }
                            }
                            Spacer(Modifier.width(12.dp))
                            PrimaryButton(
                                "立即更新",
                                onClick = { AppStore.installUpdate(ctx) },
                                height = 40.dp,
                                enabled = !AppStore.updateChecking && !AppStore.updateDownloading
                            )
                        }
                        Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    }
                    Row(
                        Modifier.fillMaxWidth().padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(Modifier.weight(1f)) {
                            DmText("当前版本 v${AppStore.APP_VERSION}", c.text, 15.sp, weight = FontWeight.Medium)
                            val statusText = when {
                                AppStore.updateDownloading -> "正在下载更新…"
                                AppStore.updateChecking -> "正在检查…"
                                AppStore.updateError.isNotBlank() -> AppStore.updateError
                                else -> ""
                            }
                            if (statusText.isNotEmpty()) {
                                Spacer(Modifier.height(3.dp))
                                DmText(statusText, c.text3, 12.5.sp, lineHeight = 18.sp)
                            }
                        }
                        Spacer(Modifier.width(12.dp))
                        PrimaryButton(
                            "检查更新",
                            onClick = { AppStore.checkUpdate() },
                            height = 40.dp,
                            secondary = true,
                            enabled = !AppStore.updateChecking && !AppStore.updateDownloading
                        )
                    }
                }
            }
            Spacer(Modifier.height(6.dp))
            HintText("应用启动时每天自动检查一次更新；下载完成并通过校验后才会显示提示，安装时需允许安装未知应用。")

            SectionTitle("密钥与关于")
            DmCard {
                Column(Modifier.fillMaxWidth()) {
                    SettingsNavRow("密钥管理", "管理") { AppStore.go(AppStore.SCREEN_KEYS) }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    SettingsNavRow("应用", "暗物质", null)
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                    SettingsNavRow("版本", AppStore.APP_VERSION, null)
                }
            }
            Spacer(Modifier.height(18.dp))
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmText("更多平台请访问", c.text3, 12.5.sp)
                Spacer(Modifier.width(6.dp))
                Row(
                    Modifier.clip(RoundedCornerShape(6.dp))
                        .pointerHoverIcon(PointerIcon.Hand)
                        .noRippleClick(enabled = true) {
                            val ok = NetUtil.openExternal(ctx, "https://github.com/larryluk/darkmatter")
                            AppStore.toast(if (ok) "已在系统浏览器中打开" else "无法打开系统浏览器")
                        }
                        .heightIn(min = 32.dp)
                        .padding(horizontal = 2.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    DmIcon("github", c.accent, size = 16.dp, contentDesc = "GitHub")
                    Spacer(Modifier.width(4.dp))
                    DmText("larryluk/darkmatter", c.accent, 12.5.sp, weight = FontWeight.Medium)
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (AppStore.wide) {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            WideHead("设置", onBack = { AppStore.back() })
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.TopCenter) {
                Column(
                    Modifier.widthIn(max = 560.dp).fillMaxWidth().verticalScroll(rememberScrollState())
                        .padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 96.dp)
                ) { body() }
            }
        }
    } else {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            TopBar("设置", onLeft = { AppStore.back() })
            Column(
                Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 32.dp)
            ) { body() }
        }
    }
}

/** 空闲自动释放会话设置：开关 on ⇔ idleMinutes > 0；开启默认 30 分钟，范围 1..1440。 */
@Composable
private fun IdleReleaseSetting(idleMinutes: Int, onMinutes: (Int) -> Unit) {
    val c = dmColors()
    val enabled = idleMinutes > 0
    var text by remember { mutableStateOf(if (enabled) idleMinutes.toString() else "30") }
    LaunchedEffect(idleMinutes) {
        if (idleMinutes > 0) text = idleMinutes.toString()
    }
    Column(Modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 16.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(Modifier.weight(1f)) {
                DmText("空闲自动释放会话", c.text, 15.sp, weight = FontWeight.Medium)
                Spacer(Modifier.height(3.dp))
                if (enabled) {
                    DmText(
                        "主机没有运行中的隧道且空闲超过 $idleMinutes 分钟后自动断开 SSH 会话",
                        c.text3, 12.5.sp, lineHeight = 18.sp
                    )
                } else {
                    DmText("一直不释放", c.text3, 12.5.sp, lineHeight = 18.sp)
                }
            }
            Spacer(Modifier.width(12.dp))
            WSwitch(enabled, { on ->
                if (on) {
                    text = "30"
                    onMinutes(30)
                } else {
                    text = "30"
                    onMinutes(0)
                }
            }, "空闲自动释放会话")
        }
        if (enabled) {
            Row(
                Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmText("空闲分钟数", c.text2, 13.sp)
                Spacer(Modifier.weight(1f))
                Box(
                    Modifier.width(84.dp).height(38.dp).clip(RoundedCornerShape(10.dp))
                        .background(c.surface2).border(1.dp, c.line, RoundedCornerShape(10.dp))
                        .padding(horizontal = 10.dp),
                    contentAlignment = Alignment.Center
                ) {
                    BasicTextField(
                        value = text,
                        onValueChange = { v ->
                            val filtered = v.filter { it.isDigit() }.take(4)
                            text = filtered
                            val n = filtered.toIntOrNull()
                            if (n != null && n in 1..1440) onMinutes(n)
                        },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        cursorBrush = SolidColor(c.accent),
                        textStyle = TextStyle(color = c.text, fontSize = 14.sp, fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth().onFocusChanged { st ->
                            if (!st.isFocused) {
                                val n = (text.toIntOrNull() ?: idleMinutes).coerceIn(1, 1440)
                                text = n.toString()
                                onMinutes(n)
                            }
                        }
                    )
                }
                Spacer(Modifier.width(6.dp))
                DmText("分钟", c.text3, 12.5.sp)
            }
        }
    }
}

@Composable
private fun ThemeRow(
    title: String, subtitle: String, selected: Boolean,
    leftColor: Color, rightColor: Color, onClick: () -> Unit
) {
    val c = dmColors()
    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp)
            .noRippleClick(enabled = true, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        RadioDot(selected)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            DmText(title, c.text, 15.sp, weight = FontWeight.Medium)
            Spacer(Modifier.height(2.dp))
            DmText(subtitle, c.text3, 12.5.sp, maxLines = 1)
        }
        Spacer(Modifier.width(12.dp))
        val shape = RoundedCornerShape(9.dp)
        Row(
            Modifier.size(44.dp, 28.dp).clip(shape)
                .border(if (selected) 1.5.dp else 1.dp, if (selected) c.accentSolid else c.line2, shape)
        ) {
            Box(Modifier.weight(1f).fillMaxHeight().background(leftColor))
            Box(Modifier.width(1.dp).fillMaxHeight().background(c.line2))
            Box(Modifier.weight(1f).fillMaxHeight().background(rightColor))
        }
    }
}

@Composable
private fun SettingsToggleRow(title: String, sub: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    val c = dmColors()
    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 16.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            DmText(title, c.text, 15.sp, weight = FontWeight.Medium)
            Spacer(Modifier.height(3.dp))
            DmText(sub, c.text3, 12.5.sp, lineHeight = 18.sp)
        }
        Spacer(Modifier.width(12.dp))
        WSwitch(checked, onChange, title)
    }
}

@Composable
private fun SettingsNavRow(title: String, value: String, onClick: (() -> Unit)?) {
    val c = dmColors()
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp)
            .then(if (onClick != null) Modifier.noRippleClick(enabled = true, onClick = onClick) else Modifier)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmText(title, c.text, 15.sp, Modifier.weight(1f), weight = FontWeight.Medium)
        DmText(value, c.text3, 13.sp)
        if (onClick != null) {
            Spacer(Modifier.width(4.dp))
            DmIcon("chevr", c.text3, size = 16.dp)
        }
    }
}
