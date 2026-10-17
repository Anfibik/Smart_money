import XCTest
@testable import Smart_money

final class CurrencyInputFormatterTests: XCTestCase {
    private let regions = ["en_US", "en_GB", "uk_UA", "ru_RU", "de_DE", "fr_FR", "de_CH", "en_IN"]

    func testRegionalCurrencyDisplaySeparatorsPositionAndPrecision() {
        XCTAssertEqual(AppCurrencyFormatter.string(1_234.5, currencyCode: "USD", locale: Locale(identifier: "en_US")), "$1,234.50")
        let german = AppCurrencyFormatter.string(1_234.5, currencyCode: "EUR", locale: Locale(identifier: "de_DE"))
        XCTAssertEqual(spaces(german), "1.234,50 €")
        for identifier in ["uk_UA", "ru_RU"] {
            XCTAssertEqual(spaces(AppCurrencyFormatter.string(1_234.5, currencyCode: "UAH", locale: Locale(identifier: identifier))), "1 234,50 ₴")
        }
        XCTAssertTrue(AppCurrencyFormatter.string(1.25, currencyCode: "JPY", locale: Locale(identifier: "en_US")).contains("1.25"))
        XCTAssertEqual(AppCurrencyFormatter.string(.nan, currencyCode: "USD"), "—")
        XCTAssertEqual(AppCurrencyFormatter.string(.infinity, currencyCode: "USD"), "—")
        XCTAssertFalse(AppCurrencyFormatter.string(-0.0, currencyCode: "USD").contains("-"))
    }

    func testUnambiguousPastedAmountsAcrossRegions() {
        for identifier in regions {
            let locale = Locale(identifier: identifier)
            for input in ["1234.56", "1234,56", "1,234.56", "1.234,56", "1 234,56",
                          "1\u{00A0}234.56", "1\u{202F}234,56", "1'234.56", "1’234,56", "+1234.56"] {
                XCTAssertEqual(CurrencyInputFormatter.value(from: input, locale: locale), 1_234.56, accuracy: 0.00001, "\(identifier): \(input)")
                let text = CurrencyInputFormatter.sanitized(input, locale: locale)
                XCTAssertEqual(text, "1234" + (locale.decimalSeparator ?? ".") + "56")
                XCTAssertEqual(CurrencyInputFormatter.sanitized(text, locale: locale), text)
            }
        }
    }

    func testAmbiguousSingleSeparatorFollowsRegionWithoutTruncation() {
        let us = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        let ua = Locale(identifier: "uk_UA")
        XCTAssertEqual(CurrencyInputFormatter.value(from: "1,234", locale: us), 1234)
        XCTAssertEqual(CurrencyInputFormatter.value(from: "1.234", locale: de), 1234)
        XCTAssertTrue(CurrencyInputFormatter.value(from: "1,234", locale: ua).isNaN)
        XCTAssertTrue(CurrencyInputFormatter.value(from: "1.234", locale: us).isNaN)
        XCTAssertTrue(CurrencyInputFormatter.value(from: "1,234", locale: de).isNaN)
        XCTAssertTrue(CurrencyInputFormatter.value(from: "1.234", locale: ua).isNaN)
        XCTAssertEqual(CurrencyInputFormatter.value(from: "1,234,567", locale: us), 1_234_567)
        XCTAssertEqual(CurrencyInputFormatter.value(from: "1.234.567", locale: de), 1_234_567)
        XCTAssertEqual(CurrencyInputFormatter.value(from: "12,34,567.89", locale: Locale(identifier: "en_IN")), 1_234_567.89, accuracy: 0.00001)
    }

    func testInvalidPasteIsNeverPartiallyParsedOrSilentlyChanged() {
        let invalid = ["12a 345,678 ₴", "12a345", "$123.45", "123 ₴", "USD 123", "1e3",
                       "NaN", "Infinity", "--12", "12-3", "12+3", "(123)", "12 34",
                       "1,2,456.78", "1..2", "1,,2", "1.2.3", "1,2,3", "1,234.567",
                       "1.234,567", "12.3456", "½", "10\n20", "10\t20", "1 234'567", "-"]
        for identifier in regions {
            let locale = Locale(identifier: identifier)
            for input in invalid {
                XCTAssertTrue(CurrencyInputFormatter.value(from: input, locale: locale).isNaN, "\(identifier): \(input)")
                XCTAssertEqual(CurrencyInputFormatter.sanitized(input, locale: locale), input)
                XCTAssertNotNil(CurrencyInputFormatter.validationMessage(input, locale: locale))
            }
        }
    }

    func testNegativeValuesCannotTurnIntoPositiveDeposits() {
        for identifier in regions {
            let locale = Locale(identifier: identifier)
            for input in ["-20000", "−20 000"] {
                XCTAssertEqual(CurrencyInputFormatter.value(from: input, allowsNegative: true, locale: locale), -20_000)
                XCTAssertTrue(CurrencyInputFormatter.value(from: input, allowsNegative: false, locale: locale).isNaN)
                XCTAssertEqual(CurrencyInputFormatter.sanitized(input, allowsNegative: false, locale: locale), input)
            }
            XCTAssertEqual(CurrencyInputFormatter.value(from: "", locale: locale), 0)
            XCTAssertNil(CurrencyInputFormatter.validationMessage("", locale: locale))
            XCTAssertTrue(CurrencyInputFormatter.value(from: "-", locale: locale).isNaN)
        }
    }

    func testFourFractionDigitsAreExplicitAndNeverTruncated() {
        let locale = Locale(identifier: "uk_UA")
        XCTAssertEqual(CurrencyInputFormatter.sanitized("41.1234", maximumFractionDigits: 4, locale: locale), "41,1234")
        XCTAssertEqual(CurrencyInputFormatter.value(from: "41,1234", maximumFractionDigits: 4, locale: locale), 41.1234, accuracy: 0.000001)
        XCTAssertEqual(CurrencyInputFormatter.sanitized("41.12345", maximumFractionDigits: 4, locale: locale), "41.12345")
        XCTAssertTrue(CurrencyInputFormatter.value(from: "41.12345", maximumFractionDigits: 4, locale: locale).isNaN)
    }

    func testUnicodeDigitsAndSpaceSeparators() {
        let locale = Locale(identifier: "uk_UA")
        for input in ["１２３４,５６", "١٢٣٤٫٥٦", "1\u{202F}234,56"] {
            XCTAssertEqual(CurrencyInputFormatter.value(from: input, locale: locale), 1234.56, accuracy: 0.00001)
        }
        XCTAssertTrue(CurrencyInputFormatter.value(from: "1\u{200B}234", locale: locale).isNaN)
    }

    func testKeypadEntryBackspaceAndDecimalAreStableAcrossRegions() {
        for identifier in regions {
            let locale = Locale(identifier: identifier)
            var input = ""
            for digit in "1234567" {
                input = CurrencyInputFormatter.appendingDigit(String(digit), to: input, locale: locale)
            }
            XCTAssertEqual(input, "1234567")
            input = CurrencyInputFormatter.appendingDecimal(to: input, locale: locale)
            XCTAssertEqual(CurrencyInputFormatter.appendingDecimal(to: input, locale: locale), input)
            input = CurrencyInputFormatter.appendingDigit("8", to: input, locale: locale)
            input = CurrencyInputFormatter.appendingDigit("9", to: input, locale: locale)
            XCTAssertEqual(CurrencyInputFormatter.value(from: input, locale: locale), 1_234_567.89, accuracy: 0.00001)
            XCTAssertEqual(CurrencyInputFormatter.appendingDigit("5", to: input, locale: locale), input)
            input.removeLast()
            XCTAssertEqual(CurrencyInputFormatter.value(from: input, locale: locale), 1_234_567.8, accuracy: 0.00001)
            XCTAssertEqual(CurrencyInputFormatter.appendingDecimal(to: "", locale: locale), "0" + (locale.decimalSeparator ?? "."))
        }
    }

    func testPrefillAndRoundTripDoNotDependOnLanguageOrCurrency() {
        for identifier in regions {
            let locale = Locale(identifier: identifier)
            for value in [0.0, 0.01, 1_234.56, -1_234.56, 1_000_000_000, 12_345_678_901.25] {
                let text = CurrencyInputFormatter.string(value, locale: locale)
                XCTAssertFalse(text.contains("e"))
                XCTAssertEqual(CurrencyInputFormatter.value(from: text, locale: locale), value, accuracy: 0.00001)
            }
            XCTAssertTrue(BudgetInputLimit.isValid(CurrencyInputFormatter.value(from: CurrencyInputFormatter.string(1_000_000_000, locale: locale), locale: locale)))
            XCTAssertFalse(BudgetInputLimit.isValid(CurrencyInputFormatter.value(from: "1000000000" + (locale.decimalSeparator ?? ".") + "01", locale: locale)))
            XCTAssertTrue(CurrencyInputFormatter.value(from: String(repeating: "9", count: 600), locale: locale).isNaN)
        }
    }

    func testBaseCurrencyCatalogRemainsIndependentOfRegion() {
        XCTAssertEqual(BaseCurrencyType.allCases.map(\.rawValue), [
            "UAH", "USD", "EUR", "GBP", "CHF", "PLN", "CAD", "JPY", "CNY", "RUB", "BYN"
        ])
        for identifier in regions {
            for currency in BaseCurrencyType.allCases {
                XCTAssertTrue(AppCurrencyFormatter.string(1234.5, currencyCode: currency.rawValue, locale: Locale(identifier: identifier))
                    .contains(AppCurrencyFormatter.symbol(for: currency.rawValue)))
            }
        }
    }

    func testDateLanguageAndRegionRemainIndependent() {
        let englishUA = AppLocale.dateLocale(language: .english, regionLocale: Locale(identifier: "uk_UA"))
        let ukrainianUS = AppLocale.dateLocale(language: .ukrainian, regionLocale: Locale(identifier: "en_US"))
        XCTAssertEqual(englishUA.region?.identifier, "UA")
        XCTAssertEqual(englishUA.language.languageCode?.identifier, "en")
        XCTAssertEqual(ukrainianUS.region?.identifier, "US")
        XCTAssertEqual(ukrainianUS.language.languageCode?.identifier, "uk")
        XCTAssertEqual(AppDateFormatter.monthName(9, locale: englishUA), "September")
        XCTAssertEqual(AppDateFormatter.monthName(9, locale: ukrainianUS), "Вересень")
        XCTAssertEqual(AppDateFormatter.monthName(9, locale: Locale(identifier: "ru_RU")), "Сентябрь")
        XCTAssertEqual(AppDateFormatter.monthName(0), "")
    }

    func testDateFormattingRespectsRegionAndDoesNotChangePeriodIdentity() throws {
        var calendar = Calendar(identifier: .gregorian)
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.timeZone = zone
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 18, minute: 45)))
        let us = Locale(identifier: "en_US")
        let gb = Locale(identifier: "en_GB")
        let usTime = AppDateFormatter.string(date, style: .time, locale: us, calendar: calendar, timeZone: zone)
        let gbTime = AppDateFormatter.string(date, style: .time, locale: gb, calendar: calendar, timeZone: zone)
        XCTAssertTrue(usTime.contains("6:45"))
        XCTAssertTrue(usTime.contains("PM"))
        XCTAssertEqual(gbTime, "18:45")
        for identifier in regions {
            for style in [AppDateFormatter.Style.day, .monthAndYear, .dateAndTime, .time, .cardTimestamp] {
                XCTAssertFalse(AppDateFormatter.string(date, style: style, locale: Locale(identifier: identifier), calendar: calendar, timeZone: zone).isEmpty)
                XCTAssertEqual(BudgetPeriod(date: date, calendar: calendar).key, "2026-09")
            }
        }
    }

    private func spaces(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
