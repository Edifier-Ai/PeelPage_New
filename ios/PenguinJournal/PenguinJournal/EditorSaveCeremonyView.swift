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
                .degrees(skipMotion || peeled ? 0 : -14),
                axis: (x: 0, y: 1, z: 0),
                anchor: .leading,
                perspective: 0.55
            )
            .scaleEffect(skipMotion || peeled ? 1 : 0.96, anchor: .leading)
            .opacity(skipMotion || peeled ? 1 : 0.85)
            .onAppear {
                if skipMotion {
                    peeled = true
                } else {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
                    withAnimation(.spring(response: 0.48, dampingFraction: 0.84)) {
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
    let onDismiss: () -> Void

    @State private var animateIn = false
    @State private var fishArrived = false
    @State private var moodDropped = false

    private var skipMotion: Bool {
        reduceMotion || app.penguin.state.quietMode
    }

    var body: some View {
        ZStack {
            Color.black.opacity(animateIn ? 0.28 : 0)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color("glacierSoft"))
                        .frame(width: 96, height: 108)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(Palette.line, lineWidth: 1.5)
                        )

                    StickerArtwork(
                        name: moodStickerId,
                        label: app.text("editor.mood"),
                        tint: Color("glacierSoft")
                    )
                    .frame(width: 60, height: 60)
                    .offset(y: moodDropped || skipMotion ? 10 : -46)
                    .scaleEffect(moodDropped || skipMotion ? 1 : 0.72)
                    .opacity(moodDropped || skipMotion ? 1 : 0.2)
                }

                Text(app.text("editor.ceremony.saved"))
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(Palette.ink)

                if fishEarned > 0 {
                    HStack(spacing: 8) {
                        StickerArtwork(
                            name: "stk_badge_fish_coin",
                            label: "Fish",
                            tint: Color("butterSoft")
                        )
                        .frame(width: 28, height: 28)
                        .offset(x: fishArrived || skipMotion ? 0 : -48, y: fishArrived || skipMotion ? 0 : 24)
                        .scaleEffect(fishArrived || skipMotion ? 1 : 0.5)

                        Text(isRemotePending
                             ? app.text("fish.pending")
                             : app.format("fish.gained", fishEarned))
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Palette.ink)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color("butterSoft"))
                    .clipShape(Capsule())
                }

                if let penguinNote, !penguinNote.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.text("editor.ai.noteTitle"))
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        Text(penguinNote)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                Button(app.text("common.done")) {
                    onDismiss()
                }
                .buttonStyle(PaperButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: 320)
            .background(Palette.canvas)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: Color("shadowWarm").opacity(0.25), radius: 18, y: 8)
            .scaleEffect(animateIn || skipMotion ? 1 : 0.9)
            .opacity(animateIn || skipMotion ? 1 : 0)
        }
        .onAppear {
            if !app.penguin.state.quietMode {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            if skipMotion {
                animateIn = true
                moodDropped = true
                fishArrived = true
            } else {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
                    animateIn = true
                }
                withAnimation(.spring(response: 0.52, dampingFraction: 0.65).delay(0.1)) {
                    moodDropped = true
                }
                withAnimation(.spring(response: 0.48, dampingFraction: 0.72).delay(0.18)) {
                    fishArrived = true
                }
            }
        }
    }
}
