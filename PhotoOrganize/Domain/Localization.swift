import Foundation
import Observation

/// App language is independent from library/session persistence. Changing it never resets navigation or decisions.
@Observable final class AppLanguage {
    static let shared = AppLanguage()
    var choice: String {
        didSet { UserDefaults.standard.set(choice, forKey: "kacha.language") }
    }
    init() { choice = UserDefaults.standard.string(forKey: "kacha.language") ?? "system" }
    static func resolved(_ choice: String, preferred: [String] = Locale.preferredLanguages) -> String {
        if choice == "en" || choice == "zh-Hans" { return choice }
        return preferred.first?.hasPrefix("zh") == true ? "zh-Hans" : "en"
    }
    var code: String { Self.resolved(choice) }
    var locale: Locale { Locale(identifier: code) }
}

enum Localization {
    static var resourceBundle: Bundle {
        #if SWIFT_PACKAGE
        .module
        #else
        .main
        #endif
    }
    static func catalog(_ language: String) -> [String: String] {
        guard let path = resourceBundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let result = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] else { return [:] }
        return result
    }
    static let english = catalog("en")
    static let chinese = catalog("zh-Hans")

    private static let englishSingularRules: [(regex: NSRegularExpression, replacement: String)] = {
        ["items", "photos", "videos", "groups"].compactMap { noun in
            let pattern = "(?<![0-9])1 ((?:demo |similar |duplicate |selected |later |matching )?)" + noun + "\\b"
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return (regex, "1 $1" + String(noun.dropLast()))
        }
    }()

    private static let storedParameterizedKeys: [(key: String, regex: NSRegularExpression)] = {
        english.keys
            .filter { $0.contains("%@") }
            .sorted { $0.count > $1.count }
            .compactMap { key in
                let pattern = "^" + key.components(separatedBy: "%@").map(NSRegularExpression.escapedPattern).joined(separator: "([\\s\\S]*?)") + "$"
                guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
                return (key, regex)
            }
    }()

    private static let storedLiteralKeys: [String] = {
        english.keys
            .filter { !$0.contains("%@") }
            .sorted { $0.count > $1.count }
    }()

    static func text(_ key: String, arguments: [String] = [], language: String) -> String {
        let format = (language == "en" ? english[key] : chinese[key]) ?? key
        // Replace placeholders in one pass: user/system text containing %@ cannot be interpreted as a new argument.
        var result: String
        if arguments.isEmpty || !format.contains("%@") {
            result = format
        } else {
            let pieces = format.components(separatedBy: "%@")
            result = pieces[0]
            for (i, piece) in pieces.dropFirst().enumerated() {
                result += (i < arguments.count ? arguments[i] : "%@") + piece
            }
        }
        if language == "en", result.contains("1 ") {
            for rule in englishSingularRules {
                let range = NSRange(result.startIndex..., in: result)
                result = rule.regex.stringByReplacingMatches(in: result, range: range, withTemplate: rule.replacement)
            }
        }
        return result
    }
    /// Older snapshots contain Chinese result strings. Translate those at display time without rewriting saved data.
    static func stored(_ value: String, language: String) -> String {
        if chinese[value] != nil { return text(value, language: language) }
        let fullRange = NSRange(value.startIndex..., in: value)
        for entry in storedParameterizedKeys {
            guard let match = entry.regex.firstMatch(in: value, range: fullRange) else { continue }
            let nsValue = value as NSString
            let args = (1..<match.numberOfRanges).map { nsValue.substring(with: match.range(at: $0)) }
            return text(entry.key, arguments: args, language: language)
        }
        // Analysis reasons consist of a few separately stored sentences.
        var result = value
        for key in storedLiteralKeys where result.contains(key) {
            result = result.replacingOccurrences(of: key, with: text(key, language: language))
        }
        return result
    }
}

func L(_ key: String, _ arguments: String...) -> String {
    Localization.text(key, arguments: arguments, language: AppLanguage.shared.code)
}
func LT(_ value: String) -> String { Localization.stored(value, language: AppLanguage.shared.code) }
func LDate(_ date: Date, time: Bool = false) -> String {
    date.formatted(Date.FormatStyle(date: .abbreviated, time: time ? .shortened : .omitted).locale(AppLanguage.shared.locale))
}
