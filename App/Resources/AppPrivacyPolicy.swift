import Foundation

enum AppPrivacyPolicy {
    /// The URL contains no budget values, user identifiers or tracking parameters.
    static func url(language: AppLanguage = .current) -> URL {
        // Both the fixed address and language fragments are controlled by the app.
        URL(string: "https://anfibik.github.io/smart-money-privacy/#\(language.rawValue)")!
    }
}
