import Foundation

enum AppLanguage: String, CaseIterable {
    case russian = "ru"
    case ukrainian = "uk"
    case english = "en"

    /// Bundle respects both the app-specific language in Settings and the
    /// system's ordered language preferences. Region/currency are independent.
    static var current: AppLanguage {
        resolve(preferredLanguages: Bundle.main.preferredLocalizations)
    }

    static func resolve(preferredLanguages: [String]) -> AppLanguage {
        for identifier in preferredLanguages {
            let code = identifier.replacingOccurrences(of: "_", with: "-")
                .split(separator: "-").first.map(String.init)?.lowercased()
            if let code, let language = AppLanguage(rawValue: code) { return language }
        }
        return .english
    }

    var locale: Locale { Locale(identifier: rawValue) }
}

/// All presentation strings use the same native language selection. Explicit
/// injection keeps translations testable without changing device preferences.
enum AppLocalization {
    static func text(_ key: String, language: AppLanguage = .current) -> String {
        let bundle = Bundle.main
        let path = bundle.path(forResource: language.rawValue, ofType: "lproj")
            ?? bundle.path(forResource: AppLanguage.english.rawValue, ofType: "lproj")
        let localizedBundle = path.flatMap(Bundle.init(path:)) ?? bundle
        return localizedBundle.localizedString(forKey: key, value: nil, table: "Localizable")
    }

    static func format(_ key: String, _ arguments: CVarArg..., language: AppLanguage = .current) -> String {
        String(format: text(key, language: language), locale: language.locale, arguments: arguments)
    }
}

/// The same expense kind can have three titles, determined by onboarding answers.
/// Store the role rather than deriving it from translated text.
enum FamilyCardRole: String, Codable, CaseIterable {
    case family
    case partner
    case children

    var localizationKey: String { "card.\(rawValue).name" }

    func localizedName(language: AppLanguage = .current) -> String {
        AppLocalization.text(localizationKey, language: language)
    }
}

extension SystemSubcategoryKey {
    var localizationKey: String { "card.\(rawValue).name" }

    func localizedName(language: AppLanguage = .current) -> String {
        AppLocalization.text(localizationKey, language: language)
    }
}

extension ExpenseCategoryType {
    var localizationKey: String { "category.\(rawValue).name" }

    func localizedName(language: AppLanguage = .current) -> String {
        AppLocalization.text(localizationKey, language: language)
    }
}

extension ExpenseCardState {
    func localizedName(language: AppLanguage = .current) -> String {
        if kind == .custom { return name }
        if kind == .family {
            // Legacy schema-7 system cards had a title but no explicit role.
            // This display-only fallback never changes saved data or custom cards.
            return (familyRole ?? FamilyCardRole.legacyRole(for: name))?
                .localizedName(language: language) ?? name
        }
        return SystemSubcategoryKey(rawValue: kind.rawValue)?.localizedName(language: language) ?? name
    }
}

extension AppBudgetHistoryOperation {
    func expenseTitle(in state: AppBudgetState?, language: AppLanguage) -> String {
        guard let state, let category else { return title }
        let cards = category == .essentials ? state.essentials.cards : state.wants.cards
        return expenseTitle(cards: cards, language: language)
    }

    func expenseTitle(cards: [ExpenseCardState], language: AppLanguage) -> String {
        guard let card = cards.first(where: { $0.id == cardID }), card.kind != .custom else { return title }
        return card.localizedName(language: language)
    }
}

extension FinanceAccountState {
    func localizedName(language: AppLanguage = .current) -> String {
        switch kind {
        case .emergencyFund: return SystemSubcategoryKey.emergencyFund.localizedName(language: language)
        case .currencySavings: return SystemSubcategoryKey.currency.localizedName(language: language)
        case .savings: return SystemSubcategoryKey.savings.localizedName(language: language)
        case .goal: return name // A user-entered goal name is never translated.
        }
    }
}

extension FamilyCardRole {
    static func legacyRole(for name: String) -> FamilyCardRole? {
        switch name {
        case "Семья": return .family
        case "Партнер", "Партнёр": return .partner
        case "Дети": return .children
        default: return nil
        }
    }
}
