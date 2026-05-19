import Foundation

struct TranscriptionLanguageHint {
    let primaryLanguageCode: String?
    let likelyLanguageCodes: [String]

    static var current: TranscriptionLanguageHint {
        TranscriptionLanguageHint(
            preferredLanguages: Locale.preferredLanguages,
            currentLocale: .autoupdatingCurrent
        )
    }

    init(preferredLanguages: [String], currentLocale: Locale) {
        var candidates = preferredLanguages.compactMap(Self.languageCode(fromLocaleIdentifier:))

        if let localeLanguageCode = currentLocale.language.languageCode?.identifier {
            candidates.append(localeLanguageCode)
        }

        if let regionCode = currentLocale.region?.identifier {
            candidates.append(contentsOf: Self.languageCodes(forRegionCode: regionCode))
        }

        likelyLanguageCodes = Self.uniqueLanguageCodes(candidates)
        primaryLanguageCode = likelyLanguageCodes.first
    }

    private static func languageCode(fromLocaleIdentifier identifier: String) -> String? {
        let languageCode = Locale(identifier: identifier).language.languageCode?.identifier
        return normalizedISO6391LanguageCode(languageCode)
    }

    private static func languageCodes(forRegionCode regionCode: String) -> [String] {
        switch regionCode.uppercased() {
        case "AT", "DE":
            ["de"]
        case "BE":
            ["nl", "fr", "de"]
        case "BR":
            ["pt"]
        case "CA":
            ["en", "fr"]
        case "CH":
            ["de", "fr", "it"]
        case "ES", "MX":
            ["es"]
        case "FR":
            ["fr"]
        case "GB", "IE", "US":
            ["en"]
        case "IN":
            ["hi", "en"]
        case "IT":
            ["it"]
        case "NL":
            ["nl"]
        case "PL":
            ["pl"]
        case "PT":
            ["pt"]
        case "SE":
            ["sv"]
        default:
            []
        }
    }

    private static func uniqueLanguageCodes(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            guard let languageCode = normalizedISO6391LanguageCode(value), !seen.contains(languageCode) else {
                return nil
            }

            seen.insert(languageCode)
            return languageCode
        }
    }

    private static func normalizedISO6391LanguageCode(_ value: String?) -> String? {
        guard let value else { return nil }

        let languageCode = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard languageCode.count == 2, languageCode.allSatisfy(\.isLetter) else {
            return nil
        }

        return languageCode
    }
}
