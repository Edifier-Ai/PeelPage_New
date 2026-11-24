import SwiftUI
import UIKit

enum PeelFlightSpace {
    static let name = "peel.flight.space"
}

enum FlightAnchorID: Hashable {
    case fishChip
    case dockJournal
    case dockCalendar
    case dockCompose
    case dockPenguin
    case dockShelf
    case moodJar
    case penguinMouth
    case custom(String)

    var dockTab: DockTab? {
        switch self {
        case .dockJournal: return .journal
        case .dockCalendar: return .calendar
        case .dockPenguin: return .penguin
        case .dockShelf: return .shelf
        default: return nil
        }
    }
}

struct FlightItem: Identifiable {
    let id: UUID
    let assetName: String
    let start: CGPoint
    let end: CGPoint
    let size: CGFloat
    let duration: TimeInterval
    let arcLift: CGFloat
    let spinDegrees: Double
    let delay: TimeInterval
    let targetDockTab: DockTab?
}

@MainActor
@Observable
final class FlightCoordinator {
    private(set) var activeFlights: [FlightItem] = []
    private(set) var anchors: [FlightAnchorID: CGPoint] = [:]
    private(set) var bouncingDockTab: DockTab?
    private(set) var dockBounceNonce: Int = 0

    @ObservationIgnored private var arrivalHandlers: [UUID: () -> Void] = [:]

    func registerAnchors(_ updated: [FlightAnchorID: CGPoint]) {
        for (key, value) in updated {
            anchors[key] = value
        }
    }

    func registerAnchor(_ id: FlightAnchorID, point: CGPoint) {
        anchors[id] = point
    }

    func anchorPoint(for id: FlightAnchorID) -> CGPoint? {
        anchors[id]
    }

    func launchFish(
        from start: CGPoint,
        to end: CGPoint,
        count: Int = 1,
        onArrive: (() -> Void)? = nil
    ) {
        let clampedCount = min(max(count, 1), 6)
        if UIAccessibility.isReduceMotionEnabled || PeelHaptics.isQuietMode {
            onArrive?()
            return
        }

        for index in 0..<clampedCount {
            let id = UUID()
            let jitterX = CGFloat(index - clampedCount / 2) * 8
            let item = FlightItem(
                id: id,
                assetName: UIStickerAsset.badgeFishCoin.rawValue,
                start: CGPoint(x: start.x + jitterX, y: start.y),
                end: end,
                size: 28,
                duration: 0.62,
                arcLift: 92 + CGFloat(index) * 14,
                spinDegrees: index.isMultiple(of: 2) ? 24 : -24,
                delay: Double(index) * 0.075,
                targetDockTab: nil
            )
            if index == clampedCount - 1, let onArrive {
                arrivalHandlers[id] = onArrive
            }
            activeFlights.append(item)
        }
    }

    func launchFish(
        from startAnchor: FlightAnchorID,
        to endAnchor: FlightAnchorID = .fishChip,
        count: Int = 1,
        onArrive: (() -> Void)? = nil
    ) {
        guard let start = anchors[startAnchor], let end = anchors[endAnchor] else {
            onArrive?()
            return
        }
        launchFish(from: start, to: end, count: count, onArrive: onArrive)
    }

    func launchSticker(
        asset: String,
        from start: CGPoint,
        to end: CGPoint,
        size: CGFloat = 48,
        targetDockTab: DockTab? = nil,
        onArrive: (() -> Void)? = nil
    ) {
        if UIAccessibility.isReduceMotionEnabled || PeelHaptics.isQuietMode {
            if let tab = targetDockTab {
                triggerDockBounce(tab)
            }
            onArrive?()
            return
        }

        let id = UUID()
        let item = FlightItem(
            id: id,
            assetName: asset,
            start: start,
            end: end,
            size: size,
            duration: 0.68,
            arcLift: 110,
            spinDegrees: -16,
            delay: 0,
            targetDockTab: targetDockTab
        )
        if let onArrive {
            arrivalHandlers[id] = onArrive
        }
        activeFlights.append(item)
    }

    func launchSticker(
        asset: String,
        from startAnchor: FlightAnchorID,
        to endAnchor: FlightAnchorID = .dockJournal,
        size: CGFloat = 48,
        onArrive: (() -> Void)? = nil
    ) {
        guard let start = anchors[startAnchor], let end = anchors[endAnchor] else {
            if let tab = endAnchor.dockTab {
                triggerDockBounce(tab)
            }
            onArrive?()
            return
        }
        launchSticker(
            asset: asset,
            from: start,
            to: end,
            size: size,
            targetDockTab: endAnchor.dockTab,
            onArrive: onArrive
        )
    }

    func triggerDockBounce(_ tab: DockTab) {
        bouncingDockTab = tab
        dockBounceNonce += 1
        let capturedNonce = dockBounceNonce
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(360))
            guard self.dockBounceNonce == capturedNonce else { return }
            self.bouncingDockTab = nil
        }
    }

    fileprivate func completeFlight(_ item: FlightItem) {
        activeFlights.removeAll { $0.id == item.id }
        if let tab = item.targetDockTab {
            triggerDockBounce(tab)
            PeelHaptics.soft(intensity: 0.55)
        }
        if let handler = arrivalHandlers.removeValue(forKey: item.id) {
            handler()
        }
    }
}

struct PeelFlightOverlay: View {
    let coordinator: FlightCoordinator

    var body: some View {
        ZStack {
            ForEach(coordinator.activeFlights) { item in
                FlyingArcItemView(item: item) {
                    coordinator.completeFlight(item)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingArcItemView: View {
    let item: FlightItem
    let onFinish: () -> Void

    @State private var progress: CGFloat = 0
    @State private var started = false

    private var controlPoint: CGPoint {
        let midX = (item.start.x + item.end.x) * 0.5
        let topY = min(item.start.y, item.end.y) - item.arcLift
        return CGPoint(x: midX, y: topY)
    }

    var body: some View {
        StickerArtwork(name: item.assetName, label: "", tint: Palette.butterSoft)
            .frame(width: item.size, height: item.size)
            .shadow(color: Palette.shadow.opacity(0.22), radius: 6, x: 0, y: 4)
            .modifier(
                BezierFlightModifier(
                    progress: progress,
                    start: item.start,
                    control: controlPoint,
                    end: item.end,
                    spinDegrees: item.spinDegrees
                )
            )
            .opacity(started ? 1 : 0)
            .task {
                if item.delay > 0 {
                    try? await Task.sleep(for: .seconds(item.delay))
                }
                guard !Task.isCancelled else { return }
                started = true
                withAnimation(.timingCurve(0.22, 0.85, 0.35, 1.0, duration: item.duration)) {
                    progress = 1
                }
                try? await Task.sleep(for: .seconds(item.duration + 0.03))
                guard !Task.isCancelled else { return }
                onFinish()
            }
    }
}

private struct BezierFlightModifier: ViewModifier, Animatable {
    var progress: CGFloat
    let start: CGPoint
    let control: CGPoint
    let end: CGPoint
    let spinDegrees: Double

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = min(max(progress, 0), 1)
        let inv = 1 - t
        let x = inv * inv * start.x + 2 * inv * t * control.x + t * t * end.x
        let y = inv * inv * start.y + 2 * inv * t * control.y + t * t * end.y
        let scale: CGFloat = t < 0.5
            ? (0.86 + (t / 0.5) * 0.34)
            : (1.20 - ((t - 0.5) / 0.5) * 0.54)
        let opacity: Double = t > 0.86 ? Double((1 - t) / 0.14) : 1.0
        let angle = sin(Double(t) * .pi) * spinDegrees

        content
            .scaleEffect(scale)
            .rotationEffect(.degrees(angle))
            .opacity(opacity)
            .position(x: x, y: y)
    }
}

struct FlightAnchorPreferenceKey: PreferenceKey {
    static var defaultValue: [FlightAnchorID: CGPoint] = [:]

    static func reduce(value: inout [FlightAnchorID: CGPoint], nextValue: () -> [FlightAnchorID: CGPoint]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func flightAnchor(_ id: FlightAnchorID) -> some View {
        background(
            GeometryReader { proxy in
                let frame = proxy.frame(in: .named(PeelFlightSpace.name))
                Color.clear
                    .preference(
                        key: FlightAnchorPreferenceKey.self,
                        value: [id: CGPoint(x: frame.midX, y: frame.midY)]
                    )
            }
        )
    }
}
