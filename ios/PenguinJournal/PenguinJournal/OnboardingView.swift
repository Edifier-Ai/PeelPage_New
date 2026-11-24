import PenguinCore
import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onWriteFirstPage: () -> Void

    @State private var step = 0
    @State private var name = "Pip"
    @State private var greetState: PenguinAnimState = .waving
    @State private var bounceResetTask: Task<Void, Never>? = nil

    private let suggestedNames = ["Pip", "Mochi", "Pebble", "Snowy"]

    var body: some View {
        ZStack {
            Palette.paperCream.ignoresSafeArea()
            PaperGrainOverlay(opacity: 0.045).ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer()
                if step == 0 {
                    adoptStep
                } else if step == 1 {
                    welcomeGiftStep
                } else {
                    firstPageStep
                }
                Spacer()
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { idx in
                        Capsule()
                            .fill(idx == step ? Palette.lavender : Palette.stitchLine)
                            .frame(width: idx == step ? 22 : 8, height: 8)
                    }
                }
                .padding(.bottom, 12)
            }
            .padding(24)
            .frame(maxWidth: 520)
        }
        .onDisappear {
            bounceResetTask?.cancel()
        }
    }

    private var adoptStep: some View {
        VStack(spacing: 16) {
            InteractivePenguinView(
                baseState: greetState,
                outfitSlots: [:],
                stage: .chick,
                size: 162,
                allowDrag: false,
                allowWander: false,
                onTap: {
                    triggerWelcomeBounce()
                }
            )
            Text(app.text("penguin.onboarding.adoptTitle"))
                .font(PeelTypography.pageTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(app.text("penguin.onboarding.adoptBody"))
                .font(PeelTypography.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)

            TextField(app.text("penguin.onboarding.namePlaceholder"), text: $name)
                .font(PeelTypography.cardTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .frame(maxWidth: 260, minHeight: 46)
                .background(Palette.stickerWhite, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Palette.stitchLine, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                )

            HStack(spacing: 8) {
                ForEach(suggestedNames, id: \.self) { candidate in
                    Button(candidate) {
                        name = candidate
                        PeelHaptics.selection(quietMode: app.penguin.state.quietMode)
                        triggerWelcomeBounce()
                    }
                    .font(PeelTypography.handwrittenNote)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(name == candidate ? Palette.lavenderSoft : Palette.stickerWhite, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine, lineWidth: 1))
                    .buttonStyle(.plain)
                }
            }

            Button(app.text("penguin.onboarding.next")) {
                app.penguin.grantWelcomeFish(50)
                PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode) {
                    step = 1
                }
            }
            .buttonStyle(StitchedPillButtonStyle(role: .primary))
        }
    }

    private var welcomeGiftStep: some View {
        let chosenName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Pip" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(spacing: 16) {
            HStack(spacing: 16) {
                InteractivePenguinView(
                    baseState: .happyBounce,
                    outfitSlots: [:],
                    stage: .chick,
                    size: 118
                )
                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 74, height: 74))
            }
            Text(app.format("penguin.onboarding.giftTitle", chosenName))
                .font(PeelTypography.pageTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(app.text("penguin.onboarding.giftBody"))
                .font(PeelTypography.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button(app.text("penguin.onboarding.next")) {
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode) {
                    step = 2
                }
            }
            .buttonStyle(StitchedPillButtonStyle(role: .primary))
        }
    }

    private var firstPageStep: some View {
        let chosenName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Pip" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(spacing: 16) {
            InteractivePenguinView(
                penguinState: app.penguin.state,
                baseState: .writing,
                size: 150,
                propOverride: .writing
            )
            Text(app.text("penguin.onboarding.writeTitle"))
                .font(PeelTypography.pageTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(app.format("penguin.onboarding.writeBody", chosenName))
                .font(PeelTypography.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button(app.text("penguin.onboarding.writeButton")) {
                app.penguin.adopt(name: chosenName)
                onWriteFirstPage()
            }
            .buttonStyle(StitchedPillButtonStyle(role: .primary))
            Button(app.text("penguin.onboarding.skipToJournal")) {
                app.penguin.adopt(name: chosenName)
            }
            .buttonStyle(StitchedPillButtonStyle(role: .cream))
        }
    }

    private func triggerWelcomeBounce() {
        bounceResetTask?.cancel()
        greetState = .happyBounce
        bounceResetTask = Task {
            try? await Task.sleep(for: .milliseconds(1050))
            guard !Task.isCancelled else { return }
            greetState = .waving
        }
    }
}
