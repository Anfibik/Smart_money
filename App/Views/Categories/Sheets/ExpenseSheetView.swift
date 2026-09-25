import SwiftUI

struct ExpenseSheetView<ManagementDestination: View>: View {
    let target: ExpenseTarget
    let currencyCode: String
    let currentCardAmount: Double
    let fundingPreview: ExpenseFundingPreview?
    let historyEntries: [AppBudgetHistoryEntry]
    let managementDestination: ManagementDestination
    @Binding var expenseInput: String
    @Binding var fundingStrategy: ExpenseFundingStrategy
    let onPay: (Double, ExpenseFundingStrategy) async throws -> Void
    let onHide: () async throws -> Void
    let onCancel: () -> Void


    @State private var errorMessage: String?
    @State private var isSubmitting = false

    private var enteredAmount: Double {
        CurrencyInputFormatter.value(from: expenseInput, allowsNegative: false)
    }

    private var canPay: Bool {
        guard !isSubmitting, BudgetInputLimit.isValid(enteredAmount), enteredAmount > 0 else { return false }

        return fundingPreview?.canPay ?? false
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
                    .accessibilityLabel("Бюджет категории")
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
            .alert("Операция не выполнена", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("Понятно") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
            .navigationTitle(target.subcategoryName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "chevron.left")
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("Назад")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if target.editTarget.isSystem {
                        if !target.editTarget.isRequired {
                            Button(action: hideCard) {
                                Image(systemName: "eye.slash")
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Скрыть карточку")
                            .accessibilityHint("Вернуть карточку можно через кнопку плюс в категории")
                            .disabled(isSubmitting)
                        }
                    } else {
                        NavigationLink {
                            managementDestination
                        } label: {
                            Image(systemName: "gearshape")
                                .frame(width: 44, height: 44)
                                .accessibilityLabel("Настройки")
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
            submitTitle: "Оплатить",
            disabledSubmitTitle: "Оплата недоступна",
            onSubmit: submitPayment
        )
    }

    private var historyRows: [CardHistoryRow] {
        CardHistoryService().rows(from: historyEntries, cardID: target.subcategoryID)
    }

    private func hideCard() {
        guard target.editTarget.isSystem, !target.editTarget.isRequired else { return }
        Task {
            guard !isSubmitting else { return }
            isSubmitting = true
            defer { isSubmitting = false }
            do { try await onHide() }
            catch { errorMessage = "Не удалось скрыть карточку. Повторите попытку. Данные не изменены." }
        }
    }

    private func submitPayment() {
        guard canPay else { return }
        let amount = enteredAmount
        Task {
            guard !isSubmitting else { return }
            isSubmitting = true
            defer { isSubmitting = false }
            do { try await onPay(amount, fundingStrategy) }
            catch { errorMessage = "Не удалось записать расход. Проверьте дату телефона и повторите попытку. Данные не изменены." }
        }
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }

}
