import PenguinCore
import SwiftUI
import UIKit

struct PagePeelOpenModifier: ViewModifier {
    let reduceMotion: Bool
    let quietMode: Bool
    @State private var peeled = false

    func body(content: Content) -> some View {
        let skipMotion = reduceMotion || quietMode
        content
            .rotation3DEffect(
                .degrees(skipMotion || peeled ? 0 : -12),
                axis: (x: 0, y: 1, z: 0),
                anchor: .leading,
                perspective: 0.55
            )
            .scaleEffect(skipMotion || peeled ? 1 : 0.96, anchor: .leading)
            .opacity(skipMotion || peeled ? 1 : 0.86)
            .onAppear {
                if skipMotion {
                    peeled = true
                } else {
                    PeelHaptics.soft(intensity: 0.6, quietMode: quietMode)
                    withAnimation(PeelMotion.peel) {
                        peeled = true
                    }
                }
            }
    }
}

struct EditorSaveCeremonyView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let moodStickerId: String
    let fishEarned: Int
    let isRemotePending: Bool
    let penguinNote: String?
    var shortEntryTopUpHint: Int = 0
    var claimableRewardCount: Int = 0
    var onClaimRewards: (() -> Void)? = nil
    let onDismiss: () -> Void

    @State private var animateIn = false
    @State private var stampLanded = false
    @State private var ringExpanded = false
    @State private var sparklesOut = false
    @State private var fishArrived = false
    @State private var pipImpulseToken = 0

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var skipMotion: Bool {
        reduceMotion || quietMode
    }

    private var penguinStage: PenguinGrowthStage {
        PenguinLeveling.progress(forXP: app.penguin.state.affectionXP).stage
    }

    var body: some View {
        ZStack {
            Palette.ink.opacity(animateIn ? 0.30 : 0)
                .ignoresSafeArea()
                .onTapGesture { handleDismiss() }

            DeckledPaperCard(
                fill: Palette.paperCream,
                padding: EdgeInsets(top: 26, leading: 22, bottom: 22, trailing: 22),
                grainOpacity: 0.06,
                seed: 73
            ) {
                VStack(spacing: 16) {
                    // Mood wax/ink stamp thud + confetti sparkles + live happyBounce skeletal Pip
                    HStack(alignment: .center, spacing: 14) {
                        stampHero
                        PenguinRigView(
                            state: .happyBounce,
                            outfitSlots: app.penguin.state.outfit,
                            stage: penguinStage,
                            size: 102,
                            animated: true,
                            showGroundShadow: true,
                            showDieCutOutline: true,
                            impulseToken: pipImpulseToken,
                            squashImpulse: -1.8
                        )
                    }
                    .padding(.top, 4)

                    Text(app.text("editor.ceremony.stamped"))
                        .font(PeelTypography.pageTitle)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    if fishEarned > 0 {
                        fishRewardBadge
                    }

                    if shortEntryTopUpHint > 0 {
                        Text(app.format("editor.checkin.topUpHint", shortEntryTopUpHint))
                            .font(PeelTypography.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }

                    if let penguinNote, !penguinNote.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.text("editor.ai.noteTitle"))
                                .font(PeelTypography.caption.weight(.semibold))
                                .foregroundStyle(Palette.inkSecondary)
                            Text(penguinNote)
                                .font(PeelTypography.handwrittenNote)
                                .foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Palette.butterSoft.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Palette.stitchLine.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        )
                    }

                    if claimableRewardCount > 0, let onClaimRewards {
                        StitchedPillButton(
                            app.format("ceremony.claimRewards", claimableRewardCount),
                            role: .sage,
                            fullWidth: true,
                            compact: true,
                            trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                        ) {
                            if fishEarned > 0 {
                                let coinCount = min(4, max(1, fishEarned / 10))
                                app.flights.launchFish(from: .dockCompose, to: .fishChip, count: coinCount)
                            }
                            onClaimRewards()
                        }
                    }

                    StitchedPillButton(app.text("common.done"), role: .primary, fullWidth: true) {
                        handleDismiss()
                    }
                    .padding(.top, 2)
                }
            }
            .overlay(alignment: .top) {
                WashiTapeStrip(style: .lavender, width: 106, height: 22, rotationDegrees: -2.2)
                    .offset(y: -11)
            }
            .frame(maxWidth: 336)
            .padding(.horizontal, 20)
            .scaleEffect(animateIn || skipMotion ? 1 : 0.90)
            .opacity(animateIn || skipMotion ? 1 : 0)
        }
        .onAppear {
            runCeremonyChoreography()
        }
    }

    // MARK: - Animated Stamp + Confetti Sparkles

    private var stampHero: some View {
        ZStack {
            // Radial ink-thud shockwave ring
            if !skipMotion {
                Circle()
                    .stroke(Palette.coral.opacity(ringExpanded ? 0 : 0.55), lineWidth: 2.5)
                    .frame(width: 96, height: 96)
                    .scaleEffect(ringExpanded ? 1.52 : 0.72)
            }

            // Warm pastel confetti sparkles bursting outward on stamp thud
            if !skipMotion {
                ForEach(0..<10, id: \.self) { index in
                    let angle = (Double(index) / 10.0) * .pi * 2.0 + 0.25
                    let radius: CGFloat = sparklesOut ? (index.isMultiple(of: 2) ? 62 : 50) : 12
                    let sparkleColors: [Color] = [
                        Palette.fish, Palette.coral, Palette.lavender, Palette.waxSage, Palette.cottageGlow
                    ]
                    CeremonySparkleDot(
                        isStar: index.isMultiple(of: 2),
                        color: sparkleColors[index % sparkleColors.count]
                    )
                    .offset(
                        x: CGFloat(cos(angle)) * radius,
                        y: CGFloat(sin(angle)) * radius
                    )
                    .scaleEffect(sparklesOut ? 1.0 : 0.2)
                    .opacity(sparklesOut ? 0.95 : 0)
                }
            }

            // Sculpted wax/ink stamp badge
            ZStack {
                WaxSealShape(lobes: 12, waviness: 0.05)
                    .fill(Palette.waxSage.opacity(0.24))
                    .frame(width: 104, height: 104)

                Circle()
                    .fill(Color(MoodCatalog.colorName(for: moodStickerId)).opacity(0.72))
                    .frame(width: 84, height: 84)

                Circle()
                    .strokeBorder(
                        Palette.coral.opacity(0.68),
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [4, 3])
                    )
                    .frame(width: 92, height: 92)

                StickerArtwork(
                    name: moodStickerId,
                    label: app.text("editor.mood"),
                    tint: Color(MoodCatalog.colorName(for: moodStickerId))
                )
                .frame(width: 66, height: 66)
                .shadow(color: Palette.shadow.opacity(0.18), radius: 3, x: 0, y: 2)
            }
            .rotationEffect(.degrees(stampLanded || skipMotion ? -6 : -22))
            .scaleEffect(stampLanded || skipMotion ? 1.0 : 1.72)
            .opacity(stampLanded || skipMotion ? 1.0 : 0.12)
        }
        .frame(width: 112, height: 112)
    }

    // MARK: - Flying Fish Coin Feedback

    private var fishRewardBadge: some View {
        ZStack {
            // Celebratory miniature fish coins arcing playfully into the reward capsule
            if !skipMotion {
                ForEach(0..<3, id: \.self) { index in
                    let dx: CGFloat = CGFloat(index - 1) * 34
                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 22, height: 22))
                        .offset(
                            x: fishArrived ? -54 : dx,
                            y: fishArrived ? 0 : -44 - CGFloat(index) * 10
                        )
                        .rotationEffect(.degrees(fishArrived ? 0 : Double(index - 1) * 28))
                        .scaleEffect(fishArrived ? 0.25 : 1.05)
                        .opacity(fishArrived ? 0 : 0.95)
                }
            }

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 26, height: 26))
                        .scaleEffect(fishArrived || skipMotion ? 1.0 : 0.55)

                    Text(app.format("fish.gained", fishEarned))
                        .font(PeelTypography.fishDigits(size: 16, weight: .bold))
                        .foregroundStyle(Palette.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Palette.butterSoft, in: Capsule())
                .overlay(
                    Capsule()
                        .inset(by: 2.5)
                        .strokeBorder(Palette.stitchLine.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
                .scaleEffect(fishArrived || skipMotion ? 1.0 : 0.88)

                if isRemotePending {
                    Text(app.text("fish.pending"))
                        .font(PeelTypography.body(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Choreography & Dismiss

    private func runCeremonyChoreography() {
        if skipMotion {
            animateIn = true
            stampLanded = true
            fishArrived = true
            if !quietMode {
                SoundPlayer.shared.playSFX(.stamp, quietMode: false)
                PeelHaptics.solid(intensity: 0.9, quietMode: false)
            }
            return
        }

        withAnimation(PeelMotion.snappy) {
            animateIn = true
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            SoundPlayer.shared.playSFX(.stamp, quietMode: quietMode)
            PeelHaptics.solid(intensity: 0.92, quietMode: quietMode)
            pipImpulseToken += 1

            withAnimation(.spring(response: 0.34, dampingFraction: 0.60)) {
                stampLanded = true
            }
            withAnimation(.easeOut(duration: 0.45)) {
                ringExpanded = true
            }
            withAnimation(.spring(response: 0.48, dampingFraction: 0.64)) {
                sparklesOut = true
            }

            if fishEarned > 0 {
                try? await Task.sleep(for: .milliseconds(210))
                SoundPlayer.shared.playSFX(.chime, quietMode: quietMode)
                PeelHaptics.celebrate(quietMode: quietMode)
                withAnimation(PeelMotion.bouncy) {
                    fishArrived = true
                }
            }
        }
    }

    private func handleDismiss() {
        if fishEarned > 0 {
            let coinCount = min(4, max(1, fishEarned / 10))
            app.flights.launchFish(from: .dockCompose, to: .fishChip, count: coinCount)
        }
        onDismiss()
    }
}

private struct CeremonySparkleDot: View {
    let isStar: Bool
    let color: Color

    var body: some View {
        if isStar {
            SparkleStarShape()
                .fill(color)
                .frame(width: 11, height: 11)
        } else {
            Circle()
                .fill(color)
                .frame(width: 6.5, height: 6.5)
        }
    }
}

private struct SparkleStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let outer = min(rect.width, rect.height) * 0.5
        let inner = outer * 0.38
        var path = Path()
        for i in 0..<8 {
            let angle = (Double(i) * .pi / 4.0) - (.pi / 2.0)
            let r = i.isMultiple(of: 2) ? outer : inner
            let pt = CGPoint(x: cx + CGFloat(cos(angle)) * r, y: cy + CGFloat(sin(angle)) * r)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}
