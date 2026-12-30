package com.darkmatter.app.ui

import android.os.Handler
import android.os.Looper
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.darkmatter.app.model.Host
import com.darkmatter.app.model.ParsedSshL
import com.darkmatter.app.model.effectiveRemoteHost
import com.darkmatter.app.model.formatFingerprint
import com.darkmatter.app.model.isValidRemoteHost
import com.darkmatter.app.model.parseSshCommand
import com.darkmatter.app.ssh.TunnelEngine
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.IntranetSyncLogic
import com.darkmatter.app.store.NetUtil

@Composable
private fun FormCard(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val c = dmColors()
    Box(
        modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp))
            .background(c.surface).border(1.dp, c.line, RoundedCornerShape(16.dp))
    ) { content() }
}

@Composable
private fun CardDivider() {
    val c = dmColors()
    Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
}

@Composable
private fun LinkRow(icon: String, text: String, danger: Boolean = false, topBorder: Boolean = false, onClick: () -> Unit) {
    val c = dmColors()
    Column(Modifier.fillMaxWidth()) {
        if (topBorder) CardDivider()
        Row(
            modifier = Modifier.fillMaxWidth().height(52.dp).noRippleClick(enabled = true, onClick = onClick)
                .padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmIcon(icon, if (danger) c.danger else c.text2, size = 20.dp)
            Spacer(Modifier.width(10.dp))
            DmText(text, if (danger) c.danger else c.text, 15.sp, maxLines = 1)
        }
    }
}

@Composable
fun AddHostScreen() {
    val c = dmColors()
    val editHost = remember {
        val eh = AppStore.editingHostId.takeIf { it.isNotEmpty() }?.let { AppStore.host(it) }
        if (eh == null && AppStore.editingHostId.isNotEmpty()) AppStore.editingHostId = ""
        val presetKeyId = eh?.keyId ?: AppStore.pendingHost?.keyId ?: ""
        if (presetKeyId.isNotEmpty()) AppStore.formKeyId = presetKeyId
        eh
    }
    val editing = editHost != null
    val editId = editHost?.id ?: ""
    val init = editHost ?: remember { AppStore.pendingHost }
    var name by remember { mutableStateOf(init?.name ?: "") }
    var addr by remember { mutableStateOf(init?.addr ?: "") }
    var port by remember { mutableStateOf(init?.port?.toString() ?: "22") }
    var user by remember { mutableStateOf(init?.user ?: "") }
    var authIdx by remember { mutableStateOf(if (init?.auth == "key") 1 else 0) }
    var password by remember { mutableStateOf(init?.password ?: "") }
    var showPw by remember { mutableStateOf(false) }
    var nameErr by remember { mutableStateOf("") }
    var addrErr by remember { mutableStateOf("") }
    var portErr by remember { mutableStateOf("") }
    var userErr by remember { mutableStateOf("") }
    var pwErr by remember { mutableStateOf("") }
    var keyErr by remember { mutableStateOf("") }
    val nameFocus = remember { FocusRequester() }
    val addrFocus = remember { FocusRequester() }
    val portFocus = remember { FocusRequester() }
    val userFocus = remember { FocusRequester() }
    val pwFocus = remember { FocusRequester() }
    val selKey = AppStore.key(AppStore.formKeyId)

    fun clearErrors() {
        nameErr = ""; addrErr = ""; portErr = ""; userErr = ""; pwErr = ""; keyErr = ""
    }

    fun submit() {
        val n = name.trim(); val a = addr.trim(); val u = user.trim()
        val p = port.trim().toIntOrNull()
        val auth = if (authIdx == 1) "key" else "password"
        clearErrors()
        var first: FocusRequester? = null
        if (n.isEmpty()) { nameErr = "请填写名称"; first = nameFocus }
        if (a.isEmpty()) { addrErr = "请填写主机地址"; if (first == null) first = addrFocus }
        if (p == null || p < 1 || p > 65535) { portErr = "端口需为 1 到 65535 之间的整数"; if (first == null) first = portFocus }
        if (u.isEmpty()) { userErr = "请填写用户名"; if (first == null) first = userFocus }
        if (auth == "password" && password.isEmpty()) { pwErr = "请填写密码"; if (first == null) first = pwFocus }
        if (auth == "key" && selKey == null) keyErr = "请选择一把密钥"
        if (first != null) {
            try { first.requestFocus() } catch (_: Throwable) {}
            return
        }
        if (keyErr.isNotEmpty()) return
        val portNum = p ?: return
        if (editing) {
            val host = AppStore.host(editId)
            AppStore.editingHostId = ""
            if (host == null) { AppStore.back(); return }
            val wasUp = host.up
            val updated = host.copy(
                name = n, addr = a, port = portNum, user = u, auth = auth,
                password = if (auth == "password") password else "",
                keyId = if (auth == "key") AppStore.formKeyId else ""
            )
            AppStore.updateHost(updated)
            if (wasUp) TunnelEngine.disconnectHost(host.id)
            AppStore.toast(if (wasUp) "已保存，请重新连接主机" else "主机信息已保存")
            AppStore.back()
            return
        }
        val dup = AppStore.hosts.firstOrNull { it.addr == a && it.port == portNum && it.user == u }
        if (dup != null) {
            AppStore.editingHostId = ""
            AppStore.toast("已存在相同主机")
            return
        }
        val pw = if (auth == "password") password else ""
        val kid = if (auth == "key") AppStore.formKeyId else ""
        AppStore.addHost(n, a, portNum, u, auth, pw, kid)
        AppStore.editingHostId = ""
        AppStore.clearPendingHost()
        AppStore.toast("主机已保存")
        AppStore.resetHome()
    }

    @Composable
    fun formContent() {
        Column(Modifier.fillMaxWidth()) {
            FormCard {
                Column(Modifier.fillMaxWidth()) {
                    InputRow("名称", name, { name = it; if (nameErr.isNotEmpty()) nameErr = "" },
                        placeholder = "备注名，例如 prod-server", error = nameErr, focusRequester = nameFocus)
                    InputRow("地址", addr, { addr = it; if (addrErr.isNotEmpty()) addrErr = "" },
                        placeholder = "IP 或域名", error = addrErr, topBorder = true, focusRequester = addrFocus)
                    InputRow("端口", port, { port = it; if (portErr.isNotEmpty()) portErr = "" },
                        placeholder = "22", error = portErr, keyboardType = KeyboardType.Number,
                        topBorder = true, focusRequester = portFocus)
                    InputRow("用户名", user, { user = it; if (userErr.isNotEmpty()) userErr = "" },
                        placeholder = "登录用户", error = userErr, topBorder = true, focusRequester = userFocus)
                }
            }
            SectionTitle("认证方式")
            FormCard {
                Column(Modifier.fillMaxWidth()) {
                    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 4.dp)) {
                        SegControl(
                            options = listOf("密码", "密钥"), selected = if (authIdx == 0) "密码" else "密钥",
                            onSelect = { authIdx = if (it == "密钥") 1 else 0; pwErr = ""; keyErr = "" },
                            label = { it }, modifier = Modifier.fillMaxWidth()
                        )
                    }
                    if (authIdx == 0) {
                        CardDivider()
                        Row(
                            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
                                .padding(start = 16.dp, end = 8.dp, top = 4.dp, bottom = 4.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            DmText("密码", c.text2, 14.sp, Modifier.width(76.dp), maxLines = 1)
                            Box(Modifier.weight(1f).height(44.dp), contentAlignment = Alignment.CenterStart) {
                                if (password.isEmpty()) DmText("登录密码", c.text3, 15.sp, maxLines = 1)
                                BasicTextField(
                                    value = password,
                                    onValueChange = { password = it; if (pwErr.isNotEmpty()) pwErr = "" },
                                    modifier = Modifier.fillMaxWidth().semantics { contentDescription = "密码" },
                                    singleLine = true,
                                    textStyle = TextStyle(color = c.text, fontSize = 15.sp),
                                    keyboardOptions = KeyboardOptions(keyboardType = if (showPw) KeyboardType.Text else KeyboardType.Password),
                                    visualTransformation = if (showPw) VisualTransformation.None else PasswordVisualTransformation(),
                                    cursorBrush = SolidColor(c.accentSolid)
                                )
                            }
                            IconButton44(
                                icon = if (showPw) "eyeoff" else "eye",
                                contentDesc = if (showPw) "隐藏密码" else "显示密码",
                                onClick = { showPw = !showPw }, tint = c.text2, size = 20.dp
                            )
                        }
                        if (pwErr.isNotEmpty()) {
                            DmText(pwErr, c.danger, 12.5.sp, Modifier.fillMaxWidth().padding(start = 92.dp, end = 16.dp, bottom = 8.dp))
                        }
                    } else {
                        CardDivider()
                        Row(
                            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).noRippleClick { AppStore.openSheet("keys") }
                                .padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 6.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            DmText("密钥", c.text2, 14.sp, Modifier.width(76.dp), maxLines = 1)
                            Column(Modifier.weight(1f)) {
                                DmText(selKey?.name ?: "未选择密钥", c.text, 15.sp, maxLines = 1)
                                DmText(
                                    if (selKey != null) "RSA ${selKey.bits} · ${selKey.origin}" else "点此选择",
                                    c.text3, 12.sp, Modifier.padding(top = 1.dp), maxLines = 1
                                )
                            }
                            DmIcon("chevr", c.text3, size = 18.dp)
                        }
                        LinkRow("plus", "创建 RSA 密钥对", topBorder = true) { AppStore.openSheet("newkey") }
                        LinkRow("up", "导入已有私钥", topBorder = true) { AppStore.openSheet("import") }
                        if (keyErr.isNotEmpty()) {
                            DmText(keyErr, c.danger, 12.5.sp, Modifier.fillMaxWidth().padding(start = 92.dp, end = 16.dp, bottom = 8.dp))
                        }
                    }
                }
            }
            HintText(
                if (authIdx == 0) "密码加密保存在系统凭据库内，连接时用于 SSH 登录。"
                else "密钥登录需要先把公钥添加到远程主机的 ~/.ssh/authorized_keys。",
                Modifier.padding(top = 12.dp, bottom = 12.dp)
            )
            HintText(
                if (editing) "保存后返回上一页；如主机已连接，将断开并需要重新连接。"
                else "保存后可在侧边栏主机的更多菜单中新建隧道。"
            )
        }
    }

    Column(Modifier.fillMaxSize().background(c.bg)) {
        if (AppStore.wide) {
            WideHead(if (editing) "编辑主机" else "添加主机", onBack = { AppStore.back() })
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
                PrimaryButton("保存", { submit() }, Modifier.widthIn(min = 200.dp))
            }
        } else {
            TopBar(if (editing) "编辑主机" else "添加主机", leftIcon = "back", onLeft = { AppStore.back() })
            Column(
                modifier = Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 30.dp)
            ) { formContent() }
            Column(Modifier.fillMaxWidth().background(c.surface)) {
                CardDivider()
                Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 28.dp)) {
                    PrimaryButton("保存", { submit() }, Modifier.fillMaxWidth())
                }
            }
        }
    }
}

@Composable
fun RulesScreen() {
    val c = dmColors()
    val host = AppStore.host(AppStore.currentHostId)
    val hbSec = AppStore.settings.hbSeconds.takeIf { it > 0 } ?: 10
    var tname by remember { mutableStateOf("") }
    var rhost by remember { mutableStateOf("") }
    var rp by remember { mutableStateOf("") }
    var lp by remember { mutableStateOf("") }
    var lan by remember { mutableStateOf(AppStore.settings.defaultLan) }
    var rhostErr by remember { mutableStateOf("") }
    var rpErr by remember { mutableStateOf("") }
    var lpErr by remember { mutableStateOf("") }
    val rhostFocus = remember { FocusRequester() }
    val rpFocus = remember { FocusRequester() }
    val lpFocus = remember { FocusRequester() }
    var showImport by remember { mutableStateOf(false) }
    var importText by remember { mutableStateOf("") }
    var importErr by remember { mutableStateOf("") }
    var importNotice by remember { mutableStateOf("") }
    var importNotes by remember { mutableStateOf(listOf<String>()) }

    fun applyTemplate(port: Int) {
        rp = port.toString()
        lp = port.toString()
        rhost = ""
        rhostErr = ""; rpErr = ""; lpErr = ""
    }

    fun applyParsed(p: ParsedSshL): Boolean {
        val rh = if (p.rhost.equals("localhost", true) || p.rhost == "127.0.0.1") "" else p.rhost
        if (rh.isNotEmpty() && !isValidRemoteHost(rh)) {
            importErr = "远程主机 " + rh + " 不是有效的 IP 或域名"
            return false
        }
        rp = p.rport.toString()
        lp = p.lport.toString()
        rhost = rh
        lan = p.lan
        rhostErr = ""; rpErr = ""; lpErr = ""
        importErr = ""
        val notes = ArrayList<String>()
        importNotes.forEach { notes.add(it) }
        val h = host
        val targetMismatch = p.targetHost.isNotEmpty() && (
            h == null ||
                !p.targetHost.equals(h.addr, true) ||
                (p.targetPort != null && p.targetPort != h.port) ||
                (p.targetUser.isNotEmpty() && p.targetUser != h.user)
            )
        if (targetMismatch) {
            notes.add("命令中的主机 " + p.destDisplay + " 与当前主机不同，仅已填入端口映射")
        }
        importNotice = notes.joinToString("；")
        showImport = false
        importText = ""
        AppStore.toast("已从命令导入映射")
        return true
    }

    fun accessPort(): String = lp.trim().ifEmpty { rp.trim() }
    fun accessHint(): String {
        val h = if (lan) NetUtil.localIp() else "127.0.0.1"
        val port = accessPort()
        val prefix = if (lan) "局域网设备可通过 " else "仅本机可通过 "
        return if (port.isEmpty()) prefix + h + " 访问（端口随远程端口）" else prefix + h + ":" + port + " 访问"
    }
    fun save() {
        val h = host ?: return
        val rh = rhost.trim()
        rpErr = ""; lpErr = ""; rhostErr = ""
        if (rh.isNotEmpty() && !isValidRemoteHost(rh)) {
            rhostErr = "请输入有效的 IP 或域名，留空则为 127.0.0.1"
            try { rhostFocus.requestFocus() } catch (_: Throwable) {}
            return
        }
        val rpNum = if (rp.trim().isEmpty()) null else rp.trim().toIntOrNull()
        if (rpNum == null || rpNum < 1 || rpNum > 65535) {
            rpErr = "远程主机端口需在 1 到 65535 之间"
            try { rpFocus.requestFocus() } catch (_: Throwable) {}
            return
        }
        val lpNum = if (lp.trim().isEmpty()) rpNum else lp.trim().toIntOrNull()
        if (lpNum == null || lpNum < 1 || lpNum > 65535) {
            lpErr = "本地主机端口需在 1 到 65535 之间"
            try { lpFocus.requestFocus() } catch (_: Throwable) {}
            return
        }
        val remoteHost = effectiveRemoteHost(rh)
        for (t in AppStore.tunnels) {
            if (t.lp == lpNum) {
                lpErr = "本地端口 $lpNum 已被占用"
                try { lpFocus.requestFocus() } catch (_: Throwable) {}
                return
            }
            if (t.hostId == h.id && t.rp == rpNum && effectiveRemoteHost(t.rhost) == remoteHost) {
                rpErr = "远程端口 $rpNum 已有映射"
                try { rpFocus.requestFocus() } catch (_: Throwable) {}
                return
            }
        }
        val t = AppStore.addTunnel(h.id, rpNum, lpNum, lan, rh, tname)
        AppStore.resetHome()
        AppStore.toast("隧道已开启，正在探测服务")
        TunnelEngine.startTunnel(t.id) { ok, msg -> if (!ok) AppStore.toast(msg ?: "隧道启动失败") }
    }

    fun openTunnel(t: com.darkmatter.app.model.Tunnel) {
        if (t.status == "up" && t.probe == "done" && t.web != null) AppStore.openWebTab(t.id)
        else { AppStore.selectTunnel(t.id); AppStore.go(AppStore.SCREEN_DETAIL) }
    }

    @Composable fun RulesTitle(text: String, top: Int) {
        DmText(
            text, c.text2, 13.sp,
            Modifier.padding(start = 4.dp, end = 4.dp, top = top.dp, bottom = 8.dp),
            weight = FontWeight.Medium
        )
    }

    @Composable fun ExistingMappings() {
        FormCard {
            Column(Modifier.fillMaxWidth()) {
                val list = if (host != null) AppStore.hostTunnels(host.id) else emptyList()
                if (list.isEmpty()) {
                    Box(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 10.dp), contentAlignment = Alignment.CenterStart) {
                        DmText("这台主机还没有映射", c.text3, 15.sp, Modifier.fillMaxWidth())
                    }
                } else {
                    list.forEachIndexed { i, t ->
                        if (i > 0) CardDivider()
                        Row(
                            modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp).noRippleClick { openTunnel(t) }
                                .padding(horizontal = 16.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(Modifier.weight(1f)) {
                                val displayName = IntranetSyncLogic.tunnelDisplayName(t)
                                if (displayName.isNotBlank()) {
                                    DmText(displayName, c.text, 14.sp, Modifier.fillMaxWidth(), weight = FontWeight.Medium, maxLines = 1)
                                }
                                DmText("远程 :${t.rp} → 本地 :${t.lp}", c.text, 14.sp, Modifier.fillMaxWidth(), mono = true, maxLines = 1)
                                if (effectiveRemoteHost(t.rhost) != "127.0.0.1") {
                                    DmText(
                                        "远程主机 " + effectiveRemoteHost(t.rhost), c.text3, 11.5.sp,
                                        Modifier.fillMaxWidth().padding(top = 2.dp), mono = true, maxLines = 1
                                    )
                                }
                            }
                            Spacer(Modifier.width(8.dp))
                            if (t.web != null) DmTag("网页", TagKind.WEB, "globe") else DmTag("TCP", TagKind.NEUTRAL)
                        }
                    }
                }
            }
        }
    }

    @Composable fun NewMapForm() {
        Column(Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
            DmText("常见服务模板", c.text2, 13.sp, Modifier.padding(start = 4.dp, bottom = 6.dp), weight = FontWeight.Medium)
            Row(
                Modifier.fillMaxWidth().padding(bottom = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                listOf(
                    Triple("MySQL", 3306, "MySQL 3306"),
                    Triple("PostgreSQL", 5432, "PostgreSQL 5432"),
                    Triple("Redis", 6379, "Redis 6379"),
                    Triple("MongoDB", 27017, "MongoDB 27017"),
                    Triple("Web", 8080, "Web 8080")
                ).forEach { (key, port, label) ->
                    Row(
                        Modifier.weight(1f).height(34.dp).clip(RoundedCornerShape(17.dp))
                            .background(c.surface).border(1.dp, c.line, RoundedCornerShape(17.dp))
                            .noRippleClick { applyTemplate(port) }
                            .padding(horizontal = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center
                    ) {
                        DmText(label, c.text2, 11.5.sp, maxLines = 1)
                    }
                }
            }
            DmText(
                "22 SSH · 80/443 网页 · 3306 MySQL · 5432 PostgreSQL · 6379 Redis · 27017 MongoDB · 8080 常用网页或代理",
                c.text3, 11.5.sp, Modifier.padding(start = 4.dp, end = 4.dp, bottom = 4.dp), lineHeight = 17.sp
            )
            DmText(
                "仅支持本地转发（-L）：本机端口 → SSH 隧道 → 远程主机端口",
                c.text3, 11.5.sp, Modifier.padding(start = 4.dp, end = 4.dp, bottom = 10.dp), lineHeight = 17.sp
            )
            FormCard {
                Column(Modifier.fillMaxWidth()) {
                    InputRow("隧道名", tname, { tname = it }, placeholder = "选填，给这条隧道起个好记的名字",
                        labelWidth = 104.dp)
                    InputRow("远程主机 IP", rhost, { rhost = it; rhostErr = "" }, placeholder = "留空为 127.0.0.1",
                        labelWidth = 104.dp, error = rhostErr, topBorder = true, focusRequester = rhostFocus)
                    InputRow("远程主机端口", rp, { rp = it; rpErr = "" }, placeholder = "远程服务监听的端口",
                        labelWidth = 104.dp, error = rpErr, keyboardType = KeyboardType.Number,
                        topBorder = true, focusRequester = rpFocus)
                    InputRow("本地主机端口", lp, { lp = it; lpErr = "" }, placeholder = "留空则与远程一致",
                        labelWidth = 104.dp, error = lpErr, keyboardType = KeyboardType.Number,
                        topBorder = true, focusRequester = lpFocus)
                    CardDivider()
                    Box(Modifier.fillMaxWidth().noRippleClick { lan = !lan }) {
                        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 10.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                DmText("允许局域网访问", c.text2, 14.sp, Modifier.weight(1f), maxLines = 1)
                                WSwitch(lan, { lan = it }, "局域网访问")
                            }
                            DmText(accessHint(), c.text3, 12.sp, Modifier.fillMaxWidth().padding(top = 4.dp), lineHeight = 18.sp)
                        }
                    }
                }
            }
            Spacer(Modifier.size(10.dp))
            Row(
                Modifier.fillMaxWidth().height(40.dp).clip(RoundedCornerShape(12.dp)).background(c.surface)
                    .border(1.dp, c.line, RoundedCornerShape(12.dp))
                    .noRippleClick { importErr = ""; importText = ""; showImport = true }
                    .padding(horizontal = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.Center
            ) {
                DmIcon("link", c.accent, size = 16.dp)
                Spacer(Modifier.width(6.dp))
                DmText("粘贴 ssh -L 命令", c.accent, 13.sp, weight = FontWeight.Medium)
            }
            if (importNotice.isNotEmpty()) {
                DmText(importNotice, c.warn, 12.sp, Modifier.fillMaxWidth().padding(start = 4.dp, top = 8.dp), lineHeight = 18.sp)
            }
        }
    }

    @Composable fun MapDiagram(pad: Int) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(bottom = 16.dp)
                .clip(RoundedCornerShape(16.dp)).background(c.surface).border(1.dp, c.line, RoundedCornerShape(16.dp))
                .padding(pad.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.Start) {
                DmText("本机", c.text3, 12.sp, maxLines = 1)
                DmText(
                    ":" + accessPort().ifEmpty { "端口" }, c.text, 19.sp,
                    Modifier.padding(top = 2.dp, bottom = 2.dp), weight = FontWeight.Medium, mono = true, maxLines = 1
                )
                DmText(if (lan) "0.0.0.0" else "127.0.0.1", c.text3, 12.sp, maxLines = 1)
            }
            Box(Modifier.width(64.dp).height(28.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.line2))
                DmText(
                    "SSH 隧道", c.text3, 11.sp,
                    Modifier.background(c.surface).padding(horizontal = 8.dp, vertical = 2.dp), maxLines = 1
                )
            }
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.End) {
                DmText("远程主机", c.text3, 12.sp, maxLines = 1)
                DmText(
                    ":" + rp.trim().ifEmpty { "端口" }, c.text, 19.sp,
                    Modifier.padding(top = 2.dp, bottom = 2.dp), weight = FontWeight.Medium, mono = true, maxLines = 1
                )
                DmText(effectiveRemoteHost(rhost), c.text3, 12.sp, maxLines = 1)
            }
        }
    }

    @Composable fun ConnInfo() {
        FormCard {
            Column(Modifier.fillMaxWidth()) {
                if (host != null) {
                    KvRow("主机", host.addr, labelWidth = 44.dp, suffix = ":" + host.port)
                    KvRow("用户", host.user, labelWidth = 44.dp, topBorder = true)
                    KvRow("认证", if (host.auth == "key") "密钥" else "密码", labelWidth = 44.dp, topBorder = true)
                }
            }
        }
    }

    @Composable fun Hint() {
        HintText(
            if (AppStore.wide) "保存后立即开启隧道，并每 $hbSec 秒发送一次心跳；首次心跳会探测该端口是否为网页服务。"
            else "保存后立即开启隧道、发送第一次心跳探测该端口是否为网页服务，之后每 $hbSec 秒一次心跳。",
            Modifier.padding(top = 4.dp)
        )
    }

    @Composable fun ImportPanel() {
        Box(Modifier.fillMaxSize().background(c.scrim).noRippleClick { showImport = false }) {
            Column(
                Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                    .clip(RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp))
                    .background(c.surface)
                    .padding(horizontal = 18.dp, vertical = 16.dp)
            ) {
                DmText("粘贴 ssh -L 命令", c.text, 16.sp, weight = FontWeight.Medium)
                Spacer(Modifier.size(4.dp))
                DmText("仅支持本地转发 -L，例如：ssh -L 3306:127.0.0.1:3306 user@host", c.text3, 12.sp, lineHeight = 18.sp)
                Spacer(Modifier.size(10.dp))
                Box(
                    Modifier.fillMaxWidth().heightIn(min = 96.dp).clip(RoundedCornerShape(12.dp))
                        .background(c.surface2).border(1.dp, c.line, RoundedCornerShape(12.dp))
                        .padding(horizontal = 12.dp, vertical = 10.dp)
                ) {
                    if (importText.isEmpty()) {
                        DmText("ssh -L 3306:127.0.0.1:3306 user@host", c.text3, 13.sp, mono = true)
                    }
                    BasicTextField(
                        value = importText,
                        onValueChange = { importText = it; importErr = "" },
                        cursorBrush = SolidColor(c.accent),
                        textStyle = TextStyle(color = c.text, fontSize = 13.sp, fontFamily = FontFamily.Monospace),
                        modifier = Modifier.fillMaxWidth().heightIn(min = 76.dp)
                    )
                }
                if (importErr.isNotEmpty()) {
                    Spacer(Modifier.size(6.dp))
                    DmText(importErr, c.danger, 12.sp, lineHeight = 18.sp)
                }
                Spacer(Modifier.size(12.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(
                        Modifier.weight(1f).height(44.dp).clip(RoundedCornerShape(12.dp)).background(c.surface2)
                            .noRippleClick { showImport = false; importErr = "" }
                            .padding(horizontal = 12.dp),
                        contentAlignment = Alignment.Center
                    ) { DmText("取消", c.text2, 14.sp, weight = FontWeight.Medium) }
                    Box(
                        Modifier.weight(1.4f).height(44.dp).clip(RoundedCornerShape(12.dp)).background(c.accentSolid)
                            .noRippleClick {
                                val res = parseSshCommand(importText)
                                val v = res.value
                                if (v == null) {
                                    importErr = res.error
                                } else {
                                    importNotes = res.notes
                                    applyParsed(v)
                                }
                            }
                            .padding(horizontal = 12.dp),
                        contentAlignment = Alignment.Center
                    ) { DmText("解析并填入", Color.White, 14.sp, weight = FontWeight.Medium) }
                }
            }
        }
    }

    val title = host?.name ?: "新建映射"
    Box(Modifier.fillMaxSize().background(c.bg)) {
    Column(Modifier.fillMaxSize().background(c.bg)) {
        if (AppStore.wide) {
            WideHead(title, onBack = { AppStore.back() }) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Box(Modifier.size(7.dp).clip(CircleShape).background(if (host?.up == true) c.okDot else c.text3))
                        DmText(if (host?.up == true) "已连接" else "未连接", if (host?.up == true) c.ok else c.text3, 13.sp, weight = FontWeight.Medium)
                    }
                    Row(
                        modifier = Modifier.widthIn(max = 320.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        if (host != null) {
                            DmText(
                                host.user + "@" + host.addr, c.text3, 12.5.sp,
                                Modifier.weight(1f, fill = false), mono = true, maxLines = 1
                            )
                            DmText(":" + host.port, c.text3, 12.5.sp, mono = true, maxLines = 1)
                        }
                    }
                    IconButton44("more", "更多", { AppStore.openSheet("hmore") })
                }
            }
            Row(
                modifier = Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 24.dp),
                horizontalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                Column(Modifier.weight(107f), horizontalAlignment = Alignment.Start) {
                    RulesTitle("已有映射", 2)
                    ExistingMappings()
                    Spacer(Modifier.height(16.dp))
                    RulesTitle("新建映射", 4)
                    NewMapForm()
                    Hint()
                }
                Column(Modifier.weight(93f), horizontalAlignment = Alignment.Start) {
                    RulesTitle("映射示意", 2)
                    MapDiagram(16)
                    RulesTitle("连接信息", 4)
                    ConnInfo()
                }
            }
            WideFooter { PrimaryButton("保存并开启隧道", { save() }, Modifier.widthIn(min = 200.dp)) }
        } else {
            TopBar(title, leftIcon = "back", onLeft = { AppStore.back() }) {
                IconButton44("more", "更多", { AppStore.openSheet("hmore") })
            }
            Column(
                modifier = Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 30.dp)
            ) {
                if (host != null) {
                    Column(
                        Modifier.fillMaxWidth().padding(bottom = 16.dp).clip(RoundedCornerShape(12.dp))
                            .background(c.surface).border(1.dp, c.line, RoundedCornerShape(12.dp))
                            .padding(horizontal = 14.dp, vertical = 10.dp)
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.size(7.dp).clip(CircleShape).background(if (host?.up == true) c.okDot else c.text3))
                            Spacer(Modifier.width(6.dp))
                            DmText(if (host?.up == true) "已连接" else "未连接", if (host?.up == true) c.ok else c.text3, 13.sp, weight = FontWeight.Medium, maxLines = 1)
                            Spacer(Modifier.width(8.dp))
                            DmText((if (host.auth == "key") "密钥" else "密码") + "登录", c.text2, 13.sp, Modifier.weight(1f), maxLines = 1)
                            DmText(":" + host.port, c.text3, 12.sp, mono = true, maxLines = 1)
                        }
                        DmText(
                            host.user + "@" + host.addr, c.text2, 12.5.sp,
                            Modifier.fillMaxWidth().padding(top = 4.dp), mono = true, maxLines = 1
                        )
                    }
                }
                RulesTitle("已有映射", 4)
                ExistingMappings()
                Spacer(Modifier.height(16.dp))
                RulesTitle("新建映射", 4)
                NewMapForm()
                MapDiagram(16)
                Hint()
            }
            Column(Modifier.fillMaxWidth().background(c.surface)) {
                CardDivider()
                Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 28.dp)) {
                    PrimaryButton("保存并开启隧道", { save() }, Modifier.fillMaxWidth())
                }
            }
        }
    }
    if (showImport) ImportPanel()
    }
}
