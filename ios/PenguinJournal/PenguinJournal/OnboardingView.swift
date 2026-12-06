import PenguinCore
import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    var onWriteFirstPage: () -> Void

    @State private var step = 0
    @State private var name = ""
    @State private var hasEditedName = false
    @State private var greetState: PenguinAnimState = .waving
    @State private var bounceResetTask: Task<Void, Never>? = nil

    private var suggestedNames: [String] {
        let code = app.languageCode.lowercased()
        if code.hasPrefix("zh") {
            return ["皮皮", "糯米", "小砾", "雪球"]
        } else if code.hasPrefix("ja") {
            return ["ピップ", "モチ", "コイシ", "ユキ"]
        } else if code.hasPrefix("ko") {
            return ["핍", "모찌", "조약돌", "눈송이"]
        } else {
            return ["Pip", "Mochi", "Pebble", "Snowy"]
        }
    }

    private var defaultPenguinName: String {
        suggestedNames.first ?? "Pip"
    }

    private var resolvedChosenName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultPenguinName : trimmed
    }

    private var inputSurface: Color {
        colorScheme == .dark ? Palette.elevated : Palette.surface
    }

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
        .accessibilityAddTraits(.isModal)
        .onAppear {
            syncDefaultNameIfNeeded()
        }
        .onChange(of: app.languageCode) { _, _ in
            syncDefaultNameIfNeeded()
        }
        .onDisappear {
            bounceResetTask?.cancel()
        }
    }

    private func syncDefaultNameIfNeeded() {
        if !hasEditedName || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            name = defaultPenguinName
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
            let adoptBody = app.text("penguin.onboarding.adoptBody").trimmingCharacters(in: .whitespacesAndNewlines)
            if !adoptBody.isEmpty {
                Text(adoptBody)
                    .font(PeelTypography.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }

            TextField(
                app.text("penguin.onboarding.namePlaceholder"),
                text: Binding(
                    get: { name },
                    set: { updated in
                        name = updated
                        hasEditedName = true
                    }
                )
            )
            .font(PeelTypography.cardTitle)
            .foregroundStyle(Palette.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .frame(maxWidth: 260, minHeight: 46)
            .background(inputSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Palette.stitchLine, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            )

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    ForEach(suggestedNames, id: \.self) { candidate in
                        suggestedNamePill(candidate)
                    }
                }

                FlowLayout(spacing: 8) {
                    ForEach(suggestedNames, id: \.self) { candidate in
                        suggestedNamePill(candidate)
                    }
                }
            }

            Button {
                PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode) {
                    step = 1
                }
            } label: {
                Text(app.text("penguin.onboarding.next"))
                    .frame(minWidth: 200)
            }
            .buttonStyle(StitchedPillButtonStyle(role: .primary))
        }
    }

    private func suggestedNamePill(_ candidate: String) -> some View {
        let isSelected = name == candidate
        return Button {
            name = candidate
            hasEditedName = true
            PeelHaptics.selection(quietMode: app.penguin.state.quietMode)
            triggerWelcomeBounce()
        } label: {
            Text(candidate)
                .font(PeelTypography.handwrittenNote)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 15)
                .frame(minWidth: 56, minHeight: 44)
                .background(isSelected ? Palette.lavenderSoft : inputSurface, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isSelected ? Palette.lavender : Palette.stitchLine,
                            lineWidth: isSelected ? 1.5 : 1
                        )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var welcomeGiftStep: some View {
        let chosenName = resolvedChosenName
        return VStack(spacing: 16) {
            HStack(spacing: 14) {
                InteractivePenguinView(
                    baseState: .happyBounce,
                    outfitSlots: [:],
                    stage: .chick,
                    size: 108
                )

                StickerArtwork(
                    name: "stk_mood_cozy",
                    label: app.text("mood.cozy"),
                    tint: Palette.lavenderSoft
                )
                .frame(width: 68, height: 68)
                .rotationEffect(.degrees(-5))
                .shadow(color: Palette.shadow.opacity(0.14), radius: 4, y: 2)

                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 68, height: 68), tiltDegrees: 5)
                    .shadow(color: Palette.shadow.opacity(0.14), radius: 4, y: 2)
            }
            Text(app.format("penguin.onboarding.giftTitle", chosenName))
                .font(PeelTypography.pageTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            let giftBody = app.text("penguin.onboarding.giftBody").trimmingCharacters(in: .whitespacesAndNewlines)
            if !giftBody.isEmpty {
                Text(giftBody)
                    .font(PeelTypography.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            Button {
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode) {
                    step = 2
                }
            } label: {
                Text(app.text("penguin.onboarding.next"))
                    .frame(minWidth: 200)
            }
            .buttonStyle(StitchedPillButtonStyle(role: .primary))
        }
    }

    private var firstPageStep: some View {
        let chosenName = resolvedChosenName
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
            let writeBody = app.format("penguin.onboarding.writeBody", chosenName).trimmingCharacters(in: .whitespacesAndNewlines)
            if !writeBody.isEmpty {
                Text(writeBody)
                    .font(PeelTypography.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            Button {
                app.penguin.adopt(name: chosenName)
                onWriteFirstPage()
            } label: {
                Text(app.text("penguin.onboarding.writeButton"))
                    .frame(minWidth: 200)
            }
            .buttonStyle(StitchedPillButtonStyle(role: .primary))
            Button {
                app.penguin.adopt(name: chosenName)
            } label: {
                Text(app.text("penguin.onboarding.skipToJournal"))
                    .frame(minWidth: 200)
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
