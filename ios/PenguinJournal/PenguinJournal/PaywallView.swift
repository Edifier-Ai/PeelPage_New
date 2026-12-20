import PenguinCore
import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private enum LegalTopic: String, Identifiable {
        case privacy
        case terms

        var id: String { rawValue }
    }

    @State private var products: [Product] = []
    @State private var selectedOfferID: String = Billing.annualID
    @State private var busyID: String?
    @State private var isRestoring = false
    @State private var penguinBounceToken = 0
    @State private var activeLegalTopic: LegalTopic?

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var allowMotion: Bool { PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode) }

    private struct PerkGridItem: Identifiable {
        let id: String
        let assetName: String
        let labelKey: String
        let tint: Color
    }

    private var perkItems: [PerkGridItem] {
        [
            PerkGridItem(id: "sync", assetName: "stk_ui_cloud_sync", labelKey: "paywallv2.perk.sync", tint: Palette.glacierSoft),
            PerkGridItem(id: "shop", assetName: UIStickerAsset.badgeFishCoin.rawValue, labelKey: "paywallv2.perk.shop", tint: Palette.butterSoft),
            PerkGridItem(id: "cottage", assetName: UIStickerAsset.navPenguinRoom.rawValue, labelKey: "paywallv2.perk.cottage", tint: Palette.sageSoft),
            PerkGridItem(id: "adventures", assetName: "stk_ui_world_map", labelKey: "paywallv2.perk.adventures", tint: Palette.butterSoft),
            PerkGridItem(id: "freeze", assetName: "stk_item_streak_freeze", labelKey: "paywallv2.perk.freeze", tint: Palette.glacierSoft),
            PerkGridItem(id: "stickers", assetName: "stk_mood_star", labelKey: "paywallv2.perk.stickers", tint: Palette.lavenderSoft)
        ]
    }

    private var annualOffer: Billing.Offer {
        Billing.offers.first { $0.id == Billing.annualID }
            ?? Billing.Offer(id: Billing.annualID, fallbackPrice: "$29.99", titleKey: "paywall.annual", highlighted: true)
    }

    private var monthlyOffer: Billing.Offer {
        Billing.offers.first { $0.id == Billing.monthlyID }
            ?? Billing.Offer(id: Billing.monthlyID, fallbackPrice: "$4.99", titleKey: "paywall.monthly", highlighted: false)
    }

    private var weeklyOffer: Billing.Offer {
        Billing.offers.first { $0.id == Billing.weeklyID }
            ?? Billing.Offer(id: Billing.weeklyID, fallbackPrice: "$1.99", titleKey: "paywall.weekly", highlighted: false)
    }

    private var lifetimeOffer: Billing.Offer {
        Billing.offers.first { $0.id == Billing.lifetimeID }
            ?? Billing.Offer(id: Billing.lifetimeID, fallbackPrice: "$79.99", titleKey: "paywall.lifetime", highlighted: false)
    }

    private var selectedOffer: Billing.Offer {
        Billing.offers.first { $0.id == selectedOfferID } ?? annualOffer
    }

    private var normalizedHeadline: String {
        let name = app.penguin.displayName
        var raw = app.format("paywallv2.headline", name)
        if app.languageCode.lowercased().hasPrefix("zh") {
            raw = raw
                .replacingOccurrences(of: "让 \(name) 的", with: "让\(name)的")
                .replacingOccurrences(of: "让  \(name)  的", with: "让\(name)的")
        }
        return raw
    }

    var body: some View {
        let _ = app.commerce.snapshot

        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.06, seed: 0x5052_4F36))
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12) {
                    topBar
                    heroAuroraArch
                    headlineBlock
                    perkStickerGrid
                    pricingTicketsSection
                    primaryCTASection
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 34)
            }
            .safeAreaPadding(.bottom, 20)
        }
        .sheet(item: $activeLegalTopic) { topic in
            PaywallLegalSheet(
                title: legalTitle(for: topic),
                bodyText: legalBody(for: topic),
                includeStandardEULALink: topic == .terms,
                eulaLinkTitle: eulaExternalLinkTitle
            )
        }
        .task {
            AnalyticsService.shared.track("paywall_view", properties: ["is_pro": app.commerce.isPro ? "true" : "false"])
            await loadProducts()
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationBackground(Palette.canvas)
    }

    // MARK: - Top Bar (Restore + Soft Cream Close Pill)

    private var topBar: some View {
        HStack {
            Button {
                guard !isRestoring else { return }
                isRestoring = true
                PeelHaptics.soft(quietMode: quietMode)
                Task {
                    await Billing.restore(app: app)
                    isRestoring = false
                }
            } label: {
                Text(app.text("paywallv2.restoreShort"))
                    .font(PeelTypography.body(size: 15, weight: .medium))
                    .underline()
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                PeelHaptics.soft(quietMode: quietMode)
                dismiss()
            } label: {
                HStack(spacing: 5) {
                    Text(app.text("common.close"))
                        .font(PeelTypography.body(size: 14, weight: .semibold))
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 13)
                .frame(minHeight: 34)
                .background(Palette.canvas, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.8), lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("common.close"))
        }
    }

    // MARK: - Storybook Crowned Penguin in Arched Aurora Window + Wax Seal

    private var heroAuroraArch: some View {
        let archWidth: CGFloat = 228
        let archHeight: CGFloat = 198
        let archShape = ArchedCottagePortalShape(bottomCornerRadius: 16)

        return ZStack(alignment: .topTrailing) {
            ZStack(alignment: .bottom) {
                // Framed arched cottage window portal with animated aurora sky
                ZStack {
                    // Layer 1: Twilight Aurora Sky + Twinkling Stars
                    AuroraNightSkyView(animated: allowMotion)

                    // Layer 2: Subtle warm cottage wall vignette around window
                    if let wallImg = UIImage(named: "scene_wall_wood") {
                        Image(uiImage: wallImg)
                            .resizable()
                            .scaledToFill()
                            .opacity(colorScheme == .dark ? 0.08 : 0.18)
                            .mask(
                                RadialGradient(
                                    colors: [Color.clear, Color.clear, Color.black],
                                    center: .center,
                                    startRadius: 56,
                                    endRadius: 145
                                )
                            )
                    }

                    // Layer 3: Arched wooden cottage window frame
                    if let winImg = UIImage(named: "scene_window_arch") {
                        Image(uiImage: winImg)
                            .resizable()
                            .scaledToFit()
                            .colorMultiply(colorScheme == .dark ? Color(red: 0.78, green: 0.72, blue: 0.70) : .white)
                            .frame(width: archWidth * 0.90, height: archHeight * 0.88)
                            .offset(y: -4)
                    }

                    // Layer 4: Warm oak floor sill strip at base
                    VStack(spacing: 0) {
                        Spacer()
                        if let floorImg = UIImage(named: "scene_floor_oak") {
                            Image(uiImage: floorImg)
                                .resizable()
                                .scaledToFill()
                                .colorMultiply(colorScheme == .dark ? Color(red: 0.76, green: 0.70, blue: 0.68) : .white)
                                .frame(width: archWidth, height: 32)
                                .clipped()
                        } else {
                            Rectangle()
                                .fill(Palette.woodWarm)
                                .frame(height: 30)
                        }
                    }
                }
                .frame(width: archWidth, height: archHeight)
                .clipShape(archShape)
                .overlay(
                    archShape
                        .stroke(Palette.woodDark.opacity(0.65), lineWidth: 2.2)
                )
                .overlay(
                    archShape
                        .inset(by: 3)
                        .stroke(Palette.woodWarm.opacity(0.75), lineWidth: 2.5)
                )
                .shadow(color: Palette.shadow.opacity(0.18), radius: 12, x: 0, y: 6)

                // Live skeletal royal penguin standing proudly in front of the aurora window!
                Button {
                    penguinBounceToken += 1
                    PeelHaptics.soft(quietMode: quietMode)
                } label: {
                    PenguinRigView(
                        state: .royalPose,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: 148,
                        isInteractive: false,
                        showGroundShadow: false,
                        impulseToken: penguinBounceToken,
                        propOverride: .royal
                    )
                }
                .buttonStyle(.plain)
                .offset(y: 12)
                .accessibilityLabel(app.penguin.displayName)
            }
            .padding(.bottom, 10)
            .padding(.trailing, 22)

            // Upper-right sage wax seal stamp ("Zero ads, ever")
            WaxSealBadge(
                title: waxSealLabel,
                tint: StitchedPillRole.sage.fillColor(for: colorScheme),
                size: 88,
                rotationDegrees: 7
            )
            .offset(x: 10, y: 14)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Handwritten Headline

    private var headlineBlock: some View {
        VStack(spacing: 6) {
            Text(normalizedHeadline)
                .font(PeelTypography.pageTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if app.commerce.isPro {
                HStack(spacing: 6) {
                    StickerImageView(asset: .badgeProCrown, size: CGSize(width: 18, height: 18))
                    Text(app.text("paywall.current"))
                        .font(PeelTypography.body(size: 13.5, weight: .bold))
                        .foregroundStyle(Palette.waxSage)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Palette.sageSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.waxSage.opacity(0.55), lineWidth: 1))
            }
        }
    }

    // MARK: - 2×3 Illustrated Sticker Perk Grid

    private var perkStickerGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ],
            spacing: 14
        ) {
            ForEach(perkItems) { perk in
                VStack(spacing: 6) {
                    StickerArtwork(name: perk.assetName, label: "", tint: perk.tint)
                        .frame(width: 48, height: 48)
                        .shadow(color: Palette.shadow.opacity(0.14), radius: 4, x: 0, y: 2)

                    Text(app.text(perk.labelKey))
                        .font(PeelTypography.body(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Scalloped Cotton-Paper Ticket Pricing Cards (4 Tiers: Yearly + Weekly / Monthly / Lifetime)

    private var pricingTicketsSection: some View {
        VStack(spacing: 10) {
            yearlyTicketCard

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                compactTicketCard(offer: weeklyOffer)
                compactTicketCard(offer: monthlyOffer)
                compactTicketCard(offer: lifetimeOffer)
            }
        }
        .disabled(app.commerce.isPro)
        .opacity(app.commerce.isPro ? 0.88 : 1.0)
    }

    private var yearlyTicketCard: some View {
        let isSelected = selectedOfferID == annualOffer.id
        let price = displayPrice(for: annualOffer)
        let shape = CottonTicketShape(cornerRadius: 14, notchRadius: 8)

        return Button {
            selectOffer(annualOffer.id)
        } label: {
            ZStack(alignment: .topTrailing) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.text(annualOffer.titleKey))
                            .font(PeelTypography.handwritten(size: 23, relativeTo: .title2, uiStyle: .title2))
                            .foregroundStyle(Palette.ink)
                        Text(app.text("paywallv2.trialSubtitle"))
                            .font(PeelTypography.body(size: 13.5, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    Text(price)
                        .font(PeelTypography.fishDigits(size: 24, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
                .background {
                    ZStack {
                        shape.fill(isSelected ? Palette.butterSoft : Palette.paperCream)
                        PaperGrainOverlay(opacity: 0.045, seed: 0x5952_544B)
                            .clipShape(shape)
                        shape
                            .stroke(
                                isSelected ? Palette.lavender : Palette.stitchLine.opacity(0.85),
                                lineWidth: isSelected ? 2.4 : 1.3
                            )
                        shape
                            .inset(by: 4.5)
                            .stroke(
                                isSelected ? Palette.lavender.opacity(0.45) : Palette.stitchLine.opacity(0.42),
                                style: StrokeStyle(lineWidth: 0.9, dash: [4, 3])
                            )
                    }
                    .shadow(
                        color: Palette.shadow.opacity(isSelected ? 0.18 : 0.09),
                        radius: isSelected ? 9 : 4,
                        x: 0,
                        y: isSelected ? 4 : 2
                    )
                }

                // Lavender "Best value" notched ribbon badge
                Text(app.text("paywallv2.bestValue"))
                    .font(PeelTypography.body(size: 11.5, weight: .bold))
                    .foregroundStyle(Palette.stickerWhite)
                    .padding(.leading, 14)
                    .padding(.trailing, 12)
                    .padding(.vertical, 4)
                    .background(BestValueRibbonShape().fill(Palette.lavender))
                    .shadow(color: Palette.shadow.opacity(0.16), radius: 3, x: 0, y: 1.5)
                    .offset(x: 3, y: -9)
            }
            .padding(.top, 6)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel("\(app.text(annualOffer.titleKey)) \(price) \(app.text("paywallv2.trialSubtitle"))")
    }

    private func compactTicketCard(offer: Billing.Offer) -> some View {
        let isSelected = selectedOfferID == offer.id
        let price = displayPrice(for: offer)
        let shape = CottonTicketShape(cornerRadius: 12, notchRadius: 5.5)

        return Button {
            selectOffer(offer.id)
        } label: {
            VStack(alignment: .center, spacing: 5) {
                Text(app.text(offer.titleKey))
                    .font(PeelTypography.handwritten(size: 16.5, relativeTo: .headline, uiStyle: .headline))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.84)

                Text(price)
                    .font(PeelTypography.fishDigits(size: 16, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .center)
            .background {
                ZStack {
                    shape.fill(isSelected ? Palette.butterSoft : Palette.paperCream)
                    PaperGrainOverlay(opacity: 0.04, seed: UInt64(abs(offer.id.hashValue)))
                        .clipShape(shape)
                    shape
                        .stroke(
                            isSelected ? Palette.lavender : Palette.stitchLine.opacity(0.85),
                            lineWidth: isSelected ? 2.2 : 1.2
                        )
                    shape
                        .inset(by: 3.5)
                        .stroke(
                            isSelected ? Palette.lavender.opacity(0.45) : Palette.stitchLine.opacity(0.4),
                            style: StrokeStyle(lineWidth: 0.8, dash: [3.5, 3])
                        )
                }
                .shadow(
                    color: Palette.shadow.opacity(isSelected ? 0.16 : 0.08),
                    radius: isSelected ? 7 : 3.5,
                    x: 0,
                    y: isSelected ? 3.5 : 1.5
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel("\(app.text(offer.titleKey)) \(price)")
    }

    // MARK: - Dusty-Lavender Stitched Primary CTA & Compliance Legal Footer

    private var primaryCTASection: some View {
        let isAlreadyPro = app.commerce.isPro
        return VStack(spacing: 8) {
            StitchedPillButton(role: isAlreadyPro ? .sage : .primary, fullWidth: true) {
                guard !isAlreadyPro else { return }
                purchaseSelectedOffer()
            } label: {
                HStack(spacing: 8) {
                    if busyID != nil {
                        ProgressView()
                            .tint(Palette.stickerWhite)
                    } else if isAlreadyPro {
                        StickerImageView(asset: .badgeProCrown, size: CGSize(width: 20, height: 20))
                    }
                    Text(isAlreadyPro ? app.text("paywall.current") : primaryCTATitle)
                        .font(PeelTypography.body(size: 17, weight: .bold))
                }
                .frame(minHeight: 48)
            }
            .disabled(isAlreadyPro || busyID != nil)
            .opacity(isAlreadyPro ? 0.85 : 1.0)

            Text(footerNoteText)
                .font(PeelTypography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    activeLegalTopic = .privacy
                } label: {
                    Text(privacyLinkTitle)
                        .font(PeelTypography.caption)
                        .underline()
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("·")
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)

                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    activeLegalTopic = .terms
                } label: {
                    Text(termsLinkTitle)
                        .font(PeelTypography.caption)
                        .underline()
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 4)
        }
        .padding(.top, 2)
    }

    private var langPrefix: String {
        String(app.languageCode.prefix(2)).lowercased()
    }

    private func textWithFallback(_ key: String, fallback: [String: String]) -> String {
        let resolved = app.text(key)
        if resolved != key && !resolved.isEmpty {
            return resolved
        }
        return fallback[langPrefix] ?? fallback["en"] ?? key
    }

    private var privacyLinkTitle: String {
        textWithFallback("paywallv2.privacyLink", fallback: [
            "en": "Privacy Policy",
            "ja": "プライバシーポリシー",
            "ko": "개인정보 처리방침",
            "de": "Datenschutz",
            "fr": "Confidentialité",
            "es": "Privacidad",
            "zh": "隐私政策"
        ])
    }

    private var termsLinkTitle: String {
        textWithFallback("paywallv2.termsLink", fallback: [
            "en": "Terms of Use (EULA)",
            "ja": "利用規約（EULA）",
            "ko": "이용약관 (EULA)",
            "de": "Nutzungsbedingungen (EULA)",
            "fr": "Conditions (EULA)",
            "es": "Términos (EULA)",
            "zh": "服务条款（EULA）"
        ])
    }

    private var eulaExternalLinkTitle: String {
        switch langPrefix {
        case "zh": return "查看 Apple 标准最终用户许可协议（EULA）"
        case "ja": return "Apple標準利用規約（EULA）を開く"
        case "ko": return "Apple 표준 최종 사용자 사용권 계약(EULA) 보기"
        case "de": return "Apple Standard-EULA öffnen"
        case "fr": return "Ouvrir le CLUF standard d’Apple (EULA)"
        case "es": return "Abrir el EULA estándar de Apple"
        default: return "Open Apple Standard EULA"
        }
    }

    private func legalTitle(for topic: LegalTopic) -> String {
        switch topic {
        case .privacy: return privacyLinkTitle
        case .terms: return termsLinkTitle
        }
    }

    private func legalBody(for topic: LegalTopic) -> String {
        switch topic {
        case .privacy:
            switch langPrefix {
            case "zh":
                return "PeelPage 采用本地优先隐私设计：\n\n1. 手账与照片隐私：所有手账标题、正文、心情打卡与照片默认仅存储于你的本机设备；开启 Pro 云同步后，仅加密同步至你个人的私有 iCloud 容器（CloudKit Private Database），开发者与第三方均无法访问。\n2. 账号与权益校验：匿名账号标识、小鱼干账本与 StoreKit 2 订阅状态仅用于同步已购贴纸、道具与会员权益，绝不包含任何个人手账内容。\n3. 体验统计：你可随时在“设置 > 隐私与数据”中关闭匿名体验统计或清除本机全部手账数据。"
            case "ja":
                return "PeelPageはローカルファーストのプライバシー設計を採用しています。\n\n1. 日記と写真の保護：日記本文・タイトル・気分記録・写真は端末内にのみ保存され、ProのiCloud同期を有効にした場合もご自身のプライベートiCloudコンテナにのみ暗号化保存されます。\n2. 購入と会員状態：小魚残高やStoreKit 2の購読確認には日記データは一切含まれません。\n3. データ管理：「設定 > プライバシーとデータ」からいつでも匿名統計の停止や端末データの消去が可能です。"
            case "ko":
                return "PeelPage는 로컬 우선 개인정보 보호 설계를 따릅니다.\n\n1. 일기 및 사진 보호: 모든 일기 본문, 제목, 기분 기록 및 사진은 기기 내에 저장되며, Pro iCloud 동기화 활성화 시에도 개인 비공개 iCloud 컨테이너에만 암호화되어 보관됩니다.\n2. 계정 및 구독 확인: 물고기 잔액과 StoreKit 2 구독 상태 확인에는 개인 일기 내용이 전혀 포함되지 않습니다.\n3. 데이터 관리: ‘설정 > 개인정보 및 데이터’에서 언제든 익명 통계를 끄거나 기기 데이터를 삭제할 수 있습니다."
            case "de":
                return "PeelPage schützt deine Privatsphäre lokal zuerst:\n\n1. Tagebuch & Fotos: Alle Seiten, Titel, Stimmungen und Fotos bleiben auf deinem Gerät (bzw. bei aktivierter Pro-Synchronisierung ausschließlich in deinem privaten iCloud-Container).\n2. Konto & Abo-Prüfung: Fisch-Guthaben und StoreKit-2-Status übertragen niemals Tagebuchinhalte.\n3. Kontrolle: Unter „Einstellungen > Datenschutz & Daten“ kannst du anonyme Statistiken jederzeit deaktivieren oder lokale Daten löschen."
            case "fr":
                return "PeelPage protège votre vie privée dès la conception :\n\n1. Journal et photos : Vos pages, titres, humeurs et photos restent sur votre appareil (et uniquement dans votre conteneur iCloud privé lorsque la synchronisation Pro est activée).\n2. Compte et abonnement : Le solde de poissons et la vérification StoreKit 2 n’incluent jamais le contenu de votre journal.\n3. Contrôle : Vous pouvez désactiver les statistiques anonymes ou effacer les données locales à tout moment dans « Réglages > Confidentialité et données »."
            case "es":
                return "PeelPage protege tu privacidad con un diseño local primero:\n\n1. Diario y fotos: Tus páginas, títulos, estados de ánimo y fotos permanecen en tu dispositivo (y únicamente en tu contenedor privado de iCloud si activas la sincronización Pro).\n2. Cuenta y suscripción: El saldo de peces y la verificación de StoreKit 2 nunca incluyen el contenido de tu diario.\n3. Control: Puedes desactivar las estadísticas anónimas o borrar los datos locales en cualquier momento desde «Ajustes > Privacidad y datos»."
            default:
                return "PeelPage is built local-first for your privacy:\n\n1. Journal & Photo Privacy: Your journal pages, titles, mood check-ins, and photos stay on your device—and strictly inside your private iCloud container (CloudKit Private Database) if you enable Pro iCloud Sync. Neither PeelPage nor third parties can read your journal.\n2. Account & Entitlements: Anonymous account IDs, fish balances, and StoreKit 2 membership checks are used solely to sync purchased stickers, items, and Pro perks, never journal content.\n3. Data Control: You can opt out of anonymous usage stats or erase local journal data anytime in Settings > Privacy & Data."
            }
        case .terms:
            switch langPrefix {
            case "zh":
                return "自动续订订阅与服务条款说明：\n\n1. 扣款与续订：确认购买（或 7 天免费试用期结束）后，费用将从你的 Apple ID 账户扣除。除非在当前计费周期（或试用期）结束至少 24 小时前关闭自动续订，订阅将按所选方案（周度 / 月度 / 年度）价格自动续期；账户将在当前周期结束前 24 小时内扣取续订费用。\n2. 管理与取消：购买后可随时前往系统“设置 > Apple 账户 > 订阅”管理或取消自动续订；若在免费试用期内购买正式订阅，未使用的免费试用时长将自动失效。\n3. 永久买断：永久 Pro 为一次性非消耗型内购，不自动续订。\n4. 许可协议：PeelPage 适用 Apple 标准最终用户许可协议（Standard EULA）。"
            case "ja":
                return "自動更新サブスクリプションと利用規約：\n\n1. 課金と自動更新：購入確定時（または7日間無料トライアル終了時）にApple IDアカウントへ課金されます。現在の期間終了の24時間前までに自動更新をオフにしない限り、選択したプラン（週額・月額・年額）の料金で自動更新されます。\n2. 管理と解約：購入後はiOSの「設定 > Appleアカウント > サブスクリプション」からいつでも管理・解約できます。\n3. 買い切りプラン：永久Proは1回限りの購入で自動更新されません。\n4. ライセンス：Apple標準エンドユーザ使用許諾契約（Standard EULA）が適用されます。"
            case "ko":
                return "자동 갱신 구독 및 이용약관 안내:\n\n1. 결제 및 자동 갱신: 구매 확정 시(또는 7일 무료 체험 종료 시) Apple ID 계정으로 요금이 청구됩니다. 현재 구독 기간이 끝나기 최소 24시간 전에 자동 갱신을 끄지 않으면 선택한 플랜(주간/월간/연간) 요금으로 자동 갱신됩니다.\n2. 관리 및 해지: 구매 후 기기의 ‘설정 > Apple 계정 > 구독’에서 언제든지 구독을 관리하거나 해지할 수 있습니다.\n3. 평생 이용권: 평생 Pro는 일회성 결제로 자동 갱신되지 않습니다.\n4. 라이선스: Apple 표준 최종 사용자 사용권 계약(Standard EULA)이 적용됩니다."
            case "de":
                return "Abonnementbedingungen & Standard-EULA:\n\n1. Abrechnung & Verlängerung: Die Zahlung wird bei Kaufbestätigung (bzw. nach Ende des 7-tägigen Gratiszeitraums) über dein Apple-ID-Konto abgerechnet. Abonnements verlängern sich automatisch zum Preis des gewählten Tarifs (wöchentlich, monatlich oder jährlich), sofern die automatische Verlängerung nicht mindestens 24 Stunden vor Ablauf des aktuellen Zeitraums deaktiviert wird.\n2. Verwaltung & Kündigung: Du kannst dein Abonnement jederzeit unter „Einstellungen > Apple-Account > Abonnements“ verwalten oder kündigen.\n3. Einmalkauf: Lifetime Pro ist ein einmaliger Kauf ohne automatische Verlängerung.\n4. Lizenz: Es gilt die Apple Standard-EULA."
            case "fr":
                return "Conditions d’abonnement et CLUF (EULA) :\n\n1. Facturation et renouvellement : Le paiement est débité de votre compte Apple ID à la confirmation de l’achat (ou à la fin de l’essai gratuit de 7 jours). L’abonnement se renouvelle automatiquement au tarif choisi (hebdomadaire, mensuel ou annuel), sauf désactivation au moins 24 heures avant la fin de la période en cours.\n2. Gestion et résiliation : Gérez ou annulez votre abonnement à tout moment dans « Réglages > Compte Apple > Abonnements ».\n3. Achat unique : Pro à vie est un achat unique sans renouvellement automatique.\n4. Licence : Soumis au CLUF standard d’Apple (Standard EULA)."
            case "es":
                return "Términos de suscripción y EULA:\n\n1. Facturación y renovación: El pago se cargará a tu cuenta de Apple ID al confirmar la compra (o al finalizar la prueba gratuita de 7 días). La suscripción se renueva automáticamente al precio del plan elegido (semanal, mensual o anual) a menos que se desactive al menos 24 horas antes del final del periodo actual.\n2. Gestión y cancelación: Puedes gestionar o cancelar tu suscripción en cualquier momento en «Ajustes > Cuenta de Apple > Suscripciones».\n3. Pago único: Pro de por vida es una compra única sin renovación automática.\n4. Licencia: Sujeto al EULA estándar de Apple."
            default:
                return "Auto-Renewable Subscription Terms & EULA:\n\n1. Billing & Auto-Renewal: Payment is charged to your Apple ID account at confirmation of purchase (or after the 7-day free trial ends). Subscriptions automatically renew at the selected plan price (Weekly, Monthly, or Yearly) unless auto-renew is turned off at least 24 hours before the end of the current billing period. Your account will be charged for renewal within 24 hours prior to the end of the current period.\n2. Manage & Cancel: You can manage or cancel auto-renewal anytime in Settings > Apple Account > Subscriptions after purchase. Any unused portion of a free trial period is forfeited when purchasing a subscription.\n3. Lifetime Plan: Lifetime Pro is a one-time non-consumable purchase and does not auto-renew.\n4. License: PeelPage is governed by Apple's Standard End User License Agreement (EULA)."
            }
        }
    }

    private var footerNoteText: String {
        let price = displayPrice(for: selectedOffer)
        switch selectedOfferID {
        case Billing.lifetimeID:
            return app.text("platform.paywall.zeroAds")
        case Billing.weeklyID:
            let fmt = textWithFallback("paywallv2.autoRenewWeekly", fallback: [
                "en": "Auto-renews at %@/week. Cancel anytime in Settings.",
                "ja": "%@/週で自動更新。設定からいつでも解約可能。",
                "ko": "%@/주 자동 갱신. 설정에서 언제든 해지 가능.",
                "de": "Automatische Verlängerung für %@/Woche. Jederzeit kündbar.",
                "fr": "Renouvellement auto à %@/semaine. Annulable dans Réglages.",
                "es": "Renovación automática por %@/semana. Cancela cuando quieras.",
                "zh": "按 %@/周自动续订，随时可在系统设置中取消。"
            ])
            return String(format: fmt, locale: Locale(identifier: app.languageCode), price)
        case Billing.monthlyID:
            let fmt = textWithFallback("paywallv2.autoRenewMonthly", fallback: [
                "en": "Auto-renews at %@/month. Cancel anytime in Settings.",
                "ja": "%@/月で自動更新。設定からいつでも解約可能。",
                "ko": "%@/월 자동 갱신. 설정에서 언제든 해지 가능.",
                "de": "Automatische Verlängerung für %@/Monat. Jederzeit kündbar.",
                "fr": "Renouvellement auto à %@/mois. Annulable dans Réglages.",
                "es": "Renovación automática por %@/mes. Cancela cuando quieras.",
                "zh": "按 %@/月自动续订，随时可在系统设置中取消。"
            ])
            return String(format: fmt, locale: Locale(identifier: app.languageCode), price)
        default:
            let fmt = textWithFallback("paywallv2.autoRenewTrial", fallback: [
                "en": "7-day free trial, then %@/year. Auto-renews; cancel anytime.",
                "ja": "7日間無料体験後、%@/年で自動更新。いつでも解約可能。",
                "ko": "7일 무료 체험 후 %@/년 자동 갱신. 언제든 해지 가능.",
                "de": "7 Tage gratis, danach %@/Jahr. Jederzeit kündbar.",
                "fr": "7 j d’essai gratuit puis %@/an. Renouvellement auto, annulable.",
                "es": "7 días gratis y luego %@/año. Renovación automática, cancelable.",
                "zh": "7 天免费试用后按 %@/年自动续订，随时可在设置取消。"
            ])
            return String(format: fmt, locale: Locale(identifier: app.languageCode), price)
        }
    }

    private var primaryCTATitle: String {
        switch selectedOfferID {
        case Billing.weeklyID:
            return textWithFallback("paywallv2.ctaWeekly", fallback: [
                "en": "Continue Weekly",
                "ja": "週額プランをはじめる",
                "ko": "주간 멤버십 시작",
                "de": "Wochenabo starten",
                "fr": "Continuer à la semaine",
                "es": "Continuar semanal",
                "zh": "开启周度会员"
            ])
        case Billing.monthlyID:
            return app.text("paywallv2.ctaMonthly")
        case Billing.lifetimeID:
            return app.text("paywallv2.ctaLifetime")
        default:
            return app.text("paywallv2.ctaTrial")
        }
    }

    private var waxSealLabel: String {
        let raw = app.text("platform.paywall.zeroAds")
        if raw.contains(" ") {
            return raw.replacingOccurrences(of: " ", with: "\n")
        }
        if raw.count >= 5 {
            let mid = raw.index(raw.startIndex, offsetBy: (raw.count + 1) / 2)
            return "\(raw[..<mid])\n\(raw[mid...])"
        }
        return raw
    }

    // MARK: - Helpers & StoreKit Actions (Never Blocks or Dims UI!)

    private func displayPrice(for offer: Billing.Offer) -> String {
        products.first { $0.id == offer.id }?.displayPrice ?? offer.fallbackPrice
    }

    private func selectOffer(_ offerID: String) {
        guard selectedOfferID != offerID else { return }
        PeelHaptics.selection(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            selectedOfferID = offerID
        }
    }

    @MainActor
    private func loadProducts() async {
        let fetched = (try? await Product.products(for: Billing.productIDs)) ?? []
        if !fetched.isEmpty {
            products = fetched
        }
    }

    private func purchaseSelectedOffer() {
        guard busyID == nil else { return }
        let offer = selectedOffer
        busyID = offer.id
        AnalyticsService.shared.track("paywall_purchase_tap", properties: ["offer_id": offer.id])

        Task { @MainActor in
            var product = products.first { $0.id == offer.id }
            if product == nil {
                await loadProducts()
                product = products.first { $0.id == offer.id }
            }

            if let product {
                await Billing.purchase(product, app: app)
            } else {
                app.showToast(app.text("paywallv2.loadingToast"))
            }
            busyID = nil
        }
    }
}

// MARK: - Animated Aurora Night Sky (Palette-Only, Zero Hard-Coded RGB)

private struct AuroraNightSkyView: View {
    let animated: Bool

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                skyCanvas(time: timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            skyCanvas(time: 1.4)
        }
    }

    private func skyCanvas(time: TimeInterval) -> some View {
        let deepMidnightTop = Color(.sRGB, red: 23.0 / 255.0, green: 26.0 / 255.0, blue: 46.0 / 255.0, opacity: 1.0)
        let deepIndigoMid = Color(.sRGB, red: 36.0 / 255.0, green: 43.0 / 255.0, blue: 74.0 / 255.0, opacity: 1.0)
        let polarHorizon = Color(.sRGB, red: 40.0 / 255.0, green: 62.0 / 255.0, blue: 92.0 / 255.0, opacity: 1.0)
        let starGlow = Color(.sRGB, red: 1.0, green: 0.96, blue: 0.84, opacity: 1.0)

        return ZStack {
            LinearGradient(
                colors: [
                    deepMidnightTop,
                    deepIndigoMid,
                    polarHorizon
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            Canvas { context, size in
                guard size.width > 1, size.height > 1 else { return }

                // Ribbon 1 — luminous sage aurora curtain
                drawAuroraRibbon(
                    in: &context,
                    size: size,
                    yBase: size.height * 0.34,
                    amplitude: 16,
                    phase: time * 0.55,
                    thickness: 38,
                    color: Palette.waxSage.opacity(0.78)
                )

                // Ribbon 2 — luminous lavender shimmer curtain
                drawAuroraRibbon(
                    in: &context,
                    size: size,
                    yBase: size.height * 0.22,
                    amplitude: 12,
                    phase: -time * 0.42 + 1.8,
                    thickness: 30,
                    color: Palette.lavender.opacity(0.70)
                )

                // Ribbon 3 — warm polar aurora glow
                drawAuroraRibbon(
                    in: &context,
                    size: size,
                    yBase: size.height * 0.45,
                    amplitude: 10,
                    phase: time * 0.35 + 3.1,
                    thickness: 24,
                    color: Palette.cottageGlow.opacity(0.32)
                )

                // Twinkling storybook stars
                let stars: [(CGFloat, CGFloat, CGFloat, Double)] = [
                    (0.54, 0.15, 7.0, 0.0),
                    (0.28, 0.28, 5.5, 1.3),
                    (0.75, 0.42, 6.5, 2.4),
                    (0.22, 0.48, 5.0, 3.6),
                    (0.66, 0.23, 4.2, 4.8),
                    (0.42, 0.20, 4.0, 5.5)
                ]
                for (nx, ny, radius, seed) in stars {
                    let pulse = 0.65 + 0.35 * sin(time * 2.1 + seed)
                    let cx = size.width * nx
                    let cy = size.height * ny
                    let r = radius * CGFloat(0.82 + 0.25 * pulse)
                    var star = Path()
                    star.move(to: CGPoint(x: cx, y: cy - r))
                    star.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + r * 0.24, y: cy - r * 0.24))
                    star.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + r * 0.24, y: cy + r * 0.24))
                    star.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - r * 0.24, y: cy + r * 0.24))
                    star.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - r * 0.24, y: cy - r * 0.24))
                    star.closeSubpath()
                    context.fill(star, with: .color(starGlow.opacity(pulse)))
                }
            }
            .blur(radius: 1.5)
        }
    }

    private func drawAuroraRibbon(
        in context: inout GraphicsContext,
        size: CGSize,
        yBase: CGFloat,
        amplitude: CGFloat,
        phase: Double,
        thickness: CGFloat,
        color: Color
    ) {
        var path = Path()
        let steps = 18
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let x = t * size.width
            let y = yBase + CGFloat(sin(Double(t) * .pi * 2.1 + phase)) * amplitude
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - Paywall Custom Shapes (Arched Portal, Cotton Ticket, Ribbon)

private struct ArchedCottagePortalShape: InsettableShape {
    var bottomCornerRadius: CGFloat = 16
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> ArchedCottagePortalShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else { return Path(r) }

        let archRadius = r.width * 0.5
        let archCenterY = r.minY + archRadius
        let bottomR = min(bottomCornerRadius, r.width * 0.2, max(0, r.maxY - archCenterY))

        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: archCenterY))
        path.addArc(
            center: CGPoint(x: r.midX, y: archCenterY),
            radius: archRadius,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottomR))
        path.addQuadCurve(to: CGPoint(x: r.maxX - bottomR, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX + bottomR, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - bottomR), control: CGPoint(x: r.minX, y: r.maxY))
        path.closeSubpath()
        return path
    }
}

private struct CottonTicketShape: InsettableShape {
    var cornerRadius: CGFloat = 14
    var notchRadius: CGFloat = 8
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> CottonTicketShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 12, r.height > 12 else { return Path(r) }

        let cr = max(2, min(cornerRadius - insetAmount * 0.4, r.height * 0.28))
        let nr = max(3, min(notchRadius, r.height * 0.22))
        let midY = r.midY

        var path = Path()
        path.move(to: CGPoint(x: r.minX + cr, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - cr, y: r.minY))
        path.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + cr), control: CGPoint(x: r.maxX, y: r.minY))

        // Right edge down to side ticket notch
        path.addLine(to: CGPoint(x: r.maxX, y: midY - nr))
        path.addArc(
            center: CGPoint(x: r.maxX, y: midY),
            radius: nr,
            startAngle: .degrees(-90),
            endAngle: .degrees(90),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cr))
        path.addQuadCurve(to: CGPoint(x: r.maxX - cr, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))

        // Bottom edge
        path.addLine(to: CGPoint(x: r.minX + cr, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - cr), control: CGPoint(x: r.minX, y: r.maxY))

        // Left edge up to side ticket notch
        path.addLine(to: CGPoint(x: r.minX, y: midY + nr))
        path.addArc(
            center: CGPoint(x: r.minX, y: midY),
            radius: nr,
            startAngle: .degrees(90),
            endAngle: .degrees(270),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + cr))
        path.addQuadCurve(to: CGPoint(x: r.minX + cr, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        path.closeSubpath()
        return path
    }
}

private struct BestValueRibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let notch = min(7, rect.height * 0.35)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 4, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + 4), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 4))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 4, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + notch, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

private struct PaywallLegalSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let title: String
    let bodyText: String
    let includeStandardEULALink: Bool
    let eulaLinkTitle: String

    private static let appleStandardEULAURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        DeckledPaperCard(
                            fill: Palette.paperCream,
                            padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18),
                            seed: 37
                        ) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(bodyText)
                                    .font(PeelTypography.body(size: 14.5, weight: .regular))
                                    .foregroundStyle(Palette.ink)
                                    .fixedSize(horizontal: false, vertical: true)

                                if includeStandardEULALink {
                                    Divider()
                                        .overlay(Palette.stitchLine.opacity(0.5))

                                    Link(destination: Self.appleStandardEULAURL) {
                                        HStack(spacing: 6) {
                                            Text(eulaLinkTitle)
                                                .font(PeelTypography.body(size: 14, weight: .bold))
                                            Image(systemName: "arrow.up.right.square")
                                                .font(.system(size: 13, weight: .semibold))
                                        }
                                        .foregroundStyle(Palette.lavender)
                                        .frame(minHeight: 40)
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
