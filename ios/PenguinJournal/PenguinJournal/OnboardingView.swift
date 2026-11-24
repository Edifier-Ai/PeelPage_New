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
            Palette.canvas.opacity(0.98).ignoresSafeArea()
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
                            .fill(idx == step ? Palette.lavender : Palette.line)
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
                size: 156,
                allowDrag: false,
                allowWander: false,
                onTap: {
                    triggerWelcomeBounce()
                }
            )
            Text(app.text("penguin.onboarding.adoptTitle"))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(app.text("penguin.onboarding.adoptBody"))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)

            TextField(app.text("penguin.onboarding.namePlaceholder"), text: $name)
                .textFieldStyle(.roundedBorder)
                .font(.system(.headline, design: .rounded))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)

            HStack(spacing: 8) {
                ForEach(suggestedNames, id: \.self) { candidate in
                    Button(candidate) {
                        name = candidate
                        triggerWelcomeBounce()
                    }
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(name == candidate ? Color("lavenderSoft") : Palette.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
                    .buttonStyle(.plain)
                }
            }

            Button(app.text("penguin.onboarding.next")) {
                app.penguin.grantWelcomeFish(50)
                withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.8)) {
                    step = 1
                }
            }
            .buttonStyle(PaperButtonStyle())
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
                    size: 112
                )
                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 72, height: 72))
            }
            Text(app.format("penguin.onboarding.giftTitle", chosenName))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(app.text("penguin.onboarding.giftBody"))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button(app.text("penguin.onboarding.next")) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.8)) {
                    step = 2
                }
            }
            .buttonStyle(PaperButtonStyle())
        }
    }

    private var firstPageStep: some View {
        let chosenName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Pip" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(spacing: 16) {
            InteractivePenguinView(
                penguinState: app.penguin.state,
                baseState: .writing,
                size: 146,
                propOverride: .writing
            )
            Text(app.text("penguin.onboarding.writeTitle"))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(app.format("penguin.onboarding.writeBody", chosenName))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button(app.text("penguin.onboarding.writeButton")) {
                app.penguin.adopt(name: chosenName)
                onWriteFirstPage()
            }
            .buttonStyle(PaperButtonStyle())
            Button(app.text("penguin.onboarding.skipToJournal")) {
                app.penguin.adopt(name: chosenName)
            }
            .buttonStyle(PaperButtonStyle(role: .quiet))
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
