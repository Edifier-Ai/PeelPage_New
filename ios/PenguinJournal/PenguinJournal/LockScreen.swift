import LocalAuthentication
import SwiftUI

struct LockScreen: View {
    @Environment(AppModel.self) private var app
    @State private var pin = ""
    @State private var wrong = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            VStack(spacing: 20) {
                StickerImageView(asset: .navJournal, size: CGSize(width: 88, height: 88), tiltDegrees: -2)
                Text(app.text("privacy.enter"))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                SecureField(app.text("privacy.set"), text: $pin)
                    .keyboardType(.numberPad)
                    .textContentType(.password)
                    .multilineTextAlignment(.center)
                    .font(.system(.title2, design: .rounded).monospacedDigit())
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
                    .padding(.horizontal, 48)
                    .onChange(of: pin) { _, value in
                        let digits = value.filter(\.isNumber)
                        pin = String(digits.prefix(6))
                        wrong = false
                    }
                if wrong {
                    Text(app.text("privacy.wrong"))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.coral)
                }
                Button(app.text("privacy.unlock")) { unlock() }
                    .buttonStyle(PaperButtonStyle())
                    .padding(.horizontal, 48)
                if UserDefaults.standard.bool(forKey: "peel.face.on") {
                    Button(app.text("privacy.face")) { Task { await face() } }
                        .buttonStyle(PaperButtonStyle(role: .quiet))
                        .padding(.horizontal, 48)
                }
            }
            .padding(24)
        }
        .task {
            guard UserDefaults.standard.bool(forKey: "peel.face.on") else { return }
            await face()
        }
    }

    private func unlock() {
        guard PrivacyPIN.matches(pin) else {
            wrong = true
            return
        }
        app.isLocked = false
        pin = ""
    }

    private func face() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return }
        let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: app.text("privacy.reason"))) ?? false
        if ok {
            app.isLocked = false
        }
    }
}
