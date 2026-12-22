import SwiftUI

struct ExchangeRateField: View {
    @Binding var input: String
    let foreignCode: String
    let baseCode: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(AppLocalization.text("Exchange rate"))
                .font(.subheadline.weight(.medium))
            HStack {
                Text("1 \(foreignCode) =")
                TextField("0", text: $input)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel(AppLocalization.text("Exchange rate"))
                Text(baseCode).foregroundStyle(.secondary)
            }
            .font(.body.monospacedDigit().weight(.medium))
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(focused ? AppTheme.accent : AppTheme.mutedIcon.opacity(0.35))
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if focused {
                        Spacer()
                        Button(AppLocalization.text("Done")) { focused = false }
                    }
                }
            }
            if ForeignHolding.parseRate(input) == nil {
                Text(AppLocalization.text("Enter a positive rate with up to 6 decimal places."))
                    .font(.caption)
                    .foregroundStyle(input.isEmpty ? AppTheme.secondaryText : AppTheme.negative)
            }
        }
    }
}

struct ExchangeRateEditor: View {
    @ObservedObject var model: AppBudgetViewModel
    let account: FinanceAccountState
    let required: Bool
    let onSaved: () -> Void
    @State private var currency: ForeignCurrencyType
    @State private var input: String
    @Environment(\.dismiss) private var dismiss

    init(model: AppBudgetViewModel, account: FinanceAccountState, currency: ForeignCurrencyType,
         required: Bool = false, onSaved: @escaping () -> Void = {}) {
        self.model = model
        self.account = account
        self.required = required
        self.onSaved = onSaved
        _currency = State(initialValue: currency)
        let rate = currency.rawValue == account.currencyCode ? account.exchangeRate : nil
        _input = State(initialValue: rate.map { CurrencyInputFormatter.string($0, maximumFractionDigits: 6) } ?? "")
    }

    var body: some View {
        let baseCode = model.state?.currencyCode ?? "UAH"
        let rate = ForeignHolding.parseRate(input)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if required {
                        Text(AppLocalization.text("Set the exchange rate to include your currency savings in the total balance."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if account.currencyCode == baseCode {
                        Picker(AppLocalization.text("Currency"), selection: $currency) {
                            ForEach(ForeignCurrencyType.available(excluding: baseCode)) {
                                Text($0.displayName).tag($0)
                            }
                        }
                        .onChange(of: currency) { input = "" }
                    }
                    ExchangeRateField(input: $input, foreignCode: currency.rawValue, baseCode: baseCode)
                    if account.balanceAmount > 0 {
                        if currency.rawValue != account.currencyCode {
                            Text(AppLocalization.text("Changing the currency keeps the same number of units. No exchange takes place."))
                                .font(.caption)
                                .foregroundStyle(AppTheme.warning)
                        }
                        if let rate {
                            let converted = ForeignHolding.convert(account.balanceAmount, at: rate)
                            Text("\(AppCurrencyFormatter.string(account.balanceAmount, currencyCode: currency.rawValue)) = \(AppCurrencyFormatter.string(converted, currencyCode: baseCode))")
                                .font(.headline.monospacedDigit())
                        }
                    }
                    Button(AppLocalization.text("Save")) {
                        if let rate { save(rate) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .buttonSizing(.flexible)
                    .disabled(rate == nil || currency.rawValue == baseCode)
                }
                .padding()
                .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 16))
                .padding()
            }
            .background(AppTheme.appBackground)
            .navigationTitle(AppLocalization.text("Exchange rate"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !required {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(AppLocalization.text("Cancel")) { dismiss() }
                    }
                }
            }
        }
        .budgetOperationStatus(model)
        .interactiveDismissDisabled(required || model.isSaving)
    }

    private func save(_ rate: Double) {
        Task {
            do {
                let now = Date()
                try await model.performSavedAction(now: now) {
                    try model.selectAccountCurrency(accountID: account.id, currency: currency,
                                                    exchangeRate: rate, now: now)
                }
                onSaved()
                if !required { dismiss() }
            } catch { model.showOperationError(error) }
        }
    }
}
