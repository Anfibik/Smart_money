import Foundation

extension ForeignHolding {
    var summaryText: String {
        AppLocalization.format("Currency: %@", AppCurrencyFormatter.string(amount, currencyCode: currencyCode))
    }
}

enum AppCurrencyFormatter {
    static func symbol(for currencyCode: String) -> String {
        switch currencyCode {
        case "UAH":
            return "₴"
        case ForeignCurrencyType.usd.rawValue:
            return "$"
        case ForeignCurrencyType.eur.rawValue:
            return "€"
        case ForeignCurrencyType.gbp.rawValue:
            return "£"
        case ForeignCurrencyType.chf.rawValue:
            return "CHF"
        case ForeignCurrencyType.pln.rawValue:
            return "zł"
        case ForeignCurrencyType.cad.rawValue:
            return "C$"
        case ForeignCurrencyType.jpy.rawValue:
            return "¥"
        case ForeignCurrencyType.cny.rawValue:
            return "CN¥"
        case ForeignCurrencyType.rub.rawValue:
            return "₽"
        case BaseCurrencyType.byn.rawValue:
            return "Br"
        default:
            return currencyCode
        }
    }

    static func string(_ value: Double, currencyCode: String, locale: Locale = AppLocale.numbers) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.currencySymbol = symbol(for: currencyCode)
        // Preserve the ledger's two-decimal precision, including JPY.
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        guard value.isFinite else { return "—" }
        return formatter.string(from: NSNumber(value: value == 0 ? 0 : value)) ?? "—"
    }

    static func numberString(_ value: Double, fractionDigits: Int = 0, locale: Locale = AppLocale.numbers) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        guard value.isFinite else { return "—" }
        return formatter.string(from: NSNumber(value: value)) ?? "—"
    }

    static func percentString(_ value: Double, locale: Locale = AppLocale.numbers) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .percent
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: value / 100)) ?? "—"
    }
}
