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

// MARK: - Crisp Custom Vector Penguin & Mood Badges (Zero System Emoji)

private struct WidgetPenguinBadge: View {
    let mood: String
    var size: CGFloat = 38

    private let headSlate = Color(red: 0.224, green: 0.239, blue: 0.282)
    private let faceCream = Color(red: 0.988, green: 0.976, blue: 0.949)
    private let eyeInk = Color(red: 0.149, green: 0.125, blue: 0.106)
    private let beakAmber = Color(red: 0.933, green: 0.624, blue: 0.235)
    private let blushCoral = Color(red: 0.925, green: 0.569, blue: 0.549)
    private let scarfSage = Color(red: 0.443, green: 0.627, blue: 0.514)
    private let stickerBacking = Color(red: 0.992, green: 0.984, blue: 0.965)

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let cx = w * 0.5
            let cy = h * 0.5

            // Die-cut warm sticker backing
            let bgRect = CGRect(x: w * 0.04, y: h * 0.04, width: w * 0.92, height: h * 0.92)
            context.fill(Path(ellipseIn: bgRect), with: .color(stickerBacking))

            // Penguin plump head dome
            let headRect = CGRect(x: w * 0.14, y: h * 0.12, width: w * 0.72, height: h * 0.68)
            context.fill(Path(ellipseIn: headRect), with: .color(headSlate))

            // Warm ivory facial mask (two soft overlapping cheeks + brow)
            let leftMask = CGRect(x: w * 0.23, y: h * 0.28, width: w * 0.32, height: h * 0.44)
            let rightMask = CGRect(x: w * 0.45, y: h * 0.28, width: w * 0.32, height: h * 0.44)
            let centerMask = CGRect(x: w * 0.30, y: h * 0.34, width: w * 0.40, height: h * 0.39)
            context.fill(Path(ellipseIn: leftMask), with: .color(faceCream))
            context.fill(Path(ellipseIn: rightMask), with: .color(faceCream))
            context.fill(Path(ellipseIn: centerMask), with: .color(faceCream))

            // Rosy cheek blush
            let blushL = CGRect(x: w * 0.24, y: h * 0.50, width: w * 0.12, height: h * 0.075)
            let blushR = CGRect(x: w * 0.64, y: h * 0.50, width: w * 0.12, height: h * 0.075)
            context.fill(Path(ellipseIn: blushL), with: .color(blushCoral.opacity(0.62)))
            context.fill(Path(ellipseIn: blushR), with: .color(blushCoral.opacity(0.62)))

            // Expressive eyes in constant dark penguinEyeInk
            let lower = mood.lowercased()
            let eyeY = h * 0.44
            let leftEyeX = w * 0.36
            let rightEyeX = w * 0.64

            if lower.contains("happy") || lower.contains("cozy") {
                for ex in [leftEyeX, rightEyeX] {
                    var arc = Path()
                    arc.move(to: CGPoint(x: ex - w * 0.055, y: eyeY + h * 0.015))
                    arc.addQuadCurve(
                        to: CGPoint(x: ex + w * 0.055, y: eyeY + h * 0.015),
                        control: CGPoint(x: ex, y: eyeY - h * 0.055)
                    )
                    context.stroke(
                        arc,
                        with: .color(eyeInk),
                        style: StrokeStyle(lineWidth: max(1.6, w * 0.048), lineCap: .round)
                    )
                }
            } else if lower.contains("sleep") {
                for ex in [leftEyeX, rightEyeX] {
                    var lid = Path()
                    lid.move(to: CGPoint(x: ex - w * 0.055, y: eyeY))
                    lid.addQuadCurve(
                        to: CGPoint(x: ex + w * 0.055, y: eyeY),
                        control: CGPoint(x: ex, y: eyeY + h * 0.045)
                    )
                    context.stroke(
                        lid,
                        with: .color(eyeInk),
                        style: StrokeStyle(lineWidth: max(1.5, w * 0.045), lineCap: .round)
                    )
                }
            } else {
                let r = max(2.0, w * 0.052)
                for ex in [leftEyeX, rightEyeX] {
                    let eyeRect = CGRect(x: ex - r, y: eyeY - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: eyeRect), with: .color(eyeInk))
                    let glint = CGRect(x: ex - r * 0.45, y: eyeY - r * 0.55, width: r * 0.65, height: r * 0.65)
                    context.fill(Path(ellipseIn: glint), with: .color(.white))
                }
            }

            // Plump amber diamond/rounded beak
            var beak = Path()
            beak.move(to: CGPoint(x: cx, y: h * 0.46))
            beak.addQuadCurve(to: CGPoint(x: cx + w * 0.085, y: h * 0.525), control: CGPoint(x: cx + w * 0.075, y: h * 0.47))
            beak.addQuadCurve(to: CGPoint(x: cx, y: h * 0.585), control: CGPoint(x: cx + w * 0.055, y: h * 0.58))
            beak.addQuadCurve(to: CGPoint(x: cx - w * 0.085, y: h * 0.525), control: CGPoint(x: cx - w * 0.055, y: h * 0.58))
            beak.closeSubpath()
            context.fill(beak, with: .color(beakAmber))

            // Cozy knitted sage scarf collar
            let scarfRect = CGRect(x: w * 0.22, y: h * 0.70, width: w * 0.56, height: h * 0.15)
            context.fill(Path(roundedRect: scarfRect, cornerRadius: h * 0.075), with: .color(scarfSage))
            let tailRect = CGRect(x: cx + w * 0.06, y: h * 0.76, width: w * 0.13, height: h * 0.15)
            context.fill(Path(roundedRect: tailRect, cornerRadius: w * 0.045), with: .color(scarfSage))

            context.stroke(
                Path(ellipseIn: bgRect),
                with: .color(Color(red: 0.82, green: 0.77, blue: 0.69)),
                lineWidth: 1.0
            )
            _ = cy
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct WidgetMoodStamp: View {
    let token: String
    let hasEntry: Bool
    let theme: WidgetStationeryTheme

    private var iconSpec: (symbol: String, color: Color) {
        let lower = token.lowercased()
        if !hasEntry || lower == "none" || lower == "·" {
            return ("circle.dotted", theme.inkMuted.opacity(0.45))
        }
        if lower.contains("happy") { return ("sun.max.fill", theme.fishGold) }
        if lower.contains("cozy") { return ("heart.fill", theme.coral) }
        if lower.contains("coffee") { return ("cup.and.saucer.fill", theme.fishGold) }
        if lower.contains("rain") { return ("cloud.rain.fill", theme.lavender) }
        if lower.contains("star") { return ("sparkles", theme.fishGold) }
        if lower.contains("sleep") { return ("moon.zzz.fill", theme.lavender) }
        if lower.contains("writ") { return ("pencil.and.scribble", theme.sage) }
        return ("leaf.fill", theme.sage)
    }

    var body: some View {
        let spec = iconSpec
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hasEntry ? spec.color.opacity(theme.isDark ? 0.22 : 0.18) : theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            hasEntry ? spec.color.opacity(0.45) : theme.stitch.opacity(0.65),
                            lineWidth: 0.9
                        )
                )

            Image(systemName: spec.symbol)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(spec.color)
        }
        .frame(width: 34, height: 34)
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
