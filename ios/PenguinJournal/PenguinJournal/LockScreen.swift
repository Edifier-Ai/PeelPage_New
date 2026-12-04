import LocalAuthentication
import PenguinCore
import SwiftUI

struct LockScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pin = ""
    @State private var wrong = false
    @State private var shakeTrigger: CGFloat = 0

    private let maxDigits = 6
    private let keypadRows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"]
    ]

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var biometricEnabled: Bool {
        UserDefaults.standard.bool(forKey: "peel.face.on")
    }

    var body: some View {
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.06, seed: 0x4C4F_434B))
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer(minLength: 16)

                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 26, leading: 20, bottom: 22, trailing: 20),
                        seed: 29
                    ) {
                        VStack(spacing: 16) {
                            companionMedallion

                            VStack(spacing: 4) {
                                Text(app.text("privacy.enter"))
                                    .font(PeelTypography.sectionTitle)
                                    .foregroundStyle(Palette.ink)
                                    .multilineTextAlignment(.center)

                                Text(app.text("lock.subtitle"))
                                    .font(PeelTypography.caption)
                                    .foregroundStyle(Palette.inkSecondary)
                                    .multilineTextAlignment(.center)
                            }

                            pinDotsRow
                                .modifier(ShakeOffsetEffect(animatableData: shakeTrigger))

                            if wrong {
                                Text(app.text("privacy.wrong"))
                                    .font(PeelTypography.caption)
                                    .foregroundStyle(Palette.coral)
                                    .multilineTextAlignment(.center)
                                    .transition(.opacity)
                            }

                            keypadGrid

                            if pin.count >= 4 {
                                StitchedPillButton(app.text("privacy.unlock"), role: .primary, fullWidth: true) {
                                    unlock()
                                }
                                .padding(.top, 2)
                            } else if biometricEnabled {
                                StitchedPillButton(app.text("privacy.face"), role: .cream, fullWidth: true, compact: true) {
                                    Task { await face() }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                    .overlay(alignment: .top) {
                        WashiTapeStrip(
                            style: .lavender,
                            width: 94,
                            height: 18,
                            rotationDegrees: -1.6
                        )
                        .offset(y: -8)
                    }
                    .frame(maxWidth: 380)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)

                    Spacer(minLength: 16)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .task {
            guard biometricEnabled else { return }
            await face()
        }
    }

    private var companionMedallion: some View {
        ZStack(alignment: .bottomTrailing) {
            Circle()
                .fill(Palette.butterSoft.opacity(0.68))
                .frame(width: 92, height: 92)
                .overlay(
                    Circle()
                        .strokeBorder(
                            Palette.stitchLine.opacity(0.85),
                            style: StrokeStyle(lineWidth: 1.1, dash: [4.5, 3])
                        )
                )

            InteractivePenguinView(
                baseState: .idle,
                outfitSlots: app.penguin.state.outfit,
                stage: app.penguin.levelProgress.stage,
                size: 76,
                allowDrag: false,
                allowWander: false,
                showGroundShadow: false
            )
            .allowsHitTesting(false)

            StickerImageView(asset: .navJournal, size: CGSize(width: 30, height: 30), tiltDegrees: 7)
                .offset(x: 4, y: 2)
                .accessibilityHidden(true)
        }
        .accessibilityHidden(true)
    }

    private var pinDotsRow: some View {
        HStack(spacing: 10) {
            ForEach(0..<maxDigits, id: \.self) { index in
                let filled = index < pin.count
                ZStack {
                    Circle()
                        .fill(filled ? Palette.lavender.opacity(0.22) : Palette.canvas)
                        .frame(width: 24, height: 24)
                        .overlay(
                            Circle().strokeBorder(
                                wrong ? Palette.coral : (filled ? Palette.lavender : Palette.stitchLine),
                                style: StrokeStyle(lineWidth: 1.2, dash: filled ? [] : [3, 2.5])
                            )
                        )

                    if filled {
                        Circle()
                            .fill(wrong ? Palette.coral : Palette.lavender)
                            .frame(width: 11, height: 11)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.text("privacy.enter"))
        .accessibilityValue("\(pin.count)")
    }

    private var keypadGrid: some View {
        VStack(spacing: 10) {
            ForEach(keypadRows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row, id: \.self) { digit in
                        digitButton(digit)
                    }
                }
            }

            HStack(spacing: 10) {
                if biometricEnabled {
                    actionTile(
                        systemImage: "faceid",
                        accessibilityTitle: app.text("privacy.face")
                    ) {
                        Task { await face() }
                    }
                } else {
                    actionTile(
                        systemImage: "xmark",
                        accessibilityTitle: app.text("lock.clearDigits"),
                        disabled: pin.isEmpty
                    ) {
                        PeelHaptics.soft(quietMode: quietMode)
                        pin = ""
                        wrong = false
                    }
                }

                digitButton("0")

                actionTile(
                    systemImage: "delete.left",
                    accessibilityTitle: app.text("lock.deleteDigit"),
                    disabled: pin.isEmpty
                ) {
                    PeelHaptics.soft(quietMode: quietMode)
                    if !pin.isEmpty {
                        pin.removeLast()
                    }
                    wrong = false
                }
            }
        }
    }

    private func digitButton(_ digit: String) -> some View {
        Button {
            appendDigit(digit)
        } label: {
            Text(digit)
                .font(PeelTypography.fishDigits(size: 22, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity)
                .frame(minWidth: 64, minHeight: 58)
                .background { keypadTileBackground(prominent: true) }
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(LockTilePressStyle())
        .accessibilityLabel(digit)
    }

    private func actionTile(
        systemImage: String,
        accessibilityTitle: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(disabled ? Palette.inkTertiary : Palette.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(minWidth: 64, minHeight: 58)
                .background { keypadTileBackground(prominent: false) }
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(LockTilePressStyle())
        .disabled(disabled)
        .accessibilityLabel(accessibilityTitle)
    }

    private func keypadTileBackground(prominent: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack {
            shape.fill(prominent ? Palette.canvas : Palette.elevated.opacity(0.85))
            shape.strokeBorder(Palette.stitchLine.opacity(0.85), lineWidth: 1)
            shape
                .inset(by: 3.5)
                .strokeBorder(
                    Palette.stitchLine.opacity(0.42),
                    style: StrokeStyle(lineWidth: 0.85, dash: [4, 3])
                )
        }
        .shadow(color: Palette.shadow.opacity(0.10), radius: 4, x: 0, y: 2)
    }

    private func appendDigit(_ digit: String) {
        if wrong {
            pin = ""
            wrong = false
        }
        guard pin.count < maxDigits else { return }
        PeelHaptics.selection(quietMode: quietMode)
        pin.append(digit)

        if pin.count >= 4 && PrivacyPIN.matches(pin) {
            completeUnlock()
            return
        }
        if pin.count == maxDigits {
            triggerWrong()
        }
    }

    private func unlock() {
        guard PrivacyPIN.matches(pin) else {
            triggerWrong()
            return
        }
        completeUnlock()
    }

    private func completeUnlock() {
        PeelHaptics.celebrate(quietMode: quietMode)
        wrong = false
        pin = ""
        app.isLocked = false
    }

    private func triggerWrong() {
        PeelHaptics.soft(intensity: 0.9, quietMode: quietMode)
        wrong = true
        if !reduceMotion {
            withAnimation(.default) {
                shakeTrigger += 1
            }
        }
        let attempted = pin
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            if pin == attempted && wrong {
                pin = ""
            }
        }
    }

    private func face() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return }
        let ok = (try? await context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: app.text("privacy.reason")
        )) ?? false
        if ok {
            completeUnlock()
        }
    }
}

private struct LockTilePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .offset(y: configuration.isPressed ? 1.2 : 0)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72),
                value: configuration.isPressed
            )
    }
}

private struct ShakeOffsetEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let offset = sin(animatableData * .pi * 4) * 6
        return ProjectionTransform(CGAffineTransform(translationX: offset, y: 0))
    }
}
