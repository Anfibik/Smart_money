import SwiftUI

struct ExpenseSheetView<ManagementDestination: View>: View {
    let target: ExpenseTarget
    let currencyCode: String
    let currentCardAmount: Double
    let historyEntries: [AppBudgetHistoryEntry]
    var financeAccounts: [FinanceAccountState] = []
    let managementDestination: ManagementDestination
    @Binding var expenseInput: String
    let onPay: (Double) async throws -> Void
    let onHide: () async throws -> Void
    let onCancel: () -> Void


    @State private var errorMessage: String?
    @State private var isSubmitting = false

    private var enteredAmount: Double {
        CurrencyInputFormatter.value(from: expenseInput, allowsNegative: false)
    }

    var canPay: Bool {
        !isSubmitting && BudgetInputLimit.isValid(enteredAmount) && enteredAmount > 0
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(currency(currentCardAmount))
                    .font(.title.monospacedDigit().weight(.semibold))
                    .foregroundStyle(
                        currentCardAmount < -0.005
                            ? AppTheme.negative
                            : AppTheme.primaryText
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .accessibilityLabel(AppLocalization.text("Category budget"))
                    .accessibilityValue(currency(currentCardAmount))

                CardMonthlyHistoryView(rows: historyRows)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .frame(maxHeight: .infinity)

                amountCard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                customKeyboard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .background(AppTheme.appBackground)
            }
            .background(AppTheme.appBackground.ignoresSafeArea())
            .disabled(isSubmitting)
            .interactiveDismissDisabled(isSubmitting)
            .alert(AppLocalization.text("Transaction failed"), isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button(AppLocalization.text("OK")) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
            .navigationTitle(target.subcategoryName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "chevron.left")
                            .frame(width: 44, height: 44)
                            .accessibilityLabel(AppLocalization.text("Back"))
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if target.editTarget.isSystem {
                        if !target.editTarget.isRequired {
                            Button(action: hideCard) {
                                Image(systemName: "eye.slash")
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(AppLocalization.text("Hide card"))
                            .accessibilityHint(AppLocalization.text("Restore this card using the plus button in its category"))
                            .disabled(isSubmitting)
                        }
                    } else {
                        NavigationLink {
                            managementDestination
                        } label: {
                            Image(systemName: "gearshape")
                                .frame(width: 44, height: 44)
                                .accessibilityLabel(AppLocalization.text("Settings"))
                        }
                        .disabled(isSubmitting)
                    }
                }
            }
        }
    }

    private var amountCard: some View {
        AmountEntryCardView(amountInput: $expenseInput, currencyCode: currencyCode)
    }

    private var customKeyboard: some View {
        AmountKeypadView(
            amountInput: $expenseInput,
            canSubmit: canPay,
            submitTitle: AppLocalization.text("Pay"),
            disabledSubmitTitle: AppLocalization.text("Payment unavailable"),
            onSubmit: submitPayment
        )
    }

    private var historyRows: [CardHistoryRow] {
        CardHistoryService().rows(from: historyEntries, cardID: target.subcategoryID,
                                  financeAccounts: financeAccounts)
    }

    private func hideCard() {
        guard target.editTarget.isSystem, !target.editTarget.isRequired else { return }
        Task {
            guard !isSubmitting else { return }
            isSubmitting = true
            defer { isSubmitting = false }
            do { try await onHide() }
            catch { errorMessage = AppLocalization.text("Could not hide the card. Try again. No data was changed.") }
        }
    }

    private func submitPayment() {
        guard canPay else { return }
        let amount = enteredAmount
        Task {
            guard !isSubmitting else { return }
            isSubmitting = true
            defer { isSubmitting = false }
            do { try await onPay(amount) }
            catch { errorMessage = AppLocalization.text("Could not record the expense. Check your phone’s date and try again. No data was changed.") }
        }
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }

}
