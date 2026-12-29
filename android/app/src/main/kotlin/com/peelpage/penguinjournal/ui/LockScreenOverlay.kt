package com.peelpage.penguinjournal.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Backspace
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Fingerprint
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.fragment.app.FragmentActivity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.penguin.PenguinAvatar
import com.peelpage.penguinjournal.core.designsystem.theme.LocalLanguageCode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.platform.security.AppLockManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.roundToInt
import kotlin.math.sin

@Composable
fun LockScreenOverlay(
    appStore: PeelAppStore,
    appState: PeelAppState,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = LocalLanguageCode.current
    val scope = rememberCoroutineScope()

    var digits by remember { mutableStateOf("") }
    var isWrong by remember { mutableStateOf(false) }
    var isVerifying by remember { mutableStateOf(false) }
    var lockoutRemainingSeconds by remember { mutableStateOf(appStore.remainingPinLockoutSeconds()) }
    val shakeAnim = remember { Animatable(0f) }

    LaunchedEffect(lockoutRemainingSeconds) {
        if (lockoutRemainingSeconds > 0) {
            delay(1000L)
            lockoutRemainingSeconds = appStore.remainingPinLockoutSeconds()
        }
    }

    fun triggerBiometric() {
        val activity = context as? FragmentActivity ?: return
        AppLockManager.authenticateBiometric(
            activity = activity,
            title = L10n.text("privacy.title", lang),
            subtitle = L10n.text("android.privacy.reason", lang),
            negativeButtonText = L10n.text("common.cancel", lang),
            onSuccess = {
                appStore.resetPinFailures()
                lockoutRemainingSeconds = 0
                appStore.unlockApp()
            }
        )
    }

    LaunchedEffect(appState.isBiometricEnabled) {
        if (appState.isBiometricEnabled) {
            triggerBiometric()
        }
    }

    fun appendDigit(d: Char) {
        val remaining = appStore.remainingPinLockoutSeconds()
        if (remaining > 0) {
            lockoutRemainingSeconds = remaining
            PeelHaptics.solid(context)
            return
        }
        if (isWrong || isVerifying || digits.length >= appState.pinLength) return
        PeelHaptics.selection(context)
        val next = digits + d
        digits = next
        if (next.length == appState.pinLength) {
            isVerifying = true
            scope.launch {
                val matched = withContext(Dispatchers.Default) {
                    appStore.verifyPin(next)
                }
                isVerifying = false
                if (matched) {
                    appStore.resetPinFailures()
                    lockoutRemainingSeconds = 0
                    PeelHaptics.celebrate(context)
                    digits = ""
                    appStore.unlockApp()
                } else {
                    val cooldown = appStore.recordPinFailure()
                    lockoutRemainingSeconds = cooldown
                    isWrong = true
                    PeelHaptics.solid(context)
                    shakeAnim.snapTo(0f)
                    shakeAnim.animateTo(1f, tween(380))
                    delay(80L)
                    digits = ""
                    isWrong = false
                }
            }
        }
    }

    val shakeOffsetPx = (sin(shakeAnim.value * 4.0 * PI) * 18.0 * (1f - shakeAnim.value)).roundToInt()

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .fillMaxSize()
            .background(colors.canvas)
            .padding(20.dp)
    ) {
        PaperGrainOverlay(opacity = 0.045f)

        Box(contentAlignment = Alignment.TopCenter) {
            DeckledPaperCard(
                modifier = Modifier
                    .widthIn(max = 380.dp)
                    .fillMaxWidth()
                    .padding(top = 10.dp)
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Spacer(modifier = Modifier.height(6.dp))
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(92.dp)
                            .clip(CircleShape)
                            .background(colors.butterSoft)
                            .drawBehind {
                                drawCircle(
                                    color = colors.stitchLine,
                                    style = Stroke(
                                        width = 1.4.dp.toPx(),
                                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))
                                    )
                                )
                            }
                    ) {
                        PenguinAvatar(penguinState = appState.penguinState, size = 76.dp)
                        StickerArtwork(
                            assetKey = "stk_nav_journal",
                            size = 30.dp,
                            modifier = Modifier
                                .align(Alignment.BottomEnd)
                                .graphicsLayer { rotationZ = 7f }
                        )
                    }

                    Text(
                        text = L10n.text("privacy.enter", lang),
                        style = PeelTypography.sectionTitle,
                        color = colors.ink
                    )

                    Row(
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.offset { IntOffset(shakeOffsetPx, 0) }
                    ) {
                        repeat(appState.pinLength) { idx ->
                            val filled = idx < digits.length
                            val activeColor = if (isWrong) colors.coral else colors.lavender
                            Box(
                                contentAlignment = Alignment.Center,
                                modifier = Modifier
                                    .size(24.dp)
                                    .border(1.5.dp, if (filled) activeColor else colors.stitchLine, CircleShape)
                            ) {
                                if (filled) {
                                    Box(
                                        modifier = Modifier
                                            .size(11.dp)
                                            .clip(CircleShape)
                                            .background(activeColor)
                                    )
                                }
                            }
                        }
                    }

                    if (lockoutRemainingSeconds > 0) {
                        Text(
                            text = "${L10n.text("privacy.wrong", lang)} (${lockoutRemainingSeconds}s)",
                            style = PeelTypography.caption(sizeSp = 13f, weight = FontWeight.SemiBold),
                            color = colors.coral
                        )
                    } else if (isWrong) {
                        Text(
                            text = L10n.text("privacy.wrong", lang),
                            style = PeelTypography.caption(sizeSp = 13f, weight = FontWeight.SemiBold),
                            color = colors.coral
                        )
                    } else {
                        Spacer(modifier = Modifier.height(16.dp))
                    }

                    val rows = listOf(
                        listOf("1", "2", "3"),
                        listOf("4", "5", "6"),
                        listOf("7", "8", "9"),
                        listOf("LEFT", "0", "BACK")
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        for (row in rows) {
                            Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                                for (cell in row) {
                                    Box(
                                        contentAlignment = Alignment.Center,
                                        modifier = Modifier
                                            .size(64.dp)
                                            .clip(CircleShape)
                                            .background(colors.elevated)
                                            .border(1.dp, colors.line, CircleShape)
                                            .clickable {
                                                when (cell) {
                                                    "LEFT" -> if (appState.isBiometricEnabled) {
                                                        triggerBiometric()
                                                    } else {
                                                        digits = ""
                                                    }
                                                    "BACK" -> if (digits.isNotEmpty()) {
                                                        PeelHaptics.selection(context)
                                                        digits = digits.dropLast(1)
                                                    }
                                                    else -> appendDigit(cell.first())
                                                }
                                            }
                                    ) {
                                        when (cell) {
                                            "LEFT" -> Icon(
                                                imageVector = if (appState.isBiometricEnabled) {
                                                    Icons.Default.Fingerprint
                                                } else {
                                                    Icons.Default.Close
                                                },
                                                contentDescription = L10n.text(
                                                    if (appState.isBiometricEnabled) "android.privacy.biometric" else "lock.clearDigits",
                                                    lang
                                                ),
                                                tint = colors.ink
                                            )
                                            "BACK" -> Icon(
                                                imageVector = Icons.AutoMirrored.Filled.Backspace,
                                                contentDescription = L10n.text("lock.deleteDigit", lang),
                                                tint = colors.ink
                                            )
                                            else -> Text(
                                                text = cell,
                                                style = PeelTypography.sectionTitle,
                                                color = colors.ink
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if (appState.isBiometricEnabled) {
                        StitchedPillButton(
                            text = L10n.text("android.privacy.biometric", lang),
                            onClick = { triggerBiometric() },
                            role = StitchedPillRole.CREAM,
                            compact = true
                        )
                    }
                }
            }

            WashiTapeStrip(
                style = WashiTapeStyle.LAVENDER,
                width = 96.dp,
                height = 22.dp,
                rotationDegrees = -1.6f
            )
        }
    }
}
