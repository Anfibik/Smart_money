import Foundation

/// A valuation is for reporting only. It must never enter a spendable pool.
struct ForeignHolding: Codable, Hashable, Identifiable {
    let id: UUID
    let currencyCode: String
    let amount: Double
    let rate: Double

    init?(_ account: FinanceAccountState) {
        guard account.kind == .currencySavings, account.balanceAmount > 0,
              let code = account.currencyCode, let rate = account.exchangeRate,
              Self.validRate(rate) else { return nil }
        id = account.id
        currencyCode = code
        amount = account.balanceAmount
        self.rate = rate
    }

    var convertedAmount: Double {
        Self.convert(amount, at: rate)
    }

    static func convert(_ amount: Double, at rate: Double) -> Double {
        let cents = Decimal((amount * 100).rounded())
        let millionths = Decimal((rate * 1_000_000).rounded())
        var product = cents * millionths / 100_000_000
        var rounded = Decimal()
        NSDecimalRound(&rounded, &product, 2, .plain)
        return NSDecimalNumber(decimal: rounded).doubleValue
    }

    static func validRate(_ value: Double) -> Bool {
        value >= 0.000001 && BudgetInputLimit.isValid(value)
            && (value * 1_000_000).rounded() / 1_000_000 == value
    }

    static func parseRate(_ text: String) -> Double? {
        // Rates have no grouping. Interpret 0.025 and 0,025 identically in every region.
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              parts.count == 1 || (parts.last?.count ?? 0) <= 6,
              let value = Double(normalized), validRate(value) else { return nil }
        return value
    }
}
