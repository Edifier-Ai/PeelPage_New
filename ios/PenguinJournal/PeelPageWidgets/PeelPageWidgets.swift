import AppIntents
import SwiftUI
import WidgetKit

@main
struct PeelPageWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PenguinStatusWidget()
        WeekMoodWidget()
        MemoryLineWidget()
    }
}

// MARK: - Adaptive V2 Warm Stationery Widget Palette

private struct WidgetStationeryTheme {
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    var paper: Color {
        isDark
            ? Color(red: 0.133, green: 0.125, blue: 0.110)
            : Color(red: 0.980, green: 0.965, blue: 0.933)
    }

    var surface: Color {
        isDark
            ? Color(red: 0.192, green: 0.176, blue: 0.153)
            : Color(red: 0.945, green: 0.918, blue: 0.867)
    }

    var ink: Color {
        isDark
            ? Color(red: 0.953, green: 0.925, blue: 0.882)
            : Color(red: 0.169, green: 0.141, blue: 0.118)
    }

    var inkMuted: Color {
        isDark
            ? Color(red: 0.729, green: 0.682, blue: 0.624)
            : Color(red: 0.435, green: 0.388, blue: 0.345)
    }

    var stitch: Color {
        isDark
            ? Color(red: 0.310, green: 0.282, blue: 0.243)
            : Color(red: 0.835, green: 0.788, blue: 0.714)
    }

    var lavender: Color {
        isDark
            ? Color(red: 0.686, green: 0.624, blue: 0.882)
            : Color(red: 0.565, green: 0.490, blue: 0.776)
    }

    var sage: Color {
        isDark
            ? Color(red: 0.525, green: 0.729, blue: 0.600)
            : Color(red: 0.408, green: 0.604, blue: 0.486)
    }

    var fishGold: Color {
        isDark
            ? Color(red: 0.922, green: 0.710, blue: 0.318)
            : Color(red: 0.824, green: 0.576, blue: 0.192)
    }

    var coral: Color {
        isDark
            ? Color(red: 0.918, green: 0.580, blue: 0.529)
            : Color(red: 0.859, green: 0.478, blue: 0.427)
    }
}

private struct WidgetPaperBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = WidgetStationeryTheme(colorScheme: colorScheme)
        ZStack {
            theme.paper
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .inset(by: 5)
                .strokeBorder(
                    theme.stitch.opacity(theme.isDark ? 0.55 : 0.65),
                    style: StrokeStyle(lineWidth: 0.9, dash: [4, 3])
                )
        }
    }
}

// MARK: - 7-Language Widget Localization

private enum WidgetCopy {
    private static func normalized(_ raw: String) -> String {
        let code = String(raw.prefix(2)).lowercased()
        let supported: Set<String> = ["en", "ja", "ko", "de", "fr", "es", "zh"]
        if supported.contains(code) { return code }
        let sys = Locale.current.language.languageCode?.identifier.lowercased() ?? "en"
        if sys.hasPrefix("zh") { return "zh" }
        let sysShort = String(sys.prefix(2))
        return supported.contains(sysShort) ? sysShort : "en"
    }

    static func journaledToday(_ lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "今日已记录"
        case "ja": return "今日は記録済み"
        case "ko": return "오늘 기록 완료"
        case "de": return "Heute geschrieben"
        case "fr": return "Écrit aujourd'hui"
        case "es": return "Escrito hoy"
        default: return "Journaled today"
        }
    }

    static func openToday(_ lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "查看今日手账"
        case "ja": return "今日のページ"
        case "ko": return "오늘 일기 열기"
        case "de": return "Heute öffnen"
        case "fr": return "Ouvrir la page"
        case "es": return "Abrir hoy"
        default: return "Open today"
        }
    }

    static func writeToday(_ lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "写下今天"
        case "ja": return "今日を書く"
        case "ko": return "오늘 일기 쓰기"
        case "de": return "Heute schreiben"
        case "fr": return "Écrire aujourd'hui"
        case "es": return "Escribir hoy"
        default: return "Write today"
        }
    }

    static func tapToWrite(_ lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "轻点写下今天的一页"
        case "ja": return "タップして今日の1ページを書く"
        case "ko": return "탭하여 오늘의 페이지 쓰기"
        case "de": return "Tippen zum Schreiben"
        case "fr": return "Touche pour écrire"
        case "es": return "Toca para escribir"
        default: return "Tap to write today's page"
        }
    }

    static func petLabel(_ count: Int, lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "摸摸 (\(count))"
        case "ja": return "なでる (\(count))"
        case "ko": return "쓰다듬기 (\(count))"
        case "de": return "Streicheln (\(count))"
        case "fr": return "Caresser (\(count))"
        case "es": return "Mimar (\(count))"
        default: return "Pet (\(count))"
        }
    }

    static func streakShort(_ days: Int, lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "\(days)天"
        case "ja": return "\(days)日"
        case "ko": return "\(days)일"
        case "de": return "\(days)T"
        case "fr": return "\(days)j"
        default: return "\(days)d"
        }
    }

    static func streakBadge(_ days: Int, lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "连续 \(days) 天"
        case "ja": return "\(days)日連続"
        case "ko": return "\(days)일 연속"
        case "de": return "\(days)T Serie"
        case "fr": return "Série \(days)j"
        case "es": return "Racha \(days)d"
        default: return "\(days)d streak"
        }
    }

    static func thisWeek(_ lang: String) -> String {
        switch normalized(lang) {
        case "zh": return "本周心情"
        case "ja": return "今週のきぶん"
        case "ko": return "이번 주 기분"
        case "de": return "Diese Woche"
        case "fr": return "Cette semaine"
        case "es": return "Esta semana"
        default: return "This Week"
        }
    }

    static func moodLabel(_ rawMood: String, lang: String) -> String {
        let m = rawMood.lowercased()
        let code = normalized(lang)
        if m.contains("happy") {
            switch code {
            case "zh": return "开心"
            case "ja": return "ごきげん"
            case "ko": return "기쁨"
            case "de": return "Fröhlich"
            case "fr": return "Joyeux"
            case "es": return "Feliz"
            default: return "Happy"
            }
        }
        if m.contains("sleep") {
            switch code {
            case "zh": return "困困"
            case "ja": return "ねむい"
            case "ko": return "졸림"
            case "de": return "Müde"
            case "fr": return "Endormi"
            case "es": return "Soñoliento"
            default: return "Sleepy"
            }
        }
        if m.contains("hung") {
            switch code {
            case "zh": return "想吃鱼干"
            case "ja": return "おなかぺこぺこ"
            case "ko": return "배고픔"
            case "de": return "Hungrig"
            case "fr": return "Affamé"
            case "es": return "Hambriento"
            default: return "Hungry"
            }
        }
        if m.contains("curious") || m.contains("excit") {
            switch code {
            case "zh": return "好奇雀跃"
            case "ja": return "わくわく"
            case "ko": return "설렘"
            case "de": return "Neugierig"
            case "fr": return "Curieux"
            case "es": return "Curioso"
            default: return "Curious"
            }
        }
        if m.contains("calm") {
            switch code {
            case "zh": return "平静"
            case "ja": return "おだやか"
            case "ko": return "평온"
            case "de": return "Ruhig"
            case "fr": return "Calme"
            case "es": return "Tranquilo"
            default: return "Calm"
            }
        }
        switch code {
        case "zh": return "温暖惬意"
        case "ja": return "ぽかぽか"
        case "ko": return "포근함"
        case "de": return "Gemütlich"
        case "fr": return "Douillet"
        case "es": return "Acogedor"
        default: return "Cozy"
        }
    }
}

// MARK: - Signature Soft Periwinkle-Lavender Mochi Penguin & Hand-Drawn Mood Stamps

private enum WidgetMochiPalette {
    static let outlineInk = Color(.sRGB, red: 94.0 / 255.0, green: 79.0 / 255.0, blue: 75.0 / 255.0, opacity: 1.0)
    static let innerDivider = Color(.sRGB, red: 122.0 / 255.0, green: 107.0 / 255.0, blue: 102.0 / 255.0, opacity: 0.72)
    static let eyeEspresso = Color(.sRGB, red: 72.0 / 255.0, green: 56.0 / 255.0, blue: 51.0 / 255.0, opacity: 1.0)
    static let catchlight = Color(.sRGB, red: 1.0, green: 0.99, blue: 0.965, opacity: 0.96)

    // Signature PeelPage Mochi periwinkle-lavender coat (#BEB8D1 -> #A099B6) & cream belly (#FBF8F0)
    static let coatTop = Color(.sRGB, red: 190.0 / 255.0, green: 184.0 / 255.0, blue: 209.0 / 255.0, opacity: 1.0)
    static let coatMid = Color(.sRGB, red: 179.0 / 255.0, green: 173.0 / 255.0, blue: 198.0 / 255.0, opacity: 1.0)
    static let coatHip = Color(.sRGB, red: 160.0 / 255.0, green: 153.0 / 255.0, blue: 182.0 / 255.0, opacity: 1.0)
    static let crownHighlight = Color(.sRGB, red: 224.0 / 255.0, green: 219.0 / 255.0, blue: 240.0 / 255.0, opacity: 0.88)
    static let bellyCream = Color(.sRGB, red: 251.0 / 255.0, green: 248.0 / 255.0, blue: 240.0 / 255.0, opacity: 1.0)

    static let beakGold = Color(.sRGB, red: 246.0 / 255.0, green: 202.0 / 255.0, blue: 143.0 / 255.0, opacity: 1.0)
    static let mouthCoral = Color(.sRGB, red: 210.0 / 255.0, green: 128.0 / 255.0, blue: 118.0 / 255.0, opacity: 1.0)
    static let blushRose = Color(.sRGB, red: 244.0 / 255.0, green: 160.0 / 255.0, blue: 156.0 / 255.0, opacity: 1.0)

    static let scarfSage = Color(.sRGB, red: 142.0 / 255.0, green: 172.0 / 255.0, blue: 144.0 / 255.0, opacity: 1.0)
    static let scarfCoral = Color(.sRGB, red: 226.0 / 255.0, green: 138.0 / 255.0, blue: 124.0 / 255.0, opacity: 1.0)
    static let scarfRib = Color(.sRGB, red: 248.0 / 255.0, green: 242.0 / 255.0, blue: 228.0 / 255.0, opacity: 0.65)
    static let stickerBacking = Color(.sRGB, red: 0.992, green: 0.984, blue: 0.965, opacity: 1.0)
    static let stickerRim = Color(.sRGB, red: 0.84, green: 0.79, blue: 0.71, opacity: 1.0)
}

private struct WidgetPenguinBadge: View {
    let mood: String
    var size: CGFloat = 38

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let cx = w * 0.5
            let lower = mood.lowercased()
            let strokeW = max(1.1, w * 0.036)
            let thinW = max(0.8, w * 0.022)

            // 1. Die-cut warm cream sticker medallion backing
            let bgRect = CGRect(x: w * 0.03, y: h * 0.03, width: w * 0.94, height: h * 0.94)
            context.fill(Path(ellipseIn: bgRect), with: .color(WidgetMochiPalette.stickerBacking))

            // 2. Stubby outspread baby flippers in soft periwinkle-lavender coat
            for sgn: CGFloat in [-1.0, 1.0] {
                var wing = Path()
                wing.move(to: CGPoint(x: cx + sgn * w * 0.25, y: h * 0.47))
                wing.addQuadCurve(
                    to: CGPoint(x: cx + sgn * w * 0.41, y: h * 0.63),
                    control: CGPoint(x: cx + sgn * w * 0.42, y: h * 0.50)
                )
                wing.addQuadCurve(
                    to: CGPoint(x: cx + sgn * w * 0.26, y: h * 0.67),
                    control: CGPoint(x: cx + sgn * w * 0.36, y: h * 0.71)
                )
                wing.closeSubpath()
                context.fill(wing, with: .color(WidgetMochiPalette.coatMid))
                context.stroke(
                    wing,
                    with: .color(WidgetMochiPalette.outlineInk),
                    style: StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round)
                )
            }

            // 3. One-piece plump baby-schema Mochi coat (#BEB8D1 -> #A099B6)
            var coat = Path()
            coat.move(to: CGPoint(x: cx, y: h * 0.13))
            coat.addCurve(
                to: CGPoint(x: cx + w * 0.31, y: h * 0.42),
                control1: CGPoint(x: cx + w * 0.21, y: h * 0.13),
                control2: CGPoint(x: cx + w * 0.30, y: h * 0.26)
            )
            coat.addCurve(
                to: CGPoint(x: cx, y: h * 0.86),
                control1: CGPoint(x: cx + w * 0.34, y: h * 0.67),
                control2: CGPoint(x: cx + w * 0.24, y: h * 0.86)
            )
            coat.addCurve(
                to: CGPoint(x: cx - w * 0.31, y: h * 0.42),
                control1: CGPoint(x: cx - w * 0.24, y: h * 0.86),
                control2: CGPoint(x: cx - w * 0.34, y: h * 0.67)
            )
            coat.addCurve(
                to: CGPoint(x: cx, y: h * 0.13),
                control1: CGPoint(x: cx - w * 0.30, y: h * 0.26),
                control2: CGPoint(x: cx - w * 0.21, y: h * 0.13)
            )
            coat.closeSubpath()

            context.fill(
                coat,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: WidgetMochiPalette.coatTop, location: 0.0),
                        .init(color: WidgetMochiPalette.coatMid, location: 0.58),
                        .init(color: WidgetMochiPalette.coatHip, location: 1.0)
                    ]),
                    startPoint: CGPoint(x: cx, y: h * 0.13),
                    endPoint: CGPoint(x: cx, y: h * 0.86)
                )
            )

            // Pale-lilac forehead shine arc
            var shine = Path()
            shine.move(to: CGPoint(x: cx - w * 0.20, y: h * 0.27))
            shine.addQuadCurve(
                to: CGPoint(x: cx - w * 0.05, y: h * 0.17),
                control: CGPoint(x: cx - w * 0.15, y: h * 0.19)
            )
            context.stroke(
                shine,
                with: .color(WidgetMochiPalette.crownHighlight),
                style: StrokeStyle(lineWidth: max(1.2, w * 0.038), lineCap: .round)
            )

            // 4. Airy widow's-peak cream facial mask + round tummy (#FBF8F0)
            var belly = Path()
            belly.move(to: CGPoint(x: cx, y: h * 0.36))
            belly.addCurve(
                to: CGPoint(x: cx + w * 0.23, y: h * 0.44),
                control1: CGPoint(x: cx + w * 0.05, y: h * 0.24),
                control2: CGPoint(x: cx + w * 0.25, y: h * 0.25)
            )
            belly.addCurve(
                to: CGPoint(x: cx, y: h * 0.84),
                control1: CGPoint(x: cx + w * 0.25, y: h * 0.66),
                control2: CGPoint(x: cx + w * 0.18, y: h * 0.84)
            )
            belly.addCurve(
                to: CGPoint(x: cx - w * 0.23, y: h * 0.44),
                control1: CGPoint(x: cx - w * 0.18, y: h * 0.84),
                control2: CGPoint(x: cx - w * 0.25, y: h * 0.66)
            )
            belly.addCurve(
                to: CGPoint(x: cx, y: h * 0.36),
                control1: CGPoint(x: cx - w * 0.25, y: h * 0.25),
                control2: CGPoint(x: cx - w * 0.05, y: h * 0.24)
            )
            belly.closeSubpath()

            context.fill(belly, with: .color(WidgetMochiPalette.bellyCream))
            context.stroke(
                belly,
                with: .color(WidgetMochiPalette.innerDivider),
                style: StrokeStyle(lineWidth: thinW, lineCap: .round, lineJoin: .round)
            )
            context.stroke(
                coat,
                with: .color(WidgetMochiPalette.outlineInk),
                style: StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round)
            )

            // 5. Soft rosy-peach cheek blush
            let blushL = CGRect(x: cx - w * 0.22, y: h * 0.44, width: w * 0.11, height: h * 0.065)
            let blushR = CGRect(x: cx + w * 0.11, y: h * 0.44, width: w * 0.11, height: h * 0.065)
            context.fill(Path(ellipseIn: blushL), with: .color(WidgetMochiPalette.blushRose.opacity(0.66)))
            context.fill(Path(ellipseIn: blushR), with: .color(WidgetMochiPalette.blushRose.opacity(0.66)))

            // 6. Kawaii eyes
            let eyeY = h * 0.385
            let leftEyeX = cx - w * 0.125
            let rightEyeX = cx + w * 0.125

            if lower.contains("happy") || lower.contains("cozy") {
                for ex in [leftEyeX, rightEyeX] {
                    var arc = Path()
                    arc.move(to: CGPoint(x: ex - w * 0.048, y: eyeY + h * 0.014))
                    arc.addQuadCurve(
                        to: CGPoint(x: ex + w * 0.048, y: eyeY + h * 0.014),
                        control: CGPoint(x: ex, y: eyeY - h * 0.048)
                    )
                    context.stroke(
                        arc,
                        with: .color(WidgetMochiPalette.outlineInk),
                        style: StrokeStyle(lineWidth: max(1.3, w * 0.040), lineCap: .round)
                    )
                }
            } else if lower.contains("sleep") {
                for ex in [leftEyeX, rightEyeX] {
                    var lid = Path()
                    lid.move(to: CGPoint(x: ex - w * 0.046, y: eyeY))
                    lid.addQuadCurve(
                        to: CGPoint(x: ex + w * 0.046, y: eyeY),
                        control: CGPoint(x: ex, y: eyeY + h * 0.038)
                    )
                    context.stroke(
                        lid,
                        with: .color(WidgetMochiPalette.outlineInk),
                        style: StrokeStyle(lineWidth: max(1.2, w * 0.038), lineCap: .round)
                    )
                }
            } else {
                let rx = max(1.6, w * 0.038)
                let ry = max(1.9, h * 0.046)
                for ex in [leftEyeX, rightEyeX] {
                    let eyeRect = CGRect(x: ex - rx, y: eyeY - ry, width: rx * 2, height: ry * 2)
                    context.fill(Path(ellipseIn: eyeRect), with: .color(WidgetMochiPalette.eyeEspresso))
                    let glint = CGRect(x: ex - rx * 0.45, y: eyeY - ry * 0.52, width: rx * 0.72, height: rx * 0.72)
                    context.fill(Path(ellipseIn: glint), with: .color(WidgetMochiPalette.catchlight))
                }
            }

            // 7. Honey-gold rounded beak + coral smile
            var beak = Path()
            beak.move(to: CGPoint(x: cx, y: h * 0.405))
            beak.addQuadCurve(to: CGPoint(x: cx + w * 0.072, y: h * 0.455), control: CGPoint(x: cx + w * 0.068, y: h * 0.41))
            beak.addQuadCurve(to: CGPoint(x: cx, y: h * 0.505), control: CGPoint(x: cx + w * 0.052, y: h * 0.50))
            beak.addQuadCurve(to: CGPoint(x: cx - w * 0.072, y: h * 0.455), control: CGPoint(x: cx - w * 0.052, y: h * 0.50))
            beak.addQuadCurve(to: CGPoint(x: cx, y: h * 0.405), control: CGPoint(x: cx - w * 0.068, y: h * 0.41))
            beak.closeSubpath()
            context.fill(beak, with: .color(WidgetMochiPalette.beakGold))
            if lower.contains("happy") || lower.contains("excit") {
                let mouthRect = CGRect(x: cx - w * 0.036, y: h * 0.455, width: w * 0.072, height: h * 0.036)
                context.fill(Path(ellipseIn: mouthRect), with: .color(WidgetMochiPalette.mouthCoral))
            }
            context.stroke(
                beak,
                with: .color(WidgetMochiPalette.outlineInk),
                style: StrokeStyle(lineWidth: thinW)
            )

            // 8. Plush knitted sage/coral scarf collar + wide fringed scarf tail
            let scarfColor = (lower.contains("excit") || lower.contains("curious"))
                ? WidgetMochiPalette.scarfCoral
                : WidgetMochiPalette.scarfSage

            let tailRect = CGRect(x: cx + w * 0.04, y: h * 0.57, width: w * 0.145, height: h * 0.22)
            let tailPath = Path(roundedRect: tailRect, cornerRadius: w * 0.05)
            context.fill(tailPath, with: .color(scarfColor))
            context.stroke(tailPath, with: .color(WidgetMochiPalette.outlineInk), style: StrokeStyle(lineWidth: thinW))

            let collarRect = CGRect(x: cx - w * 0.28, y: h * 0.515, width: w * 0.56, height: h * 0.135)
            let collarPath = Path(roundedRect: collarRect, cornerRadius: h * 0.068)
            context.fill(collarPath, with: .color(scarfColor))
            for frac: CGFloat in [-0.14, 0.0, 0.14] {
                var rib = Path()
                rib.move(to: CGPoint(x: cx + w * frac, y: collarRect.minY + h * 0.02))
                rib.addLine(to: CGPoint(x: cx + w * frac, y: collarRect.maxY - h * 0.02))
                context.stroke(rib, with: .color(WidgetMochiPalette.scarfRib), style: StrokeStyle(lineWidth: thinW, lineCap: .round))
            }
            context.stroke(collarPath, with: .color(WidgetMochiPalette.outlineInk), style: StrokeStyle(lineWidth: thinW * 1.15))

            // Outer sticker rim
            context.stroke(
                Path(ellipseIn: bgRect),
                with: .color(WidgetMochiPalette.stickerRim),
                lineWidth: 0.9
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct WidgetMoodStamp: View {
    let token: String
    let hasEntry: Bool
    let theme: WidgetStationeryTheme

    private enum MoodFaceKind {
        case none, happy, cozy, coffee, rainy, star, cheer, sleepy, shy, fish, writing, calm
    }

    private var kind: MoodFaceKind {
        let lower = token.lowercased()
        if !hasEntry || lower == "none" || lower == "·" { return .none }
        if lower.contains("happy") { return .happy }
        if lower.contains("cozy") { return .cozy }
        if lower.contains("coffee") { return .coffee }
        if lower.contains("rain") { return .rainy }
        if lower.contains("star") { return .star }
        if lower.contains("cheer") { return .cheer }
        if lower.contains("sleep") { return .sleepy }
        if lower.contains("shy") { return .shy }
        if lower.contains("fish") { return .fish }
        if lower.contains("writ") { return .writing }
        return .calm
    }

    private var faceFill: Color {
        switch kind {
        case .none: return theme.surface
        case .happy: return Color(.sRGB, red: 0.99, green: 0.91, blue: 0.72, opacity: 1.0)
        case .cozy: return Color(.sRGB, red: 0.98, green: 0.84, blue: 0.82, opacity: 1.0)
        case .coffee: return Color(.sRGB, red: 0.95, green: 0.86, blue: 0.76, opacity: 1.0)
        case .rainy: return Color(.sRGB, red: 0.84, green: 0.89, blue: 0.96, opacity: 1.0)
        case .star: return Color(.sRGB, red: 0.89, green: 0.86, blue: 0.97, opacity: 1.0)
        case .cheer: return Color(.sRGB, red: 0.86, green: 0.95, blue: 0.87, opacity: 1.0)
        case .sleepy: return Color(.sRGB, red: 0.87, green: 0.85, blue: 0.95, opacity: 1.0)
        case .shy: return Color(.sRGB, red: 0.99, green: 0.86, blue: 0.88, opacity: 1.0)
        case .fish: return Color(.sRGB, red: 0.98, green: 0.92, blue: 0.76, opacity: 1.0)
        case .writing: return Color(.sRGB, red: 0.85, green: 0.92, blue: 0.85, opacity: 1.0)
        case .calm: return Color(.sRGB, red: 0.88, green: 0.93, blue: 0.86, opacity: 1.0)
        }
    }

    private var accentColor: Color {
        switch kind {
        case .none: return theme.stitch
        case .happy, .coffee, .star, .fish: return theme.fishGold
        case .cozy, .shy: return theme.coral
        case .rainy, .sleepy: return theme.lavender
        case .writing, .calm, .cheer: return theme.sage
        }
    }

    var body: some View {
        let currentKind = kind
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hasEntry ? accentColor.opacity(theme.isDark ? 0.20 : 0.14) : theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            hasEntry ? accentColor.opacity(0.42) : theme.stitch.opacity(0.65),
                            style: hasEntry
                                ? StrokeStyle(lineWidth: 0.9)
                                : StrokeStyle(lineWidth: 0.9, dash: [3, 2.5])
                        )
                )

            Canvas { context, size in
                let w = size.width
                let h = size.height
                let cx = w * 0.5
                let cy = h * 0.53

                if currentKind == .none {
                    let dotR: CGFloat = 2.0
                    context.fill(
                        Path(ellipseIn: CGRect(x: cx - dotR, y: h * 0.5 - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(theme.inkMuted.opacity(0.38))
                    )
                    return
                }

                // Hand-drawn round Mochi mood face medallion
                let r = min(w, h) * 0.34
                let faceRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: faceRect), with: .color(faceFill))
                context.stroke(
                    Path(ellipseIn: faceRect),
                    with: .color(WidgetMochiPalette.outlineInk),
                    style: StrokeStyle(lineWidth: 1.15)
                )

                // Rosy cheeks
                for sgn: CGFloat in [-1.0, 1.0] {
                    let cheek = CGRect(x: cx + sgn * r * 0.52 - 2.3, y: cy + r * 0.04, width: 4.6, height: 2.8)
                    context.fill(Path(ellipseIn: cheek), with: .color(WidgetMochiPalette.blushRose.opacity(0.72)))
                }

                // Eyes
                let eyeY = cy - r * 0.14
                for sgn: CGFloat in [-1.0, 1.0] {
                    let ex = cx + sgn * r * 0.38
                    switch currentKind {
                    case .happy, .cozy, .star, .cheer, .fish:
                        var arc = Path()
                        arc.move(to: CGPoint(x: ex - 2.1, y: eyeY + 0.8))
                        arc.addQuadCurve(to: CGPoint(x: ex + 2.1, y: eyeY + 0.8), control: CGPoint(x: ex, y: eyeY - 2.2))
                        context.stroke(arc, with: .color(WidgetMochiPalette.outlineInk), style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                    case .sleepy, .rainy, .shy:
                        var lid = Path()
                        lid.move(to: CGPoint(x: ex - 2.0, y: eyeY))
                        lid.addQuadCurve(to: CGPoint(x: ex + 2.0, y: eyeY), control: CGPoint(x: ex, y: eyeY + 1.8))
                        context.stroke(lid, with: .color(WidgetMochiPalette.outlineInk), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    default:
                        let er: CGFloat = 1.45
                        context.fill(Path(ellipseIn: CGRect(x: ex - er, y: eyeY - er, width: er * 2, height: er * 2)), with: .color(WidgetMochiPalette.eyeEspresso))
                    }
                }

                // Tiny hand-drawn smile / beak curve
                var mouth = Path()
                if currentKind == .rainy {
                    mouth.move(to: CGPoint(x: cx - 2.0, y: cy + r * 0.30))
                    mouth.addQuadCurve(to: CGPoint(x: cx + 2.0, y: cy + r * 0.30), control: CGPoint(x: cx, y: cy + r * 0.18))
                } else {
                    mouth.move(to: CGPoint(x: cx - 2.4, y: cy + r * 0.18))
                    mouth.addQuadCurve(to: CGPoint(x: cx + 2.4, y: cy + r * 0.18), control: CGPoint(x: cx, y: cy + r * 0.40))
                }
                context.stroke(mouth, with: .color(WidgetMochiPalette.outlineInk), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))

                // Hand-drawn miniature corner charm per mood
                switch currentKind {
                case .cozy, .shy:
                    var heart = Path()
                    let hx = w * 0.78, hy = h * 0.23
                    heart.move(to: CGPoint(x: hx, y: hy + 2.6))
                    heart.addCurve(to: CGPoint(x: hx, y: hy - 1.2), control1: CGPoint(x: hx - 3.4, y: hy + 0.4), control2: CGPoint(x: hx - 1.8, y: hy - 2.6))
                    heart.addCurve(to: CGPoint(x: hx, y: hy + 2.6), control1: CGPoint(x: hx + 1.8, y: hy - 2.6), control2: CGPoint(x: hx + 3.4, y: hy + 0.4))
                    context.fill(heart, with: .color(WidgetMochiPalette.scarfCoral))
                case .star, .happy, .cheer:
                    var sp = Path()
                    let sx = w * 0.78, sy = h * 0.22, sr: CGFloat = 3.2
                    sp.move(to: CGPoint(x: sx, y: sy - sr))
                    sp.addQuadCurve(to: CGPoint(x: sx + sr, y: sy), control: CGPoint(x: sx + 0.8, y: sy - 0.8))
                    sp.addQuadCurve(to: CGPoint(x: sx, y: sy + sr), control: CGPoint(x: sx + 0.8, y: sy + 0.8))
                    sp.addQuadCurve(to: CGPoint(x: sx - sr, y: sy), control: CGPoint(x: sx - 0.8, y: sy + 0.8))
                    sp.addQuadCurve(to: CGPoint(x: sx, y: sy - sr), control: CGPoint(x: sx - 0.8, y: sy - 0.8))
                    context.fill(sp, with: .color(currentKind == .cheer ? WidgetMochiPalette.scarfSage : WidgetMochiPalette.beakGold))
                case .fish:
                    let fx = w * 0.76, fy = h * 0.23
                    let bodyRect = CGRect(x: fx - 3.2, y: fy - 1.8, width: 5.2, height: 3.6)
                    context.fill(Path(ellipseIn: bodyRect), with: .color(WidgetMochiPalette.beakGold))
                    var tail = Path()
                    tail.move(to: CGPoint(x: fx + 1.6, y: fy))
                    tail.addLine(to: CGPoint(x: fx + 3.6, y: fy - 1.8))
                    tail.addLine(to: CGPoint(x: fx + 3.6, y: fy + 1.8))
                    tail.closeSubpath()
                    context.fill(tail, with: .color(WidgetMochiPalette.beakGold))
                case .rainy:
                    var drop = Path()
                    let dx = w * 0.78, dy = h * 0.22
                    drop.move(to: CGPoint(x: dx, y: dy - 2.6))
                    drop.addQuadCurve(to: CGPoint(x: dx, y: dy + 2.4), control: CGPoint(x: dx + 2.8, y: dy + 1.2))
                    drop.addQuadCurve(to: CGPoint(x: dx, y: dy - 2.6), control: CGPoint(x: dx - 2.8, y: dy + 1.2))
                    context.fill(drop, with: .color(WidgetMochiPalette.coatHip))
                case .calm, .writing:
                    var leaf = Path()
                    leaf.move(to: CGPoint(x: cx, y: cy - r))
                    leaf.addQuadCurve(to: CGPoint(x: cx + 3.6, y: cy - r - 3.2), control: CGPoint(x: cx + 3.2, y: cy - r - 0.2))
                    leaf.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx + 0.4, y: cy - r - 3.4))
                    context.fill(leaf, with: .color(WidgetMochiPalette.scarfSage))
                default:
                    break
                }
            }
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
    }
}

// MARK: - Timeline

private struct PeelEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct PeelTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PeelEntry {
        PeelEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (PeelEntry) -> Void) {
        completion(PeelEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PeelEntry>) -> Void) {
        let now = Date()
        let entry = PeelEntry(date: now, snapshot: WidgetSnapshotStore.load())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

// MARK: - 1. Penguin Status + Write-Today + Lock Screen Accessories

struct PenguinStatusWidget: Widget {
    let kind = "PenguinStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PeelTimelineProvider()) { entry in
            PenguinStatusWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPaperBackground()
                }
        }
        .configurationDisplayName("Penguin Companion")
        .description("Check on your penguin, pet them, or jump straight into today's page.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

private struct PenguinStatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: PeelEntry

    private var theme: WidgetStationeryTheme {
        WidgetStationeryTheme(colorScheme: colorScheme)
    }

    private var lang: String {
        entry.snapshot.languageCode
    }

    private var entryActionURL: URL {
        URL(string: entry.snapshot.wroteToday ? "peelpage://today" : "peelpage://compose")!
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            accessoryCircular
        case .accessoryRectangular:
            accessoryRectangular
        case .accessoryInline:
            accessoryInline
        case .systemMedium:
            mediumView
        default:
            smallView
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                WidgetPenguinBadge(mood: entry.snapshot.penguinMood, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.snapshot.penguinName)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Text("Lv.\(entry.snapshot.penguinLevel) · \(WidgetCopy.moodLabel(entry.snapshot.penguinMood, lang: lang))")
                        .font(.system(.caption2, design: .rounded))
                        .foregroundStyle(theme.inkMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Button(intent: PetPenguinIntent()) {
                    Label("\(entry.snapshot.petCountToday)", systemImage: "heart.fill")
                        .font(.system(.caption2, design: .rounded).weight(.semibold))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(theme.lavender.opacity(0.24), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                Link(destination: entryActionURL) {
                    Image(systemName: entry.snapshot.wroteToday ? "checkmark.circle.fill" : "square.and.pencil")
                        .font(.system(.callout, design: .rounded).weight(.semibold))
                        .foregroundStyle(entry.snapshot.wroteToday ? theme.sage : theme.lavender)
                }
            }

            Link(destination: entryActionURL) {
                Text(entry.snapshot.wroteToday ? WidgetCopy.journaledToday(lang) : WidgetCopy.writeToday(lang))
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(theme.stitch.opacity(0.75), lineWidth: 0.8)
                    )
            }
        }
        .padding(3)
    }

    private var mediumView: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    WidgetPenguinBadge(mood: entry.snapshot.penguinMood, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.snapshot.penguinName)
                            .font(.system(.headline, design: .rounded).weight(.bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text("Lv.\(entry.snapshot.penguinLevel) · \(WidgetCopy.moodLabel(entry.snapshot.penguinMood, lang: lang))")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(theme.inkMuted)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 10) {
                    Label(WidgetCopy.streakShort(entry.snapshot.streakDays, lang: lang), systemImage: "flame.fill")
                        .foregroundStyle(theme.fishGold)
                    Label("\(entry.snapshot.fishBalance)", systemImage: "fish.fill")
                        .foregroundStyle(theme.lavender)
                }
                .font(.system(.caption, design: .rounded).weight(.semibold))
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 8) {
                Button(intent: PetPenguinIntent()) {
                    Label(WidgetCopy.petLabel(entry.snapshot.petCountToday, lang: lang), systemImage: "heart.fill")
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.lavender.opacity(0.24), in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.lavender.opacity(0.45), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                Link(destination: entryActionURL) {
                    Label(
                        entry.snapshot.wroteToday ? WidgetCopy.openToday(lang) : WidgetCopy.writeToday(lang),
                        systemImage: entry.snapshot.wroteToday ? "checkmark.circle.fill" : "square.and.pencil"
                    )
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.stitch.opacity(0.75), lineWidth: 0.8))
                }
            }
        }
        .padding(4)
    }

    private var accessoryCircular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: entry.snapshot.wroteToday ? "checkmark.circle.fill" : "pencil.tip")
                    .font(.system(size: 16, weight: .semibold))
                Text(WidgetCopy.streakShort(entry.snapshot.streakDays, lang: lang))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
            }
        }
        .widgetURL(entryActionURL)
    }

    private var accessoryRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(entry.snapshot.penguinName)
                    .font(.system(.headline, design: .rounded))
                    .lineLimit(1)
                Text("· Lv.\(entry.snapshot.penguinLevel)")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Text(
                entry.snapshot.wroteToday
                    ? "\(WidgetCopy.journaledToday(lang)) · \(WidgetCopy.streakBadge(entry.snapshot.streakDays, lang: lang))"
                    : WidgetCopy.tapToWrite(lang)
            )
            .font(.system(.caption, design: .rounded))
            .lineLimit(1)
        }
        .widgetURL(entryActionURL)
    }

    private var accessoryInline: some View {
        Label(
            entry.snapshot.wroteToday
                ? "\(entry.snapshot.penguinName) · \(WidgetCopy.streakBadge(entry.snapshot.streakDays, lang: lang))"
                : "\(entry.snapshot.penguinName) · \(WidgetCopy.writeToday(lang))",
            systemImage: entry.snapshot.wroteToday ? "checkmark.circle" : "pencil"
        )
        .widgetURL(entryActionURL)
    }
}

// MARK: - 2. Week Mood Strip Widget

struct WeekMoodWidget: Widget {
    let kind = "WeekMoodWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PeelTimelineProvider()) { entry in
            WeekMoodWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPaperBackground()
                }
        }
        .configurationDisplayName("Week Mood Strip")
        .description("See your last 7 days of moods and current streak at a glance.")
        .supportedFamilies([.systemMedium])
    }
}

private struct WeekMoodWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: PeelEntry

    private var theme: WidgetStationeryTheme {
        WidgetStationeryTheme(colorScheme: colorScheme)
    }

    private var lang: String {
        entry.snapshot.languageCode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(WidgetCopy.thisWeek(lang))
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Label(WidgetCopy.streakBadge(entry.snapshot.streakDays, lang: lang), systemImage: "flame.fill")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.fishGold)
            }

            HStack(spacing: 7) {
                ForEach(entry.snapshot.weekMoods.prefix(7)) { day in
                    VStack(spacing: 4) {
                        WidgetMoodStamp(token: day.moodEmoji, hasEntry: day.hasEntry, theme: theme)
                        Text(day.weekdayLabel)
                            .font(.system(.caption2, design: .rounded).weight(.medium))
                            .foregroundStyle(theme.inkMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(4)
        .widgetURL(URL(string: "peelpage://calendar"))
    }
}

// MARK: - 3. Memory / Inspiration Line Widget

struct MemoryLineWidget: Widget {
    let kind = "MemoryLineWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PeelTimelineProvider()) { entry in
            MemoryLineWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPaperBackground()
                }
        }
        .configurationDisplayName("Memory Line")
        .description("A gentle prompt or memory from your PeelPage notebook.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct MemoryLineWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: PeelEntry

    private var theme: WidgetStationeryTheme {
        WidgetStationeryTheme(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                WidgetPenguinBadge(mood: entry.snapshot.penguinMood, size: 22)
                Text(entry.snapshot.penguinName)
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.inkMuted)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "quote.opening")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(theme.lavender)
            }

            Text(entry.snapshot.memoryLine)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(theme.ink)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(4)
        .widgetURL(URL(string: entry.snapshot.wroteToday ? "peelpage://today" : "peelpage://journal"))
    }
}
