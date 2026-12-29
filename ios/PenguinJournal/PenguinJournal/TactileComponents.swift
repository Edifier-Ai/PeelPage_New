import PenguinCore
import SwiftUI
import UIKit

// MARK: - PaperGrainOverlay

struct PaperGrainOverlay: View {
    var opacity: Double = 0.055
    var seed: UInt64 = 0x5045_454C
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let tile = UIImage(named: "paper_grain_tile") {
                Image(uiImage: tile)
                    .resizable(resizingMode: .tile)
                    .opacity(colorScheme == .dark ? opacity * 0.7 : opacity)
                    .blendMode(colorScheme == .dark ? .screen : .multiply)
            } else {
                Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { context, size in
                    guard size.width > 1, size.height > 1 else { return }
                    let area = size.width * size.height
                    let speckleCount = min(max(Int(area / 1_400), 36), 240)
                    let fiberCount = min(max(Int(area / 7_500), 8), 44)
                    let baseColor = colorScheme == .dark ? Palette.stickerWhite : Palette.woodDark
                    let softColor = colorScheme == .dark ? Palette.paperCream : Palette.stitchLine

                    var rng = SplitMix64(seed: seed)

                    for _ in 0..<speckleCount {
                        let x = rng.nextUnit() * size.width
                        let y = rng.nextUnit() * size.height
                        let radius = 0.45 + rng.nextUnit() * 0.95
                        let alpha = opacity * (0.45 + rng.nextUnit() * 0.95)
                        let rect = CGRect(x: x, y: y, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(baseColor.opacity(alpha)))
                    }

                    for _ in 0..<fiberCount {
                        let x0 = rng.nextUnit() * size.width
                        let y0 = rng.nextUnit() * size.height
                        let angle = rng.nextUnit() * .pi * 2
                        let len = 4.0 + rng.nextUnit() * 9.0
                        let curve = (rng.nextUnit() - 0.5) * 3.0
                        let x1 = x0 + cos(angle) * len
                        let y1 = y0 + sin(angle) * len
                        let cx = (x0 + x1) * 0.5 - sin(angle) * curve
                        let cy = (y0 + y1) * 0.5 + cos(angle) * curve
                        var fiber = Path()
                        fiber.move(to: CGPoint(x: x0, y: y0))
                        fiber.addQuadCurve(to: CGPoint(x: x1, y: y1), control: CGPoint(x: cx, y: cy))
                        let alpha = opacity * (0.55 + rng.nextUnit() * 0.7)
                        context.stroke(fiber, with: .color(softColor.opacity(alpha)), lineWidth: 0.65)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextUnit() -> CGFloat {
        let value = nextUInt64() >> 11
        return CGFloat(Double(value) / Double(1 << 53))
    }
}

// MARK: - DeckledPaperCard

struct DeckledPaperShape: Shape {
    var amplitude: CGFloat = 1.8
    var segmentLength: CGFloat = 13
    var seed: Int = 7

    func path(in rect: CGRect) -> Path {
        guard rect.width > 8, rect.height > 8 else {
            return Path(roundedRect: rect, cornerRadius: 8)
        }

        let inset = min(amplitude + 0.5, min(rect.width, rect.height) * 0.08)
        let inner = rect.insetBy(dx: inset, dy: inset)

        func jitter(edge: Int, index: Int) -> CGFloat {
            let phase = Double((index + 1) * 37 + edge * 131 + seed * 19)
            let wave = sin(phase * 0.73) * 0.62 + cos(phase * 1.41) * 0.38
            return CGFloat(wave) * amplitude
        }

        let hSteps = max(4, Int(inner.width / max(segmentLength, 6)))
        let vSteps = max(4, Int(inner.height / max(segmentLength, 6)))

        var points: [CGPoint] = []
        points.reserveCapacity((hSteps + vSteps) * 2 + 4)

        // Top edge (left -> right)
        for i in 0...hSteps {
            let t = CGFloat(i) / CGFloat(hSteps)
            let x = inner.minX + inner.width * t
            let edgeFactor: CGFloat = (i == 0 || i == hSteps) ? 0.35 : 1.0
            let y = inner.minY + jitter(edge: 0, index: i) * edgeFactor
            points.append(CGPoint(x: x, y: y))
        }

        // Right edge (top -> bottom)
        for i in 1...vSteps {
            let t = CGFloat(i) / CGFloat(vSteps)
            let edgeFactor: CGFloat = (i == vSteps) ? 0.35 : 1.0
            let x = inner.maxX + jitter(edge: 1, index: i) * edgeFactor
            let y = inner.minY + inner.height * t
            points.append(CGPoint(x: x, y: y))
        }

        // Bottom edge (right -> left)
        for i in 1...hSteps {
            let t = CGFloat(i) / CGFloat(hSteps)
            let edgeFactor: CGFloat = (i == hSteps) ? 0.35 : 1.0
            let x = inner.maxX - inner.width * t
            let y = inner.maxY + jitter(edge: 2, index: i) * edgeFactor
            points.append(CGPoint(x: x, y: y))
        }

        // Left edge (bottom -> top)
        for i in 1..<vSteps {
            let t = CGFloat(i) / CGFloat(vSteps)
            let x = inner.minX + jitter(edge: 3, index: i)
            let y = inner.maxY - inner.height * t
            points.append(CGPoint(x: x, y: y))
        }

        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        let startMid = CGPoint(x: (last.x + first.x) * 0.5, y: (last.y + first.y) * 0.5)
        path.move(to: startMid)
        for i in points.indices {
            let current = points[i]
            let next = points[(i + 1) % points.count]
            let mid = CGPoint(x: (current.x + next.x) * 0.5, y: (current.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, control: current)
        }
        path.closeSubpath()
        return path
    }
}

struct DeckledPaperCard<Content: View>: View {
    var fill: Color = Palette.paperCream
    var padding: EdgeInsets = EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)
    var grainOpacity: Double = 0.055
    var seed: Int = 7
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = DeckledPaperShape(amplitude: 1.9, segmentLength: 13, seed: seed)
        content()
            .padding(padding)
            .background {
                ZStack {
                    shape.fill(fill)
                    PaperGrainOverlay(opacity: grainOpacity, seed: UInt64(abs(seed) &+ 101))
                        .clipShape(shape)
                    shape.stroke(Palette.stitchLine.opacity(0.45), lineWidth: 0.85)
                }
                .shadow(color: Palette.shadow.opacity(0.14), radius: 10, x: 0, y: 4)
                .shadow(color: Palette.shadow.opacity(0.05), radius: 2, x: 0, y: 1)
            }
    }
}

// MARK: - WashiTapeStrip

enum WashiTapeStyle: Hashable, CaseIterable {
    case sageGrid
    case lavender
    case butter
    case coral
    case wood

    var baseColor: Color {
        switch self {
        case .sageGrid: return Palette.waxSage
        case .lavender: return Palette.lavender
        case .butter: return Palette.cottageGlow
        case .coral: return Palette.coral
        case .wood: return Palette.woodWarm
        }
    }

    var defaultOpacity: Double {
        switch self {
        case .sageGrid: return 0.62
        case .lavender: return 0.56
        case .butter: return 0.78
        case .coral: return 0.54
        case .wood: return 0.68
        }
    }
}

struct TornTapeShape: Shape {
    var toothWidth: CGFloat = 4.5
    var toothCount: Int = 5

    func path(in rect: CGRect) -> Path {
        let teeth = max(2, toothCount)
        let tw = min(toothWidth, rect.width * 0.14)
        let step = rect.height / CGFloat(teeth * 2)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tw * 0.4, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tw * 0.4, y: rect.minY))

        // Right torn zigzag edge
        for i in 0..<(teeth * 2) {
            let y = rect.minY + step * CGFloat(i + 1)
            let x = (i % 2 == 0) ? rect.maxX : (rect.maxX - tw)
            path.addLine(to: CGPoint(x: x, y: y))
        }

        path.addLine(to: CGPoint(x: rect.minX + tw * 0.4, y: rect.maxY))

        // Left torn zigzag edge (bottom -> top)
        for i in stride(from: teeth * 2 - 1, through: 0, by: -1) {
            let y = rect.minY + step * CGFloat(i)
            let x = (i % 2 == 0) ? rect.minX : (rect.minX + tw)
            path.addLine(to: CGPoint(x: x, y: y))
        }

        path.closeSubpath()
        return path
    }
}

struct WashiTapeStrip: View {
    var style: WashiTapeStyle = .sageGrid
    var width: CGFloat? = 96
    var height: CGFloat = 24
    var rotationDegrees: Double = 0
    var opacity: Double? = nil
    var label: String? = nil

    var body: some View {
        let shape = TornTapeShape(toothWidth: 4.5, toothCount: max(3, Int(height / 6)))
        let fillAlpha = opacity ?? style.defaultOpacity

        ZStack {
            shape
                .fill(style.baseColor.opacity(fillAlpha))

            Canvas { context, size in
                switch style {
                case .sageGrid:
                    let step: CGFloat = 8
                    var grid = Path()
                    var x: CGFloat = step * 0.5
                    while x < size.width {
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                        x += step
                    }
                    var y: CGFloat = step * 0.5
                    while y < size.height {
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                        y += step
                    }
                    context.stroke(grid, with: .color(Palette.stickerWhite.opacity(0.45)), lineWidth: 0.75)

                case .lavender, .coral:
                    var weave = Path()
                    var x: CGFloat = -size.height
                    while x < size.width + size.height {
                        weave.move(to: CGPoint(x: x, y: size.height))
                        weave.addLine(to: CGPoint(x: x + size.height * 0.65, y: 0))
                        x += 10
                    }
                    context.stroke(weave, with: .color(Palette.stickerWhite.opacity(0.22)), lineWidth: 0.7)

                case .butter, .wood:
                    var lines = Path()
                    var y: CGFloat = 4
                    while y < size.height {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y))
                        y += 5
                    }
                    context.stroke(lines, with: .color(Palette.stickerWhite.opacity(0.24)), lineWidth: 0.6)
                }
            }
            .clipShape(shape)

            shape
                .stroke(Palette.stickerWhite.opacity(0.32), lineWidth: 0.6)

            if let label {
                Text(label)
                    .font(PeelTypography.body(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 12)
            }
        }
        .frame(width: width, height: height)
        .shadow(color: Palette.shadow.opacity(0.11), radius: 2.5, x: 0, y: 1.5)
        .rotationEffect(.degrees(rotationDegrees))
    }
}

// MARK: - WashiSegmentBar

enum WashiSegmentStyle {
    /// Hand-torn colored washi tape strips side-by-side (e.g. Calendar Moods/Stickers/Photos).
    case washiTape
    /// Hanging wooden plaques with twine strings & cream eyelet tag for active tab (e.g. Sticker Stall).
    case woodTag
    /// Warm cotton cream pill switcher with sliding inner paper tab (e.g. Home Pages/Timeline).
    case paperPill
}

struct WashiSegmentItem<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var tapeStyle: WashiTapeStyle? = nil

    var id: Value { value }
}

struct WashiSegmentBar<SelectionValue: Hashable>: View {
    @Binding var selection: SelectionValue
    let items: [WashiSegmentItem<SelectionValue>]
    var style: WashiSegmentStyle = .washiTape
    var quietMode: Bool? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace
    @Namespace private var compactPillNamespace

    private var effectiveQuietMode: Bool {
        quietMode ?? PeelHaptics.isQuietMode
    }

    var body: some View {
        switch style {
        case .washiTape:
            washiTapeRow
        case .woodTag:
            woodTagRow
        case .paperPill:
            paperPillRow
        }
    }

    private func select(_ value: SelectionValue) {
        guard selection != value else { return }
        PeelHaptics.selection(quietMode: effectiveQuietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: effectiveQuietMode) {
            selection = value
        }
    }

    private func defaultTapeStyle(at index: Int) -> WashiTapeStyle {
        let cycle: [WashiTapeStyle] = [.lavender, .butter, .sageGrid, .coral]
        return cycle[index % cycle.count]
    }

    private var washiTapeRow: some View {
        HStack(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let isSelected = selection == item.value
                let tape = item.tapeStyle ?? defaultTapeStyle(at: index)
                Button {
                    select(item.value)
                } label: {
                    WashiTapeStrip(
                        style: tape,
                        width: nil,
                        height: 36,
                        rotationDegrees: isSelected ? 0 : (index.isMultiple(of: 2) ? -0.8 : 0.8),
                        opacity: isSelected ? min(tape.defaultOpacity + 0.24, 0.92) : tape.defaultOpacity * 0.65,
                        label: item.title
                    )
                    .overlay(alignment: .bottom) {
                        if isSelected {
                            Capsule()
                                .fill(Palette.ink.opacity(0.6))
                                .frame(width: 24, height: 2.2)
                                .offset(y: -4)
                        }
                    }
                    .scaleEffect(isSelected ? 1.03 : 0.98)
                    .offset(y: isSelected ? -1.5 : 0)
                    .shadow(color: Palette.shadow.opacity(isSelected ? 0.16 : 0.05), radius: isSelected ? 5 : 2, x: 0, y: isSelected ? 3 : 1)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var woodTagRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.element.id) { _, item in
                    let isSelected = selection == item.value
                    Button {
                        select(item.value)
                    } label: {
                        VStack(spacing: 0) {
                            TwineHangerShape()
                                .stroke(Palette.woodDark.opacity(0.65), lineWidth: 1.2)
                                .frame(width: 34, height: 10)
                                .opacity(isSelected ? 0.25 : 0.9)

                            Group {
                                if isSelected {
                                    HStack(spacing: 5) {
                                        Text(item.title)
                                            .font(PeelTypography.body(size: 14, weight: .bold))
                                            .foregroundStyle(Palette.ink)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                        Circle()
                                            .strokeBorder(Palette.woodDark.opacity(0.75), lineWidth: 1.5)
                                            .background(Circle().fill(Palette.canvas))
                                            .frame(width: 7, height: 7)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 34)
                                    .background(Palette.paperCream, in: PriceTagShape())
                                    .overlay(PriceTagShape().stroke(Palette.lavender.opacity(0.75), lineWidth: 1.5))
                                    .shadow(color: Palette.shadow.opacity(0.18), radius: 5, x: 0, y: 2.5)
                                } else {
                                    Text(item.title)
                                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                        .foregroundStyle(Palette.ink)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 34)
                                        .background(
                                            LinearGradient(
                                                colors: [Palette.woodWarm, Palette.woodWarm.opacity(0.84)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(Palette.woodDark.opacity(0.55), lineWidth: 1.1)
                                        )
                                        .shadow(color: Palette.shadow.opacity(0.14), radius: 3, x: 0, y: 2)
                                }
                            }
                        }
                        .frame(minWidth: 56, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }

    private var paperPillRow: some View {
        ViewThatFits(in: .horizontal) {
            paperPillContainer(fixedLabels: true, namespace: pillNamespace)
                .fixedSize(horizontal: true, vertical: false)
            paperPillContainer(fixedLabels: false, namespace: compactPillNamespace)
        }
        .layoutPriority(1)
    }

    private func paperPillContainer(fixedLabels: Bool, namespace: Namespace.ID) -> some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isSelected = selection == item.value
                Button {
                    select(item.value)
                } label: {
                    Group {
                        if fixedLabels {
                            Text(item.title)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        } else {
                            Text(item.title)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        }
                    }
                    .font(PeelTypography.body(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                    .padding(.horizontal, fixedLabels ? 11 : 8)
                    .frame(minWidth: 44, minHeight: 36)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Palette.paperCream)
                                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.8))
                                .shadow(color: Palette.shadow.opacity(0.12), radius: 3, x: 0, y: 1.5)
                                .matchedGeometryEffect(id: "peel.washi.pill.active", in: namespace)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.elevated, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.line.opacity(0.8), lineWidth: 0.8))
    }
}

private struct TwineHangerShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 3, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.maxY))
        return path
    }
}

private struct PriceTagShape: Shape {
    func path(in rect: CGRect) -> Path {
        let chamfer = min(9, rect.height * 0.28)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 6, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - chamfer, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - chamfer, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + 6, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - 6), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + 6))
        path.addQuadCurve(to: CGPoint(x: rect.minX + 6, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - StitchedPillButton

enum StitchedPillRole {
    case primary
    case sage
    case warm
    case cream
    case danger

    var fillColor: Color {
        fillColor(for: .light)
    }

    func fillColor(for colorScheme: ColorScheme) -> Color {
        switch self {
        case .primary:
            return colorScheme == .dark
                ? Color(red: 0.431, green: 0.361, blue: 0.600)
                : Color(red: 0.478, green: 0.408, blue: 0.667)
        case .sage:
            return colorScheme == .dark
                ? Color(red: 0.310, green: 0.416, blue: 0.318)
                : Color(red: 0.345, green: 0.467, blue: 0.353)
        case .warm:
            return Palette.woodWarm
        case .cream:
            return Palette.paperCream
        case .danger:
            return Color(red: 0.725, green: 0.353, blue: 0.306)
        }
    }

    var foregroundColor: Color {
        switch self {
        case .cream, .warm: return Palette.ink
        case .primary, .sage, .danger: return Palette.stickerWhite
        }
    }

    var stitchColor: Color {
        switch self {
        case .cream: return Palette.stitchLine
        case .warm: return Palette.woodDark.opacity(0.55)
        case .primary, .sage, .danger: return Palette.stickerWhite.opacity(0.65)
        }
    }
}

struct StitchedPillButtonStyle: ButtonStyle {
    var role: StitchedPillRole = .primary
    var fullWidth: Bool = false
    var compact: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let pressAnimation = PeelMotion.animation(
            PeelMotion.snappy,
            reduceMotion: reduceMotion,
            quietMode: PeelHaptics.isQuietMode
        )

        configuration.label
            .font(PeelTypography.body(size: compact ? 14.5 : 16.5, weight: .semibold))
            .foregroundStyle(role.foregroundColor)
            .lineLimit(compact && !fullWidth ? 1 : 2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.72)
            .padding(.horizontal, compact ? 13 : 20)
            .padding(.vertical, compact ? 9 : 11)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minHeight: 44)
            .background {
                Capsule()
                    .fill(role.fillColor(for: colorScheme))
                    .overlay {
                        Capsule()
                            .inset(by: 3.5)
                            .strokeBorder(
                                role.stitchColor,
                                style: StrokeStyle(lineWidth: 1.15, lineCap: .round, dash: [4.5, 3])
                            )
                    }
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                role == .cream ? Palette.stitchLine.opacity(0.65) : Palette.ink.opacity(0.10),
                                lineWidth: 0.85
                            )
                    }
                    .shadow(
                        color: Palette.shadow.opacity(configuration.isPressed ? 0.08 : 0.20),
                        radius: configuration.isPressed ? 2 : 7,
                        x: 0,
                        y: configuration.isPressed ? 1 : 3.5
                    )
            }
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .offset(y: configuration.isPressed ? 1.5 : 0)
            .animation(pressAnimation, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed {
                    PeelHaptics.soft()
                }
            }
    }
}

struct StitchedPillButton<Label: View>: View {
    var role: StitchedPillRole = .primary
    var fullWidth: Bool = false
    var compact: Bool = false
    var leadingSticker: String? = nil
    var trailingSticker: String? = nil
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            if leadingSticker != nil || trailingSticker != nil {
                HStack(spacing: 6) {
                    if let leadingSticker {
                        StickerArtwork(name: leadingSticker, label: "", tint: Palette.butterSoft)
                            .frame(width: 20, height: 20)
                    }
                    label()
                    if let trailingSticker {
                        StickerArtwork(name: trailingSticker, label: "", tint: Palette.butterSoft)
                            .frame(width: 20, height: 20)
                    }
                }
            } else {
                label()
            }
        }
        .buttonStyle(StitchedPillButtonStyle(role: role, fullWidth: fullWidth, compact: compact))
    }
}

extension StitchedPillButton where Label == AnyView {
    init(
        _ title: String,
        role: StitchedPillRole = .primary,
        fullWidth: Bool = false,
        compact: Bool = false,
        leadingSticker: String? = nil,
        trailingSticker: String? = nil,
        action: @escaping () -> Void
    ) {
        self.role = role
        self.fullWidth = fullWidth
        self.compact = compact
        self.leadingSticker = nil
        self.trailingSticker = nil
        self.action = action
        self.label = {
            AnyView(
                HStack(spacing: 6) {
                    if let leadingSticker {
                        StickerArtwork(name: leadingSticker, label: "", tint: Palette.butterSoft)
                            .frame(width: 20, height: 20)
                    }
                    Text(title)
                        .minimumScaleFactor(0.72)
                    if let trailingSticker {
                        StickerArtwork(name: trailingSticker, label: "", tint: Palette.butterSoft)
                            .frame(width: 20, height: 20)
                    }
                }
            )
        }
    }
}

// MARK: - WaxSealBadge

struct WaxSealShape: Shape {
    var lobes: Int = 12
    var waviness: CGFloat = 0.055

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let baseRadius = min(rect.width, rect.height) * 0.455
        let steps = max(48, lobes * 8)

        var path = Path()
        for i in 0...steps {
            let theta = (Double(i) / Double(steps)) * .pi * 2
            let primary = sin(theta * Double(lobes)) * Double(waviness)
            let organic = cos(theta * 3.0 + 0.7) * Double(waviness * 0.42)
            let r = baseRadius * CGFloat(1.0 + primary + organic)
            let pt = CGPoint(x: center.x + cos(theta) * r, y: center.y + sin(theta) * r)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}

struct WaxSealBadge: View {
    let title: String
    var tint: Color = Palette.waxSage
    var useCustomTintOnly: Bool = false
    var size: CGFloat = 80
    var rotationDegrees: Double = 6

    var body: some View {
        let seal = WaxSealShape()
        ZStack {
            if !useCustomTintOnly, let sealImage = UIImage(named: "obj_wax_seal") {
                Image(uiImage: sealImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
            } else {
                seal
                    .fill(tint)
                    .overlay {
                        seal
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Palette.stickerWhite.opacity(0.32),
                                        Color.clear,
                                        Palette.ink.opacity(0.24)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .overlay {
                        seal
                            .stroke(Palette.ink.opacity(0.22), lineWidth: 1.1)
                    }

                Circle()
                    .strokeBorder(Palette.stickerWhite.opacity(0.38), lineWidth: 1.4)
                    .frame(width: size * 0.72, height: size * 0.72)

                Circle()
                    .strokeBorder(Palette.ink.opacity(0.20), lineWidth: 1.0)
                    .frame(width: size * 0.66, height: size * 0.66)
            }

            Text(title)
                .font(PeelTypography.handwritten(size: max(11, size * 0.185), relativeTo: .caption, uiStyle: .caption1, fallbackWeight: .bold))
                .foregroundStyle(Palette.stickerWhite)
                .multilineTextAlignment(.center)
                .lineSpacing(-1.5)
                .minimumScaleFactor(0.65)
                .shadow(color: Color.black.opacity(0.30), radius: 1, x: 0, y: 1)
                .padding(size * 0.19)
        }
        .frame(width: size, height: size)
        .shadow(color: Palette.shadow.opacity(0.24), radius: 6, x: 0, y: 3.5)
        .rotationEffect(.degrees(rotationDegrees))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.replacingOccurrences(of: "\n", with: " "))
    }
}

// MARK: - Unified Asset Category Taxonomy & Badges

enum AssetCategoryKind: String, CaseIterable, Sendable {
    case sticker
    case fish
    case food
    case outfit
    case decor
    case keepsake
    case consumable
    case bundle
    case postcard

    var titleKey: String {
        "badge.kind.\(rawValue)"
    }

    var symbolName: String {
        switch self {
        case .sticker: return "seal.fill"
        case .fish: return "fish.fill"
        case .food: return "cup.and.saucer.fill"
        case .outfit: return "tshirt.fill"
        case .decor: return "sofa.fill"
        case .keepsake: return "sparkles"
        case .consumable: return "wand.and.stars"
        case .bundle: return "gift.fill"
        case .postcard: return "envelope.fill"
        }
    }

    func palette(for colorScheme: ColorScheme) -> (fill: Color, border: Color, icon: Color) {
        let isDark = colorScheme == .dark
        switch self {
        case .sticker:
            return (Palette.lavenderSoft, Palette.lavender.opacity(isDark ? 0.72 : 0.65), Palette.lavender)
        case .fish:
            return (Palette.butterSoft, Palette.fish.opacity(isDark ? 0.72 : 0.80), isDark ? Palette.fish : Palette.woodDark)
        case .food:
            return (Palette.butterSoft, Palette.woodWarm.opacity(isDark ? 0.85 : 0.90), Palette.woodDark)
        case .outfit:
            return (Palette.coral.opacity(isDark ? 0.26 : 0.17), Palette.coral.opacity(isDark ? 0.72 : 0.65), Palette.coral)
        case .decor:
            return (Palette.sageSoft, Palette.waxSage.opacity(isDark ? 0.72 : 0.72), Palette.waxSage)
        case .keepsake:
            return (Palette.glacierSoft, Palette.polar.opacity(isDark ? 0.68 : 0.45), Palette.polar)
        case .consumable:
            return (Palette.lavenderSoft, Palette.lavender.opacity(isDark ? 0.72 : 0.65), Palette.lavender)
        case .bundle:
            return (Palette.coral.opacity(isDark ? 0.26 : 0.17), Palette.coral.opacity(isDark ? 0.72 : 0.65), Palette.coral)
        case .postcard:
            return (Palette.glacierSoft, Palette.polar.opacity(isDark ? 0.68 : 0.45), Palette.polar)
        }
    }

    static func from(shopItem: ShopItem) -> AssetCategoryKind {
        switch shopItem.kind {
        case .food:
            return .food
        case .outfit:
            return .outfit
        case .consumable, .gacha:
            return .consumable
        case .bundle:
            return .bundle
        case .decor:
            if RoomLayoutHelper.slot(for: shopItem) == .keepsake
                || shopItem.id == ProPerks.monthlyGiftItemID
                || shopItem.id == "item_aurora_snow_charm" {
                return .keepsake
            }
            return .decor
        }
    }

    static func from(gachaEntry: GachaPoolEntry, catalogItems: [ShopItem]) -> AssetCategoryKind {
        let canonical = GachaEngine.canonicalPrizeID(gachaEntry.id)
        if let direct = catalogItems.first(where: { $0.id == canonical }) {
            return from(shopItem: direct)
        }
        if let rewardID = gachaEntry.rewardShopItemID,
           let fallback = catalogItems.first(where: { $0.id == rewardID }) {
            return from(shopItem: fallback)
        }
        if gachaEntry.assetKey.hasPrefix("stk_outfit_") { return .outfit }
        if gachaEntry.assetKey.hasPrefix("stk_decor_") { return .decor }
        return .keepsake
    }

    static func slotTitleKey(for shopItem: ShopItem) -> String? {
        if shopItem.kind == .decor, let slot = RoomLayoutHelper.slot(for: shopItem) {
            return "world.decor.slot.\(slot.rawValue)"
        }
        if shopItem.kind == .outfit, let meta = PenguinOutfitMetadata.parse(from: shopItem.metadataJSON) {
            return "penguin.slot.\(meta.slot.rawValue)"
        }
        return nil
    }
}

struct AssetCategoryBadge: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    let kind: AssetCategoryKind
    var compact: Bool = false

    var body: some View {
        let colors = kind.palette(for: colorScheme)
        HStack(spacing: compact ? 3 : 4) {
            Image(systemName: kind.symbolName)
                .font(.system(size: compact ? 8.5 : 10, weight: .bold))
                .foregroundStyle(colors.icon)
            Text(app.text(kind.titleKey))
                .font(PeelTypography.body(size: compact ? 10 : 11, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 2.5 : 3.5)
        .background(colors.fill, in: Capsule())
        .overlay(Capsule().strokeBorder(colors.border, lineWidth: compact ? 0.85 : 0.95))
    }
}

struct LabeledGiftTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let assetKey: String
    let kind: AssetCategoryKind
    let caption: String
    var artworkSize: CGFloat = 60
    var tiltDegrees: Double = 0
    var captionIsNumeric: Bool = false

    var body: some View {
        let colors = kind.palette(for: colorScheme)
        let cardFill = colorScheme == .dark ? Palette.elevated : Palette.paperCream

        VStack(spacing: 8) {
            HStack {
                AssetCategoryBadge(kind: kind, compact: false)
                Spacer(minLength: 0)
            }

            ZStack {
                Circle()
                    .fill(colors.fill.opacity(colorScheme == .dark ? 0.72 : 0.85))
                    .frame(width: artworkSize + 14, height: artworkSize + 14)

                StickerArtwork(name: assetKey, label: caption, tint: colors.fill)
                    .frame(width: artworkSize, height: artworkSize)
                    .rotationEffect(.degrees(tiltDegrees))
                    .shadow(color: Palette.shadow.opacity(0.14), radius: 4, x: 0, y: 2)
            }
            .padding(.vertical, 2)

            Text(caption)
                .font(
                    captionIsNumeric
                        ? PeelTypography.fishDigits(size: 16, weight: .bold)
                        : PeelTypography.body(size: 14.5, weight: .bold)
                )
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(11)
        .frame(maxWidth: .infinity)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.75), style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))
        )
        .shadow(color: Palette.shadow.opacity(0.10), radius: 6, x: 0, y: 3)
    }
}

struct CompactRewardChip: View {
    @Environment(\.colorScheme) private var colorScheme
    let assetKey: String
    let kind: AssetCategoryKind
    let label: String
    var owned: Bool = false

    var body: some View {
        let colors = kind.palette(for: colorScheme)
        let cardFill = colorScheme == .dark ? Palette.elevated : Palette.paperCream

        HStack(spacing: 7) {
            StickerArtwork(name: assetKey, label: label, tint: colors.fill)
                .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                AssetCategoryBadge(kind: kind, compact: true)
                Text(label)
                    .font(PeelTypography.body(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }

            if owned {
                StationeryCheckBadgeIcon(checked: true, style: .sage, size: 13)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 0.9)
        )
    }
}
