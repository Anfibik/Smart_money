struct IncomeEntryDraft: Equatable {
    var amountInput = ""
    private(set) var isVisible = false
    var canSubmit: Bool { submissionAmount != nil }

    var submissionAmount: Double? {
        guard isVisible else { return nil }
        let value = CurrencyInputFormatter.value(from: amountInput, allowsNegative: false)
        return BudgetInputLimit.isValid(value) && value > 0 ? value : nil
    }

    mutating func show() {
        isVisible = true
    }

    mutating func cancel() {
        self = IncomeEntryDraft()
    }
}
