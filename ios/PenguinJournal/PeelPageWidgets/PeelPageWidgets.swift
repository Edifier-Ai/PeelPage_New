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

private enum WidgetPalette {
    static let paper = Color(red: 0.98, green: 0.97, blue: 0.94)
    static let surface = Color(red: 0.95, green: 0.93, blue: 0.89)
    static let ink = Color(red: 0.17, green: 0.18, blue: 0.22)
    static let inkMuted = Color(red: 0.44, green: 0.45, blue: 0.50)
    static let lavender = Color(red: 0.62, green: 0.56, blue: 0.84)
    static let sage = Color(red: 0.49, green: 0.69, blue: 0.58)
    static let fishGold = Color(red: 0.91, green: 0.72, blue: 0.29)
}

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
                    WidgetPalette.paper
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
    let entry: PeelEntry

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
            HStack {
                Text("🐧")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.snapshot.penguinName)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(WidgetPalette.ink)
                        .lineLimit(1)
                    Text("Lv.\(entry.snapshot.penguinLevel) · \(entry.snapshot.penguinMood)")
                        .font(.system(.caption2, design: .rounded))
                        .foregroundStyle(WidgetPalette.inkMuted)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Button(intent: PetPenguinIntent()) {
                    Label("\(entry.snapshot.petCountToday)", systemImage: "heart.fill")
                        .font(.system(.caption2, design: .rounded).weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(WidgetPalette.lavender.opacity(0.24), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                Link(destination: URL(string: "peelpage://compose")!) {
                    Image(systemName: entry.snapshot.wroteToday ? "checkmark.circle.fill" : "square.and.pencil")
                        .font(.system(.callout, design: .rounded).weight(.semibold))
                        .foregroundStyle(entry.snapshot.wroteToday ? WidgetPalette.sage : WidgetPalette.lavender)
                }
            }

            Link(destination: URL(string: "peelpage://compose")!) {
                Text(entry.snapshot.wroteToday ? "Journaled today" : "Write today")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(WidgetPalette.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(WidgetPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(2)
    }

    private var mediumView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("🐧")
                        .font(.largeTitle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.snapshot.penguinName)
                            .font(.system(.headline, design: .rounded).weight(.bold))
                            .foregroundStyle(WidgetPalette.ink)
                        Text("Lv.\(entry.snapshot.penguinLevel) · \(entry.snapshot.penguinMood)")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(WidgetPalette.inkMuted)
                    }
                }

                HStack(spacing: 10) {
                    Label("\(entry.snapshot.streakDays)d", systemImage: "flame.fill")
                        .foregroundStyle(WidgetPalette.fishGold)
                    Label("\(entry.snapshot.fishBalance)", systemImage: "fish.fill")
                        .foregroundStyle(WidgetPalette.lavender)
                }
                .font(.system(.caption, design: .rounded).weight(.semibold))
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 8) {
                Button(intent: PetPenguinIntent()) {
                    Label("Pet (\(entry.snapshot.petCountToday))", systemImage: "heart.fill")
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(WidgetPalette.lavender.opacity(0.25), in: Capsule())
                }
                .buttonStyle(.plain)

                Link(destination: URL(string: "peelpage://compose")!) {
                    Label(
                        entry.snapshot.wroteToday ? "Open today" : "Write today",
                        systemImage: entry.snapshot.wroteToday ? "checkmark.circle.fill" : "square.and.pencil"
                    )
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(WidgetPalette.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(WidgetPalette.surface, in: Capsule())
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
                Text("\(entry.snapshot.streakDays)d")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
            }
        }
        .widgetURL(URL(string: "peelpage://compose"))
    }

    private var accessoryRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(entry.snapshot.penguinName)
                    .font(.system(.headline, design: .rounded))
                Text("· Lv.\(entry.snapshot.penguinLevel)")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Text(entry.snapshot.wroteToday ? "Journaled · \(entry.snapshot.streakDays)d streak" : "Tap to write today's page")
                .font(.system(.caption, design: .rounded))
                .lineLimit(1)
        }
        .widgetURL(URL(string: "peelpage://compose"))
    }

    private var accessoryInline: some View {
        Label(
            entry.snapshot.wroteToday
                ? "\(entry.snapshot.penguinName) · \(entry.snapshot.streakDays)d streak"
                : "\(entry.snapshot.penguinName) · Write today",
            systemImage: entry.snapshot.wroteToday ? "checkmark.circle" : "pencil"
        )
        .widgetURL(URL(string: "peelpage://compose"))
    }
}

// MARK: - 2. Week Mood Strip Widget

struct WeekMoodWidget: Widget {
    let kind = "WeekMoodWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PeelTimelineProvider()) { entry in
            WeekMoodWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPalette.paper
                }
        }
        .configurationDisplayName("Week Mood Strip")
        .description("See your last 7 days of moods and current streak at a glance.")
        .supportedFamilies([.systemMedium])
    }
}

private struct WeekMoodWidgetView: View {
    let entry: PeelEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("This Week")
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundStyle(WidgetPalette.ink)
                Spacer()
                Label("\(entry.snapshot.streakDays)d streak", systemImage: "flame.fill")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(WidgetPalette.fishGold)
            }

            HStack(spacing: 8) {
                ForEach(entry.snapshot.weekMoods.prefix(7)) { day in
                    VStack(spacing: 4) {
                        Text(day.moodEmoji)
                            .font(.title3)
                            .frame(width: 34, height: 34)
                            .background(
                                day.hasEntry ? WidgetPalette.lavender.opacity(0.22) : WidgetPalette.surface,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                        Text(day.weekdayLabel)
                            .font(.system(.caption2, design: .rounded).weight(.medium))
                            .foregroundStyle(WidgetPalette.inkMuted)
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
                    WidgetPalette.paper
                }
        }
        .configurationDisplayName("Memory Line")
        .description("A gentle prompt or memory from your PeelPage notebook.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct MemoryLineWidgetView: View {
    let entry: PeelEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "quote.opening")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(WidgetPalette.lavender)
                Text(entry.snapshot.penguinName)
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(WidgetPalette.inkMuted)
                Spacer()
            }

            Text(entry.snapshot.memoryLine)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(WidgetPalette.ink)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(4)
        .widgetURL(URL(string: "peelpage://journal"))
    }
}
