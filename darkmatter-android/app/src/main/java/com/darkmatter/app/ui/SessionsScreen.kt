package com.darkmatter.app.ui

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.darkmatter.app.model.fmtBytes
import com.darkmatter.app.model.fmtDuration
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.ActiveSession
import com.darkmatter.app.store.AppStore

@Composable
fun SessionsScreen() {
    val c = dmColors()
    val sessions = AppStore.activeSessions
    if (AppStore.wide) {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            WideHead("活动会话", sub = "${sessions.size} 个活动会话") { AppStore.back() }
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                SessionsBody(sessions)
            }
        }
    } else {
        Column(Modifier.fillMaxSize().background(c.bg)) {
            TopBar("活动会话", onLeft = { AppStore.back() })
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                SessionsBody(sessions)
            }
        }
    }
}

@Composable
private fun SessionsBody(sessions: List<ActiveSession>) {
    val c = dmColors()
    if (sessions.isEmpty()) {
        Column(
            Modifier.fillMaxWidth().padding(vertical = 60.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(
                Modifier.size(64.dp).clip(RoundedCornerShape(20.dp)).background(c.surface)
                    .border(1.dp, c.line, RoundedCornerShape(20.dp)),
                contentAlignment = Alignment.Center
            ) { DmIcon("pulse", c.text3, size = 30.dp) }
            Spacer(Modifier.size(16.dp))
            DmText("没有活动会话", c.text, 16.sp, weight = FontWeight.Medium)
            Spacer(Modifier.size(6.dp))
            DmText("启动隧道后，对应的 SSH 控制会话会显示在这里。", c.text3, 13.sp)
        }
        return
    }
    sessions.forEach { s -> SessionCard(s) }
}

@Composable
private fun SessionCard(s: ActiveSession) {
    val c = dmColors()
    DmCard(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(c.surface2),
                    contentAlignment = Alignment.Center
                ) { DmIcon("server", c.text2, size = 20.dp) }
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    DmText(s.hostName, c.text, 15.sp, weight = FontWeight.Medium, maxLines = 1)
                    Spacer(Modifier.size(2.dp))
                    DmText(s.endpoint, c.text3, 12.5.sp, mono = true, maxLines = 1)
                }
                Row(
                    Modifier.height(32.dp).clip(RoundedCornerShape(16.dp)).background(c.dangerSoft)
                        .noRippleClick { TunnelEngine.disconnectHost(s.hostId) }
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) { DmText("断开会话", c.danger, 12.5.sp, weight = FontWeight.Medium) }
            }
            Spacer(Modifier.size(12.dp))
            Box(Modifier.fillMaxWidth().size(1.dp).background(c.line))
            Spacer(Modifier.size(12.dp))
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    DmText("运行中隧道", c.text3, 11.5.sp)
                    Spacer(Modifier.size(2.dp))
                    DmText("${s.runningTunnels} 条", c.text, 14.sp, weight = FontWeight.Medium, mono = true)
                }
                Column(Modifier.weight(1f)) {
                    DmText("会话时长", c.text3, 11.5.sp)
                    Spacer(Modifier.size(2.dp))
                    DmText(fmtDuration(s.durationSec), c.text, 14.sp, weight = FontWeight.Medium, mono = true)
                }
                Column(Modifier.weight(1.3f)) {
                    DmText("流量", c.text3, 11.5.sp)
                    Spacer(Modifier.size(2.dp))
                    val up = s.sent?.let { "↑" + fmtBytes(it) } ?: "↑—"
                    val down = s.recv?.let { "↓" + fmtBytes(it) } ?: "↓—"
                    DmText("$up  $down", c.text, 13.sp, weight = FontWeight.Medium, mono = true, maxLines = 1)
                }
            }
        }
    }
}
