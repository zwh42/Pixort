import Foundation
import Observation

/// Public release information only. Never store credentials in this resource.
enum ReleaseConfiguration {
    private static let values: [String: String] = {
        guard let url = Bundle.main.url(forResource: "ReleaseConfiguration", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        else { return [:] }
        return values
    }()

    static func value(_ key: String) -> String? {
        guard let value = values[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    @MainActor static func webURL(_ key: String) -> URL? {
        let localized = value(key + "." + AppLanguage.shared.code) ?? value(key)
        guard let value = localized, let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    static var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(version) (\(build))"
    }

    static var privacyText: String? {
        guard let url = Bundle.main.url(forResource: "PrivacyPolicy", withExtension: "txt",
                                        subdirectory: nil, localization: AppLanguage.shared.code) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

/// Public support information fetched from the App's own mainland backend.
/// Photo data, identifiers and location are never included in this request.
@MainActor @Observable
final class SupportInformation {
    private struct Response: Decodable {
        let schemaVersion: Int
        let supportEmail: String
        let messageZhHans: String
        let messageEn: String
    }

    private(set) var email = ReleaseConfiguration.value("supportEmail") ?? ""
    private(set) var messageZhHans = ""
    private(set) var messageEn = ""

    var message: String {
        AppLanguage.shared.code == "zh-Hans" ? messageZhHans : messageEn
    }

    func refresh() async {
        guard let url = ReleaseConfiguration.webURL("supportInformationURL") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  response.statusCode == 200, data.count <= 8_192 else { return }
            let payload = try JSONDecoder().decode(Response.self, from: data)
            let email = payload.supportEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            guard payload.schemaVersion == 1,
                  email.count <= 254,
                  email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil,
                  payload.messageZhHans.count <= 500,
                  payload.messageEn.count <= 500 else { return }
            // Older servers still return a personal address. Keep the bundled contact in that case.
            if email.lowercased().hasSuffix("@beyondthisday.cc") { self.email = email }
            messageZhHans = payload.messageZhHans
            messageEn = payload.messageEn
        } catch {
            // The bundled support contact remains available offline.
        }
    }
}
