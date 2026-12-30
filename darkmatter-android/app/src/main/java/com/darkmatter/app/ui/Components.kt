package com.darkmatter.app.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.darkmatter.app.model.Host
import com.darkmatter.app.model.IntranetService
import com.darkmatter.app.model.Tunnel
import com.darkmatter.app.model.backoffFor
import com.darkmatter.app.model.fmtDuration
import com.darkmatter.app.store.AppStore
import com.darkmatter.app.store.IntranetLogic
import com.darkmatter.app.store.IntranetSyncLogic

@Composable
fun dmColors(): DmColors = LocalDmColors.current

@Composable
fun DmSpinner(color: Color, size: Dp = 18.dp, stroke: Dp = 2.2.dp, modifier: Modifier = Modifier) {
    val transition = rememberInfiniteTransition(label = "dm_spin")
    val angle by transition.animateFloat(
        initialValue = 0f, targetValue = 360f,
        animationSpec = infiniteRepeatable(tween(900, easing = LinearEasing)),
        label = "dm_angle"
    )
    Canvas(modifier.size(size).rotate(angle)) {
        drawArc(
            color = color, startAngle = -90f, sweepAngle = 270f, useCenter = false,
            style = Stroke(width = stroke.toPx(), cap = StrokeCap.Round)
        )
    }
}

fun Modifier.noRippleClick(enabled: Boolean = true, onClick: () -> Unit): Modifier = composed {
    clickable(
        interactionSource = remember { MutableInteractionSource() },
        indication = null,
        enabled = enabled,
        onClick = onClick
    )
}

@Composable
fun DmIcon(
    name: String, tint: Color, modifier: Modifier = Modifier,
    size: Dp = 22.dp, contentDesc: String? = null
) {
    val ctx = LocalContext.current
    val resId = remember(name) {
        val id = ctx.resources.getIdentifier("ic_dm_" + name, "drawable", ctx.packageName)
        if (id != 0) id else android.R.drawable.ic_menu_help
    }
    Image(
        painter = painterResource(resId),
        contentDescription = contentDesc,
        modifier = modifier.size(size),
        colorFilter = ColorFilter.tint(tint)
    )
}

@Composable
fun DmText(
    text: String, color: Color, size: TextUnit, modifier: Modifier = Modifier,
    weight: FontWeight = FontWeight.Normal, mono: Boolean = false,
    maxLines: Int = Int.MAX_VALUE, lineHeight: TextUnit = TextUnit.Unspecified,
    letterSpacing: TextUnit = TextUnit.Unspecified, align: TextAlign? = null,
    overflow: TextOverflow = TextOverflow.Ellipsis, lineBreak: LineBreak = LineBreak.Simple
) {
    BasicText(
        text = text,
        modifier = modifier,
        style = TextStyle(
            color = color,
            fontSize = size,
            fontWeight = weight,
            fontFamily = if (mono) FontFamily.Monospace else FontFamily.Default,
            lineHeight = lineHeight,
            letterSpacing = letterSpacing,
            textAlign = align ?: TextAlign.Unspecified,
            lineBreak = lineBreak
        ),
        maxLines = maxLines,
        overflow = if (maxLines == Int.MAX_VALUE) TextOverflow.Clip else overflow
    )
}

@Composable
fun IconButton44(
    icon: String, contentDesc: String, onClick: () -> Unit,
    modifier: Modifier = Modifier, tint: Color? = null,
    enabled: Boolean = true, size: Dp = 22.dp, iconModifier: Modifier = Modifier
) {
    val c = dmColors()
    Box(
        modifier = modifier
            .size(44.dp)
            .clip(RoundedCornerShape(12.dp))
            .noRippleClick(enabled, onClick),
        contentAlignment = Alignment.Center
    ) {
        DmIcon(icon, tint ?: c.text, Modifier.alpha(if (enabled) 1f else 0.38f).then(iconModifier), size, contentDesc)
    }
}

@Composable
fun WSwitch(
    checked: Boolean, onCheckedChange: (Boolean) -> Unit,
    label: String, modifier: Modifier = Modifier
) {
    val c = dmColors()
    Box(
        modifier = modifier
            .height(44.dp)
            .widthIn(min = 52.dp)
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange)
            .semantics { contentDescription = label + (if (checked) "，已开启" else "，已关闭") },
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier
                .size(44.dp, 24.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(if (checked) c.accentSolid else c.surface3)
                .padding(2.dp),
            contentAlignment = if (checked) Alignment.CenterEnd else Alignment.CenterStart
        ) {
            Box(
                Modifier
                    .size(20.dp)
                    .clip(CircleShape)
                    .background(if (checked) Color.White else c.text3)
            )
        }
    }
}

@Composable
fun <T> SegControl(
    options: List<T>, selected: T, onSelect: (T) -> Unit,
    label: (T) -> String, modifier: Modifier = Modifier
) {
    val c = dmColors()
    Row(
        modifier = modifier
            .height(36.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(c.surface2)
            .padding(3.dp)
            .selectableGroup(),
        verticalAlignment = Alignment.CenterVertically
    ) {
        options.forEach { opt ->
            val sel = opt == selected
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(9.dp))
                    .background(if (sel) c.segOn else Color.Transparent)
                    .then(if (sel) Modifier.border(1.dp, c.line, RoundedCornerShape(9.dp)) else Modifier)
                    .selectable(selected = sel, role = Role.RadioButton, onClick = { onSelect(opt) }),
                contentAlignment = Alignment.Center
            ) {
                DmText(
                    label(opt), if (sel) c.text else c.text2, 14.sp,
                    weight = if (sel) FontWeight.Medium else FontWeight.Normal, maxLines = 1
                )
            }
        }
    }
}

enum class TagKind { WEB, WARN, NEUTRAL, OK, DANGER }

@Composable
fun DmTag(text: String, kind: TagKind = TagKind.NEUTRAL, icon: String? = null, modifier: Modifier = Modifier) {
    val c = dmColors()
    val (bg, fg) = when (kind) {
        TagKind.WEB -> c.accentSoft to c.accent
        TagKind.WARN -> c.warnSoft to c.warn
        TagKind.OK -> c.okSoft to c.ok
        TagKind.DANGER -> c.dangerSoft to c.danger
        TagKind.NEUTRAL -> c.surface2 to c.text2
    }
    Row(
        modifier = modifier
            .height(22.dp)
            .clip(RoundedCornerShape(11.dp))
            .background(bg)
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center
    ) {
        if (icon != null) {
            DmIcon(icon, fg, size = 13.dp)
            Spacer(Modifier.width(3.dp))
        }
        DmText(text, fg, 12.sp, weight = FontWeight.Medium, maxLines = 1)
    }
}

@Composable
fun TopBar(
    title: String, leftIcon: String = "back", onLeft: () -> Unit,
    right: @Composable RowScope.() -> Unit = {}
) {
    val c = dmColors()
    Row(
        modifier = Modifier.fillMaxWidth().height(52.dp).background(c.bg).padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        IconButton44(leftIcon, if (leftIcon == "menu") "打开菜单" else "返回", onLeft)
        DmText(
            title, c.text, 20.sp, Modifier.weight(1f).padding(horizontal = 4.dp),
            weight = FontWeight.SemiBold, maxLines = 1, letterSpacing = 0.2.sp
        )
        right()
    }
}

@Composable
fun WideHead(
    title: String, sub: String = "", onBack: (() -> Unit)? = null,
    trailing: @Composable () -> Unit = {}
) {
    val c = dmColors()
    Row(
        modifier = Modifier.fillMaxWidth().height(60.dp).background(c.bg)
            .padding(start = 12.dp, end = 24.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (onBack != null) {
            IconButton44("back", "返回", onBack)
        }
        Column(Modifier.weight(1f).padding(start = 4.dp)) {
            DmText(title, c.text, 20.sp, weight = FontWeight.SemiBold, maxLines = 1)
            if (sub.isNotEmpty()) DmText(sub, c.text2, 13.sp, maxLines = 1)
        }
        trailing()
    }
}

@Composable
fun WideFooter(content: @Composable RowScope.() -> Unit) {
    val c = dmColors()
    Column(Modifier.fillMaxWidth().background(c.surface)) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.End,
            verticalAlignment = Alignment.CenterVertically,
            content = content
        )
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    val c = dmColors()
    DmText(
        text, c.text2, 13.sp, modifier.padding(start = 4.dp, end = 4.dp, top = 20.dp, bottom = 8.dp),
        weight = FontWeight.Medium
    )
}

@Composable
fun HintText(text: String, modifier: Modifier = Modifier) {
    val c = dmColors()
    DmText(text, c.text3, 12.5.sp, modifier.padding(horizontal = 4.dp), lineHeight = 19.5.sp)
}

@Composable
fun DmCard(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    Box(
        modifier.clip(shape).background(c.surface).border(1.dp, c.line, shape)
    ) { content() }
}

@Composable
fun InputRow(
    label: String, value: String, onValueChange: (String) -> Unit,
    placeholder: String = "", error: String = "", labelWidth: Dp = 76.dp,
    keyboardType: KeyboardType = KeyboardType.Text, singleLine: Boolean = true,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    trailing: (@Composable () -> Unit)? = null,
    modifier: Modifier = Modifier,
    onFocus: (() -> Unit)? = null,
    topBorder: Boolean = false,
    focusRequester: FocusRequester? = null
) {
    val c = dmColors()
    Column(modifier.fillMaxWidth()) {
        if (topBorder) {
            Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
        }
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp)
                .height(52.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmText(label, c.text2, 14.sp, Modifier.width(labelWidth), maxLines = 1)
            Box(Modifier.weight(1f).height(44.dp), contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) {
                    DmText(placeholder, c.text3, 15.sp, maxLines = 1)
                }
                BasicTextField(
                    value = value,
                    onValueChange = onValueChange,
                    modifier = Modifier.fillMaxWidth().then(if (focusRequester != null) Modifier.focusRequester(focusRequester) else Modifier).semantics { contentDescription = label },
                    singleLine = singleLine,
                    textStyle = TextStyle(
                        color = c.text, fontSize = 15.sp,
                        fontFamily = if (keyboardType == KeyboardType.Password) FontFamily.Default else FontFamily.Default
                    ),
                    keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
                    visualTransformation = visualTransformation,
                    cursorBrush = SolidColor(c.accentSolid)
                )
            }
            if (trailing != null) {
                Spacer(Modifier.width(4.dp))
                trailing()
            }
        }
        if (error.isNotEmpty()) {
            DmText(
                error, c.danger, 12.5.sp,
                Modifier.fillMaxWidth().padding(start = labelWidth + 16.dp, end = 16.dp).padding(bottom = 8.dp)
            )
        }
    }
}

@Composable
fun KvRow(
    label: String, value: String, labelWidth: Dp = 64.dp, mono: Boolean = false,
    suffix: String? = null, icon: String? = null, onClick: (() -> Unit)? = null,
    valueColor: Color? = null, modifier: Modifier = Modifier, topBorder: Boolean = false
) {
    val c = dmColors()
    Column(modifier.fillMaxWidth()) {
        if (topBorder) Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(46.dp)
                .then(if (onClick != null) Modifier.noRippleClick(enabled = true, onClick = onClick) else Modifier)
                .padding(horizontal = 16.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmText(label, c.text2, 14.sp, Modifier.width(labelWidth), maxLines = 1)
            DmText(
                value, valueColor ?: c.text, 14.sp, Modifier.weight(1f),
                mono = mono, maxLines = Int.MAX_VALUE, overflow = TextOverflow.Clip
            )
            if (suffix != null) DmText(suffix, c.text3, 14.sp)
            if (icon != null) {
                Spacer(Modifier.width(6.dp))
                DmIcon(icon, c.text3, size = 16.dp)
            }
        }
    }
}

@Composable
fun RadioDot(selected: Boolean, modifier: Modifier = Modifier) {
    val c = dmColors()
    Box(
        modifier.size(20.dp).border(1.5.dp, if (selected) c.accentSolid else c.line2, CircleShape)
            .padding(4.dp),
        contentAlignment = Alignment.Center
    ) {
        if (selected) {
            Box(Modifier.size(10.dp).clip(CircleShape).background(c.accentSolid))
        }
    }
}

@Composable
fun PrimaryButton(
    text: String, onClick: () -> Unit, modifier: Modifier = Modifier,
    enabled: Boolean = true, icon: String? = null, height: Dp = 46.dp,
    danger: Boolean = false, secondary: Boolean = false
) {
    val c = dmColors()
    val bg = when {
        danger -> c.dangerSoft
        secondary -> c.surface2
        else -> c.accentSolid
    }
    val fg = when {
        danger -> c.danger
        secondary -> c.text
        else -> Color.White
    }
    Row(
        modifier = modifier
            .height(height)
            .clip(RoundedCornerShape(height / 2))
            .background(bg)
            .alpha(if (enabled) 1f else 0.55f)
            .noRippleClick(enabled, onClick)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center
    ) {
        if (icon != null) {
            DmIcon(icon, fg, size = 19.dp)
            Spacer(Modifier.width(6.dp))
        }
        DmText(text, fg, 16.sp, weight = FontWeight.Medium, maxLines = 1)
    }
}

@Composable
fun WebThumb(title: String, subtitle: String, opened: Boolean, modifier: Modifier = Modifier) {
    val c = dmColors()
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier.size(96.dp, 54.dp).clip(shape).background(c.surface2)
            .border(1.dp, if (opened) c.accent else c.line, shape),
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            DmIcon("globe", if (opened) c.accent else c.text3, size = 18.dp)
            DmText(title, if (opened) c.accent else c.text2, 9.sp, maxLines = 1, modifier = Modifier.padding(horizontal = 4.dp).widthIn(max = 84.dp))
        }
    }
}

// ---------------------------------------------------------------- tunnel cards

private fun statusLabel(t: Tunnel): String = when (t.status) {
    "up" -> "已连接"
    "down" -> if (t.retryEnabled && !t.retryPaused) "重连中 · 第 " + maxOf(1, t.retries) + " 次" else "已断开"
    else -> "已停止"
}

private fun statusColor(t: Tunnel, c: DmColors): Color = when (t.status) {
    "up" -> c.ok
    "down" -> c.warn
    else -> c.text2
}

private fun dotColor(t: Tunnel, c: DmColors): Color = when (t.status) {
    "up" -> c.okDot
    "down" -> c.warnDot
    else -> c.text3
}

private fun latencyLabel(t: Tunnel): String = when (t.status) {
    "up" -> if (t.ms > 0) t.ms.toString() + " ms" else ""
    "down" -> when {
        t.retryPaused -> "等待手动重试"
        t.retryEnabled -> t.retryIn.toString() + "s 后重试"
        else -> "自动重连已关闭"
    }
    else -> ""
}

private fun countdownLabel(t: Tunnel, hbSec: Int): String = when (t.status) {
    "up" -> maxOf(0, hbSec - t.hb).toString() + "s"
    "down" -> if (t.retryEnabled && !t.retryPaused) t.retryIn.toString() + "s" else "—"
    else -> "—"
}

private fun progressFraction(t: Tunnel, hbSec: Int): Float = when (t.status) {
    "up" -> (t.hb.toFloat() / hbSec.coerceAtLeast(1)).coerceIn(0f, 1f)
    "down" -> if (t.retryEnabled && !t.retryPaused) {
        (1f - t.retryIn.toFloat() / backoffFor(maxOf(1, t.retries)).coerceAtLeast(1)).coerceIn(0f, 1f)
    } else 1f
    else -> 0f
}

private fun subtitleOf(t: Tunnel, host: Host?): String {
    val name = host?.name ?: ""
    val rh = if (t.rhost.isNotBlank()) " · " + t.rhost.trim() else ""
    return name + rh + " · " + (if (t.lan) "局域网可访问" else "仅本机访问")
}

@Composable
private fun TunnelTag(t: Tunnel) {
    when {
        t.status == "down" -> DmTag("已断开", TagKind.WARN)
        t.status == "up" && t.probe == "pending" -> DmTag("探测中", TagKind.NEUTRAL)
        t.status == "up" && t.web != null -> DmTag("网页", TagKind.WEB, icon = "globe")
        t.status == "up" -> DmTag("TCP", TagKind.NEUTRAL)
        else -> {}
    }
}

@Composable
private fun QuickCircle(t: Tunnel, onClick: () -> Unit) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    Box(
        modifier = Modifier.size(32.dp).clip(shape).background(c.surface2).noRippleClick(enabled = true, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        if (t.status == "up") DmIcon("stop", c.text, size = 16.dp, contentDesc = "停止隧道")
        else DmIcon("play", c.text, size = 16.dp, contentDesc = "启动隧道")
    }
}

@Composable
fun TunnelCard(
    t: Tunnel, host: Host?, hbSec: Int, onTap: () -> Unit, onQuick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    val displayName = IntranetSyncLogic.tunnelDisplayName(t)
    Column(
        modifier.fillMaxWidth().clip(shape).background(c.surface)
            .border(1.dp, c.line, shape).noRippleClick(enabled = true, onClick = onTap)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(Modifier.size(7.dp).clip(CircleShape).background(dotColor(t, c)))
            Spacer(Modifier.width(7.dp))
            DmText(statusLabel(t), statusColor(t, c), 13.sp, weight = FontWeight.Medium, maxLines = 1)
            val lat = latencyLabel(t)
            if (lat.isNotEmpty()) {
                Spacer(Modifier.width(8.dp))
                DmText(lat, c.text3, 12.sp, maxLines = 1)
            }
            Spacer(Modifier.weight(1f))
            TunnelTag(t)
            Spacer(Modifier.width(8.dp))
            QuickCircle(t, onQuick)
        }
        if (displayName.isNotBlank()) {
            DmText(
                displayName, c.text, 16.sp,
                Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 10.dp),
                weight = FontWeight.SemiBold, maxLines = 1
            )
        }
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 9.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmText("远程", c.text3, 12.sp)
            Spacer(Modifier.width(3.dp))
            DmText(":" + t.rp, c.text, 19.sp, weight = FontWeight.SemiBold, mono = true, letterSpacing = (-0.3).sp)
            Spacer(Modifier.width(8.dp))
            DmIcon("arrow", c.text3, size = 16.dp)
            Spacer(Modifier.width(8.dp))
            DmText("本地", c.text3, 12.sp)
            Spacer(Modifier.width(3.dp))
            DmText(":" + t.lp, c.text, 19.sp, weight = FontWeight.SemiBold, mono = true, letterSpacing = (-0.3).sp)
        }
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmText(subtitleOf(t, host), c.text2, 13.sp, Modifier.weight(1f), maxLines = 1)
            DmIcon("pulse", c.text3, size = 14.dp)
            Spacer(Modifier.width(4.dp))
            DmText(countdownLabel(t, hbSec), c.text3, 12.sp, maxLines = 1)
        }
        Box(Modifier.fillMaxWidth().height(2.dp).background(c.surface3)) {
            Box(
                Modifier.fillMaxWidth(progressFraction(t, hbSec)).fillMaxHeight().background(
                    when (t.status) {
                        "up" -> c.text3
                        "down" -> c.warnDot
                        else -> Color.Transparent
                    }
                )
            )
        }
    }
}

@Composable
fun TunnelGridCard(
    t: Tunnel, host: Host?, hbSec: Int, cols: Int, widthDp: Int,
    onTap: () -> Unit, onQuick: () -> Unit, modifier: Modifier = Modifier
) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    val tight = cols >= 3
    val narrow = widthDp < 200
    val displayName = IntranetSyncLogic.tunnelDisplayName(t)
    Column(
        modifier.clip(shape).background(c.surface)
            .border(1.dp, c.line, shape).noRippleClick(enabled = true, onClick = onTap)
    ) {
        Box(
            Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(c.surface2)
        ) {
            // Simple stylised preview backdrop
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                if (t.status == "up" && t.web != null) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        DmIcon("globe", c.text3, size = 30.dp)
                        if (!narrow) {
                            Spacer(Modifier.height(4.dp))
                            DmText(t.web.title, c.text3, 11.sp, maxLines = 1, modifier = Modifier.padding(horizontal = 12.dp))
                        }
                    }
                } else {
                    DmIcon(if (t.web != null) "globe" else "server", c.text3, size = 30.dp)
                }
            }
            // Status pill
            Row(
                modifier = Modifier.align(Alignment.TopStart).padding(10.dp)
                    .clip(RoundedCornerShape(11.dp)).background(c.surface)
                    .border(1.dp, c.line, RoundedCornerShape(11.dp))
                    .padding(horizontal = 8.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(Modifier.size(7.dp).clip(CircleShape).background(dotColor(t, c)))
                Spacer(Modifier.width(6.dp))
                val st = when {
                    t.status == "up" -> if (t.probe == "pending") "探测中" else "已连接"
                    t.status == "down" -> "已断开"
                    else -> "已停止"
                }
                DmText(st, c.text, 11.5.sp, weight = FontWeight.Medium, maxLines = 1)
                val lat = when {
                    t.status == "up" -> if (t.ms > 0) " · " + t.ms + " ms" else ""
                    t.status == "down" -> when {
                        t.retryPaused -> " · 等待手动重试"
                        t.retryEnabled -> " · " + t.retryIn + "s 后重试"
                        else -> " · 已关闭"
                    }
                    else -> ""
                }
                if (lat.isNotEmpty()) DmText(lat, c.text3, 11.sp, maxLines = 1)
            }
            // Quick button
            val qShape = CircleShape
            Box(
                modifier = Modifier.align(Alignment.BottomEnd).padding(10.dp)
                    .size(32.dp).clip(qShape).background(c.surface)
                    .border(1.dp, c.line, qShape).noRippleClick(enabled = true, onClick = onQuick),
                contentAlignment = Alignment.Center
            ) {
                if (t.status == "up") DmIcon("stop", c.text, size = 15.dp, contentDesc = "停止隧道")
                else DmIcon("play", c.text, size = 15.dp, contentDesc = "启动隧道")
            }
        }
        Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
            if (displayName.isNotBlank()) {
                DmText(
                    displayName, c.text, if (tight) 12.5.sp else 14.sp,
                    Modifier.fillMaxWidth(), weight = FontWeight.SemiBold, maxLines = 1
                )
                Spacer(Modifier.height(3.dp))
            }
            if (tight) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    DmText("远程", c.text3, 10.5.sp)
                    Spacer(Modifier.width(3.dp))
                    DmText(":" + t.rp, c.text, 15.5.sp, weight = FontWeight.SemiBold, mono = true)
                    Spacer(Modifier.width(8.dp))
                    DmText("本地", c.text3, 10.5.sp)
                    Spacer(Modifier.width(3.dp))
                    DmText(":" + t.lp, c.text, 15.5.sp, weight = FontWeight.SemiBold, mono = true)
                }
            } else {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    DmText("远程", c.text3, 11.5.sp)
                    Spacer(Modifier.width(3.dp))
                    DmText(":" + t.rp, c.text, 17.sp, weight = FontWeight.SemiBold, mono = true)
                    Spacer(Modifier.width(7.dp))
                    DmIcon("arrow", c.text3, size = 14.dp)
                    Spacer(Modifier.width(7.dp))
                    DmText("本地", c.text3, 11.5.sp)
                    Spacer(Modifier.width(3.dp))
                    DmText(":" + t.lp, c.text, 17.sp, weight = FontWeight.SemiBold, mono = true)
                }
            }
            Spacer(Modifier.height(4.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                val sub = (host?.name ?: "") +
                    (if (t.rhost.isNotBlank()) " · " + t.rhost.trim() else "") +
                    " · " + (if (t.lan) "局域网可访问" else "仅本机访问")
                DmText(sub, c.text2, if (tight) 11.sp else 11.5.sp, Modifier.weight(1f), maxLines = 1)
                DmIcon("pulse", c.text3, size = 12.dp)
                Spacer(Modifier.width(3.dp))
                DmText(countdownLabel(t, hbSec), c.text3, if (tight) 11.sp else 11.5.sp, maxLines = 1)
            }
        }
        Box(Modifier.fillMaxWidth().height(2.dp).background(c.surface3)) {
            Box(
                Modifier.fillMaxWidth(progressFraction(t, hbSec)).fillMaxHeight().background(
                    when (t.status) {
                        "up" -> c.text3
                        "down" -> c.warnDot
                        else -> Color.Transparent
                    }
                )
            )
        }
    }
}

// ---------------------------------------------------------------- intranet cards

@Composable
fun IntranetCard(
    s: IntranetService, onTap: () -> Unit, onMore: () -> Unit,
    modifier: Modifier = Modifier
) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    val url = IntranetLogic.urlOf(s)
    val displayName = IntranetSyncLogic.intranetDisplayName(s, AppStore.tunnels)
    Column(
        modifier.fillMaxWidth().clip(shape).background(c.surface)
            .border(1.dp, c.line, shape).noRippleClick(enabled = true, onClick = onTap)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 10.dp, top = 12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            DmTag("内网", TagKind.NEUTRAL)
            Spacer(Modifier.width(6.dp))
            DmTag("网页", TagKind.WEB, icon = "globe")
            Spacer(Modifier.weight(1f))
            Box(
                modifier = Modifier.size(32.dp).clip(RoundedCornerShape(10.dp))
                    .noRippleClick(enabled = true, onClick = onMore),
                contentAlignment = Alignment.Center
            ) { DmIcon("more", c.text2, size = 18.dp, contentDesc = "内网网页操作") }
        }
        DmText(
            displayName, c.text, 17.sp,
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 8.dp),
            weight = FontWeight.SemiBold, maxLines = 1
        )
        DmText(
            url, c.text2, 13.sp,
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 14.dp),
            mono = true, maxLines = 1
        )
    }
}

@Composable
fun IntranetGridCard(
    s: IntranetService, cols: Int, widthDp: Int,
    onTap: () -> Unit, onMore: () -> Unit, modifier: Modifier = Modifier
) {
    val c = dmColors()
    val shape = RoundedCornerShape(16.dp)
    val tight = cols >= 3
    val narrow = widthDp < 200
    val url = IntranetLogic.urlOf(s)
    val displayName = IntranetSyncLogic.intranetDisplayName(s, AppStore.tunnels)
    Column(
        modifier.clip(shape).background(c.surface).border(1.dp, c.line, shape)
            .noRippleClick(enabled = true, onClick = onTap)
    ) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(c.surface2)) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    DmIcon("globe", c.text3, size = 30.dp)
                    if (!narrow) {
                        Spacer(Modifier.height(4.dp))
                        DmText(
                            displayName, c.text3, 11.sp,
                            maxLines = 1, modifier = Modifier.padding(horizontal = 12.dp)
                        )
                    }
                }
            }
            Row(
                modifier = Modifier.align(Alignment.TopStart).padding(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DmTag("内网", TagKind.NEUTRAL)
                Spacer(Modifier.width(6.dp))
                DmTag("网页", TagKind.WEB, icon = "globe")
            }
            Box(
                modifier = Modifier.align(Alignment.BottomEnd).padding(10.dp)
                    .size(32.dp).clip(CircleShape).background(c.surface)
                    .border(1.dp, c.line, CircleShape).noRippleClick(enabled = true, onClick = onMore),
                contentAlignment = Alignment.Center
            ) { DmIcon("more", c.text2, size = 16.dp, contentDesc = "内网网页操作") }
        }
        Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
            DmText(
                displayName, c.text, if (tight) 12.5.sp else 14.sp,
                Modifier.fillMaxWidth(), weight = FontWeight.SemiBold, maxLines = 1
            )
            Spacer(Modifier.height(4.dp))
            DmText(
                url, c.text2, if (tight) 11.sp else 11.5.sp,
                Modifier.fillMaxWidth(), mono = true, maxLines = 1
            )
        }
    }
}
