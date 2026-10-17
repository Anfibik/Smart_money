import Foundation

enum AppLocale {
    /// Region/number preferences are independent of the selected budget currency.
    static var numbers: Locale { .autoupdatingCurrent }
    static var dates: Locale { dateLocale(language: .current, regionLocale: .autoupdatingCurrent) }

    static func dateLocale(language: AppLanguage, regionLocale: Locale) -> Locale {
        if regionLocale.language.languageCode?.identifier == language.rawValue { return regionLocale }
        var components = Locale.Components(locale: regionLocale)
        components.languageComponents.languageCode = Locale.LanguageCode(language.rawValue)
        return Locale(components: components)
    }
}

enum AppDateFormatter {
    enum Style { case day, monthAndYear, dateAndTime, time, cardTimestamp }

    static func string(_ date: Date, style: Style, locale: Locale = AppLocale.dates,
                       calendar: Calendar = .current, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        switch style {
        case .day:
            formatter.doesRelativeDateFormatting = true
            formatter.dateStyle = .long
        case .monthAndYear:
            formatter.setLocalizedDateFormatFromTemplate("yLLLL")
        case .dateAndTime:
            formatter.dateStyle = .short
            formatter.timeStyle = .short
        case .time:
            formatter.timeStyle = .short
        case .cardTimestamp:
            formatter.setLocalizedDateFormatFromTemplate("MMMdjmm")
        }
        return formatter.string(from: date)
    }

    static func monthName(_ month: Int, locale: Locale = AppLocale.dates) -> String {
        guard (1...12).contains(month) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        return formatter.standaloneMonthSymbols[month - 1].capitalized(with: locale)
    }
}
