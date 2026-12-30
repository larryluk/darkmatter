package com.darkmatter.app.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.darkmatter.app.R
import com.darkmatter.app.model.Host
import com.darkmatter.app.model.INTRANET_HOST_ID
import com.darkmatter.app.model.IntranetService
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.model.effectiveRemoteHost
import com.darkmatter.app.model.intranetTabId
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.IntranetSyncLogic
import androidx.compose.ui.text.TextStyle
import kotlin.math.roundToInt

@Composable
fun SidePanel() {
    val c = dmColors()
    Column(
        Modifier.width(264.dp).fillMaxHeight().background(c.surface)
            .border(1.dp, c.line, RoundedCornerShape(0.dp))
    ) {
        Row(
            Modifier.fillMaxWidth().height(64.dp).padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Image(
                painter = painterResource(R.mipmap.ic_launcher_logo),
                contentDescription = "暗物质",
                modifier = Modifier.size(32.dp).clip(RoundedCornerShape(9.dp))
            )
            Spacer(Modifier.width(10.dp))
            Column {
                DmText("暗物质", c.text, 18.sp, weight = FontWeight.Medium, maxLines = 1)
                Spacer(Modifier.height(2.dp))
                DmText("${AppStore.hosts.size} 台主机 · ${AppStore.tunnels.size + AppStore.enabledIntranet().size} 条隧道 · ${AppStore.tunnels.count { it.status == "up" }} 运行", c.text3, 12.sp, maxLines = 1)
            }
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 12.dp)) {
            val mainActive = AppStore.screen == AppStore.SCREEN_MAIN
            Row(
                Modifier.fillMaxWidth().height(44.dp).clip(RoundedCornerShape(12.dp))
                    .background(if (mainActive) c.accentSoft else Color.Transparent)
                    .noRippleClick { AppStore.closeSheet(); AppStore.clearHostFilters(); AppStore.resetHome() }
                    .padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmIcon("pulse", if (mainActive) c.accent else c.text, size = 18.dp)
                Spacer(Modifier.width(10.dp))
                DmText("全部隧道", if (mainActive) c.accent else c.text, 14.5.sp, weight = FontWeight.Medium, maxLines = 1)
                Spacer(Modifier.weight(1f))
                DmText("${AppStore.tunnels.size + AppStore.enabledIntranet().size}", if (mainActive) c.accent else c.text3, 12.sp)
            }
            val sessionsActive = AppStore.screen == AppStore.SCREEN_SESSIONS
            Row(
                Modifier.fillMaxWidth().height(44.dp).clip(RoundedCornerShape(12.dp))
                    .background(if (sessionsActive) c.accentSoft else Color.Transparent)
                    .noRippleClick { AppStore.closeSheet(); AppStore.resetHome(); AppStore.go(AppStore.SCREEN_SESSIONS) }
                    .padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmIcon("pulse", if (sessionsActive) c.accent else c.text, size = 18.dp)
                Spacer(Modifier.width(10.dp))
                DmText("活动会话", if (sessionsActive) c.accent else c.text, 14.5.sp, weight = FontWeight.Medium, maxLines = 1)
                Spacer(Modifier.weight(1f))
                DmText("${AppStore.activeSessions.size}", if (sessionsActive) c.accent else c.text3, 12.sp)
            }
            Row(
                Modifier.fillMaxWidth().padding(start = 8.dp, end = 8.dp, top = 14.dp, bottom = 6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmText("主机", c.text2, 12.5.sp, weight = FontWeight.Medium)
                Spacer(Modifier.weight(1f))
                Row(
                    Modifier.noRippleClick { AppStore.editingHostId = ""; AppStore.resetHome(); AppStore.go(AppStore.SCREEN_ADD_HOST) },
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    DmIcon("plus", c.accent, size = 14.dp)
                    Spacer(Modifier.width(3.dp))
                    DmText("添加主机", c.accent, 12.5.sp, weight = FontWeight.Medium)
                }
            }
            if (AppStore.settings.intranetEnabled) SideIntranetRow()
            AppStore.hosts.forEach { h -> SideHostRow(h) }
            Spacer(Modifier.height(12.dp))
        }
        Column(Modifier.fillMaxWidth().border(1.dp, c.line, RoundedCornerShape(0.dp)).padding(horizontal = 12.dp, vertical = 8.dp)) {
            Row(
                Modifier.fillMaxWidth().height(42.dp).clip(RoundedCornerShape(10.dp))
                    .noRippleClick { AppStore.resetHome(); AppStore.go(AppStore.SCREEN_KEYS) }
                    .padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmIcon("key", c.text2, size = 18.dp)
                Spacer(Modifier.width(10.dp))
                DmText("密钥管理", c.text, 14.sp, weight = FontWeight.Medium)
                Spacer(Modifier.weight(1f))
                DmText("${AppStore.keys.size} 把", c.text3, 12.5.sp)
            }
            Row(
                Modifier.fillMaxWidth().height(42.dp).clip(RoundedCornerShape(10.dp))
                    .noRippleClick { AppStore.resetHome(); AppStore.go(AppStore.SCREEN_SETTINGS) }
                    .padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmIcon("sliders", c.text2, size = 18.dp)
                Spacer(Modifier.width(10.dp))
                DmText("设置", c.text, 14.sp, weight = FontWeight.Medium)
                Spacer(Modifier.weight(1f))
                DmText("外观 · ${effectiveModeName(AppStore.settings.themeMode)}", c.text3, 12.5.sp)
                if (AppStore.updateReady) {
                    Spacer(Modifier.width(6.dp))
                    Box(Modifier.size(8.dp).clip(CircleShape).background(c.danger))
                }
            }
        }
    }
}

@Composable
private fun effectiveModeName(mode: String): String = when (mode) {
    "light" -> "白天"
    "dark" -> "黑夜"
    else -> if (isSystemInDarkTheme()) "黑夜" else "白天"
}

@Composable
private fun SideHostRow(h: Host) {
    val c = dmColors()
    val active = AppStore.selectedHostIds.contains(h.id)
    val count = AppStore.hostTunnels(h.id).size
    Row(
        Modifier.fillMaxWidth().height(44.dp).clip(RoundedCornerShape(12.dp))
            .background(if (active) c.accentSoft else Color.Transparent)
            .noRippleClick {
                AppStore.pickHostAndShowHome(h.id)
            }
            .padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(36.dp)) {
            Box(
                Modifier.size(36.dp).clip(RoundedCornerShape(10.dp))
                    .background(if (active) c.surface else c.surface2),
                contentAlignment = Alignment.Center
            ) { DmIcon("server", if (active) c.accent else c.text2, size = 19.dp) }
            Box(
                Modifier.align(Alignment.BottomEnd).offset(2.dp, 2.dp).size(10.dp)
                    .clip(CircleShape).background(if (h.up) c.okDot else c.text3)
                    .border(2.dp, if (active) c.accentSoft else c.surface, CircleShape)
            )
        }
        Spacer(Modifier.width(8.dp))
        DmText(h.name, if (active) c.accent else c.text, 14.sp, Modifier.weight(1f), weight = FontWeight.Medium, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        if (count > 0) {
            Box(
                Modifier.height(22.dp).widthIn(min = 22.dp).clip(RoundedCornerShape(11.dp))
                    .background(if (active) c.surface else c.surface2).padding(horizontal = 7.dp),
                contentAlignment = Alignment.Center
            ) { DmText("$count 条", if (active) c.accent else c.text2, 12.sp, weight = FontWeight.Medium) }
        } else if (!h.up) {
            DmText("未连接", c.text3, 11.5.sp)
        }
        Spacer(Modifier.width(4.dp))
        Box(
            Modifier.size(32.dp).clip(RoundedCornerShape(10.dp))
                .noRippleClick { AppStore.selectHost(h.id); AppStore.openSheet("hmore") },
            contentAlignment = Alignment.Center
        ) { DmIcon("more", c.text2, size = 18.dp, contentDesc = "主机操作") }
    }
}

@Composable
private fun SideIntranetRow() {
    val c = dmColors()
    val selected = AppStore.selectedHostIds.contains(INTRANET_HOST_ID)
    val count = AppStore.intranet.size
    Row(
        Modifier.fillMaxWidth().height(44.dp).clip(RoundedCornerShape(12.dp))
            .background(if (selected) c.accentSoft else Color.Transparent)
            .noRippleClick { AppStore.pickHostAndShowHome(INTRANET_HOST_ID) }
            .padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier.size(36.dp).clip(RoundedCornerShape(10.dp))
                .background(if (selected) c.surface else c.surface2),
            contentAlignment = Alignment.Center
        ) { DmIcon("globe", if (selected) c.accent else c.text2, size = 19.dp) }
        Spacer(Modifier.width(8.dp))
        Column(Modifier.weight(1f)) {
            DmText("内网", if (selected) c.accent else c.text, 14.sp, weight = FontWeight.Medium, maxLines = 1)
            DmText(if (count > 0) "$count 个网页服务" else "直接访问网页服务", c.text3, 11.sp, maxLines = 1)
        }
        Spacer(Modifier.width(4.dp))
        Box(
            Modifier.size(32.dp).clip(RoundedCornerShape(10.dp))
                .noRippleClick { AppStore.selectHost(INTRANET_HOST_ID); AppStore.openSheet("ihmore") },
            contentAlignment = Alignment.Center
        ) { DmIcon("more", c.text2, size = 18.dp, contentDesc = "内网操作") }
    }
}

@Composable
fun DrawerPanel() {
    val c = dmColors()
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().background(c.scrim).noRippleClick { AppStore.closeDrawer() })
        Column(
            Modifier.align(Alignment.CenterEnd).fillMaxHeight().width(296.dp)
                .clip(RoundedCornerShape(topStart = 28.dp, bottomStart = 28.dp))
                .background(c.surface)
        ) {
            Row(
                Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, top = 42.dp, bottom = 18.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Image(
                    painter = painterResource(R.mipmap.ic_launcher_logo),
                    contentDescription = "暗物质",
                    modifier = Modifier.size(40.dp).clip(RoundedCornerShape(11.dp))
                )
                Spacer(Modifier.width(12.dp))
                Column {
                    DmText("暗物质", c.text, 18.sp, weight = FontWeight.Medium)
                    Spacer(Modifier.height(2.dp))
                    DmText("${AppStore.hosts.size} 台主机 · ${AppStore.tunnels.size + AppStore.enabledIntranet().size} 条隧道 · ${AppStore.tunnels.count { it.status == "up" }} 运行", c.text3, 12.5.sp, maxLines = 1)
                }
            }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp)) {
                Row(Modifier.fillMaxWidth().height(44.dp), verticalAlignment = Alignment.CenterVertically) {
                    DmText("主机", c.text2, 13.sp, Modifier.weight(1f), weight = FontWeight.Medium)
                    Row(
                        Modifier.noRippleClick { AppStore.editingHostId = ""; AppStore.closeDrawer(); AppStore.resetHome(); AppStore.go(AppStore.SCREEN_ADD_HOST) },
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        DmIcon("plus", c.accent, size = 14.dp)
                        Spacer(Modifier.width(3.dp))
                        DmText("添加主机", c.accent, 13.sp, weight = FontWeight.Medium)
                    }
                }
                if (AppStore.settings.intranetEnabled) DrawerIntranetRow()
                AppStore.hosts.forEach { h -> DrawerHostRow(h) }
            }
            Column(Modifier.fillMaxWidth().border(1.dp, c.line, RoundedCornerShape(0.dp)).padding(horizontal = 16.dp, vertical = 8.dp)) {
                DrawerFooterRow("pulse", "活动会话", "${AppStore.activeSessions.size} 个") { AppStore.closeDrawer(); AppStore.resetHome(); AppStore.go(AppStore.SCREEN_SESSIONS) }
                DrawerFooterRow("key", "密钥管理", "${AppStore.keys.size} 把") { AppStore.closeDrawer(); AppStore.resetHome(); AppStore.go(AppStore.SCREEN_KEYS) }
                DrawerFooterRow("sliders", "设置", "外观 · ${effectiveModeName(AppStore.settings.themeMode)}", dot = AppStore.updateReady) { AppStore.closeDrawer(); AppStore.resetHome(); AppStore.go(AppStore.SCREEN_SETTINGS) }
            }
        }
    }
}

@Composable
private fun DrawerHostRow(h: Host) {
    val c = dmColors()
    val selected = AppStore.selectedHostIds.contains(h.id)
    val count = AppStore.hostTunnels(h.id).size
    Row(
        Modifier.fillMaxWidth().padding(vertical = 6.dp).clip(RoundedCornerShape(12.dp))
            .background(if (selected) c.accentSoft else Color.Transparent)
            .noRippleClick { AppStore.pickHostAndShowHome(h.id) }
            .padding(horizontal = 8.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(40.dp)) {
            Box(
                Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(if (selected) c.surface else c.surface2),
                contentAlignment = Alignment.Center
            ) { DmIcon("server", if (selected) c.accent else c.text2, size = 20.dp) }
            Box(
                Modifier.align(Alignment.BottomEnd).offset(2.dp, 2.dp).size(10.dp)
                    .clip(CircleShape).background(if (h.up) c.okDot else c.text3)
                    .border(2.dp, if (selected) c.accentSoft else c.surface, CircleShape)
            )
        }
        Spacer(Modifier.width(10.dp))
        DmText(h.name, if (selected) c.accent else c.text, 15.sp, Modifier.weight(1f), weight = FontWeight.Medium, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        if (count > 0) {
            Box(
                Modifier.height(22.dp).widthIn(min = 22.dp).clip(RoundedCornerShape(11.dp))
                    .background(if (selected) c.surface else c.surface2).padding(horizontal = 7.dp),
                contentAlignment = Alignment.Center
            ) { DmText("$count 条", if (selected) c.accent else c.text2, 12.sp, weight = FontWeight.Medium) }
        } else if (!h.up) {
            DmText("未连接", c.text3, 11.5.sp)
        }
        Spacer(Modifier.width(4.dp))
        Box(
            Modifier.size(32.dp).clip(RoundedCornerShape(10.dp)).noRippleClick { AppStore.selectHost(h.id); AppStore.openSheet("hmore") },
            contentAlignment = Alignment.Center
        ) { DmIcon("more", c.text2, size = 18.dp, contentDesc = "主机操作") }
    }
}

@Composable
private fun DrawerIntranetRow() {
    val c = dmColors()
    val selected = AppStore.selectedHostIds.contains(INTRANET_HOST_ID)
    val count = AppStore.intranet.size
    Row(
        Modifier.fillMaxWidth().padding(vertical = 6.dp).clip(RoundedCornerShape(12.dp))
            .background(if (selected) c.accentSoft else Color.Transparent)
            .noRippleClick { AppStore.pickHostAndShowHome(INTRANET_HOST_ID) }
            .padding(horizontal = 8.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(if (selected) c.surface else c.surface2),
            contentAlignment = Alignment.Center
        ) { DmIcon("globe", if (selected) c.accent else c.text2, size = 20.dp) }
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            DmText("内网", if (selected) c.accent else c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1)
            DmText(if (count > 0) "$count 个网页服务" else "直接访问网页服务", c.text3, 11.5.sp, maxLines = 1)
        }
        Spacer(Modifier.width(4.dp))
        Box(
            Modifier.size(32.dp).clip(RoundedCornerShape(10.dp)).noRippleClick { AppStore.selectHost(INTRANET_HOST_ID); AppStore.openSheet("ihmore") },
            contentAlignment = Alignment.Center
        ) { DmIcon("more", c.text2, size = 18.dp, contentDesc = "内网操作") }
    }
}

@Composable
private fun DrawerFooterRow(icon: String, title: String, trailing: String, dot: Boolean = false, onClick: () -> Unit) {
    val c = dmColors()
    Row(
        Modifier.fillMaxWidth().height(46.dp).clip(RoundedCornerShape(10.dp)).noRippleClick(enabled = true, onClick = onClick).padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmIcon(icon, c.text2, size = 18.dp)
        Spacer(Modifier.width(10.dp))
        DmText(title, c.text, 15.sp, Modifier.weight(1f), weight = FontWeight.Medium)
        DmText(trailing, c.text3, 12.5.sp)
        if (dot) {
            Spacer(Modifier.width(6.dp))
            Box(Modifier.size(8.dp).clip(CircleShape).background(c.danger))
        }
    }
}

private val FILTERS = listOf("全部", "已连接", "已停止", "网页")

@Composable
private fun WebChip() {
    val c = dmColors()
    val count = AppStore.tunnels.count { it.status == "up" && it.web != null } + AppStore.enabledIntranet().size
    Row(
        Modifier.height(44.dp).noRippleClick { AppStore.openSheet("webservices") },
        verticalAlignment = Alignment.CenterVertically
    ) {
        Row(
            Modifier.height(28.dp).clip(RoundedCornerShape(14.dp))
                .background(if (count > 0) c.accentSoft else c.surface2).padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmIcon("globe", if (count > 0) c.accent else c.text3, size = 13.dp)
            Spacer(Modifier.width(4.dp))
            DmText("网页 $count", if (count > 0) c.accent else c.text3, 12.5.sp, weight = FontWeight.Medium)
        }
    }
}

@Composable
private fun HbChip() {
    val c = dmColors()
    Row(
        Modifier.height(44.dp).noRippleClick { AppStore.go(AppStore.SCREEN_SETTINGS) },
        verticalAlignment = Alignment.CenterVertically
    ) {
        Row(
            Modifier.height(28.dp).clip(RoundedCornerShape(14.dp)).background(c.surface).padding(start = 8.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmIcon("pulse", c.text3, size = 14.dp)
            Spacer(Modifier.width(4.dp))
            DmText("心跳 ${AppStore.settings.hbSeconds} 秒", c.text2, 12.5.sp, maxLines = 1)
            DmIcon("chevr", c.text3, size = 14.dp)
        }
    }
}

@Composable
private fun RestoreBanner(count: Int) {
    val c = dmColors()
    val text = "上次有 $count 条隧道在运行"
    Row(
        Modifier.fillMaxWidth().padding(bottom = 12.dp).clip(RoundedCornerShape(12.dp))
            .background(c.warnSoft).padding(start = 12.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmText(text, c.text, 13.sp, Modifier.weight(1f).padding(vertical = 8.dp, horizontal = 10.dp), maxLines = 1)
        DmText(
            "忽略", c.text2, 13.sp,
            Modifier.clip(RoundedCornerShape(8.dp)).noRippleClick { AppStore.dismissRestore() }.padding(horizontal = 10.dp, vertical = 8.dp)
        )
        DmText(
            "恢复", c.accent, 13.sp,
            Modifier.clip(RoundedCornerShape(8.dp)).noRippleClick { restoreLast() }.padding(horizontal = 10.dp, vertical = 8.dp),
            weight = FontWeight.Medium
        )
    }
}

@Composable
private fun IntranetSyncBanner() {
    val c = dmColors()
    val running = AppStore.intranetSync.running
    val text = if (running) IntranetSyncLogic.MSG_SCANNING_BANNER else AppStore.intranetSyncBanner
    if (text.isEmpty()) return
    Row(
        Modifier.fillMaxWidth().padding(bottom = 12.dp).clip(RoundedCornerShape(12.dp))
            .background(c.warnSoft).padding(start = 12.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (running) {
            DmSpinner(c.accent, size = 16.dp)
            Spacer(Modifier.width(8.dp))
        }
        DmText(text, c.text, 13.sp, Modifier.weight(1f).padding(vertical = 8.dp, horizontal = 10.dp), maxLines = 2, lineBreak = LineBreak.Heading)
        if (!running) {
            if (AppStore.intranetSync.finished && AppStore.intranetSync.matched.isNotEmpty()) {
                DmText(
                    "查看", c.accent, 13.sp,
                    Modifier.clip(RoundedCornerShape(8.dp)).noRippleClick { AppStore.openSheet("syncresult") }
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                    weight = FontWeight.Medium
                )
            }
            DmText(
                "好的", c.accent, 13.sp,
                Modifier.clip(RoundedCornerShape(8.dp)).noRippleClick { AppStore.dismissIntranetSyncBanner() }
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                weight = FontWeight.Medium
            )
        }
    }
}

fun startAllTunnels(onDone: () -> Unit = {}) {
    val rest = AppStore.tunnels.filter { it.status != "up" }
    if (rest.isEmpty()) { AppStore.toast("所有隧道都已连接"); onDone(); return }
    if (AppStore.tunnels.isEmpty()) { AppStore.toast("没有需要启动的隧道"); onDone(); return }
    Thread {
        var ok = 0
        var fail = 0
        for (t in rest) {
            val res = TunnelEngine.startTunnelBlocking(t.id)
            if (res.first) ok++ else fail++
        }
        val msg = when {
            ok > 0 && fail == 0 -> "已启动 $ok 条隧道"
            ok > 0 -> "已启动 $ok 条，$fail 条失败"
            else -> "启动失败，请打开隧道查看原因"
        }
        AppStore.toast(msg)
        android.os.Handler(android.os.Looper.getMainLooper()).post { onDone() }
    }.start()
}

private fun restoreLast() {
    val list = AppStore.lastUpTunnels()
    AppStore.dismissRestore()
    if (list.isEmpty()) { AppStore.toast("没有需要启动的隧道"); return }
    Thread {
        var ok = 0
        for (t in list) {
            if (TunnelEngine.startTunnelBlocking(t.id).first) ok++
        }
        if (ok > 0) AppStore.toast("已启动 $ok 条隧道")
    }.start()
}

private fun stopAllTunnels() {
    var n = 0
    for (t in AppStore.tunnels.toList()) {
        if (t.status != "off") { TunnelEngine.stopTunnel(t.id); n++ }
    }
    AppStore.toast(if (n > 0) "已停止 $n 条隧道" else "没有正在运行的隧道")
}

private fun openTunnel(t: Tunnel) {
    if (t.status == "up" && t.probe == "done" && t.web != null) {
        AppStore.openWebTab(t.id)
    } else {
        AppStore.selectTunnel(t.id)
        AppStore.go(AppStore.SCREEN_DETAIL)
    }
}

private fun quickToggle(t: Tunnel) {
    if (t.status == "up") {
        TunnelEngine.stopTunnel(t.id)
        AppStore.toast("隧道已停止")
    } else {
        Thread {
            val res = TunnelEngine.startTunnelBlocking(t.id)
            AppStore.toast(
                when {
                    res.first -> "隧道已启动"
                    res.second == TunnelEngine.BUSY_MSG -> "隧道正忙，请稍后再试"
                    else -> res.second ?: "隧道启动失败"
                }
            )
        }.start()
    }
}

@Composable
private fun FilterEmpty(onClear: () -> Unit) {
    val c = dmColors()
    Column(
        Modifier.fillMaxWidth().padding(vertical = 36.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        DmIcon("search", c.text3, size = 28.dp)
        Spacer(Modifier.height(10.dp))
        DmText("没有符合条件的隧道", c.text3, 13.5.sp)
        Spacer(Modifier.height(4.dp))
        DmText("请调整或清除搜索与筛选条件后重试", c.text3, 12.5.sp)
        Spacer(Modifier.height(14.dp))
        PrimaryButton("清除搜索与筛选", onClear, Modifier.widthIn(min = 180.dp), height = 40.dp, secondary = true)
    }
}

private fun matchesSearch(t: Tunnel, q: String): Boolean =
    IntranetSyncLogic.tunnelMatchesQuery(t, AppStore.host(t.hostId), q)

private fun matchesIntranetSearch(s: IntranetService, q: String): Boolean =
    IntranetSyncLogic.intranetMatchesQuery(s, AppStore.tunnel(s.sourceTunnelId), q)

private fun tunnelSuggestionStatus(t: Tunnel): String = when (t.status) {
    "up" -> "已连接"
    "down" -> "已断开"
    else -> "已停止"
}

@Composable
private fun TunnelSearchBox(
    query: String,
    onQueryChange: (String) -> Unit,
    showClear: Boolean,
    onClear: () -> Unit,
    onOpen: () -> Unit
) {
    val c = dmColors()
    val focusRequester = remember { FocusRequester() }
    Row(
        Modifier.fillMaxWidth().height(42.dp).clip(RoundedCornerShape(12.dp))
            .background(c.surface).border(1.dp, c.line, RoundedCornerShape(12.dp))
            .noRippleClick { onOpen(); focusRequester.requestFocus() }
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmIcon("search", c.text3, size = 17.dp)
        Spacer(Modifier.width(8.dp))
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
            if (query.isEmpty()) {
                DmText("搜索主机、端口或地址", c.text3, 14.sp, maxLines = 1)
            }
            BasicTextField(
                value = query,
                onValueChange = { onQueryChange(it); onOpen() },
                singleLine = true,
                cursorBrush = SolidColor(c.accent),
                textStyle = TextStyle(color = c.text, fontSize = 14.sp),
                modifier = Modifier.fillMaxWidth()
                    .focusRequester(focusRequester)
                    .onFocusChanged { state -> if (state.isFocused) onOpen() }
            )
        }
        if (showClear) {
            Spacer(Modifier.width(6.dp))
            Box(
                Modifier.size(28.dp).clip(CircleShape)
                    .noRippleClick { onClear() }
                    .semantics { contentDescription = "清除搜索" },
                contentAlignment = Alignment.Center
            ) { DmIcon("close", c.text2, size = 16.dp) }
        }
    }
}

@Composable
private fun SuggestionCheck(checked: Boolean) {
    val c = dmColors()
    val shape = RoundedCornerShape(6.dp)
    Box(
        Modifier.size(19.dp).clip(shape)
            .background(if (checked) c.accentSolid else Color.Transparent)
            .border(1.5.dp, if (checked) c.accentSolid else c.line2, shape),
        contentAlignment = Alignment.Center
    ) {
        if (checked) DmIcon("check", Color.White, size = 13.dp)
    }
}

@Composable
private fun HostSuggestionRow(h: Host, checked: Boolean, onToggle: () -> Unit) {
    val c = dmColors()
    Row(
        Modifier.fillMaxWidth().heightIn(min = 54.dp)
            .noRippleClick { onToggle() }
            .semantics(mergeDescendants = true) {
                role = Role.Checkbox
                stateDescription = if (checked) "已选择" else "未选择"
            }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SuggestionCheck(checked)
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            DmText(h.name, c.text, 14.sp, weight = FontWeight.Medium, maxLines = 1)
            Spacer(Modifier.height(2.dp))
            DmText("${h.user}@${h.addr}:${h.port}", c.text2, 12.sp, mono = true, maxLines = 1)
        }
        Spacer(Modifier.width(8.dp))
        DmText(if (h.up) "已连接" else "未连接", if (h.up) c.ok else c.text3, 12.sp, maxLines = 1)
    }
}

@Composable
private fun IntranetSuggestionRow(checked: Boolean, onToggle: () -> Unit) {
    val c = dmColors()
    val count = AppStore.intranet.size
    Row(
        Modifier.fillMaxWidth().heightIn(min = 54.dp)
            .noRippleClick { onToggle() }
            .semantics(mergeDescendants = true) {
                role = Role.Checkbox
                stateDescription = if (checked) "已选择" else "未选择"
            }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SuggestionCheck(checked)
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            DmText("内网", c.text, 14.sp, weight = FontWeight.Medium, maxLines = 1)
            Spacer(Modifier.height(2.dp))
            DmText(if (count > 0) "$count 个网页服务" else "直接访问网页服务", c.text2, 12.sp, maxLines = 1)
        }
        Spacer(Modifier.width(8.dp))
        DmText("网页服务", c.text3, 12.sp, maxLines = 1)
    }
}

@Composable
private fun TunnelSuggestionRow(t: Tunnel, checked: Boolean, onToggle: () -> Unit) {
    val c = dmColors()
    val hostName = AppStore.host(t.hostId)?.name ?: "未知主机"
    val remote = effectiveRemoteHost(t.rhost)
    val sub = buildString {
        append(hostName)
        if (remote != "127.0.0.1") append(" · ").append(remote)
        append(" · ").append(tunnelSuggestionStatus(t))
    }
    Row(
        Modifier.fillMaxWidth().heightIn(min = 58.dp)
            .noRippleClick { onToggle() }
            .semantics(mergeDescendants = true) {
                role = Role.Checkbox
                stateDescription = if (checked) "已选择" else "未选择"
            }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SuggestionCheck(checked)
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            val displayName = IntranetSyncLogic.tunnelDisplayName(t)
            DmText(
                (if (displayName.isNotBlank()) displayName + " · " else "") + "远程 :${t.rp} → 本地 :${t.lp}",
                c.text, 13.5.sp, mono = true, weight = FontWeight.Medium, maxLines = 1
            )
            Spacer(Modifier.height(2.dp))
            DmText(sub, c.text2, 12.sp, maxLines = 1)
        }
    }
}

@Composable
private fun TunnelAutocompletePanel(
    query: String,
    selectedHostIds: Set<String>,
    selectedTunnelIds: Set<String>,
    onToggleHost: (String) -> Unit,
    onToggleTunnel: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val c = dmColors()
    val hostMode = query.trim().isEmpty()
    val shape = RoundedCornerShape(12.dp)
    val scroll = rememberScrollState()
    LaunchedEffect(hostMode) { scroll.scrollTo(0) }
    Column(
        modifier.fillMaxWidth().padding(top = 6.dp)
            .clip(shape).background(c.surface)
            .border(1.dp, c.line, shape)
    ) {
        DmText(
            if (hostMode) "已配置的主机" else "相关隧道",
            c.text2, 12.5.sp,
            Modifier.padding(start = 14.dp, end = 14.dp, top = 10.dp, bottom = 8.dp),
            weight = FontWeight.Medium
        )
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
        Column(Modifier.fillMaxWidth().heightIn(max = 320.dp).verticalScroll(scroll)) {
            if (hostMode) {
                val hosts = AppStore.hosts
                val showIntranet = AppStore.settings.intranetEnabled
                if (hosts.isEmpty() && !showIntranet) {
                    DmText(
                        "还没有配置好的主机", c.text3, 13.sp,
                        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 18.dp)
                    )
                } else {
                    if (showIntranet) {
                        IntranetSuggestionRow(INTRANET_HOST_ID in selectedHostIds) { onToggleHost(INTRANET_HOST_ID) }
                    }
                    hosts.forEach { h ->
                        HostSuggestionRow(h, h.id in selectedHostIds) { onToggleHost(h.id) }
                    }
                }
            } else {
                val q = query.trim().lowercase()
                val matched = AppStore.tunnels.filter { matchesSearch(it, q) }
                if (matched.isEmpty()) {
                    DmText(
                        "没有匹配的隧道", c.text3, 13.sp,
                        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 18.dp)
                    )
                } else {
                    matched.forEach { t ->
                        TunnelSuggestionRow(t, t.id in selectedTunnelIds) { onToggleTunnel(t.id) }
                    }
                }
            }
        }
    }
}

@Composable
private fun SelectedChip(label: String, onRemove: () -> Unit) {
    val c = dmColors()
    Row(
        Modifier.height(28.dp).clip(RoundedCornerShape(14.dp)).background(c.accentSoft)
            .padding(start = 10.dp, end = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        DmText(label, c.accent, 12.5.sp, weight = FontWeight.Medium, maxLines = 1)
        Spacer(Modifier.width(2.dp))
        Box(
            Modifier.size(24.dp).clip(CircleShape)
                .noRippleClick { onRemove() }
                .semantics { contentDescription = "取消选择 $label" },
            contentAlignment = Alignment.Center
        ) { DmIcon("close", c.accent, size = 12.dp) }
    }
}

@Composable
private fun TunnelSelectionChips(
    selectedHostIds: Set<String>,
    selectedTunnelIds: Set<String>,
    onRemoveHost: (String) -> Unit,
    onRemoveTunnel: (String) -> Unit,
    onClearSelected: () -> Unit,
    modifier: Modifier = Modifier
) {
    val c = dmColors()
    val hosts = AppStore.hosts.filter { it.id in selectedHostIds }
    val tunnels = AppStore.tunnels.filter { it.id in selectedTunnelIds }
    val intranetSelected = AppStore.settings.intranetEnabled && INTRANET_HOST_ID in selectedHostIds
    FlowRow(
        modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        if (intranetSelected) {
            SelectedChip("内网") { onRemoveHost(INTRANET_HOST_ID) }
        }
        hosts.forEach { h ->
            SelectedChip(h.name) { onRemoveHost(h.id) }
        }
        tunnels.forEach { t ->
            val hostName = AppStore.host(t.hostId)?.name ?: "未知主机"
            SelectedChip("$hostName :${t.rp}→:${t.lp}") { onRemoveTunnel(t.id) }
        }
        Box(
            Modifier.height(28.dp).clip(RoundedCornerShape(14.dp))
                .noRippleClick { onClearSelected() }
                .semantics(mergeDescendants = true) { contentDescription = "清空已选" }
                .padding(horizontal = 10.dp),
            contentAlignment = Alignment.Center
        ) {
            DmText("清空已选", c.text2, 12.5.sp, weight = FontWeight.Medium, maxLines = 1)
        }
    }
}

@Composable
private fun TunnelSearchArea(
    query: String,
    onQueryChange: (String) -> Unit,
    dropdownOpen: Boolean,
    onDropdownOpen: (Boolean) -> Unit,
    selectedHostIds: Set<String>,
    selectedTunnelIds: Set<String>,
    onToggleHost: (String) -> Unit,
    onToggleTunnel: (String) -> Unit,
    onRemoveHost: (String) -> Unit,
    onRemoveTunnel: (String) -> Unit,
    onClearSelected: () -> Unit,
    onClearAll: () -> Unit,
    modifier: Modifier = Modifier
) {
    val liveHosts = AppStore.hosts.filter { it.id in selectedHostIds }
    val liveTunnels = AppStore.tunnels.filter { it.id in selectedTunnelIds }
    val intranetSelected = AppStore.settings.intranetEnabled && INTRANET_HOST_ID in selectedHostIds
    val hasSelection = liveHosts.isNotEmpty() || liveTunnels.isNotEmpty() || intranetSelected
    Column(modifier) {
        TunnelSearchBox(
            query = query,
            onQueryChange = onQueryChange,
            showClear = query.isNotEmpty() || hasSelection,
            onClear = onClearAll,
            onOpen = { onDropdownOpen(true) }
        )
        if (hasSelection) {
            Spacer(Modifier.height(8.dp))
            TunnelSelectionChips(
                selectedHostIds = selectedHostIds,
                selectedTunnelIds = selectedTunnelIds,
                onRemoveHost = onRemoveHost,
                onRemoveTunnel = onRemoveTunnel,
                onClearSelected = onClearSelected
            )
        }
        if (dropdownOpen) {
            TunnelAutocompletePanel(
                query = query,
                selectedHostIds = selectedHostIds,
                selectedTunnelIds = selectedTunnelIds,
                onToggleHost = onToggleHost,
                onToggleTunnel = onToggleTunnel
            )
        }
    }
}

@Composable
private fun BatchButtons(filter: String) {
    val c = dmColors()
    val upCount = AppStore.tunnels.count { it.status == "up" }
    val restCount = AppStore.tunnels.size - upCount
    var starting by remember { mutableStateOf(false) }
    val active = AppStore.tunnels.any { it.status != "off" }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Row(
            Modifier.height(36.dp).clip(RoundedCornerShape(18.dp))
                .background(if (upCount > 0) c.accentSoft else c.surface)
                .border(1.dp, if (upCount > 0) Color.Transparent else c.line, RoundedCornerShape(18.dp))
                .noRippleClick(enabled = !starting) {
                    if (restCount == 0) { AppStore.toast("所有隧道都已连接"); return@noRippleClick }
                    starting = true
                    startAllTunnels { starting = false }
                }
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmText(
                if (starting) "启动中…" else if (upCount == 0 || restCount == 0) "全部启动" else "启动其余 $restCount 条",
                if (upCount > 0) c.accent else c.text2, 13.sp, weight = FontWeight.Medium
            )
        }
        Spacer(Modifier.width(8.dp))
        Row(
            Modifier.height(36.dp).clip(RoundedCornerShape(18.dp)).background(c.surface)
                .border(1.dp, c.line, RoundedCornerShape(18.dp))
                .noRippleClick(enabled = active) { stopAllTunnels() }
                .padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmText("全部停止", if (active) c.text2 else c.text3.copy(alpha = 0.5f), 13.sp, weight = FontWeight.Medium)
        }
    }
}

@Composable
fun HomeScreen() {
    val c = dmColors()
    val focusManager = LocalFocusManager.current
    var filterIdx by remember { mutableStateOf(0) }
    var query by remember { mutableStateOf("") }
    var dropdownOpen by remember { mutableStateOf(false) }
    val selectedHostIds = AppStore.selectedHostIds
    val selectedTunnelIds = AppStore.selectedTunnelIds
    var rootCoords by remember { mutableStateOf<LayoutCoordinates?>(null) }
    var searchAreaBounds by remember { mutableStateOf(Rect.Zero) }
    val tunnels = AppStore.tunnels
    val intranetItems = AppStore.enabledIntranet()
    val liveHosts = AppStore.hosts.filter { it.id in selectedHostIds }
    val liveTunnels = AppStore.tunnels.filter { it.id in selectedTunnelIds }
    val intranetSelected = AppStore.settings.intranetEnabled && INTRANET_HOST_ID in selectedHostIds
    val hasSelection = liveHosts.isNotEmpty() || liveTunnels.isNotEmpty() || intranetSelected
    val q = query.trim().lowercase()
    val visible = tunnels.filter { t ->
        val passFilter = when (filterIdx) {
            1 -> t.status == "up"
            2 -> t.status != "up"
            3 -> t.status == "up" && t.web != null
            else -> true
        }
        if (!passFilter) return@filter false
        if (!matchesSearch(t, q)) return@filter false
        if (!hasSelection) return@filter true
        liveHosts.any { it.id == t.hostId } || liveTunnels.any { it.id == t.id }
    }
    val visibleIntranet = intranetItems.filter { s ->
        val passFilter = filterIdx == 0 || filterIdx == 3
        if (!passFilter) return@filter false
        if (!matchesIntranetSearch(s, q)) return@filter false
        if (!hasSelection) return@filter true
        intranetSelected
    }
    val visibleCount = visible.size + visibleIntranet.size
    val totalCount = tunnels.size + intranetItems.size
    val toggleHostSelection: (String) -> Unit = { id ->
        AppStore.toggleHostFilter(id)
    }
    val toggleTunnelSelection: (String) -> Unit = { id ->
        AppStore.toggleTunnelFilter(id)
    }
    val clearSelection: () -> Unit = {
        AppStore.clearHostFilters()
    }
    val clearAll: () -> Unit = {
        query = ""
        filterIdx = 0
        AppStore.clearHostFilters()
        dropdownOpen = false
        focusManager.clearFocus()
    }
    val searchAreaModifier = Modifier.fillMaxWidth().onGloballyPositioned { searchAreaBounds = it.boundsInWindow() }
    val restore = if (!AppStore.restoreDismissed) AppStore.lastUpTunnels() else emptyList()
    val hbSec = if (AppStore.settings.hbSeconds > 0) AppStore.settings.hbSeconds else 10
    Box(
        Modifier.fillMaxSize().background(c.bg)
            .onGloballyPositioned { rootCoords = it }
            .pointerInput(dropdownOpen) {
                if (!dropdownOpen) return@pointerInput
                awaitPointerEventScope {
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        if (event.type == PointerEventType.Press) {
                            val change = event.changes.firstOrNull() ?: continue
                            val coords = rootCoords
                            val windowPos = coords?.localToWindow(change.position) ?: change.position
                            if (!searchAreaBounds.contains(windowPos)) {
                                dropdownOpen = false
                                focusManager.clearFocus()
                            }
                        }
                    }
                }
            }
    ) {
        if (AppStore.wide) {
            Column(Modifier.fillMaxSize()) {
                WideHead("隧道", sub = "${visibleCount} 条隧道") {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        WebChip()
                        Spacer(Modifier.width(10.dp))
                        HbChip()
                        Spacer(Modifier.width(10.dp))
                        Row(
                            Modifier.height(36.dp).clip(RoundedCornerShape(18.dp)).background(c.accentSolid)
                                .noRippleClick { AppStore.editingHostId = ""; AppStore.go(AppStore.SCREEN_ADD_HOST) }
                                .padding(horizontal = 16.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            DmIcon("plus", Color.White, size = 16.dp)
                            Spacer(Modifier.width(6.dp))
                            DmText("添加主机", Color.White, 14.sp, weight = FontWeight.Medium)
                        }
                    }
                }
                if (AppStore.intranetSync.running || AppStore.intranetSyncBanner.isNotEmpty()) {
                    Box(Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, top = 8.dp)) {
                        IntranetSyncBanner()
                    }
                }
                if (totalCount == 0) {
                    Column(
                        Modifier.fillMaxWidth().weight(1f).padding(start = 20.dp, end = 20.dp, bottom = 30.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Box(
                            Modifier.size(72.dp).clip(RoundedCornerShape(22.dp)).background(c.surface).border(1.dp, c.line, RoundedCornerShape(22.dp)),
                            contentAlignment = Alignment.Center
                        ) { DmIcon("logo", c.text3, size = 34.dp) }
                        Spacer(Modifier.height(18.dp))
                        DmText("还没有隧道", c.text, 17.sp, weight = FontWeight.Medium)
                        Spacer(Modifier.height(6.dp))
                        DmText(
                            if (AppStore.settings.intranetEnabled)
                                "添加主机后，在侧边栏主机的「更多」菜单中新建隧道；\n也可在「内网」主机「更多」菜单添加或同步网页服务。"
                            else
                                "添加主机后，在侧边栏主机的「更多」菜单中新建隧道，\n远程服务就能在本地使用。",
                            c.text2, 13.5.sp, lineHeight = 21.5.sp, align = androidx.compose.ui.text.style.TextAlign.Center
                        )
                        Spacer(Modifier.height(22.dp))
                        PrimaryButton("添加主机", { AppStore.editingHostId = ""; AppStore.go(AppStore.SCREEN_ADD_HOST) }, Modifier.widthIn(min = 200.dp))
                    }
                } else {
                    Column(
                        Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())
                            .padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 96.dp)
                    ) {
                        if (restore.isNotEmpty()) RestoreBanner(restore.size)
                        TunnelSearchArea(
                            query = query,
                            onQueryChange = { query = it },
                            dropdownOpen = dropdownOpen,
                            onDropdownOpen = { dropdownOpen = it },
                            selectedHostIds = selectedHostIds,
                            selectedTunnelIds = selectedTunnelIds,
                            onToggleHost = toggleHostSelection,
                            onToggleTunnel = toggleTunnelSelection,
                            onRemoveHost = { id -> AppStore.removeHostFilter(id) },
                            onRemoveTunnel = { id -> AppStore.removeTunnelFilter(id) },
                            onClearSelected = clearSelection,
                            onClearAll = clearAll,
                            modifier = searchAreaModifier
                        )
                        Spacer(Modifier.height(10.dp))
                        Row(Modifier.fillMaxWidth().padding(bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.width(340.dp)) {
                                SegControl(FILTERS, FILTERS[filterIdx], { filterIdx = FILTERS.indexOf(it) }, { it }, Modifier.fillMaxWidth())
                            }
                            Spacer(Modifier.weight(1f))
                            BatchButtons(FILTERS[filterIdx])
                        }
                        if (visibleCount == 0) {
                            FilterEmpty { clearAll() }
                        } else {
                            val cols = if (AppStore.gridCols >= 2) AppStore.gridCols else 2
                            BoxWithConstraints(Modifier.fillMaxWidth()) {
                                val cw = ((maxWidth - 14.dp * (cols - 1)) / cols)
                                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                                    visible.chunked(cols).forEach { row ->
                                        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                            row.forEach { t ->
                                                TunnelGridCard(
                                                    t, AppStore.host(t.hostId), hbSec, cols, cw.value.toInt(),
                                                    onTap = { openTunnel(t) },
                                                    onQuick = { quickToggle(t) },
                                                    modifier = Modifier.weight(1f)
                                                )
                                            }
                                            repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                                        }
                                    }
                                    visibleIntranet.chunked(cols).forEach { row ->
                                        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                            row.forEach { s ->
                                                IntranetGridCard(
                                                    s, cols, cw.value.toInt(),
                                                    onTap = { AppStore.openWebTab(intranetTabId(s.id)) },
                                                    onMore = {
                                                        AppStore.currentIntranetId = s.id
                                                        AppStore.openSheet("intramore")
                                                    },
                                                    modifier = Modifier.weight(1f)
                                                )
                                            }
                                            repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                                        }
                                    }
                                }
                            }
                        }
                        Spacer(Modifier.height(8.dp))
                        HintText("带「网页」标签的隧道点开即用；其他服务请在本地通过 127.0.0.1:端口 连接。")
                    }
                }
            }
        } else {
            Column(Modifier.fillMaxSize()) {
                TopBar("隧道", leftIcon = "menu", onLeft = { AppStore.openDrawer() }) {
                    IconButton44("plus", "添加", { AppStore.editingHostId = ""; AppStore.go(AppStore.SCREEN_ADD_HOST) })
                }
                if (AppStore.intranetSync.running || AppStore.intranetSyncBanner.isNotEmpty()) {
                    Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 8.dp)) {
                        IntranetSyncBanner()
                    }
                }
                if (totalCount == 0) {
                    Column(
                        Modifier.fillMaxWidth().weight(1f).padding(start = 20.dp, end = 20.dp, bottom = 60.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Box(
                            Modifier.size(72.dp).clip(RoundedCornerShape(22.dp)).background(c.surface).border(1.dp, c.line, RoundedCornerShape(22.dp)),
                            contentAlignment = Alignment.Center
                        ) { DmIcon("logo", c.text3, size = 34.dp) }
                        Spacer(Modifier.height(20.dp))
                        DmText("还没有隧道", c.text, 17.sp, weight = FontWeight.Medium)
                        Spacer(Modifier.height(6.dp))
                        DmText(
                            if (AppStore.settings.intranetEnabled)
                                "添加主机后，在侧边栏主机的「更多」菜单中新建隧道；\n也可在「内网」主机「更多」菜单添加或同步网页服务。"
                            else
                                "添加主机后，在侧边栏主机的「更多」菜单中新建隧道，\n远程服务就能在本地使用。",
                            c.text2, 13.5.sp, lineHeight = 21.5.sp, align = androidx.compose.ui.text.style.TextAlign.Center
                        )
                        Spacer(Modifier.height(22.dp))
                        PrimaryButton("添加主机", { AppStore.editingHostId = ""; AppStore.go(AppStore.SCREEN_ADD_HOST) })
                    }
                } else {
                    Column(
                        Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())
                            .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 96.dp)
                    ) {
                        if (restore.isNotEmpty()) RestoreBanner(restore.size)
                        TunnelSearchArea(
                            query = query,
                            onQueryChange = { query = it },
                            dropdownOpen = dropdownOpen,
                            onDropdownOpen = { dropdownOpen = it },
                            selectedHostIds = selectedHostIds,
                            selectedTunnelIds = selectedTunnelIds,
                            onToggleHost = toggleHostSelection,
                            onToggleTunnel = toggleTunnelSelection,
                            onRemoveHost = { id -> AppStore.removeHostFilter(id) },
                            onRemoveTunnel = { id -> AppStore.removeTunnelFilter(id) },
                            onClearSelected = clearSelection,
                            onClearAll = clearAll,
                            modifier = searchAreaModifier
                        )
                        Spacer(Modifier.height(8.dp))
                        Row(Modifier.fillMaxWidth().padding(bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            Row(Modifier.padding(start = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                                DmText("${visibleCount}", c.text, 13.sp, weight = FontWeight.Medium)
                                DmText(" 条隧道", c.text2, 13.sp)
                            }
                            WebChip()
                            Spacer(Modifier.weight(1f))
                            HbChip()
                        }
                        Box(Modifier.fillMaxWidth()) { SegControl(FILTERS, FILTERS[filterIdx], { filterIdx = FILTERS.indexOf(it) }, { it }, Modifier.fillMaxWidth()) }
                        Spacer(Modifier.height(8.dp))
                        val upAll = tunnels.all { it.status == "up" }
                        val restN = tunnels.count { it.status != "up" }
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            DmText(if (filterIdx == 0) "" else "${visibleCount} / ${totalCount}", c.text3, 13.sp, Modifier.padding(start = 4.dp))
                            Spacer(Modifier.weight(1f))
                            BatchButtons(FILTERS[filterIdx])
                        }
                        Spacer(Modifier.height(10.dp))
                        if (visibleCount == 0) {
                            FilterEmpty { clearAll() }
                        } else if (AppStore.gridCols >= 2) {
                            val cols = AppStore.gridCols
                            BoxWithConstraints(Modifier.fillMaxWidth()) {
                                val cw = ((maxWidth - 12.dp * (cols - 1)) / cols)
                                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                    visible.chunked(cols).forEach { row ->
                                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                            row.forEach { t ->
                                                TunnelGridCard(
                                                    t, AppStore.host(t.hostId), hbSec, cols, cw.value.toInt(),
                                                    onTap = { openTunnel(t) },
                                                    onQuick = { quickToggle(t) },
                                                    modifier = Modifier.weight(1f)
                                                )
                                            }
                                            repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                                        }
                                    }
                                    visibleIntranet.chunked(cols).forEach { row ->
                                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                            row.forEach { s ->
                                                IntranetGridCard(
                                                    s, cols, cw.value.toInt(),
                                                    onTap = { AppStore.openWebTab(intranetTabId(s.id)) },
                                                    onMore = {
                                                        AppStore.currentIntranetId = s.id
                                                        AppStore.openSheet("intramore")
                                                    },
                                                    modifier = Modifier.weight(1f)
                                                )
                                            }
                                            repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                                        }
                                    }
                                }
                            }
                        } else {
                            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                visible.forEach { t ->
                                    TunnelCard(t, AppStore.host(t.hostId), hbSec, { openTunnel(t) }, { quickToggle(t) })
                                }
                                visibleIntranet.forEach { s ->
                                    IntranetCard(
                                        s,
                                        onTap = { AppStore.openWebTab(intranetTabId(s.id)) },
                                        onMore = {
                                            AppStore.currentIntranetId = s.id
                                            AppStore.openSheet("intramore")
                                        }
                                    )
                                }
                            }
                        }
                        Spacer(Modifier.height(12.dp))
                        HintText("带「网页」标签的隧道点开即用；其他服务请在本地通过 127.0.0.1:端口 连接。")
                    }
                }
            }
        }
    }
}

@Composable
fun HomeFab() {
    val c = dmColors()
    val density = LocalDensity.current
    var rootW by remember { mutableStateOf(0f) }
    var rootH by remember { mutableStateOf(0f) }
    var moved by remember { mutableStateOf(false) }
    var fx by remember { mutableStateOf(0f) }
    var fy by remember { mutableStateOf(0f) }
    val maxX = (rootW - with(density) { 72.dp.toPx() }).coerceAtLeast(0f)
    val maxY = (rootH - with(density) { 80.dp.toPx() }).coerceAtLeast(0f)
    val count = AppStore.tunnels.count { it.status == "up" && it.web != null } + AppStore.enabledIntranet().size
    Box(Modifier.fillMaxSize().onGloballyPositioned { coords -> rootW = coords.size.width.toFloat(); rootH = coords.size.height.toFloat() }) {
        Box(
            Modifier
                .offset {
                    val x = if (moved) fx else maxX
                    val y = if (moved) fy else maxY
                    IntOffset(x.roundToInt(), y.roundToInt())
                }
                .size(56.dp).shadow(14.dp, CircleShape, ambientColor = Color(0x22000000), spotColor = Color(0x22000000))
                .clip(CircleShape).background(c.surface).border(1.dp, c.line, CircleShape)
                .pointerInput(Unit) {
                    detectDragGestures(
                        onDragStart = {
                            if (!moved) { fx = maxX; fy = maxY; moved = true }
                        },
                        onDrag = { change, drag ->
                            change.consume()
                            fx = (fx + drag.x).coerceIn(with(density) { 16.dp.toPx() }, maxX)
                            fy = (fy + drag.y).coerceIn(with(density) { 16.dp.toPx() }, maxY)
                        },
                        onDragEnd = {
                            val mid = (with(density) { 16.dp.toPx() } + maxX) / 2f
                            fx = if (fx <= mid) with(density) { 16.dp.toPx() } else maxX
                        }
                    )
                }
                .noRippleClick {
                    if (AppStore.webTabs.isNotEmpty()) AppStore.openWebWorkspace() else AppStore.openSheet("webservices")
                },
            contentAlignment = Alignment.Center
        ) {
            DmIcon("globe", c.accent, size = 24.dp, contentDesc = "网页服务工作区，$count 个可用")
            if (count > 0) {
                Box(
                    Modifier.align(Alignment.TopEnd).offset(2.dp, (-2).dp).size(20.dp)
                        .clip(CircleShape).background(c.accentSolid).border(2.dp, c.surface, CircleShape),
                    contentAlignment = Alignment.Center
                ) { DmText("$count", Color.White, 11.sp, weight = FontWeight.Medium) }
            }
        }
    }
}
