import SwiftUI

struct StationeryCircleChrome: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 36
    var fill: Color? = nil
    var borderColor: Color? = nil

    func body(content: Content) -> some View {
        let baseFill = fill ?? Palette.paperCream
        let stroke = borderColor ?? Palette.stitchLine.opacity(colorScheme == .dark ? 0.65 : 0.78)
        let highlightOpacity = colorScheme == .dark ? 0.14 : 0.72

        content
            .frame(width: size, height: size)
            .background {
                ZStack {
                    Circle().fill(baseFill)
                    Circle().fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.36),
                                Color.clear,
                                Palette.woodDark.opacity(colorScheme == .dark ? 0.16 : 0.05)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                Circle()
                    .inset(by: 1)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(highlightOpacity),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.9
                    )
            }
            .overlay {
                Circle().strokeBorder(stroke, lineWidth: 1)
            }
            .shadow(
                color: Palette.shadow.opacity(colorScheme == .dark ? 0.28 : 0.12),
                radius: 3.5,
                x: 0,
                y: 1.8
            )
    }
}

extension View {
    func stationeryCircleChrome(
        size: CGFloat = 36,
        fill: Color? = nil,
        borderColor: Color? = nil
    ) -> some View {
        modifier(StationeryCircleChrome(size: size, fill: fill, borderColor: borderColor))
    }
}

struct StationeryGearIcon: View {
    var side: CGFloat = 23
    var tiltDegrees: Double = -6

    var body: some View {
        Canvas { context, size in
            let w = min(size.width, size.height)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let teeth = 8
            let outerR = w * 0.415
            let valleyR = w * 0.312

            func gearPath(scale: CGFloat) -> Path {
                var path = Path()
                let totalSteps = teeth * 4
                let rOut = outerR * scale
                let rIn = valleyR * scale
                var pts: [CGPoint] = []
                pts.reserveCapacity(totalSteps)

                for step in 0..<totalSteps {
                    let frac = Double(step) / Double(totalSteps)
                    let angle = frac * .pi * 2.0 - .pi * 0.5
                    let phase = step % 4
                    let radius = (phase == 1 || phase == 2) ? rOut : rIn
                    let shift = phase == 1 ? -0.042 : (phase == 2 ? 0.042 : 0.0)
                    pts.append(CGPoint(
                        x: center.x + CGFloat(cos(angle + shift)) * radius,
                        y: center.y + CGFloat(sin(angle + shift)) * radius
                    ))
                }
                guard let first = pts.first, let last = pts.last else { return path }
                path.move(to: CGPoint(x: (last.x + first.x) * 0.5, y: (last.y + first.y) * 0.5))
                for idx in 0..<pts.count {
                    let curr = pts[idx]
                    let next = pts[(idx + 1) % pts.count]
                    let mid = CGPoint(x: (curr.x + next.x) * 0.5, y: (curr.y + next.y) * 0.5)
                    path.addQuadCurve(to: mid, control: curr)
                }
                path.closeSubpath()
                return path
            }

            let dieCut = gearPath(scale: 1.13)
            context.fill(dieCut, with: .color(Palette.stickerWhite))

            let cog = gearPath(scale: 0.965)
            context.fill(
                cog,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.77, green: 0.85, blue: 0.74),
                        Color(red: 0.54, green: 0.67, blue: 0.53)
                    ]),
                    startPoint: CGPoint(x: center.x - outerR, y: center.y - outerR),
                    endPoint: CGPoint(x: center.x + outerR, y: center.y + outerR)
                )
            )

            var sheen = Path()
            sheen.addArc(
                center: center,
                radius: valleyR * 0.86,
                startAngle: .degrees(205),
                endAngle: .degrees(305),
                clockwise: false
            )
            context.stroke(
                sheen,
                with: .color(Color.white.opacity(0.45)),
                style: StrokeStyle(lineWidth: max(0.85, w * 0.04), lineCap: .round)
            )

            context.stroke(
                cog,
                with: .color(Palette.woodWalnut.opacity(0.88)),
                style: StrokeStyle(lineWidth: max(1.05, w * 0.05), lineCap: .round, lineJoin: .round)
            )

            let bezelR = w * 0.21
            let bezel = Path(ellipseIn: CGRect(
                x: center.x - bezelR,
                y: center.y - bezelR,
                width: bezelR * 2,
                height: bezelR * 2
            ))
            context.fill(
                bezel,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.99, green: 0.93, blue: 0.75),
                        Color(red: 0.92, green: 0.78, blue: 0.51)
                    ]),
                    startPoint: CGPoint(x: center.x - bezelR, y: center.y - bezelR),
                    endPoint: CGPoint(x: center.x + bezelR, y: center.y + bezelR)
                )
            )
            context.stroke(
                bezel,
                with: .color(Palette.woodWalnut.opacity(0.78)),
                lineWidth: max(0.9, w * 0.04)
            )

            let rivetR = w * 0.095
            let rivet = Path(ellipseIn: CGRect(
                x: center.x - rivetR,
                y: center.y - rivetR,
                width: rivetR * 2,
                height: rivetR * 2
            ))
            context.fill(rivet, with: .color(Color(red: 0.99, green: 0.97, blue: 0.92)))
            context.stroke(
                rivet,
                with: .color(Palette.woodWalnut.opacity(0.68)),
                lineWidth: max(0.75, w * 0.032)
            )
        }
        .frame(width: side, height: side)
        .rotationEffect(.degrees(tiltDegrees))
        .shadow(color: Palette.shadow.opacity(0.18), radius: 2, x: 0, y: 1.2)
        .accessibilityHidden(true)
    }
}

struct StationerySparkleIcon: View {
    enum Style {
        case gold
        case lavender
        case sage
    }

    var style: Style = .gold
    var size: CGFloat = 14

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let colors = palette

            func fourPointStar(center: CGPoint, rx: CGFloat, ry: CGFloat, waist: CGFloat) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: center.x, y: center.y - ry))
                p.addQuadCurve(
                    to: CGPoint(x: center.x + rx, y: center.y),
                    control: CGPoint(x: center.x + rx * waist, y: center.y - ry * waist)
                )
                p.addQuadCurve(
                    to: CGPoint(x: center.x, y: center.y + ry),
                    control: CGPoint(x: center.x + rx * waist, y: center.y + ry * waist)
                )
                p.addQuadCurve(
                    to: CGPoint(x: center.x - rx, y: center.y),
                    control: CGPoint(x: center.x - rx * waist, y: center.y + ry * waist)
                )
                p.addQuadCurve(
                    to: CGPoint(x: center.x, y: center.y - ry),
                    control: CGPoint(x: center.x - rx * waist, y: center.y - ry * waist)
                )
                p.closeSubpath()
                return p
            }

            let mainCenter = CGPoint(x: w * 0.43, y: w * 0.56)
            let mainR = w * 0.37
            let mainStar = fourPointStar(center: mainCenter, rx: mainR * 0.92, ry: mainR, waist: 0.25)

            context.fill(
                mainStar,
                with: .linearGradient(
                    Gradient(colors: [colors.top, colors.bottom]),
                    startPoint: CGPoint(x: mainCenter.x - mainR, y: mainCenter.y - mainR),
                    endPoint: CGPoint(x: mainCenter.x + mainR, y: mainCenter.y + mainR)
                )
            )
            context.stroke(
                mainStar,
                with: .color(colors.outline),
                style: StrokeStyle(lineWidth: max(0.85, w * 0.068), lineCap: .round, lineJoin: .round)
            )

            let glintR = max(0.9, w * 0.075)
            context.fill(
                Path(ellipseIn: CGRect(
                    x: mainCenter.x - glintR,
                    y: mainCenter.y - glintR,
                    width: glintR * 2,
                    height: glintR * 2
                )),
                with: .color(Color.white.opacity(0.88))
            )

            let miniCenter = CGPoint(x: w * 0.78, y: w * 0.24)
            let miniR = w * 0.175
            let miniStar = fourPointStar(center: miniCenter, rx: miniR, ry: miniR, waist: 0.28)
            context.fill(miniStar, with: .color(colors.top))
            context.stroke(
                miniStar,
                with: .color(colors.outline.opacity(0.85)),
                style: StrokeStyle(lineWidth: max(0.65, w * 0.048), lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var palette: (top: Color, bottom: Color, outline: Color) {
        switch style {
        case .gold:
            return (
                Color(red: 1.00, green: 0.87, blue: 0.44),
                Color(red: 0.86, green: 0.56, blue: 0.14),
                Color(red: 0.42, green: 0.25, blue: 0.08)
            )
        case .lavender:
            return (
                Color(red: 0.82, green: 0.76, blue: 0.96),
                Color(red: 0.50, green: 0.41, blue: 0.74),
                Color(red: 0.31, green: 0.24, blue: 0.47)
            )
        case .sage:
            return (
                Color(red: 0.75, green: 0.87, blue: 0.73),
                Color(red: 0.39, green: 0.56, blue: 0.41),
                Color(red: 0.22, green: 0.34, blue: 0.23)
            )
        }
    }
}

struct StationeryStatusDot: View {
    let color: Color
    var size: CGFloat = 7.5

    var body: some View {
        ZStack {
            Circle()
                .fill(color)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.55), Color.clear],
                        center: .init(x: 0.32, y: 0.28),
                        startRadius: 0.3,
                        endRadius: size * 0.55
                    )
                )
            Circle()
                .strokeBorder(Palette.woodWalnut.opacity(0.28), lineWidth: 0.75)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryHeartIcon: View {
    var size: CGFloat = 14
    var tintTop: Color = Color(red: 0.96, green: 0.62, blue: 0.55)
    var tintBottom: Color = Color(red: 0.84, green: 0.44, blue: 0.39)

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            var p = Path()
            p.move(to: CGPoint(x: w * 0.50, y: w * 0.88))
            p.addCurve(
                to: CGPoint(x: w * 0.10, y: w * 0.38),
                control1: CGPoint(x: w * 0.20, y: w * 0.70),
                control2: CGPoint(x: w * 0.08, y: w * 0.52)
            )
            p.addCurve(
                to: CGPoint(x: w * 0.50, y: w * 0.28),
                control1: CGPoint(x: w * 0.12, y: w * 0.14),
                control2: CGPoint(x: w * 0.42, y: w * 0.12)
            )
            p.addCurve(
                to: CGPoint(x: w * 0.90, y: w * 0.38),
                control1: CGPoint(x: w * 0.58, y: w * 0.12),
                control2: CGPoint(x: w * 0.88, y: w * 0.14)
            )
            p.addCurve(
                to: CGPoint(x: w * 0.50, y: w * 0.88),
                control1: CGPoint(x: w * 0.92, y: w * 0.52),
                control2: CGPoint(x: w * 0.80, y: w * 0.70)
            )
            p.closeSubpath()

            context.fill(
                p,
                with: .linearGradient(
                    Gradient(colors: [tintTop, tintBottom]),
                    startPoint: CGPoint(x: w * 0.2, y: w * 0.15),
                    endPoint: CGPoint(x: w * 0.8, y: w * 0.88)
                )
            )
            context.stroke(
                p,
                with: .color(Palette.woodWalnut.opacity(0.82)),
                style: StrokeStyle(lineWidth: max(0.85, w * 0.068), lineCap: .round, lineJoin: .round)
            )

            var gloss = Path()
            gloss.move(to: CGPoint(x: w * 0.24, y: w * 0.39))
            gloss.addQuadCurve(
                to: CGPoint(x: w * 0.34, y: w * 0.27),
                control: CGPoint(x: w * 0.25, y: w * 0.29)
            )
            context.stroke(
                gloss,
                with: .color(Color.white.opacity(0.75)),
                style: StrokeStyle(lineWidth: max(0.9, w * 0.072), lineCap: .round)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationerySearchIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 16

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let ink = Palette.ink
            let lensCenter = CGPoint(x: w * 0.43, y: w * 0.43)
            let lensR = w * 0.285
            let lensRect = CGRect(
                x: lensCenter.x - lensR,
                y: lensCenter.y - lensR,
                width: lensR * 2,
                height: lensR * 2
            )

            var handle = Path()
            handle.move(to: CGPoint(x: w * 0.64, y: w * 0.64))
            handle.addLine(to: CGPoint(x: w * 0.86, y: w * 0.86))
            context.stroke(
                handle,
                with: .color(ink.opacity(0.92)),
                style: StrokeStyle(lineWidth: max(2.1, w * 0.145), lineCap: .round)
            )

            context.fill(
                Path(ellipseIn: lensRect),
                with: .color(Palette.glacierSoft.opacity(colorScheme == .dark ? 0.35 : 0.78))
            )

            var shine = Path()
            shine.addArc(
                center: lensCenter,
                radius: lensR * 0.64,
                startAngle: .degrees(205),
                endAngle: .degrees(275),
                clockwise: false
            )
            context.stroke(
                shine,
                with: .color(Color.white.opacity(colorScheme == .dark ? 0.42 : 0.90)),
                style: StrokeStyle(lineWidth: max(0.9, w * 0.065), lineCap: .round)
            )

            context.stroke(
                Path(ellipseIn: lensRect),
                with: .color(ink.opacity(0.92)),
                style: StrokeStyle(lineWidth: max(1.45, w * 0.095), lineCap: .round)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryViewModeIcon: View {
    enum Mode {
        case pages
        case timeline
    }

    let mode: Mode
    let isSelected: Bool
    var size: CGFloat = 15

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let ink = isSelected ? Palette.ink : Palette.inkSecondary
            let lineW = max(1.2, w * 0.085)

            switch mode {
            case .pages:
                let topRect = CGRect(x: w * 0.14, y: w * 0.14, width: w * 0.72, height: w * 0.31)
                let botRect = CGRect(x: w * 0.14, y: w * 0.55, width: w * 0.72, height: w * 0.31)
                let topCard = Path(roundedRect: topRect, cornerRadius: w * 0.11)
                let botCard = Path(roundedRect: botRect, cornerRadius: w * 0.11)

                if isSelected {
                    context.fill(topCard, with: .color(Palette.lavenderSoft.opacity(0.9)))
                    context.fill(botCard, with: .color(Palette.sageSoft.opacity(0.85)))
                }
                context.stroke(topCard, with: .color(ink), style: StrokeStyle(lineWidth: lineW, lineJoin: .round))
                context.stroke(botCard, with: .color(ink), style: StrokeStyle(lineWidth: lineW, lineJoin: .round))

            case .timeline:
                let railX = w * 0.26
                var rail = Path()
                rail.move(to: CGPoint(x: railX, y: w * 0.14))
                rail.addLine(to: CGPoint(x: railX, y: w * 0.86))
                context.stroke(rail, with: .color(ink.opacity(0.55)), style: StrokeStyle(lineWidth: lineW, lineCap: .round))

                let dotR = w * 0.105
                for (idx, cy) in [w * 0.31, w * 0.69].enumerated() {
                    let dot = Path(ellipseIn: CGRect(x: railX - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2))
                    let fill = isSelected ? (idx == 0 ? Palette.lavender : Palette.waxSage) : Palette.paperCream
                    context.fill(dot, with: .color(fill))
                    context.stroke(dot, with: .color(ink), lineWidth: max(1.0, lineW * 0.85))

                    let barRect = CGRect(x: w * 0.46, y: cy - w * 0.11, width: w * (idx == 0 ? 0.40 : 0.32), height: w * 0.22)
                    let bar = Path(roundedRect: barRect, cornerRadius: w * 0.08)
                    if isSelected {
                        context.fill(bar, with: .color((idx == 0 ? Palette.lavenderSoft : Palette.butterSoft).opacity(0.88)))
                    }
                    context.stroke(bar, with: .color(ink), style: StrokeStyle(lineWidth: lineW * 0.9, lineJoin: .round))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryMoreDotsIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 16

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let cy = canvasSize.height * 0.5
            let r = w * 0.105
            let centers: [CGFloat] = [w * 0.21, w * 0.50, w * 0.79]

            for (idx, cx) in centers.enumerated() {
                let circle = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                if idx == 1 {
                    context.fill(circle, with: .color(Palette.lavender))
                    if colorScheme == .light {
                        context.stroke(circle, with: .color(Palette.woodWalnut.opacity(0.42)), lineWidth: 0.65)
                    }
                } else {
                    context.fill(circle, with: .color(Palette.ink.opacity(0.88)))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryRefreshIcon: View {
    var size: CGFloat = 14
    var tint: Color = Palette.inkSecondary

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
            let r = w * 0.34
            let lineW = max(1.35, w * 0.105)

            var arc = Path()
            arc.addArc(
                center: center,
                radius: r,
                startAngle: .degrees(24),
                endAngle: .degrees(312),
                clockwise: false
            )
            context.stroke(arc, with: .color(tint), style: StrokeStyle(lineWidth: lineW, lineCap: .round))

            let endRad = 312.0 * .pi / 180.0
            let tipX = center.x + CGFloat(cos(endRad)) * r
            let tipY = center.y + CGFloat(sin(endRad)) * r
            let tx = CGFloat(-sin(endRad))
            let ty = CGFloat(cos(endRad))
            let nx = CGFloat(cos(endRad))
            let ny = CGFloat(sin(endRad))
            let arm = w * 0.19

            var head = Path()
            head.move(to: CGPoint(x: tipX - tx * arm + nx * arm * 0.65, y: tipY - ty * arm + ny * arm * 0.65))
            head.addLine(to: CGPoint(x: tipX + tx * w * 0.03, y: tipY + ty * w * 0.03))
            head.addLine(to: CGPoint(x: tipX - tx * arm - nx * arm * 0.72, y: tipY - ty * arm - ny * arm * 0.72))
            context.stroke(head, with: .color(tint), style: StrokeStyle(lineWidth: lineW, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryChevronCircle: View {
    enum Direction {
        case left
        case right
    }

    var direction: Direction = .right
    var size: CGFloat = 28

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let cx = canvasSize.width * 0.5 + (direction == .right ? 0.6 : -0.6)
            let cy = canvasSize.height * 0.5
            let dx = w * 0.12 * (direction == .right ? 1 : -1)
            let dy = w * 0.18

            var chevron = Path()
            chevron.move(to: CGPoint(x: cx - dx, y: cy - dy))
            chevron.addLine(to: CGPoint(x: cx + dx, y: cy))
            chevron.addLine(to: CGPoint(x: cx - dx, y: cy + dy))

            context.stroke(
                chevron,
                with: .color(Palette.inkSecondary),
                style: StrokeStyle(lineWidth: max(1.6, w * 0.072), lineCap: .round, lineJoin: .round)
            )
        }
        .stationeryCircleChrome(size: size)
        .accessibilityHidden(true)
    }
}

struct StationeryLockShieldIcon: View {
    var size: CGFloat = 28

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let cx = canvasSize.width * 0.5
            let cy = canvasSize.height * 0.5

            func shieldPath(scale: CGFloat) -> Path {
                let sw = w * 0.68 * scale
                let sh = w * 0.78 * scale
                let topY = cy - sh * 0.50
                let botY = cy + sh * 0.50
                let shoulderY = topY + sh * 0.16
                let curveY = topY + sh * 0.56
                let halfW = sw * 0.5

                var p = Path()
                p.move(to: CGPoint(x: cx, y: topY))
                p.addQuadCurve(
                    to: CGPoint(x: cx + halfW, y: shoulderY),
                    control: CGPoint(x: cx + halfW * 0.55, y: topY + sh * 0.04)
                )
                p.addLine(to: CGPoint(x: cx + halfW, y: curveY))
                p.addQuadCurve(
                    to: CGPoint(x: cx, y: botY),
                    control: CGPoint(x: cx + halfW * 0.92, y: botY - sh * 0.12)
                )
                p.addQuadCurve(
                    to: CGPoint(x: cx - halfW, y: curveY),
                    control: CGPoint(x: cx - halfW * 0.92, y: botY - sh * 0.12)
                )
                p.addLine(to: CGPoint(x: cx - halfW, y: shoulderY))
                p.addQuadCurve(
                    to: CGPoint(x: cx, y: topY),
                    control: CGPoint(x: cx - halfW * 0.55, y: topY + sh * 0.04)
                )
                p.closeSubpath()
                return p
            }

            context.fill(shieldPath(scale: 1.15), with: .color(Palette.stickerWhite))

            let shield = shieldPath(scale: 0.96)
            context.fill(
                shield,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.74, green: 0.85, blue: 0.72),
                        Color(red: 0.45, green: 0.62, blue: 0.47)
                    ]),
                    startPoint: CGPoint(x: cx - w * 0.3, y: cy - w * 0.35),
                    endPoint: CGPoint(x: cx + w * 0.3, y: cy + w * 0.38)
                )
            )
            context.stroke(
                shield,
                with: .color(Palette.woodWalnut.opacity(0.86)),
                style: StrokeStyle(lineWidth: max(1.05, w * 0.048), lineCap: .round, lineJoin: .round)
            )

            let innerShield = shieldPath(scale: 0.78)
            context.stroke(
                innerShield,
                with: .color(Color.white.opacity(0.36)),
                style: StrokeStyle(lineWidth: max(0.7, w * 0.028), lineCap: .round, lineJoin: .round)
            )

            let headR = w * 0.095
            let holeCenter = CGPoint(x: cx, y: cy - w * 0.04)
            let holeHead = Path(ellipseIn: CGRect(
                x: holeCenter.x - headR,
                y: holeCenter.y - headR,
                width: headR * 2,
                height: headR * 2
            ))
            var stem = Path()
            stem.move(to: CGPoint(x: cx - headR * 0.48, y: holeCenter.y + headR * 0.4))
            stem.addLine(to: CGPoint(x: cx + headR * 0.48, y: holeCenter.y + headR * 0.4))
            stem.addLine(to: CGPoint(x: cx + headR * 0.72, y: cy + w * 0.19))
            stem.addLine(to: CGPoint(x: cx - headR * 0.72, y: cy + w * 0.19))
            stem.closeSubpath()

            let goldFill = Color(red: 0.99, green: 0.92, blue: 0.72)
            context.fill(stem, with: .color(goldFill))
            context.fill(holeHead, with: .color(goldFill))
            context.stroke(holeHead, with: .color(Palette.woodWalnut.opacity(0.78)), lineWidth: max(0.75, w * 0.032))
        }
        .frame(width: size, height: size)
        .shadow(color: Palette.shadow.opacity(0.16), radius: 2, x: 0, y: 1.2)
        .accessibilityHidden(true)
    }
}

struct StationeryCheckBadgeIcon: View {
    enum Style {
        case sage
        case lavender
    }

    var checked: Bool = true
    var style: Style = .sage
    var size: CGFloat = 18

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let rect = CGRect(x: w * 0.08, y: w * 0.08, width: w * 0.84, height: w * 0.84)
            let circle = Path(ellipseIn: rect)

            if checked {
                let colors: [Color] = style == .sage
                    ? [Color(red: 0.52, green: 0.69, blue: 0.53), Color(red: 0.34, green: 0.49, blue: 0.36)]
                    : [Color(red: 0.64, green: 0.56, blue: 0.84), Color(red: 0.46, green: 0.39, blue: 0.67)]

                context.fill(
                    circle,
                    with: .linearGradient(
                        Gradient(colors: colors),
                        startPoint: CGPoint(x: rect.minX, y: rect.minY),
                        endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                    )
                )
                context.stroke(
                    circle,
                    with: .color(Color.white.opacity(0.42)),
                    lineWidth: max(0.7, w * 0.045)
                )

                var check = Path()
                check.move(to: CGPoint(x: w * 0.30, y: w * 0.52))
                check.addLine(to: CGPoint(x: w * 0.45, y: w * 0.67))
                check.addLine(to: CGPoint(x: w * 0.72, y: w * 0.36))
                context.stroke(
                    check,
                    with: .color(Color(red: 0.99, green: 0.98, blue: 0.95)),
                    style: StrokeStyle(lineWidth: max(1.6, w * 0.115), lineCap: .round, lineJoin: .round)
                )
            } else {
                context.fill(circle, with: .color(Palette.paperCream.opacity(0.92)))
                context.stroke(
                    circle,
                    with: .color(Palette.lavender.opacity(0.82)),
                    style: StrokeStyle(lineWidth: max(1.15, w * 0.075), lineCap: .round, dash: [2.6, 2.2])
                )
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryPlayTicketIcon: View {
    var size: CGFloat = 15

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let cardRect = CGRect(x: w * 0.06, y: h * 0.14, width: w * 0.88, height: h * 0.72)
            let card = Path(roundedRect: cardRect, cornerRadius: h * 0.20)

            context.fill(
                card,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 1.00, green: 0.95, blue: 0.80),
                        Color(red: 0.96, green: 0.84, blue: 0.56)
                    ]),
                    startPoint: CGPoint(x: cardRect.minX, y: cardRect.minY),
                    endPoint: CGPoint(x: cardRect.maxX, y: cardRect.maxY)
                )
            )
            context.stroke(
                card,
                with: .color(Palette.woodWalnut.opacity(0.72)),
                style: StrokeStyle(lineWidth: max(0.85, h * 0.065), lineJoin: .round)
            )

            var tri = Path()
            tri.move(to: CGPoint(x: w * 0.42, y: h * 0.33))
            tri.addLine(to: CGPoint(x: w * 0.67, y: h * 0.50))
            tri.addLine(to: CGPoint(x: w * 0.42, y: h * 0.67))
            tri.closeSubpath()
            context.fill(tri, with: .color(Palette.woodWalnut.opacity(0.88)))
        }
        .frame(width: size * 1.18, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryMoonCharmIcon: View {
    var size: CGFloat = 12

    var body: some View {
        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            var moon = Path()
            moon.addArc(
                center: CGPoint(x: w * 0.48, y: w * 0.52),
                radius: w * 0.36,
                startAngle: .degrees(40),
                endAngle: .degrees(245),
                clockwise: false
            )
            moon.addQuadCurve(
                to: CGPoint(
                    x: w * 0.48 + CGFloat(cos(40.0 * .pi / 180.0)) * w * 0.36,
                    y: w * 0.52 + CGFloat(sin(40.0 * .pi / 180.0)) * w * 0.36
                ),
                control: CGPoint(x: w * 0.44, y: w * 0.54)
            )
            moon.closeSubpath()

            context.fill(moon, with: .color(Palette.lavender))
            context.stroke(
                moon,
                with: .color(Palette.woodWalnut.opacity(0.65)),
                style: StrokeStyle(lineWidth: max(0.65, w * 0.06), lineJoin: .round)
            )

            let dotR = max(0.9, w * 0.08)
            context.fill(
                Path(ellipseIn: CGRect(x: w * 0.72 - dotR, y: w * 0.24 - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(Palette.fish)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryLockCharmIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 13

    var body: some View {
        let shackleColor = colorScheme == .dark
            ? Color(red: 0.90, green: 0.80, blue: 0.58)
            : Palette.woodWalnut.opacity(0.84)

        Canvas { context, canvasSize in
            let w = min(canvasSize.width, canvasSize.height)
            let cx = canvasSize.width * 0.5

            var shackle = Path()
            let shackleR = w * 0.19
            shackle.addArc(
                center: CGPoint(x: cx, y: w * 0.37),
                radius: shackleR,
                startAngle: .degrees(180),
                endAngle: .degrees(0),
                clockwise: false
            )
            shackle.addLine(to: CGPoint(x: cx + shackleR, y: w * 0.49))
            shackle.move(to: CGPoint(x: cx - shackleR, y: w * 0.37))
            shackle.addLine(to: CGPoint(x: cx - shackleR, y: w * 0.49))
            context.stroke(
                shackle,
                with: .color(shackleColor),
                style: StrokeStyle(lineWidth: max(1.15, w * 0.095), lineCap: .round)
            )

            let bodyRect = CGRect(x: w * 0.20, y: w * 0.44, width: w * 0.60, height: w * 0.44)
            let bodyPath = Path(roundedRect: bodyRect, cornerRadius: w * 0.12)
            context.fill(
                bodyPath,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.99, green: 0.90, blue: 0.64),
                        Color(red: 0.87, green: 0.68, blue: 0.36)
                    ]),
                    startPoint: CGPoint(x: bodyRect.minX, y: bodyRect.minY),
                    endPoint: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY)
                )
            )
            context.stroke(
                bodyPath,
                with: .color(Palette.woodWalnut.opacity(0.84)),
                style: StrokeStyle(lineWidth: max(0.85, w * 0.068), lineJoin: .round)
            )

            let dotR = max(0.95, w * 0.078)
            context.fill(
                Path(ellipseIn: CGRect(
                    x: cx - dotR,
                    y: bodyRect.midY - dotR,
                    width: dotR * 2,
                    height: dotR * 2
                )),
                with: .color(Palette.woodWalnut.opacity(0.84))
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationeryIconMedallion: View {
    @Environment(\.colorScheme) private var colorScheme
    let systemName: String
    let tint: Color
    var fill: Color? = nil
    var size: CGFloat = 28
    var iconSize: CGFloat = 13.5

    var body: some View {
        let baseFill = fill ?? tint.opacity(colorScheme == .dark ? 0.22 : 0.14)

        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(baseFill)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                        .strokeBorder(tint.opacity(colorScheme == .dark ? 0.42 : 0.34), lineWidth: 0.9)
                )

            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
