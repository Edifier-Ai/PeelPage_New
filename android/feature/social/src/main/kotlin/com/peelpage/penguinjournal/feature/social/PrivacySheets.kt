package com.peelpage.penguinjournal.feature.social

import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Security
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.fragment.app.FragmentActivity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.platform.security.AppLockManager

@Composable
fun PrivacyLockSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val lang = appState.languageCode

    var lockOn by remember(appState.isLockEnabled) { mutableStateOf(appState.isLockEnabled) }
    var biometricOn by remember(appState.isBiometricEnabled) { mutableStateOf(appState.isBiometricEnabled) }
    var firstPin by remember { mutableStateOf("") }
    var secondPin by remember { mutableStateOf("") }
    var mismatch by remember { mutableStateOf(false) }
    var isVerifyingDisable by remember { mutableStateOf(false) }
    var verifyPin by remember { mutableStateOf("") }
    var verifyWrong by remember { mutableStateOf(false) }

    fun confirmDisableLock() {
        PeelHaptics.celebrate(context)
        appStore.disablePinLock()
        lockOn = false
        biometricOn = false
        isVerifyingDisable = false
        verifyPin = ""
        verifyWrong = false
    }

    fun handleMasterToggle(requested: Boolean) {
        if (requested) {
            lockOn = true
            isVerifyingDisable = false
            verifyPin = ""
            verifyWrong = false
            return
        }
        if (!appState.isLockEnabled) {
            lockOn = false
            isVerifyingDisable = false
            return
        }
        lockOn = true
        val activity = findFragmentActivity(context)
        if (activity != null && appState.isBiometricEnabled && AppLockManager.canAuthenticateBiometric(activity)) {
            AppLockManager.authenticateBiometric(
                activity = activity,
                title = L10n.text("privacy.title", lang),
                subtitle = L10n.text("android.privacy.reason", lang),
                negativeButtonText = L10n.text("common.cancel", lang),
                onSuccess = { confirmDisableLock() },
                onFailure = {
                    verifyPin = ""
                    verifyWrong = false
                    isVerifyingDisable = true
                }
            )
        } else {
            verifyPin = ""
            verifyWrong = false
            isVerifyingDisable = true
        }
    }

    fun handleSavePin() {
        val valid = firstPin.length in 4..6 && firstPin == secondPin
        if (!valid) {
            PeelHaptics.soft(context)
            mismatch = true
        } else {
            appStore.configurePinLock(firstPin, biometricOn)
            PeelHaptics.celebrate(context)
            callbacks.onShowToast(L10n.text("privacy.saved", lang), null, null, null)
            onDismiss()
        }
    }

    SocialModalSheetScaffold(
        title = L10n.text("privacy.title", lang),
        closeLabel = L10n.text("common.close", lang),
        onDismiss = onDismiss
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
        ) {
            PrivacyMasterToggleCard(
                lockOn = lockOn,
                hasActivePin = appState.isLockEnabled,
                languageCode = lang,
                onToggle = ::handleMasterToggle
            )

            if (isVerifyingDisable) {
                VerifyPinToDisableCard(
                    verifyPin = verifyPin,
                    verifyWrong = verifyWrong,
                    languageCode = lang,
                    onPinChange = { updated ->
                        verifyPin = updated
                        verifyWrong = false
                        if (updated.length >= appState.pinLength && appStore.verifyPin(updated)) {
                            confirmDisableLock()
                        }
                    },
                    onCancel = {
                        isVerifyingDisable = false
                        verifyPin = ""
                        verifyWrong = false
                        lockOn = true
                    },
                    onSubmit = {
                        if (appStore.verifyPin(verifyPin)) {
                            confirmDisableLock()
                        } else {
                            PeelHaptics.soft(context, 0.85f)
                            verifyWrong = true
                        }
                    }
                )
            } else if (lockOn) {
                PinSetupFormSection(
                    firstPin = firstPin,
                    secondPin = secondPin,
                    mismatch = mismatch,
                    biometricOn = biometricOn,
                    languageCode = lang,
                    onFirstChange = {
                        firstPin = it
                        mismatch = false
                    },
                    onSecondChange = {
                        secondPin = it
                        mismatch = false
                    },
                    onBiometricChange = { enabled ->
                        biometricOn = enabled
                        if (appState.isLockEnabled) {
                            appStore.setBiometricLockEnabled(enabled)
                        }
                    },
                    onSave = ::handleSavePin
                )
            }

            Spacer(modifier = Modifier.height(16.dp))
        }
    }
}

@Composable
private fun PrivacyMasterToggleCard(
    lockOn: Boolean,
    hasActivePin: Boolean,
    languageCode: String,
    onToggle: (Boolean) -> Unit
) {
    val colors = Palette.current

    DeckledPaperCard(
        seed = 13,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("privacy.enable", languageCode),
                    style = PeelTypography.body(sizeSp = 16f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    modifier = Modifier.weight(1f)
                )
                PeelSwitch(
                    checked = lockOn,
                    onCheckedChange = onToggle
                )
            }

            if (hasActivePin) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.sageSoft)
                        .border(0.9.dp, colors.waxSage.copy(alpha = 0.45f), CircleShape)
                        .padding(horizontal = 10.dp, vertical = 5.dp)
                ) {
                    Icon(
                        imageVector = Icons.Default.CheckCircle,
                        contentDescription = null,
                        tint = colors.waxSage,
                        modifier = Modifier.size(14.dp)
                    )
                    Text(
                        text = L10n.text("privacy.pinEnabledChange", languageCode),
                        style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                        color = colors.waxSage,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}

@Composable
private fun VerifyPinToDisableCard(
    verifyPin: String,
    verifyWrong: Boolean,
    languageCode: String,
    onPinChange: (String) -> Unit,
    onCancel: () -> Unit,
    onSubmit: () -> Unit
) {
    val colors = Palette.current

    DeckledPaperCard(
        seed = 19,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(16.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(
                text = L10n.text("privacy.verifyToDisable", languageCode),
                style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.SemiBold),
                color = colors.ink
            )

            PinBulletInputField(
                placeholder = L10n.text("privacy.enter", languageCode),
                value = verifyPin,
                onValueChange = onPinChange
            )

            if (verifyWrong) {
                Text(
                    text = L10n.text("privacy.wrong", languageCode),
                    style = PeelTypography.caption(weight = FontWeight.SemiBold),
                    color = colors.coral
                )
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                StitchedPillButton(
                    text = L10n.text("common.cancel", languageCode),
                    onClick = onCancel,
                    role = StitchedPillRole.CREAM,
                    compact = true,
                    fullWidth = true,
                    modifier = Modifier.weight(1f)
                )
                StitchedPillButton(
                    text = L10n.text("privacy.unlock", languageCode),
                    onClick = onSubmit,
                    role = StitchedPillRole.PRIMARY,
                    compact = true,
                    fullWidth = true,
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

@Composable
private fun PinSetupFormSection(
    firstPin: String,
    secondPin: String,
    mismatch: Boolean,
    biometricOn: Boolean,
    languageCode: String,
    onFirstChange: (String) -> Unit,
    onSecondChange: (String) -> Unit,
    onBiometricChange: (Boolean) -> Unit,
    onSave: () -> Unit
) {
    val colors = Palette.current

    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        PinBulletInputField(
            placeholder = L10n.text("privacy.set", languageCode),
            value = firstPin,
            onValueChange = onFirstChange
        )

        PinBulletInputField(
            placeholder = L10n.text("privacy.confirm", languageCode),
            value = secondPin,
            onValueChange = onSecondChange
        )

        if (mismatch) {
            Text(
                text = L10n.text("privacy.mismatch", languageCode),
                style = PeelTypography.caption(weight = FontWeight.SemiBold),
                color = colors.coral
            )
        }

        StitchedPillButton(
            text = L10n.text("common.save", languageCode),
            onClick = onSave,
            role = StitchedPillRole.PRIMARY,
            fullWidth = true
        )

        DeckledPaperCard(
            seed = 17,
            containerColor = colors.paperCream,
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("android.privacy.biometric", languageCode),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.Medium),
                    color = colors.ink,
                    modifier = Modifier.weight(1f)
                )
                PeelSwitch(
                    checked = biometricOn,
                    onCheckedChange = onBiometricChange
                )
            }
        }
    }
}

@Composable
private fun PinBulletInputField(
    placeholder: String,
    value: String,
    onValueChange: (String) -> Unit
) {
    val colors = Palette.current
    var isFocused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(14.dp)

    Box(
        contentAlignment = Alignment.CenterStart,
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 46.dp)
            .clip(shape)
            .background(colors.paperCream)
            .border(
                width = if (isFocused) 1.4.dp else 1.1.dp,
                color = if (isFocused) colors.lavender else colors.stitchLine,
                shape = shape
            )
            .padding(horizontal = 14.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (value.isEmpty()) {
                Text(
                    text = placeholder,
                    style = PeelTypography.body(sizeSp = 15f),
                    color = colors.inkTertiary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            } else {
                repeat(value.length) {
                    Box(
                        modifier = Modifier
                            .size(9.5.dp)
                            .clip(CircleShape)
                            .background(colors.ink)
                    )
                }
            }
            if (isFocused) {
                Box(
                    modifier = Modifier
                        .size(width = 2.dp, height = 18.dp)
                        .clip(RoundedCornerShape(1.dp))
                        .background(colors.lavender)
                )
            }
        }

        BasicTextField(
            value = value,
            onValueChange = { raw ->
                val clean = raw.filter { it in '0'..'9' }.take(6)
                if (clean != value) onValueChange(clean)
            },
            singleLine = true,
            cursorBrush = SolidColor(colors.lavender),
            keyboardOptions = KeyboardOptions(
                keyboardType = KeyboardType.NumberPassword,
                autoCorrectEnabled = false
            ),
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 46.dp)
                .alpha(0.01f)
                .onFocusChanged { isFocused = it.isFocused }
                .semantics { contentDescription = placeholder }
        )
    }
}

@Composable
fun AnalyticsPrivacyInfoSheet(
    languageCode: String,
    onDismiss: () -> Unit
) {
    SocialModalSheetScaffold(
        title = L10n.text("shelf.analyticsAllowTitle", languageCode),
        closeLabel = L10n.text("common.close", languageCode),
        onDismiss = onDismiss
    ) {
        AnalyticsPolicyCardContent(languageCode = languageCode)
        Spacer(modifier = Modifier.height(12.dp))
    }
}

@Composable
private fun AnalyticsPolicyCardContent(languageCode: String) {
    val colors = Palette.current
    DeckledPaperCard(
        seed = 23,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(18.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.Security,
                    contentDescription = null,
                    tint = colors.waxSage,
                    modifier = Modifier.size(20.dp)
                )
                Text(
                    text = L10n.text("shelf.analyticsAllowTitle", languageCode),
                    style = PeelTypography.cardTitle,
                    color = colors.ink
                )
            }
            Text(
                text = L10n.text("shelf.analyticsPolicySheetBody", languageCode),
                style = PeelTypography.body(sizeSp = 14.5f),
                color = colors.inkSecondary
            )
        }
    }
}

@Composable
internal fun PeelSwitch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    val colors = Palette.current
    Switch(
        checked = checked,
        onCheckedChange = onCheckedChange,
        colors = SwitchDefaults.colors(
            checkedThumbColor = colors.stickerWhite,
            checkedTrackColor = colors.lavender,
            uncheckedThumbColor = colors.paperCream,
            uncheckedTrackColor = colors.elevated,
            uncheckedBorderColor = colors.stitchLine
        )
    )
}

private fun findFragmentActivity(context: Context): FragmentActivity? {
    var cur: Context? = context
    while (cur is ContextWrapper) {
        if (cur is FragmentActivity) return cur
        cur = cur.baseContext
    }
    return cur as? FragmentActivity
}
