package com.peelpage.penguinjournal.feature.social

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRemoteSyncCoordinator
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.pricing.ProExpiryAlertKind
import com.peelpage.penguinjournal.core.domain.pricing.ProPlanTier
import com.peelpage.penguinjournal.core.platform.ads.ShownAdMetadata
import com.peelpage.penguinjournal.core.platform.ads.TopOnAdConfig
import com.peelpage.penguinjournal.core.platform.analytics.AnalyticsService
import com.peelpage.penguinjournal.core.platform.billing.BillingClientWrapper
import com.peelpage.penguinjournal.core.platform.notification.ReminderScheduler
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max

private const val DEFAULT_APP_VERSION = "2.2.3"

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsSheet(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit,
    isPrivacyOptionsRequired: Boolean = false,
    onOpenPrivacyOptions: () -> Unit = {},
    lastShownAd: ShownAdMetadata? = null,
    onRequestLinkGoogleAccount: (() -> Unit)? = null
) {
    val context = LocalContext.current
    val colors = Palette.current
    val lang = appState.languageCode
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var showPrivacyLockSheet by remember { mutableStateOf(false) }
    var showAnalyticsPolicySheet by remember { mutableStateOf(false) }
    var showLocalStorageInfoDialog by remember { mutableStateOf(false) }
    var showReportAdDialog by remember { mutableStateOf(false) }
    var reportAdDetails by remember { mutableStateOf("") }
    var isSubmittingAdReport by remember { mutableStateOf(false) }
    var showTimePickerDialog by remember { mutableStateOf(false) }
    var confirmEraseDialog by remember { mutableStateOf(false) }
    var confirmDeleteAccountDialog by remember { mutableStateOf(false) }
    var isDeletingAccount by remember { mutableStateOf(false) }
    var notificationsDenied by remember {
        mutableStateOf(appState.remindersEnabled && !ReminderScheduler.hasNotificationPermission(context))
    }

    fun applyDailyReminderSync(
        enabled: Boolean,
        hour: Int = appState.reminderHour,
        minute: Int = appState.reminderMinute,
        languageCode: String = lang,
        quietMode: Boolean = appState.penguinState.quietMode
    ) {
        ReminderScheduler.syncDailyReminder(
            context = context,
            enabled = enabled,
            hour = hour,
            minute = minute,
            languageCode = languageCode,
            penguinName = appState.penguinDisplayName,
            quietMode = quietMode
        )
    }

    val notificationPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { granted ->
        notificationsDenied = !granted
        appStore.setReminderConfig(
            enabled = granted,
            hour = appState.reminderHour,
            minute = appState.reminderMinute,
            adventureEnabled = appState.adventureReminderEnabled
        )
        applyDailyReminderSync(enabled = granted)
    }

    fun handleRemindersToggle(enabled: Boolean) {
        if (!enabled) {
            appStore.setReminderConfig(false, appState.reminderHour, appState.reminderMinute, appState.adventureReminderEnabled)
            applyDailyReminderSync(enabled = false)
            return
        }
        if (ReminderScheduler.hasNotificationPermission(context)) {
            notificationsDenied = false
            appStore.setReminderConfig(true, appState.reminderHour, appState.reminderMinute, appState.adventureReminderEnabled)
            applyDailyReminderSync(enabled = true)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            notificationsDenied = true
            appStore.setReminderConfig(false, appState.reminderHour, appState.reminderMinute, appState.adventureReminderEnabled)
        }
    }

    fun handleQuietModeToggle(quiet: Boolean) {
        PeelHaptics.isQuietMode = quiet
        SoundPlayer.isQuietMode = quiet
        scope.launch { appStore.setQuietMode(quiet) }
        if (appState.remindersEnabled) {
            applyDailyReminderSync(enabled = true, quietMode = quiet)
        }
    }

    fun handleLanguageSelect(newCode: String) {
        PeelHaptics.selection(context)
        appStore.setLanguage(newCode)
        if (appState.remindersEnabled) {
            applyDailyReminderSync(enabled = true, languageCode = newCode)
        }
    }

    fun handleCloudSyncToggle(enabled: Boolean) {
        if (enabled && !appState.isPro) {
            PeelHaptics.soft(context)
            callbacks.onOpenPaywall()
        } else {
            scope.launch { appStore.setCloudSync(enabled) }
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas
    ) {
        SettingsSheetScrollBody(
            appState = appState,
            notificationsDenied = notificationsDenied,
            isPrivacyOptionsRequired = isPrivacyOptionsRequired,
            languageCode = lang,
            onClose = onDismiss,
            onOpenPaywall = {
                PeelHaptics.soft(context)
                callbacks.onOpenPaywall()
            },
            onLinkAccount = onRequestLinkGoogleAccount?.let { linkAction ->
                {
                    PeelHaptics.soft(context)
                    linkAction()
                }
            },
            onClickLocalStorageInfo = {
                PeelHaptics.soft(context)
                showLocalStorageInfoDialog = true
            },
            onToggleReminders = ::handleRemindersToggle,
            onClickTimePicker = {
                PeelHaptics.selection(context)
                showTimePickerDialog = true
            },
            onToggleAdventureAlerts = { advEnabled ->
                appStore.setReminderConfig(
                    enabled = appState.remindersEnabled,
                    hour = appState.reminderHour,
                    minute = appState.reminderMinute,
                    adventureEnabled = advEnabled
                )
                if (!advEnabled) ReminderScheduler.cancelAdventureReturn(context)
            },
            onToggleQuietMode = ::handleQuietModeToggle,
            onToggleAiNote = { appStore.setPenguinNoteAiEnabled(it) },
            onSelectLanguage = ::handleLanguageSelect,
            onOpenPrivacyLock = {
                PeelHaptics.soft(context)
                showPrivacyLockSheet = true
            },
            onOpenPrivacyOptions = {
                PeelHaptics.soft(context)
                onOpenPrivacyOptions()
            },
            onOpenReportAd = {
                PeelHaptics.soft(context)
                reportAdDetails = ""
                showReportAdDialog = true
            },
            onOpenAnalyticsInfo = {
                PeelHaptics.soft(context)
                showAnalyticsPolicySheet = true
            },
            onToggleAnalyticsAllow = { allow ->
                val optOut = !allow
                appStore.setAnalyticsOptOut(optOut)
            },
            onRequestEraseAll = {
                PeelHaptics.soft(context)
                confirmEraseDialog = true
            },
            onRequestDeleteAccount = {
                PeelHaptics.soft(context)
                confirmDeleteAccountDialog = true
            },
            onCopySupportCode = {
                copyTextToClipboard(context, appState.profile.displayCode)
                PeelHaptics.soft(context)
                callbacks.onShowToast(L10n.text("shelf.copied", lang), null, null, null)
            }
        )
    }

    if (showTimePickerDialog) {
        ReminderTimePickerDialog(
            initialHour = appState.reminderHour,
            initialMinute = appState.reminderMinute,
            languageCode = lang,
            onDismiss = { showTimePickerDialog = false },
            onConfirm = { newHour, newMinute ->
                showTimePickerDialog = false
                appStore.setReminderConfig(
                    enabled = true,
                    hour = newHour,
                    minute = newMinute,
                    adventureEnabled = appState.adventureReminderEnabled
                )
                ReminderScheduler.syncDailyReminder(
                    context = context,
                    enabled = true,
                    hour = newHour,
                    minute = newMinute,
                    languageCode = lang,
                    penguinName = appState.penguinDisplayName,
                    quietMode = appState.penguinState.quietMode
                )
            }
        )
    }

    if (showPrivacyLockSheet) {
        PrivacyLockSheet(
            appStore = appStore,
            appState = appState,
            callbacks = callbacks,
            onDismiss = { showPrivacyLockSheet = false }
        )
    }

    if (showAnalyticsPolicySheet) {
        AnalyticsPrivacyInfoSheet(
            languageCode = lang,
            onDismiss = { showAnalyticsPolicySheet = false }
        )
    }

    if (showLocalStorageInfoDialog) {
        AlertDialog(
            onDismissRequest = { showLocalStorageInfoDialog = false },
            containerColor = colors.paperCream,
            title = {
                Text(
                    text = L10n.text("android.shelf.cloudBackup", lang),
                    style = PeelTypography.cardTitle,
                    color = colors.ink
                )
            },
            text = {
                Text(
                    text = L10n.text("android.cloud.body", lang),
                    style = PeelTypography.body(sizeSp = 14.5f),
                    color = colors.inkSecondary
                )
            },
            confirmButton = {
                TextButton(onClick = { showLocalStorageInfoDialog = false }) {
                    Text(text = L10n.text("common.close", lang), color = colors.lavender)
                }
            }
        )
    }

    if (showReportAdDialog) {
        AlertDialog(
            onDismissRequest = { if (!isSubmittingAdReport) showReportAdDialog = false },
            containerColor = colors.paperCream,
            title = {
                Text(
                    text = L10n.text("settings.reportAd", lang),
                    style = PeelTypography.cardTitle,
                    color = colors.ink
                )
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = L10n.text("settings.reportAdBody", lang),
                        style = PeelTypography.body(sizeSp = 14f),
                        color = colors.inkSecondary
                    )
                    OutlinedTextField(
                        value = reportAdDetails,
                        onValueChange = { reportAdDetails = it.take(500) },
                        placeholder = {
                            Text(
                                text = L10n.text("settings.reportAdPlaceholder", lang),
                                style = PeelTypography.caption(),
                                color = colors.inkTertiary
                            )
                        },
                        maxLines = 3,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            },
            dismissButton = {
                TextButton(
                    enabled = !isSubmittingAdReport,
                    onClick = { showReportAdDialog = false }
                ) {
                    Text(text = L10n.text("common.cancel", lang), color = colors.inkSecondary)
                }
            },
            confirmButton = {
                TextButton(
                    enabled = !isSubmittingAdReport,
                    onClick = {
                        isSubmittingAdReport = true
                        scope.launch {
                            val ok = appStore.reportInappropriateAd(
                                networkName = lastShownAd?.networkName,
                                placementId = lastShownAd?.placementId,
                                adFormat = lastShownAd?.adFormat,
                                details = reportAdDetails.trim().ifBlank { null }
                            )
                            isSubmittingAdReport = false
                            showReportAdDialog = false
                            callbacks.onShowToast(
                                L10n.text(if (ok) "settings.reportAdSubmitted" else "settings.reportAdFailed", lang),
                                null,
                                null,
                                null
                            )
                        }
                    }
                ) {
                    Text(
                        text = L10n.text("social.friends.report", lang),
                        color = colors.coral,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
        )
    }

    if (confirmEraseDialog) {
        EraseLocalJournalsDialog(
            languageCode = lang,
            onDismiss = { confirmEraseDialog = false },
            onConfirmDelete = {
                confirmEraseDialog = false
                scope.launch {
                    appStore.eraseAllLocalJournals()
                }
            }
        )
    }

    if (confirmDeleteAccountDialog) {
        DeleteCloudAccountDialog(
            languageCode = lang,
            isDeleting = isDeletingAccount,
            onDismiss = { if (!isDeletingAccount) confirmDeleteAccountDialog = false },
            onConfirmDelete = {
                if (isDeletingAccount) return@DeleteCloudAccountDialog
                isDeletingAccount = true
                scope.launch {
                    val deleted = appStore.deleteCloudAccount()
                    isDeletingAccount = false
                    confirmDeleteAccountDialog = false
                    if (deleted) {
                        callbacks.onShowToast(
                            L10n.text("shelf.deleteAccountSuccess", lang),
                            null,
                            null,
                            null
                        )
                        onDismiss()
                    } else {
                        callbacks.onShowToast(
                            L10n.text("shelf.deleteAccountFailed", lang),
                            null,
                            null,
                            null
                        )
                    }
                }
            }
        )
    }
}

@Composable
private fun SettingsSheetScrollBody(
    appState: PeelAppState,
    notificationsDenied: Boolean,
    isPrivacyOptionsRequired: Boolean,
    languageCode: String,
    onClose: () -> Unit,
    onOpenPaywall: () -> Unit,
    onLinkAccount: (() -> Unit)?,
    onClickLocalStorageInfo: () -> Unit,
    onToggleReminders: (Boolean) -> Unit,
    onClickTimePicker: () -> Unit,
    onToggleAdventureAlerts: (Boolean) -> Unit,
    onToggleQuietMode: (Boolean) -> Unit,
    onToggleAiNote: (Boolean) -> Unit,
    onSelectLanguage: (String) -> Unit,
    onOpenPrivacyLock: () -> Unit,
    onOpenPrivacyOptions: () -> Unit,
    onOpenReportAd: () -> Unit,
    onOpenAnalyticsInfo: () -> Unit,
    onToggleAnalyticsAllow: (Boolean) -> Unit,
    onRequestEraseAll: () -> Unit,
    onRequestDeleteAccount: () -> Unit,
    onCopySupportCode: () -> Unit
) {
    Box(modifier = Modifier.fillMaxWidth()) {
        PaperGrainOverlay(opacity = 0.055f, seed = 0x53484C46L, modifier = Modifier.matchParentSize())

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
        ) {
            SocialSheetHeader(
                title = L10n.text("settings.title", languageCode),
                closeLabel = L10n.text("common.close", languageCode),
                onClose = onClose,
                modifier = Modifier.padding(horizontal = 18.dp, vertical = 6.dp)
            )

            Column(
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 28.dp)
            ) {
                AccountAndCloudSection(
                    appState = appState,
                    languageCode = languageCode,
                    onOpenPaywall = onOpenPaywall,
                    onLinkAccount = onLinkAccount,
                    onClickLocalStorageInfo = onClickLocalStorageInfo
                )

                PreferencesAndRemindersSection(
                    appState = appState,
                    notificationsDenied = notificationsDenied,
                    languageCode = languageCode,
                    onToggleReminders = onToggleReminders,
                    onClickTimePicker = onClickTimePicker,
                    onToggleAdventureAlerts = onToggleAdventureAlerts,
                    onToggleQuietMode = onToggleQuietMode,
                    onToggleAiNote = onToggleAiNote,
                    onSelectLanguage = onSelectLanguage
                )

                PrivacyAndDataSection(
                    appState = appState,
                    isPrivacyOptionsRequired = isPrivacyOptionsRequired,
                    languageCode = languageCode,
                    onOpenPrivacyLock = onOpenPrivacyLock,
                    onOpenPrivacyOptions = onOpenPrivacyOptions,
                    onOpenReportAd = onOpenReportAd,
                    onOpenAnalyticsInfo = onOpenAnalyticsInfo,
                    onToggleAnalyticsAllow = onToggleAnalyticsAllow,
                    onRequestEraseAll = onRequestEraseAll,
                    onRequestDeleteAccount = onRequestDeleteAccount
                )

                SettingsSupportFooter(
                    displayCode = appState.profile.displayCode,
                    languageCode = languageCode,
                    onCopyCode = onCopySupportCode
                )
            }
        }
    }
}

@Composable
private fun AccountAndCloudSection(
    appState: PeelAppState,
    languageCode: String,
    onOpenPaywall: () -> Unit,
    onLinkAccount: (() -> Unit)?,
    onClickLocalStorageInfo: () -> Unit
) {
    val colors = Palette.current
    val uriHandler = LocalUriHandler.current
    val membership = appState.proMembership
    val proPlanBadge = when (membership.tier) {
        ProPlanTier.WEEKLY -> L10n.text("paywall.weekly", languageCode)
        ProPlanTier.MONTHLY -> L10n.text("paywall.monthly", languageCode)
        ProPlanTier.ANNUAL -> L10n.text("paywall.annual", languageCode)
        ProPlanTier.LIFETIME -> L10n.text("paywall.lifetime", languageCode)
        ProPlanTier.ADMIN_GRANT -> L10n.text("android.paywall.adminGrant", languageCode)
        ProPlanTier.NONE -> if (membership.alertKind == ProExpiryAlertKind.RECENTLY_EXPIRED) {
            L10n.text("android.paywall.renewNow", languageCode)
        } else {
            "Pro"
        }
    }
    val formattedExpiry = membership.expiresAtEpochMillis?.let { millis ->
        DateTimeFormatter.ISO_LOCAL_DATE.format(
            Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()).toLocalDate()
        )
    }
    val proMetaLine = when {
        membership.isPro && membership.isLifetime ->
            L10n.text("android.paywall.lifetimeForever", languageCode)
        membership.isPro && membership.alertKind == ProExpiryAlertKind.EXPIRING_SOON && membership.daysRemaining != null ->
            L10n.format("android.paywall.expiringSoon", languageCode, membership.daysRemaining.toString())
        membership.isPro && membership.isAutoRenewing && formattedExpiry != null ->
            L10n.format("android.paywall.renewsOn", languageCode, formattedExpiry)
        membership.isPro && formattedExpiry != null ->
            L10n.format("android.paywall.expiresOn", languageCode, formattedExpiry)
        !membership.isPro && membership.alertKind == ProExpiryAlertKind.RECENTLY_EXPIRED ->
            L10n.text("android.paywall.expiredBanner", languageCode)
        else -> null
    }
    val showManageSubscriptionRow = membership.isPro &&
        !membership.isLifetime &&
        membership.tier != ProPlanTier.ADMIN_GRANT

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsSectionHeader(text = L10n.text("settings.section.account", languageCode))

        StationeryGroupCard {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(11.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 44.dp)
                        .clickable(onClick = onOpenPaywall)
                ) {
                    StickerImageView(asset = UIStickerAsset.BADGE_PRO_CROWN, size = 28.dp)
                    Text(
                        text = L10n.text("shelf.pro", languageCode),
                        style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    if (membership.isPro) {
                        SettingsStatusCapsule(
                            text = proPlanBadge,
                            fill = if (membership.alertKind == ProExpiryAlertKind.EXPIRING_SOON) {
                                colors.coral.copy(alpha = 0.14f)
                            } else {
                                colors.sageSoft
                            },
                            textColor = if (membership.alertKind == ProExpiryAlertKind.EXPIRING_SOON) {
                                colors.coral
                            } else {
                                colors.waxSage
                            }
                        )
                    } else {
                        SettingsStatusCapsule(
                            text = proPlanBadge,
                            fill = if (membership.alertKind == ProExpiryAlertKind.RECENTLY_EXPIRED) {
                                colors.coral.copy(alpha = 0.14f)
                            } else {
                                colors.lavenderSoft
                            },
                            textColor = if (membership.alertKind == ProExpiryAlertKind.RECENTLY_EXPIRED) {
                                colors.coral
                            } else {
                                colors.lavender
                            }
                        )
                    }
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                        contentDescription = null,
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }

                if (proMetaLine != null) {
                    Text(
                        text = proMetaLine,
                        style = PeelTypography.caption(),
                        color = if (membership.alertKind != ProExpiryAlertKind.NONE) colors.coral else colors.inkSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(start = 39.dp, bottom = 2.dp)
                    )
                }
            }

            if (showManageSubscriptionRow) {
                StationeryGroupDivider()
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(11.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 44.dp)
                        .clickable {
                            runCatching {
                                uriHandler.openUri(BillingClientWrapper.manageSubscriptionsUrl(membership.productId))
                            }
                        }
                ) {
                    Text(
                        text = L10n.text("android.paywall.manageSubscription", languageCode),
                        style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.Medium),
                        color = colors.lavender,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier
                            .weight(1f)
                            .padding(start = 39.dp)
                    )
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                        contentDescription = null,
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            val isAccountLinked = PeelRemoteSyncCoordinator.isAuthenticLinkedSub(appState.profile.authSub)
            if (isAccountLinked || onLinkAccount != null) {
                StationeryGroupDivider()

                AccountLinkRow(
                    isLinked = isAccountLinked,
                    languageCode = languageCode,
                    onLinkAccount = { onLinkAccount?.invoke() }
                )
            }

            StationeryGroupDivider()

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(11.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 44.dp)
                    .clickable(onClick = onClickLocalStorageInfo)
            ) {
                StickerImageView(asset = UIStickerAsset.NAV_JOURNAL, size = 28.dp)
                Text(
                    text = L10n.text("android.shelf.cloudBackup", languageCode),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                SettingsStatusCapsule(
                    text = L10n.deviceAdaptedText("cloud.local", languageCode),
                    fill = colors.canvas,
                    textColor = colors.inkSecondary
                )
                Icon(
                    imageVector = Icons.Outlined.Info,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

@Composable
private fun AccountLinkRow(
    isLinked: Boolean,
    languageCode: String,
    onLinkAccount: () -> Unit
) {
    val colors = Palette.current

    if (isLinked) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(11.dp),
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 44.dp)
        ) {
            StickerImageView(asset = UIStickerAsset.BADGE_CLOUD_SYNCED, size = 28.dp)
            Text(
                text = L10n.text("android.shelf.accountLinked", languageCode),
                style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            Icon(
                imageVector = Icons.Default.CheckCircle,
                contentDescription = null,
                tint = colors.waxSage,
                modifier = Modifier.size(18.dp)
            )
        }
    } else {
        val btnBg = if (colors.isDark) Color.Transparent else Color(0xFF1A1817)
        val btnFg = if (colors.isDark) colors.ink else Color.White
        val borderMod = if (colors.isDark) {
            Modifier.border(1.2.dp, colors.ink.copy(alpha = 0.85f), CircleShape)
        } else {
            Modifier
        }

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 3.dp)
                .height(42.dp)
                .clip(CircleShape)
                .background(btnBg)
                .then(borderMod)
                .clickable(onClick = onLinkAccount)
        ) {
            Text(
                text = L10n.text("android.shelf.accountLink", languageCode),
                style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
                color = btnFg,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun PreferencesAndRemindersSection(
    appState: PeelAppState,
    notificationsDenied: Boolean,
    languageCode: String,
    onToggleReminders: (Boolean) -> Unit,
    onClickTimePicker: () -> Unit,
    onToggleAdventureAlerts: (Boolean) -> Unit,
    onToggleQuietMode: (Boolean) -> Unit,
    onToggleAiNote: (Boolean) -> Unit,
    onSelectLanguage: (String) -> Unit
) {
    val colors = Palette.current

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsSectionHeader(text = L10n.text("settings.section.preferences", languageCode))

        StationeryGroupCard {
            DailyRemindersGroup(
                remindersEnabled = appState.remindersEnabled,
                reminderHour = appState.reminderHour,
                reminderMinute = appState.reminderMinute,
                adventureEnabled = appState.adventureReminderEnabled,
                notificationsDenied = notificationsDenied,
                languageCode = languageCode,
                onToggleReminders = onToggleReminders,
                onClickTimePicker = onClickTimePicker,
                onToggleAdventureAlerts = onToggleAdventureAlerts
            )

            StationeryGroupDivider()

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(11.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 44.dp)
            ) {
                StickerArtwork(assetKey = "stk_mood_sleepy", size = 28.dp)
                Text(
                    text = L10n.text("platform.shelf.quietMode", languageCode),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                PeelSwitch(
                    checked = appState.penguinState.quietMode,
                    onCheckedChange = onToggleQuietMode
                )
            }

            if (appState.isAiSupportedOnDevice) {
                StationeryGroupDivider()

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(11.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 44.dp)
                ) {
                    StickerArtwork(assetKey = "stk_mood_writing", size = 28.dp)
                    Text(
                        text = L10n.text("android.shelf.penguinNoteAi", languageCode),
                        style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    PeelSwitch(
                        checked = appState.penguinNoteAiEnabled,
                        onCheckedChange = onToggleAiNote
                    )
                }
            }

            StationeryGroupDivider()

            LanguageSelectorRow(
                selectedLanguageCode = appState.languageCode,
                languageCode = languageCode,
                onSelectLanguage = onSelectLanguage
            )
        }
    }
}

@Composable
private fun DailyRemindersGroup(
    remindersEnabled: Boolean,
    reminderHour: Int,
    reminderMinute: Int,
    adventureEnabled: Boolean,
    notificationsDenied: Boolean,
    languageCode: String,
    onToggleReminders: (Boolean) -> Unit,
    onClickTimePicker: () -> Unit,
    onToggleAdventureAlerts: (Boolean) -> Unit
) {
    val colors = Palette.current
    val timeLabel = remember(reminderHour, reminderMinute) {
        String.format(Locale.US, "%02d:%02d", reminderHour.coerceIn(0, 23), reminderMinute.coerceIn(0, 59))
    }

    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(11.dp),
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 44.dp)
        ) {
            StickerArtwork(assetKey = "stk_mood_star", size = 28.dp)
            Text(
                text = L10n.text("platform.shelf.notifications", languageCode),
                style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            PeelSwitch(
                checked = remindersEnabled,
                onCheckedChange = onToggleReminders
            )
        }

        if (remindersEnabled) {
            StationeryGroupDivider()

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 40.dp)
                    .padding(start = 39.dp)
            ) {
                Text(
                    text = L10n.text("platform.shelf.notificationsTime", languageCode),
                    style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.Medium),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )

                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .defaultMinSize(minHeight = 34.dp)
                        .clip(CircleShape)
                        .background(colors.canvas)
                        .border(1.dp, colors.stitchLine.copy(alpha = 0.75f), CircleShape)
                        .clickable(onClick = onClickTimePicker)
                        .padding(horizontal = 12.dp, vertical = 6.dp)
                ) {
                    Text(
                        text = timeLabel,
                        style = PeelTypography.fishDigits,
                        color = colors.ink
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 40.dp)
                    .padding(start = 39.dp)
            ) {
                Text(
                    text = L10n.text("platform.shelf.notificationsAdventure", languageCode),
                    style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.Medium),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                PeelSwitch(
                    checked = adventureEnabled,
                    onCheckedChange = onToggleAdventureAlerts
                )
            }
        }

        if (notificationsDenied) {
            Text(
                text = L10n.text("platform.shelf.notificationsDenied", languageCode),
                style = PeelTypography.caption(),
                color = colors.coral,
                modifier = Modifier.padding(start = 39.dp)
            )
        }
    }
}

@Composable
private fun LanguageSelectorRow(
    selectedLanguageCode: String,
    languageCode: String,
    onSelectLanguage: (String) -> Unit
) {
    val colors = Palette.current
    var expanded by remember { mutableStateOf(false) }
    val activeLabel = remember(selectedLanguageCode) {
        L10n.languageOptions.firstOrNull { it.code == selectedLanguageCode }?.nativeLabel ?: "English"
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(11.dp),
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 44.dp)
    ) {
        StickerArtwork(assetKey = "stk_ui_world_map", size = 28.dp)

        Text(
            text = L10n.text("shelf.language", languageCode),
            style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        Box {
            LanguageDropdownTrigger(
                label = activeLabel,
                onClick = { expanded = true }
            )
            LanguageOptionsMenu(
                expanded = expanded,
                selectedLanguageCode = selectedLanguageCode,
                onDismiss = { expanded = false },
                onSelectLanguage = { code ->
                    expanded = false
                    onSelectLanguage(code)
                }
            )
        }
    }
}

@Composable
private fun LanguageDropdownTrigger(
    label: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        modifier = Modifier
            .defaultMinSize(minHeight = 36.dp)
            .clip(CircleShape)
            .background(colors.canvas)
            .border(1.dp, colors.stitchLine.copy(alpha = 0.75f), CircleShape)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp)
    ) {
        Text(
            text = label,
            style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
            color = colors.ink,
            maxLines = 1
        )
        Icon(
            imageVector = Icons.Default.UnfoldMore,
            contentDescription = null,
            tint = colors.inkSecondary,
            modifier = Modifier.size(15.dp)
        )
    }
}

@Composable
private fun LanguageOptionsMenu(
    expanded: Boolean,
    selectedLanguageCode: String,
    onDismiss: () -> Unit,
    onSelectLanguage: (String) -> Unit
) {
    val colors = Palette.current
    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss
    ) {
        L10n.languageOptions.forEach { option ->
            val isSelected = option.code == selectedLanguageCode
            DropdownMenuItem(
                text = {
                    Text(
                        text = option.nativeLabel,
                        fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal,
                        color = colors.ink
                    )
                },
                trailingIcon = if (isSelected) {
                    {
                        Icon(
                            imageVector = Icons.Default.Check,
                            contentDescription = null,
                            tint = colors.lavender,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                } else {
                    null
                },
                onClick = { onSelectLanguage(option.code) }
            )
        }
    }
}

@Composable
private fun PrivacyAndDataSection(
    appState: PeelAppState,
    isPrivacyOptionsRequired: Boolean,
    languageCode: String,
    onOpenPrivacyLock: () -> Unit,
    onOpenPrivacyOptions: () -> Unit,
    onOpenReportAd: () -> Unit,
    onOpenAnalyticsInfo: () -> Unit,
    onToggleAnalyticsAllow: (Boolean) -> Unit,
    onRequestEraseAll: () -> Unit,
    onRequestDeleteAccount: () -> Unit
) {
    val colors = Palette.current

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsSectionHeader(text = L10n.text("settings.section.privacy", languageCode))

        StationeryGroupCard {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(11.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 44.dp)
                    .clickable(onClick = onOpenPrivacyLock)
            ) {
                StickerImageView(asset = UIStickerAsset.NAV_JOURNAL, size = 28.dp)
                Text(
                    text = L10n.text("shelf.privacy", languageCode),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                if (appState.isLockEnabled) {
                    SettingsStatusCapsule(
                        text = L10n.text("privacy.activeBadge", languageCode),
                        fill = colors.sageSoft,
                        textColor = colors.waxSage
                    )
                }
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(18.dp)
                )
            }

            StationeryGroupDivider()

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 44.dp)
            ) {
                StickerArtwork(assetKey = "stk_ui_paperclip_report", size = 28.dp)

                Text(
                    text = L10n.text("shelf.analyticsAllowTitle", languageCode),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )

                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(32.dp)
                        .clip(CircleShape)
                        .clickable(onClick = onOpenAnalyticsInfo)
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Info,
                        contentDescription = L10n.text("shelf.analyticsAllowTitle", languageCode),
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }

                PeelSwitch(
                    checked = !appState.analyticsOptOut,
                    onCheckedChange = onToggleAnalyticsAllow
                )
            }

            if (isPrivacyOptionsRequired) {
                StationeryGroupDivider()

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(11.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 44.dp)
                        .clickable(onClick = onOpenPrivacyOptions)
                ) {
                    StickerArtwork(assetKey = "stk_ui_world_map", size = 28.dp)
                    Text(
                        text = resolveAdPrivacyOptionsTitle(languageCode),
                        style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                        contentDescription = null,
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            if (!appState.isPro && appState.isRemoteConfigured) {
                StationeryGroupDivider()

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(11.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 44.dp)
                        .clickable(onClick = onOpenReportAd)
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Info,
                        contentDescription = null,
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(22.dp).padding(horizontal = 2.dp)
                    )
                    Text(
                        text = L10n.text("settings.reportAd", languageCode),
                        style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                        contentDescription = null,
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            StationeryGroupDivider()

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(11.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 44.dp)
                    .clickable(onClick = onRequestEraseAll)
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier.size(28.dp)
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Delete,
                        contentDescription = null,
                        tint = colors.coral,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Text(
                    text = L10n.deviceAdaptedText("shelf.deleteAll", languageCode),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                    color = colors.coral,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
            }

            StationeryGroupDivider()

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(11.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 44.dp)
                    .clickable(onClick = onRequestDeleteAccount)
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier.size(28.dp)
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Delete,
                        contentDescription = null,
                        tint = colors.coral,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Text(
                    text = L10n.text("shelf.deleteAccount", languageCode),
                    style = PeelTypography.body(sizeSp = 15.5f, weight = FontWeight.SemiBold),
                    color = colors.coral,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

@Composable
private fun SettingsSupportFooter(
    displayCode: String,
    languageCode: String,
    onCopyCode: () -> Unit
) {
    val colors = Palette.current
    val context = LocalContext.current
    val uriHandler = LocalUriHandler.current
    val versionLabel = remember(context) {
        val versionName = runCatching {
            context.packageManager.getPackageInfo(context.packageName, 0)?.versionName
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: DEFAULT_APP_VERSION
        "PeelPage v$versionName"
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 2.dp)
    ) {
        if (displayCode.isNotBlank()) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clip(CircleShape)
                    .clickable(onClick = onCopyCode)
                    .padding(horizontal = 12.dp, vertical = 6.dp)
            ) {
                Text(
                    text = "${L10n.text("shelf.code", languageCode)}: $displayCode",
                    style = PeelTypography.caption(),
                    color = colors.inkSecondary
                )
                Icon(
                    imageVector = Icons.Outlined.ContentCopy,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(13.dp)
                )
            }
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable {
                        runCatching { uriHandler.openUri(TopOnAdConfig.PRIVACY_POLICY_URL) }
                    }
                    .padding(horizontal = 4.dp, vertical = 6.dp)
            ) {
                Text(
                    text = L10n.text("paywallv2.privacyLink", languageCode),
                    style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                    color = colors.inkSecondary
                )
            }

            Text(
                text = "·",
                style = PeelTypography.caption(),
                color = colors.inkTertiary
            )

            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable {
                        runCatching { uriHandler.openUri(TopOnAdConfig.TERMS_OF_SERVICE_URL) }
                    }
                    .padding(horizontal = 4.dp, vertical = 6.dp)
            ) {
                Text(
                    text = L10n.text("paywallv2.termsLink", languageCode),
                    style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                    color = colors.inkSecondary
                )
            }
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable {
                        runCatching { uriHandler.openUri(TopOnAdConfig.ACCOUNT_DELETION_URL) }
                    }
                    .padding(horizontal = 4.dp, vertical = 6.dp)
            ) {
                Text(
                    text = L10n.text("shelf.accountDeletionLink", languageCode),
                    style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                    color = colors.inkSecondary
                )
            }

            Text(
                text = "·",
                style = PeelTypography.caption(),
                color = colors.inkTertiary
            )

            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .defaultMinSize(minHeight = 36.dp)
                    .clickable {
                        runCatching { uriHandler.openUri(TopOnAdConfig.SUPPORT_URL) }
                    }
                    .padding(horizontal = 4.dp, vertical = 6.dp)
            ) {
                Text(
                    text = L10n.text("shelf.supportLink", languageCode),
                    style = PeelTypography.caption().copy(textDecoration = TextDecoration.Underline),
                    color = colors.inkSecondary
                )
            }
        }

        Text(
            text = versionLabel,
            style = PeelTypography.caption(),
            color = colors.inkTertiary
        )
    }
}

private fun resolveAdPrivacyOptionsTitle(languageCode: String): String =
    when (languageCode.take(2).lowercase()) {
        "zh" -> "广告隐私选项"
        "ja" -> "広告プライバシー設定"
        "ko" -> "광고 개인정보 옵션"
        "de" -> "Werbe-Datenschutz"
        "fr" -> "Options de confidentialité"
        "es" -> "Privacidad de anuncios"
        else -> "Ad Privacy Options"
    }

@Composable
private fun SettingsSectionHeader(text: String) {
    Text(
        text = text,
        style = PeelTypography.sectionTitle,
        color = Palette.current.ink,
        modifier = Modifier.padding(start = 4.dp)
    )
}

@Composable
private fun StationeryGroupCard(
    content: @Composable ColumnScope.() -> Unit
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(20.dp)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .shadow(4.dp, shape, ambientColor = colors.shadow.copy(alpha = 0.2f), spotColor = colors.shadow.copy(alpha = 0.2f))
            .clip(shape)
            .background(colors.paperCream)
            .border(BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.75f)), shape)
            .drawWithContent {
                drawContent()
                val inset = 3.5.dp.toPx()
                val innerW = max(1f, size.width - inset * 2f)
                val innerH = max(1f, size.height - inset * 2f)
                drawRoundRect(
                    color = colors.stitchLine.copy(alpha = 0.40f),
                    topLeft = Offset(inset, inset),
                    size = Size(innerW, innerH),
                    cornerRadius = CornerRadius(16.5.dp.toPx(), 16.5.dp.toPx()),
                    style = Stroke(
                        width = 0.85.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))
                    )
                )
            }
    ) {
        PaperGrainOverlay(opacity = 0.04f, seed = 0x43415244L, modifier = Modifier.matchParentSize())
        Column(
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 8.dp),
            content = content
        )
    }
}

@Composable
private fun StationeryGroupDivider() {
    HorizontalDivider(
        thickness = 0.8.dp,
        color = Palette.current.stitchLine.copy(alpha = 0.45f),
        modifier = Modifier.padding(start = 39.dp)
    )
}

@Composable
private fun SettingsStatusCapsule(
    text: String,
    fill: Color,
    textColor: Color
) {
    Text(
        text = text,
        style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.Bold),
        color = textColor,
        maxLines = 1,
        modifier = Modifier
            .clip(CircleShape)
            .background(fill)
            .padding(horizontal = 9.dp, vertical = 3.5.dp)
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ReminderTimePickerDialog(
    initialHour: Int,
    initialMinute: Int,
    languageCode: String,
    onDismiss: () -> Unit,
    onConfirm: (Int, Int) -> Unit
) {
    val colors = Palette.current
    val pickerState = rememberTimePickerState(
        initialHour = initialHour.coerceIn(0, 23),
        initialMinute = initialMinute.coerceIn(0, 59),
        is24Hour = true
    )

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.paperCream,
        title = {
            Text(
                text = L10n.text("platform.shelf.notificationsTime", languageCode),
                style = PeelTypography.cardTitle,
                color = colors.ink
            )
        },
        text = {
            Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxWidth()) {
                TimePicker(state = pickerState)
            }
        },
        confirmButton = {
            TextButton(onClick = { onConfirm(pickerState.hour, pickerState.minute) }) {
                Text(
                    text = L10n.text("common.save", languageCode),
                    color = colors.lavender,
                    fontWeight = FontWeight.Bold
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(
                    text = L10n.text("common.cancel", languageCode),
                    color = colors.inkSecondary
                )
            }
        }
    )
}

@Composable
private fun EraseLocalJournalsDialog(
    languageCode: String,
    onDismiss: () -> Unit,
    onConfirmDelete: () -> Unit
) {
    val colors = Palette.current

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.paperCream,
        title = {
            Text(
                text = L10n.deviceAdaptedText("shelf.deleteAll", languageCode),
                style = PeelTypography.cardTitle,
                color = colors.ink
            )
        },
        text = {
            Text(
                text = L10n.deviceAdaptedText("shelf.deleteAllBody", languageCode),
                style = PeelTypography.body(sizeSp = 14.5f),
                color = colors.inkSecondary
            )
        },
        confirmButton = {
            TextButton(onClick = onConfirmDelete) {
                Text(
                    text = L10n.text("common.delete", languageCode),
                    color = colors.coral,
                    fontWeight = FontWeight.Bold
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(
                    text = L10n.text("common.cancel", languageCode),
                    color = colors.inkSecondary
                )
            }
        }
    )
}

@Composable
private fun DeleteCloudAccountDialog(
    languageCode: String,
    isDeleting: Boolean,
    onDismiss: () -> Unit,
    onConfirmDelete: () -> Unit
) {
    val colors = Palette.current

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.paperCream,
        title = {
            Text(
                text = L10n.text("shelf.deleteAccount", languageCode),
                style = PeelTypography.cardTitle,
                color = colors.ink
            )
        },
        text = {
            Text(
                text = L10n.text("shelf.deleteAccountBody", languageCode),
                style = PeelTypography.body(sizeSp = 14.5f),
                color = colors.inkSecondary
            )
        },
        confirmButton = {
            TextButton(onClick = onConfirmDelete, enabled = !isDeleting) {
                Text(
                    text = L10n.text("common.delete", languageCode),
                    color = colors.coral,
                    fontWeight = FontWeight.Bold
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, enabled = !isDeleting) {
                Text(
                    text = L10n.text("common.cancel", languageCode),
                    color = colors.inkSecondary
                )
            }
        }
    )
}
