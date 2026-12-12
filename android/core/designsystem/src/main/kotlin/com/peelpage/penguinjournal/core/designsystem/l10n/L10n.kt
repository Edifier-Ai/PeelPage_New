package com.peelpage.penguinjournal.core.designsystem.l10n

import android.content.Context
import java.util.Locale

object L10n {
    val supported: List<String> = listOf("en", "ja", "ko", "de", "fr", "es", "zh")

    data class LanguageOption(val code: String, val nativeLabel: String)

    val languageOptions: List<LanguageOption> = listOf(
        LanguageOption("en", "English"),
        LanguageOption("ja", "日本語"),
        LanguageOption("ko", "한국어"),
        LanguageOption("de", "Deutsch"),
        LanguageOption("fr", "Français"),
        LanguageOption("es", "Español"),
        LanguageOption("zh", "中文")
    )

    @Volatile
    private var table: Map<String, Map<String, String>> = emptyMap()

    private val appleObjFormatRegex = Regex("""%(\d+\$)?@""")
    private val appleLongFormatRegex = Regex("""%(\d+\$)?ll?d""")

    /**
     * Android-specific localization overrides for copy keys whose shared TSV values
     * reference Apple / iOS platform branding (iCloud, App Store, Apple ID, Face ID, iPhone).
     * Checked ahead of the loaded TSV table so Android UI always renders Play-compliant copy.
     */
    val androidOverrides: Map<String, Map<String, String>> = mapOf(
        "shelf.icloud" to mapOf(
            "en" to "Private cloud sync",
            "ja" to "プライベートクラウド同期",
            "ko" to "비공개 클라우드 동기화",
            "de" to "Private Cloud-Sync",
            "fr" to "Synchro cloud privée",
            "es" to "Sincronización en la nube",
            "zh" to "私人云同步"
        ),
        "shelf.syncFailed" to mapOf(
            "en" to "Cloud sync unavailable right now",
            "ja" to "クラウド同期を切り替えられませんでした",
            "ko" to "클라우드 동기화 전환에 실패했어요",
            "de" to "Cloud-Sync derzeit nicht verfügbar",
            "fr" to "Synchro cloud indisponible pour le moment",
            "es" to "Sincronización en la nube no disponible",
            "zh" to "云同步暂未切换成功"
        ),
        "shelf.apple" to mapOf(
            "en" to "Cloud account",
            "ja" to "クラウドアカウント",
            "ko" to "클라우드 계정",
            "de" to "Cloud-Konto",
            "fr" to "Compte cloud",
            "es" to "Cuenta en la nube",
            "zh" to "云端账号"
        ),
        "shelf.appleOn" to mapOf(
            "en" to "Account linked",
            "ja" to "アカウント連携済み",
            "ko" to "계정 연결됨",
            "de" to "Konto verknüpft",
            "fr" to "Compte associé",
            "es" to "Cuenta vinculada",
            "zh" to "已绑定账号"
        ),
        "platform.shelf.appleIntelligence" to mapOf(
            "en" to "On-device penguin note",
            "ja" to "オンデバイスAIひとこと",
            "ko" to "온디바이스 AI 펭귄 메모",
            "de" to "Geräteinterne Pinguin-Notiz",
            "fr" to "Note du pingouin sur l'appareil",
            "es" to "Nota del pingüino en el dispositivo",
            "zh" to "端侧 AI 企鹅小记"
        ),
        "paywallv2.perk.sync" to mapOf(
            "en" to "Private Cloud Sync",
            "ja" to "プライベート同期",
            "ko" to "비공개 클라우드 동기화",
            "de" to "Private Cloud-Sync",
            "fr" to "Synchro cloud privée",
            "es" to "Nube privada",
            "zh" to "私人云同步"
        ),
        "paywall.unavailable" to mapOf(
            "en" to "Google Play billing is currently unavailable for this build.",
            "ja" to "現在このビルドでは Google Play の価格を取得できません。",
            "ko" to "현재 이 빌드에서는 Google Play 가격을 불러올 수 없어요.",
            "de" to "Google Play-Preise sind für diesen Build derzeit nicht verfügbar.",
            "fr" to "Les tarifs Google Play ne sont pas encore disponibles pour cette version.",
            "es" to "Los precios de Google Play no están disponibles para esta versión.",
            "zh" to "当前版本暂无法连接 Google Play 获取价格。"
        ),
        "paywall.body" to mapOf(
            "en" to "Cloud sync, discounts & papers",
            "ja" to "クラウド同期・会員割・全用紙",
            "ko" to "클라우드 동기화, 할인 및 모든 편지지",
            "de" to "Cloud-Sync, Rabatte & Papiere",
            "fr" to "Synchro cloud, remises et papiers",
            "es" to "Sincronización, descuentos y papeles",
            "zh" to "云同步、折扣与全套信纸"
        ),
        "paywallv2.loadingToast" to mapOf(
            "en" to "Connecting to Google Play… please try again in a moment.",
            "ja" to "Google Play に接続中です。少し待ってからもう一度お試しください。",
            "ko" to "Google Play에 연결 중이에요. 잠시 후 다시 시도해 주세요.",
            "de" to "Verbindung zu Google Play… bitte gleich erneut versuchen.",
            "fr" to "Connexion à Google Play… réessaie dans un instant.",
            "es" to "Conectando a Google Play… inténtalo en un momento.",
            "zh" to "正在连接 Google Play，请稍后再试。"
        ),
        "platform.paywall.perkSync" to mapOf(
            "en" to "Private encrypted journal sync",
            "ja" to "個人向け暗号化クラウド同期",
            "ko" to "개인 암호화 클라우드 동기화",
            "de" to "Private verschlüsselte Tagebuch-Synchronisierung",
            "fr" to "Synchro chiffrée et privée du journal",
            "es" to "Sincronización privada y cifrada del diario",
            "zh" to "私人加密云端日记同步"
        ),
        "cloud.body" to mapOf(
            "en" to "Private encrypted cloud backup with Pro",
            "ja" to "Proでプライベート暗号化バックアップをオン",
            "ko" to "Pro로 비공개 암호화 클라우드 백업",
            "de" to "Privates verschlüsseltes Cloud-Backup mit Pro",
            "fr" to "Sauvegarde cloud privée et chiffrée avec Pro",
            "es" to "Respaldo privado cifrado en la nube con Pro",
            "zh" to "升级 Pro 开启私人加密云备份"
        ),
        "cloud.local" to mapOf(
            "en" to "On this device",
            "ja" to "この端末のみ",
            "ko" to "이 기기에만",
            "de" to "Nur auf diesem Gerät",
            "fr" to "Sur cet appareil",
            "es" to "En este dispositivo",
            "zh" to "仅保存在本机"
        ),
        "editor.deleteBody" to mapOf(
            "en" to "The page, its photos, and its stickers leave this device.",
            "ja" to "本文と写真とシールが、この端末から消えます。",
            "ko" to "글과 사진과 스티커가 이 기기에서 사라집니다.",
            "de" to "Text, Fotos und Sticker werden von diesem Gerät entfernt.",
            "fr" to "Le texte, les photos et les stickers seront supprimés de cet appareil.",
            "es" to "El texto, las fotos y los stickers se eliminarán de este dispositivo.",
            "zh" to "正文、照片和贴纸将从这台设备上移除。"
        ),
        "shelf.deleteAll" to mapOf(
            "en" to "Erase journal on this device",
            "ja" to "この端末の日記を消す",
            "ko" to "이 기기의 일기 지우기",
            "de" to "Tagebuch auf diesem Gerät löschen",
            "fr" to "Effacer le journal sur cet appareil",
            "es" to "Borrar el diario de este dispositivo",
            "zh" to "清除这台设备上的日记"
        ),
        "shelf.deleteAllBody" to mapOf(
            "en" to "Entries, photos, and the sticker jar on this device are removed. " +
                "Fish and stickers you bought stay with your account.",
            "ja" to "この端末の本文・写真・シール瓶が消えます。購入した小魚とシールはアカウントに残ります。",
            "ko" to "이 기기의 글, 사진, 스티커 병이 사라집니다. 구매한 생선과 스티커는 계정에 남습니다.",
            "de" to "Einträge, Fotos und das Glas auf diesem Gerät werden gelöscht. " +
                "Gekaufte Fische und Sticker bleiben am Konto.",
            "fr" to "Les notes, photos et le bocal de cet appareil sont effacés. " +
                "Les poissons et stickers achetés restent sur le compte.",
            "es" to "Se borran las notas, fotos y el frasco de este dispositivo. " +
                "El pescado y los stickers comprados siguen en la cuenta.",
            "zh" to "这台设备上的日记、照片和贴纸罐会被清空。已购买的小鱼干和贴纸会保留在你的账号中。"
        ),
        "privacy.face" to mapOf(
            "en" to "Unlock with biometrics",
            "ja" to "生体認証で開く",
            "ko" to "생체 인증으로 열기",
            "de" to "Biometrisch entsperren",
            "fr" to "Déverrouiller par biométrie",
            "es" to "Desbloquear con biometría",
            "zh" to "使用生物识别解锁"
        ),
        "privacy.reason" to mapOf(
            "en" to "PeelPage uses biometrics to open your journal.",
            "ja" to "日記を開くために生体認証を使います。",
            "ko" to "일기를 열 때 생체 인증을 사용합니다.",
            "de" to "PeelPage nutzt biometrische Daten, um dein Tagebuch zu öffnen.",
            "fr" to "PeelPage utilise la biométrie pour ouvrir ton journal.",
            "es" to "PeelPage usa la biometría para abrir tu diario.",
            "zh" to "PeelPage 使用生物识别来打开你的日记。"
        ),
        "social.friends.privacySheetBody" to mapOf(
            "en" to "Friends can only view your penguin's outfit and cottage decor. " +
                "Your journal pages, moods, and photos stay strictly on your device " +
                "(and your private encrypted vault if enabled).",
            "ja" to "フレンドに表示されるのはペンギンのコーデと小屋の模様替えだけです。" +
                "日記の本文・気分・写真は端末内（および個人の暗号化保管庫）のみに安全に保たれます。",
            "ko" to "친구에게는 펭귄의 의상과 오두막 인테리어만 공개됩니다. " +
                "일기 본문, 기분, 사진은 오직 내 기기(및 개인 암호화 금고)에만 안전하게 보관됩니다.",
            "de" to "Freunde sehen ausschließlich das Outfit deines Pinguins und deine Hüttendeko. " +
                "Tagebuchseiten, Stimmungen und Fotos bleiben privat auf deinem Gerät.",
            "fr" to "Les amis voient uniquement la tenue de ton pingouin et ta cabane. " +
                "Tes pages de journal, humeurs et photos restent strictement sur ton appareil.",
            "es" to "Tus amigos solo pueden ver el atuendo de tu pingüino y tu cabaña. " +
                "Tus páginas, estados de ánimo y fotos permanecen privados en tu dispositivo.",
            "zh" to "好友仅能看到你的小企鹅穿搭与小屋布置；所有日记正文、标题、心情记录与照片" +
                "均严格保存在你的设备（及个人加密保险库）中，绝不对外公开。"
        ),
        "shelf.icloudOff" to mapOf(
            "en" to "Stored on this device",
            "ja" to "この端末に保存",
            "ko" to "이 기기에만 저장",
            "de" to "Nur auf diesem Gerät",
            "fr" to "Sur cet appareil uniquement",
            "es" to "Guardado en este dispositivo",
            "zh" to "仅保存在本机"
        ),
        "shelf.storeRecoveredBackup" to mapOf(
            "en" to "A damaged local store was safely backed up in local app storage, and a fresh store was opened.",
            "ja" to "破損したローカルデータを安全にバックアップし、新しい保存領域を開きました。",
            "ko" to "손상된 로컬 저장소를 안전하게 백업하고 새 저장소를 열었어요.",
            "de" to "Ein beschädigter lokaler Speicher wurde sicher im App-Speicher gesichert und neu angelegt.",
            "fr" to "Une base locale endommagée a été sauvegardée en toute sécurité dans le stockage de l'application.",
            "es" to "Se respaldó de forma segura una base local dañada y se abrió una nueva.",
            "zh" to "检测到本地数据库异常，已安全保留原备份并开启新账本。"
        ),
        "android.account.linkUnavailable" to mapOf(
            "en" to "Google account linking is coming soon. Save your Support Code below to protect your purchases.",
            "ja" to "Google アカウント連携は近日対応予定です。購入履歴の保護のため、下のサポートコードを控えてください。",
            "ko" to "Google 계정 연동은 곧 지원될 예정이에요. 구매 내역 보호를 위해 아래 지원 코드를 보관해 주세요.",
            "de" to "Die Google-Kontoverknüpfung folgt in Kürze. " +
                "Bewahre deinen Support-Code unten zur Sicherung deiner Käufe auf.",
            "fr" to "L'association d'un compte Google arrive bientôt. " +
                "Conserve ton code d'assistance ci-dessous pour protéger tes achats.",
            "es" to "La vinculación con cuenta de Google llegará pronto. " +
                "Guarda tu código de soporte abajo para proteger tus compras.",
            "zh" to "Google 账号绑定功能即将上线。请先妥善保存下方的支持码以保护已购权益。"
        ),
        "android.paywall.purchasePending" to mapOf(
            "en" to "Your Google Play purchase is pending confirmation. Pro unlocks automatically once completed.",
            "ja" to "Google Play の購入手続きを確認中です。完了すると Pro が自動的に有効になります。",
            "ko" to "Google Play 결제가 확인 대기 중입니다. 완료되면 Pro가 자동으로 활성화됩니다.",
            "de" to "Dein Google Play-Kauf wird noch bestätigt. " +
                "Pro wird automatisch freigeschaltet, sobald er abgeschlossen ist.",
            "fr" to "Ton achat Google Play est en attente de confirmation. " +
                "Pro sera activé automatiquement une fois validé.",
            "es" to "Tu compra en Google Play está pendiente de confirmación. " +
                "Pro se activará automáticamente al completarse.",
            "zh" to "你的 Google Play 购买正在等待确认，完成后将自动解锁 Pro。"
        )
    )

    val androidOverrideKeys: Set<String>
        get() = androidOverrides.keys

    fun ensureLoaded(context: Context) {
        if (table.isNotEmpty()) return
        synchronized(this) {
            if (table.isNotEmpty()) return
            table = loadFromAssets(context.applicationContext)
        }
    }

    /**
     * Pure-JVM helper for loading TSV payloads directly (used by unit tests to verify
     * combined TSV + Android override resolution without an Android Context).
     */
    fun loadFromTsvContents(rawTsvFiles: List<String>) {
        synchronized(this) {
            val parsed = LinkedHashMap<String, Map<String, String>>(1024)
            for (raw in rawTsvFiles) {
                parseTsv(raw, parsed)
            }
            table = parsed
        }
    }

    fun systemLanguage(locale: Locale = Locale.getDefault()): String {
        val code = locale.language.lowercase()
        if (code.startsWith("zh")) return "zh"
        return if (supported.contains(code)) code else "en"
    }

    fun localeFor(language: String): Locale = when (language.lowercase()) {
        "zh" -> Locale.SIMPLIFIED_CHINESE
        "ja" -> Locale.JAPANESE
        "ko" -> Locale.KOREAN
        "de" -> Locale.GERMAN
        "fr" -> Locale.FRENCH
        "es" -> Locale.forLanguageTag("es")
        else -> Locale.ENGLISH
    }

    fun text(key: String, language: String): String {
        androidOverrides[key]?.let { overrideRow ->
            return overrideRow[language] ?: overrideRow["en"] ?: key
        }
        val row = table[key] ?: return key
        return row[language] ?: row["en"] ?: key
    }

    fun format(key: String, language: String, vararg args: Any): String {
        val raw = text(key, language)
        if (args.isEmpty()) return raw
        val normalized = raw
            .replace(appleObjFormatRegex) { match -> "%${match.groupValues[1]}s" }
            .replace(appleLongFormatRegex) { match -> "%${match.groupValues[1]}d" }
        return runCatching {
            String.format(localeFor(language), normalized, *args)
        }.getOrDefault(raw)
    }

    fun deviceAdaptedText(key: String, language: String, deviceName: String = "this device"): String {
        val resolved = text(key, language)
        if (androidOverrides.containsKey(key)) return resolved
        return resolved
            .replace("iPhone", deviceName)
            .replace("iPad", deviceName)
    }

    private fun loadFromAssets(context: Context): Map<String, Map<String, String>> {
        val parsed = LinkedHashMap<String, Map<String, String>>(1024)
        val assets = context.assets
        val files = runCatching { assets.list("copy")?.toList().orEmpty() }.getOrDefault(emptyList())

        val baseFile = when {
            files.contains("copy.tsv") -> "copy/copy.tsv"
            files.contains("copy.txt") -> "copy/copy.txt"
            else -> null
        }
        if (baseFile != null) {
            runCatching {
                assets.open(baseFile).bufferedReader(Charsets.UTF_8).use { it.readText() }
            }.getOrNull()?.let { parseTsv(it, parsed) }
        }

        val areaFiles = files
            .filter { it.startsWith("copy_") && (it.endsWith(".tsv") || it.endsWith(".txt")) }
            .sorted()

        for (fileName in areaFiles) {
            runCatching {
                assets.open("copy/$fileName").bufferedReader(Charsets.UTF_8).use { it.readText() }
            }.getOrNull()?.let { parseTsv(it, parsed) }
        }

        return parsed
    }

    private fun parseTsv(raw: String, target: MutableMap<String, Map<String, String>>) {
        val lines = raw.replace("\r\n", "\n").split("\n")
        val header = lines.firstOrNull()?.takeIf { it.isNotBlank() } ?: return
        val columns = header.split("\t")
        if (columns.size < 2) return

        for (i in 1 until lines.size) {
            val line = lines[i]
            if (line.isEmpty()) continue
            val cells = line.split("\t")
            if (cells.size != columns.size) continue
            val row = HashMap<String, String>(columns.size - 1)
            for (col in 1 until columns.size) {
                row[columns[col]] = cells[col]
            }
            target[cells[0]] = row
        }
    }
}
