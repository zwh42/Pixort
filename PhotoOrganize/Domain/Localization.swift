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
    static func text(_ key: String, arguments: [String] = [], language: String) -> String {
        let format = (language == "en" ? english[key] : chinese[key]) ?? key
        // Replace placeholders in one pass: user/system text containing %@ cannot be interpreted as a new argument.
        let pieces = format.components(separatedBy: "%@")
        var result = pieces[0]
        for (i, piece) in pieces.dropFirst().enumerated() {
            result += (i < arguments.count ? arguments[i] : "%@") + piece
        }
        if language == "en" {
            for noun in ["items", "photos", "videos", "groups"] {
                result = result.replacingOccurrences(of: "(?<![0-9])1 ((?:demo |similar |duplicate |selected |later |matching )?)" + noun + "\\b", with: "1 $1" + noun.dropLast(), options: .regularExpression)
            }
        }
        return result
    }
    /// Older snapshots contain Chinese result strings. Translate those at display time without rewriting saved data.
    static func stored(_ value: String, language: String) -> String {
        if chinese[value] != nil { return text(value, language: language) }
        for key in english.keys.sorted(by: { $0.count > $1.count }) where key.contains("%@") {
            let pattern = "^" + key.components(separatedBy: "%@").map(NSRegularExpression.escapedPattern).joined(separator: "([\\s\\S]*?)") + "$"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) else { continue }
            let args = (1..<match.numberOfRanges).map { (value as NSString).substring(with: match.range(at: $0)) }
            return text(key, arguments: args, language: language)
        }
        // Analysis reasons consist of a few separately stored sentences.
        var result = value
        for key in english.keys.sorted(by: { $0.count > $1.count }) where !key.contains("%@") {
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
