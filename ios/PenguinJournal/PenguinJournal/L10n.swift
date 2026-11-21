import Foundation

enum L10n {
    static let supported = ["en", "ja", "ko", "de", "fr", "es", "zh"]

    static func text(_ key: String, language: String) -> String {
        let row = table[key] ?? [:]
        return row[language] ?? row["en"] ?? key
    }

    static func format(_ key: String, language: String, _ args: CVarArg...) -> String {
        String(format: text(key, language: language), locale: Locale(identifier: language), arguments: args)
    }

    static func systemLanguage() -> String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        if code.hasPrefix("zh") { return "zh" }
        return supported.contains(code) ? code : "en"
    }

    private static let table: [String: [String: String]] = load()

    private static func load() -> [String: [String: String]] {
        let url = Bundle.main.url(forResource: "copy", withExtension: "tsv")
            ?? Bundle.main.url(forResource: "copy", withExtension: "txt")
        guard let url, let raw = try? String(contentsOf: url, encoding: .utf8) else {
            return [:]
        }
        var parsed: [String: [String: String]] = [:]
        let lines = raw.components(separatedBy: "\n")
        guard let header = lines.first else { return [:] }
        let columns = header.components(separatedBy: "\t")
        for line in lines.dropFirst() where !line.isEmpty {
            let cells = line.components(separatedBy: "\t")
            guard cells.count == columns.count else { continue }
            var row: [String: String] = [:]
            for index in 1..<columns.count {
                row[columns[index]] = cells[index]
            }
            parsed[cells[0]] = row
        }
        return parsed
    }
}
