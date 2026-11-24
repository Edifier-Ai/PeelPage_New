import PenguinCore
import SwiftUI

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

struct PenguinCompanionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var activity: PenguinCompanionActivity = .idle
    var onTap: (() -> Void)? = nil

    @State private var collapsed = false

    private var animateMotion: Bool {
        !reduceMotion && !app.penguin.state.quietMode
    }

    var body: some View {
        Button {
            if let onTap {
                onTap()
            } else {
                withAnimation(animateMotion ? .spring(response: 0.28, dampingFraction: 0.82) : nil) {
                    collapsed.toggle()
                }
            }
        } label: {
            HStack(spacing: 8) {
                PenguinAvatar(
                    state: app.penguin.state,
                    pose: activity.pose,
                    side: collapsed ? 34 : 44
                )
                if !collapsed {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.penguin.displayName)
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(Palette.ink)
                        Text(app.text(activity.lineKey))
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                    .padding(.trailing, 6)
                }
            }
            .padding(.horizontal, collapsed ? 6 : 10)
            .padding(.vertical, 5)
            .frame(minWidth: 44, minHeight: 44)
            .background(Palette.surface.opacity(0.94), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
            .shadow(color: Palette.shadow.opacity(0.10), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(app.penguin.displayName): \(app.text(activity.lineKey))")
    }
}
