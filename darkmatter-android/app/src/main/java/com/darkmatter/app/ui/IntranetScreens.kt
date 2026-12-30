package com.darkmatter.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.darkmatter.app.model.intranetTabId
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.IntranetLogic

/**
 * 添加内网网页：输入「远程主机 IP」「端口」与选填的「服务名」，
 * 直接 HTTP(S) 探测，只有探测到网页服务才允许创建。
 */
@Composable
fun AddIntranetScreen() {
    val c = dmColors()
    var host by remember { mutableStateOf("") }
    var port by remember { mutableStateOf("") }
    var serviceName by remember { mutableStateOf("") }
    var hostErr by remember { mutableStateOf("") }
    var portErr by remember { mutableStateOf("") }
    var probeErr by remember { mutableStateOf("") }
    var probing by remember { mutableStateOf(false) }
    val hostFocus = remember { FocusRequester() }
    val portFocus = remember { FocusRequester() }

    fun submit() {
        if (probing) return
        hostErr = ""; portErr = ""; probeErr = ""
        val h = host.trim()
        val he = IntranetLogic.validateHost(h)
        if (he.isNotEmpty()) {
            hostErr = he
            try { hostFocus.requestFocus() } catch (_: Throwable) {}
            return
        }
        val p = port.trim().toIntOrNull()
        val pe = IntranetLogic.validatePort(p)
        if (pe.isNotEmpty() || p == null) {
            portErr = pe
            try { portFocus.requestFocus() } catch (_: Throwable) {}
            return
        }
        if (IntranetLogic.isDuplicate(AppStore.intranet, h, p)) {
            probeErr = IntranetLogic.MSG_DUPLICATE
            return
        }
        probing = true
        AppStore.addIntranet(h, port, serviceName) { ok, id, error ->
            probing = false
            if (ok) {
                AppStore.toast("已添加内网网页")
                AppStore.resetHome()
                AppStore.openWebTab(intranetTabId(id))
            } else {
                probeErr = error.ifEmpty { "探测失败，请检查 IP 和端口" }
            }
        }
    }

    @Composable fun formContent() {
        Column(Modifier.fillMaxWidth()) {
            DmCard {
                Column(Modifier.fillMaxWidth()) {
                    InputRow(
                        "远程主机 IP", host,
                        { host = it; if (hostErr.isNotEmpty()) hostErr = ""; if (probeErr.isNotEmpty()) probeErr = "" },
                        placeholder = "IP 或域名，例如 192.168.1.10", labelWidth = 104.dp,
                        error = hostErr, focusRequester = hostFocus
                    )
                    InputRow(
                        "端口", port,
                        { v -> port = v.filter { it.isDigit() }.take(5); if (portErr.isNotEmpty()) portErr = ""; if (probeErr.isNotEmpty()) probeErr = "" },
                        placeholder = "服务端口，例如 8080", labelWidth = 104.dp, error = portErr,
                        keyboardType = KeyboardType.Number, topBorder = true, focusRequester = portFocus
                    )
                    InputRow(
                        "服务名", serviceName,
                        { v -> serviceName = v; if (probeErr.isNotEmpty()) probeErr = "" },
                        placeholder = "选填，留空时显示网页标题", labelWidth = 104.dp, topBorder = true
                    )
                }
            }
            if (probeErr.isNotEmpty()) {
                DmText(probeErr, c.danger, 12.5.sp, Modifier.padding(start = 4.dp, top = 10.dp))
            }
            HintText(
                "内网模式不经过 SSH 隧道，直接访问该地址；只有探测到网页服务才会创建。",
                Modifier.padding(top = 12.dp, bottom = 12.dp)
            )
        }
    }

    val actionLabel = if (probing) "正在探测…" else "探测并添加"

    Column(Modifier.fillMaxSize().background(c.bg)) {
        if (AppStore.wide) {
            WideHead("添加内网网页", onBack = { AppStore.back() })
            Column(
                modifier = Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 24.dp, end = 24.dp, top = 4.dp, bottom = 30.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(Modifier.widthIn(max = 560.dp).fillMaxWidth()) {
                    Column(Modifier.fillMaxWidth()) { formContent() }
                }
            }
            WideFooter {
                PrimaryButton(actionLabel, { submit() }, Modifier.widthIn(min = 200.dp), enabled = !probing)
            }
        } else {
            TopBar("添加内网网页", leftIcon = "back", onLeft = { AppStore.back() })
            Column(
                modifier = Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 30.dp)
            ) { formContent() }
            Column(Modifier.fillMaxWidth().background(c.surface)) {
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
                Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 28.dp)) {
                    PrimaryButton(actionLabel, { submit() }, Modifier.fillMaxWidth(), enabled = !probing)
                }
            }
        }
    }
}
