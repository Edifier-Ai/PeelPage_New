import Foundation

public enum DateKeys {
    public static func day(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return format(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public static func month(fromDayKey key: String) -> String {
        String(key.prefix(7))
    }

    public static func format(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func parse(_ key: String) -> DateComponents? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = year
        components.month = month
        components.day = day
        guard components.isValidDate else {
            return nil
        }
        return components
    }

    public static func addingDays(_ key: String, _ delta: Int) -> String? {
        guard let components = parse(key),
              let date = components.date else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let shifted = calendar.date(byAdding: .day, value: delta, to: date) else {
            return nil
        }
        return day(shifted, timeZone: calendar.timeZone)
    }

    /// Streak counts consecutive entry dates ending today, or yesterday if today is still empty.
    public static func currentStreak(entryDates: Set<String>, today: String) -> Int {
        var cursor: String
        if entryDates.contains(today) {
            cursor = today
        } else if let yesterday = addingDays(today, -1), entryDates.contains(yesterday) {
            cursor = yesterday
        } else {
            return 0
        }

        var count = 0
        while entryDates.contains(cursor) {
            count += 1
            guard let previous = addingDays(cursor, -1) else { break }
            cursor = previous
        }
        return count
    }
}
