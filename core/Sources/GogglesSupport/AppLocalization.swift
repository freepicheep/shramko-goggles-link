// Multi-language UI string loader for all 14 languages in assets/i18n/*.json.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public struct AppLanguage: Equatable, Hashable, Sendable {
    public let code: String
    public let displayName: String

    public init(code: String, displayName: String) {
        self.code = code
        self.displayName = displayName
    }
}

public struct AppLocalization: Equatable, Sendable {
    public static let defaultLanguageCode = "en"

    public let languageCode: String
    public let availableLanguages: [AppLanguage]
    private let tables: [String: [String: String]]

    public init(languageCode: String = defaultLanguageCode, tables: [String: [String: String]]) {
        self.tables = tables
        let chosen = tables[languageCode] != nil ? languageCode : Self.defaultLanguageCode
        self.languageCode = chosen
        self.availableLanguages = tables.keys.sorted().map { code in
            AppLanguage(code: code, displayName: tables[code]?["language.name"] ?? code)
        }
    }

    /// Loads every `*.json` file in `directory` (e.g. `assets/i18n/`).
    public static func load(from directory: URL, preferredLanguage: String = defaultLanguageCode) -> AppLocalization {
        var tables: [String: [String: String]] = [:]
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "json" {
                let code = file.deletingPathExtension().lastPathComponent
                if let data = try? Data(contentsOf: file),
                   let dict = try? JSONDecoder().decode([String: String].self, from: data) {
                    tables[code] = dict
                }
            }
        }
        return AppLocalization(languageCode: preferredLanguage, tables: tables)
    }

    /// Returns a new copy switched to `code` (falls back to English if unavailable).
    public func switching(to code: String) -> AppLocalization {
        AppLocalization(languageCode: code, tables: tables)
    }

    /// Looks up `key` in the active language, falling back to English, then `fallback` (or `key`).
    /// Replaces `{name}` placeholders using `substitutions`.
    public func string(
        _ key: String,
        fallback: String? = nil,
        substitutions: [String: String] = [:]
    ) -> String {
        var value = tables[languageCode]?[key]
            ?? tables[Self.defaultLanguageCode]?[key]
            ?? fallback
            ?? key
        for (name, replacement) in substitutions {
            value = value.replacingOccurrences(of: "{\(name)}", with: replacement)
        }
        return value
    }
}
