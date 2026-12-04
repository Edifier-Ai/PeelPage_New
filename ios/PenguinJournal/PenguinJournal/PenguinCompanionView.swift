import PenguinCore
import SwiftUI
import UIKit

enum PenguinCompanionActivity: Equatable {
    case idle
    case typing
    case paused
    case stickerAdded
    case saved

    var pose: PenguinPose {
        switch self {
        case .idle: return .idle
        case .typing: return .writing
        case .paused: return .sleepy
        case .stickerAdded: return .cheer
        case .saved: return .happy
        }
    }

    var animState: PenguinAnimState {
        switch self {
        case .idle: return .writing
        case .typing: return .writing
        case .paused: return .idle
        case .stickerAdded: return .happyBounce
        case .saved: return .happyBounce
        }
    }

    var lineKey: String {
        switch self {
        case .idle: return "penguin.companion.idle"
        case .typing: return "penguin.companion.typing"
        case .paused: return "penguin.companion.paused"
        case .stickerAdded: return "penguin.companion.sticker"
        case .saved: return "penguin.companion.saved"
        }
    }
}

/// Editor writing companion perched directly on top of the canvas pencil-pouch rim
/// (no boxy capsule border), animated live in `.writing`, glancing up and cheering
/// on sticker drops and journal saves.
struct PenguinCompanionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var activity: PenguinCompanionActivity = .idle
    var size: CGFloat = 78
    var animated: Bool = true
    var showBubbleByDefault: Bool = true
    var onTap: (() -> Void)? = nil

    @State private var showBubble = true
    @State private var cheerOverride: PenguinAnimState? = nil
    @State private var impulseToken = 0
    @State private var cheerTask: Task<Void, Never>? = nil

    private var animateMotion: Bool {
        !reduceMotion && !app.penguin.state.quietMode
    }

    private var stage: PenguinGrowthStage {
        PenguinLeveling.progress(forXP: app.penguin.state.affectionXP).stage
    }

    private var activeAnimState: PenguinAnimState {
        cheerOverride ?? activity.animState
    }

    private var companionGaze: CGPoint? {
        switch activity {
        case .typing, .idle:
            return CGPoint(x: -0.35, y: 0.30)
        case .paused:
            return CGPoint(x: -0.45, y: -0.45)
        case .stickerAdded, .saved:
            return CGPoint(x: -0.25, y: -0.55)
        }
    }

    private var propOverride: PenguinRigPropOverride? {
        switch activeAnimState {
        case .writing:
            return .writing
        default:
            return nil
        }
    }

    var body: some View {
        Button {
            triggerCheerTap()
            if let onTap {
                onTap()
            } else {
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode) {
                    showBubble.toggle()
                }
            }
        } label: {
            VStack(alignment: .trailing, spacing: 2) {
                if showBubble {
                    PenguinStorySpeechBubble(text: app.text(activity.lineKey))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 168, alignment: .trailing)
                        .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
                }

                PenguinRigView(
                    state: activeAnimState,
                    outfitSlots: app.penguin.state.outfit,
                    stage: stage,
                    size: size,
                    gazeTarget: companionGaze,
                    isInteractive: false,
                    isUserInteracting: cheerOverride != nil,
                    animated: animated,
                    showGroundShadow: false,
                    showDieCutOutline: false,
                    impulseToken: impulseToken,
                    squashImpulse: -1.5,
                    propOverride: propOverride
                )
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onAppear {
            showBubble = showBubbleByDefault
        }
        .onChange(of: activity) { _, newActivity in
            if newActivity == .stickerAdded || newActivity == .saved {
                impulseToken += 1
                PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode) {
                    showBubble = true
                }
            }
        }
        .onDisappear {
            cheerTask?.cancel()
        }
        .accessibilityLabel("\(app.penguin.displayName): \(app.text(activity.lineKey))")
    }

    private func triggerCheerTap() {
        cheerTask?.cancel()
        impulseToken += 1
        cheerOverride = .happyBounce
        PeelHaptics.soft(intensity: 0.6, quietMode: app.penguin.state.quietMode)
        cheerTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            cheerOverride = nil
        }
    }
}
