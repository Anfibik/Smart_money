struct IncomeEntryDraft: Equatable {
    var amountInput = ""
    private(set) var isVisible = false
    var pendingAmount: Double?

    var canSubmit: Bool {
        let value = CurrencyInputFormatter.value(from: amountInput, allowsNegative: false)
        return BudgetInputLimit.isValid(value) && value > 0
    }

    mutating func show() {
        isVisible = true
    }

    mutating func prepareSubmission() -> Bool {
        guard isVisible, canSubmit else { return false }
        pendingAmount = CurrencyInputFormatter.value(from: amountInput, allowsNegative: false)
        return true
    }

    mutating func cancel() {
        self = IncomeEntryDraft()
    }
}
