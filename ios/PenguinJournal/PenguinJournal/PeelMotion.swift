import SwiftUI

enum PeelMotion {
    static let snappy: Animation = .spring(response: 0.28, dampingFraction: 0.78)
    static let bouncy: Animation = .spring(response: 0.42, dampingFraction: 0.58)
    static let gentle: Animation = .spring(response: 0.65, dampingFraction: 0.88)
    static let peel: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.48)
    static let quietFade: Animation = .easeOut(duration: 0.15)

    enum Preset {
        case snappy
        case bouncy
        case gentle
        case peel

        var animation: Animation {
            switch self {
            case .snappy: return PeelMotion.snappy
            case .bouncy: return PeelMotion.bouncy
            case .gentle: return PeelMotion.gentle
            case .peel: return PeelMotion.peel
            }
        }
    }

    static func animation(
        _ base: Animation,
        reduceMotion: Bool,
        quietMode: Bool,
        subtleFadeInQuietMode: Bool = false
    ) -> Animation? {
        if reduceMotion { return nil }
        if quietMode { return subtleFadeInQuietMode ? quietFade : nil }
        return base
    }

    static func animation(
        preset: Preset,
        reduceMotion: Bool,
        quietMode: Bool,
        subtleFadeInQuietMode: Bool = false
    ) -> Animation? {
        animation(preset.animation, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: subtleFadeInQuietMode)
    }

    static func allowsAmbientMotion(reduceMotion: Bool, quietMode: Bool) -> Bool {
        !reduceMotion && !quietMode
    }

    @MainActor
    static func run(
        _ base: Animation,
        reduceMotion: Bool,
        quietMode: Bool,
        subtleFadeInQuietMode: Bool = false,
        _ body: () -> Void
    ) {
        withAnimation(animation(base, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: subtleFadeInQuietMode)) {
            body()
        }
    }

    @MainActor
    static func run(
        preset: Preset,
        reduceMotion: Bool,
        quietMode: Bool,
        subtleFadeInQuietMode: Bool = false,
        _ body: () -> Void
    ) {
        run(preset.animation, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: subtleFadeInQuietMode, body)
    }
}
