import SwiftUI

/// Финансовые карты не используют экран расходов и общие настройки карточек.
struct FinanceAccountSheetView: View {
    @ObservedObject var viewModel: AppBudgetViewModel
    let accountID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var amountInput = ""
    @State private var showsSettings: Bool
    @State private var errorMessage: String?
    @State private var showsCurrencyPicker = false
    @State private var showsWithdrawalDestination = false

    init(viewModel: AppBudgetViewModel, accountID: UUID, startsInSettings: Bool = false) {
        self.viewModel = viewModel
        self.accountID = accountID
        _showsSettings = State(initialValue: startsInSettings)
    }

    private var account: FinanceAccountState? {
        viewModel.state?.finance.accounts.first { $0.id == accountID }
    }
    private var currencyCode: String { account?.currencyCode ?? viewModel.state?.currencyCode ?? "UAH" }
    private var enteredAmount: Double {
        CurrencyInputFormatter.value(from: amountInput, allowsNegative: false)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let account {
                    accountContent(account)
                } else {
                    ContentUnavailableView(
                        "Карточка недоступна",
                        systemImage: "banknote"
                    )
                }
            }
            .background(AppTheme.appBackground.ignoresSafeArea())
            .budgetOperationStatus(viewModel)
            .navigationTitle(account?.name ?? "Финансы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Назад")
                }
                if account?.kind == .emergencyFund || account?.kind == .goal {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { showsSettings = true } label: {
                            Image(systemName: "gearshape").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Настройки")
                    }
                }
            }
            .navigationDestination(isPresented: $showsSettings) {
                if let account {
                    if account.kind == .emergencyFund {
                        EmergencyFundSettingsView(account: account, currencyCode: currencyCode) { icon, target in
                            try await viewModel.performSavedAction { try viewModel.updateEmergencyFund(accountID: accountID, iconName: icon, targetAmount: target) }
                        }
                    } else if account.kind == .goal {
                        GoalEditorSheetView(
                            title: "Настройки цели",
                            currencyCode: currencyCode,
                            initialName: account.name,
                            initialTargetAmount: account.targetAmount
                        ) { name, target in
                            try await viewModel.performSavedAction { try viewModel.updateGoal(accountID: accountID, name: name, targetAmount: target) }
                        }
                    }
                }
            }
            .alert("Операция не выполнена", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("Понятно") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .confirmationDialog("Выберите валюту", isPresented: $showsCurrencyPicker, titleVisibility: .visible) {
                ForEach(ForeignCurrencyType.available(excluding: viewModel.state?.currencyCode ?? "UAH")) { currency in
                    Button(currency.displayName) {
                        Task { do {
                            try await viewModel.performSavedAction { try viewModel.selectAccountCurrency(accountID: accountID, currency: currency) }
                            amountInput = ""
                        } catch {
                            errorMessage = "Не удалось изменить валюту. Баланс не изменён. Попробуйте ещё раз."
                        } }
                    }
                }
            }
            .confirmationDialog(
                account?.kind == .goal ? "Куда направить деньги?" : "Как извлечь деньги?",
                isPresented: $showsWithdrawalDestination,
                titleVisibility: .visible
            ) {
                if account?.kind == .goal {
                    Button("В Накопления") {
                        performGoalWithdrawal(destination: .savings)
                    }
                    Button("Распределить в Основные и Желаемые") {
                        performGoalWithdrawal(destination: .expenseCategories)
                    }
                } else if account?.kind == .savings {
                    Button("Распределить внутри Финансов") {
                        performSavingsWithdrawal(destination: .financeAccounts)
                    }
                    Button("Распределить в Основные и Желаемые") {
                        performSavingsWithdrawal(destination: .expenseCategories)
                    }
                    Button("Просто извлечь") {
                        performSavingsWithdrawal(destination: .external)
                    }
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }

    private func accountContent(_ account: FinanceAccountState) -> some View {
        VStack(spacing: 0) {
            if account.kind == .currencySavings {
                VStack(alignment: .leading, spacing: 6) {
                    Button { showsCurrencyPicker = true } label: {
                        HStack {
                            Text(ForeignCurrencyType(rawValue: currencyCode)?.displayName ?? currencyCode)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                        }
                        .font(.body.weight(.medium))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 50)
                        .background(AppTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Валюта")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            VStack(spacing: 5) {
                Text(AppCurrencyFormatter.string(account.balanceAmount, currencyCode: currencyCode))
                    .font(.title.monospacedDigit().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                if account.kind == .goal, let targetAmount = account.targetAmount {
                    Text("Цель: \(AppCurrencyFormatter.string(targetAmount, currencyCode: currencyCode))")
                        .font(.subheadline.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text("Не хватает: \(AppCurrencyFormatter.string(goalRemainingAmount(account), currencyCode: currencyCode))")
                        .font(.subheadline.monospacedDigit().weight(.medium))
                        .foregroundStyle(
                            isGoalReached(account)
                                ? AppTheme.positive
                                : AppTheme.secondaryText
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(account.kind == .goal ? "Накоплено и цель" : "Баланс карты")

            if account.kind == .goal {
                Button {
                    completeGoal()
                } label: {
                    Text(
                        isGoalReached(account)
                            ? "Подтвердить выполнение"
                            : "Выполнить досрочно"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(goalCompletionColor(account).opacity(0.82))
                    .frame(maxWidth: .infinity, minHeight: 23)
                    .background(goalCompletionColor(account).opacity(0.12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                goalCompletionColor(account).opacity(0.38),
                                lineWidth: 1
                            )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .accessibilityHint("Завершить цель и удалить её карточку")
            }

            CardMonthlyHistoryView(rows: historyRows)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .frame(maxHeight: .infinity)

            AmountEntryCardView(amountInput: $amountInput, currencyCode: currencyCode)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

            AmountKeypadView(
                amountInput: $amountInput,
                canSubmit: canDeposit(account),
                submitTitle: "Внести",
                disabledSubmitTitle: "Внести",
                onSubmit: { perform(withdrawing: false) },
                secondaryTitle: "Извлечь",
                canPerformSecondary: BudgetInputLimit.isValid(enteredAmount) && enteredAmount > 0 && enteredAmount <= account.balanceAmount,
                onSecondary: {
                    if account.kind == .goal || account.kind == .savings {
                        showsWithdrawalDestination = true
                    } else {
                        perform(withdrawing: true)
                    }
                },
                submitColor: AppTheme.positive,
                submitForegroundColor: AppTheme.appBackground,
                secondaryColor: AppTheme.warning,
                secondaryForegroundColor: AppTheme.appBackground
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private var historyRows: [CardHistoryRow] {
        CardHistoryService().rows(from: viewModel.historyEntries, cardID: accountID)
    }

    private func perform(withdrawing: Bool) {
        Task {
        do {
            let operation: FinanceOperation
            if account?.kind == .currencySavings {
                operation = withdrawing
                    ? .withdrawCurrency(accountID: accountID, amount: enteredAmount)
                    : .depositCurrency(accountID: accountID, amount: enteredAmount)
            } else if account?.kind == .goal {
                operation = withdrawing
                    ? .withdrawGoal(accountID: accountID, amount: enteredAmount, destination: .expenseCategories)
                    : .depositGoal(accountID: accountID, amount: enteredAmount)
            } else if account?.kind == .savings {
                operation = withdrawing
                    ? .withdrawSavings(accountID: accountID, amount: enteredAmount, destination: .external)
                    : .depositSavings(accountID: accountID, amount: enteredAmount)
            } else {
                operation = withdrawing
                    ? .withdrawEmergencyFund(accountID: accountID, amount: enteredAmount)
                    : .depositEmergencyFund(accountID: accountID, amount: enteredAmount)
            }
            try await viewModel.performSavedAction { try viewModel.performFinanceOperation(operation, for: BudgetPeriod(date: Date())) }
            amountInput = ""
        } catch FinanceEngineError.insufficientFunds {
            errorMessage = "Нельзя извлечь больше текущего баланса карты."
        } catch FinanceEngineError.invalidAmount {
            errorMessage = "Введите корректную сумму."
        } catch FinanceEngineError.targetExceeded {
            errorMessage = "Сумма превышает остаток до достижения цели."
        } catch {
            errorMessage = "Не удалось сохранить изменения. Баланс не изменён. Попробуйте ещё раз."
        }
    
        }
    }

    private func canDeposit(_ account: FinanceAccountState) -> Bool {
        guard BudgetInputLimit.isValid(enteredAmount), enteredAmount > 0 else { return false }
        guard account.kind == .goal else { return true }
        return enteredAmount <= max(0, (account.targetAmount ?? 0) - account.balanceAmount)
    }

    private func goalRemainingAmount(_ account: FinanceAccountState) -> Double {
        max(0, (account.targetAmount ?? 0) - account.balanceAmount)
    }

    private func isGoalReached(_ account: FinanceAccountState) -> Bool {
        guard let targetAmount = account.targetAmount else { return false }
        return account.balanceAmount + 0.005 >= targetAmount
    }

    private func goalCompletionColor(_ account: FinanceAccountState) -> Color {
        isGoalReached(account) ? AppTheme.positive : AppTheme.warning
    }

    private func completeGoal() {
        Task {
        do {
            try await viewModel.performSavedAction {
            try viewModel.completeGoal(
                accountID: accountID,
                for: BudgetPeriod(date: Date())
            )
            }
            dismiss()
        } catch {
            errorMessage = "Не удалось завершить цель. Попробуйте ещё раз."
        }
    
        }
    }

    private func performGoalWithdrawal(destination: GoalWithdrawalDestination) {
        performOperation(.withdrawGoal(accountID: accountID, amount: enteredAmount, destination: destination))
    }

    private func performSavingsWithdrawal(destination: SavingsWithdrawalDestination) {
        performOperation(.withdrawSavings(accountID: accountID, amount: enteredAmount, destination: destination))
    }

    private func performOperation(_ operation: FinanceOperation) {
        Task {
        do {
            try await viewModel.performSavedAction { try viewModel.performFinanceOperation(operation, for: BudgetPeriod(date: Date())) }
            amountInput = ""
        } catch FinanceEngineError.insufficientFunds {
            errorMessage = "Нельзя извлечь больше текущего баланса карты."
        } catch {
            errorMessage = "Не удалось сохранить изменения. Баланс не изменён. Попробуйте ещё раз."
        }
    
        }
    }
}

private struct EmergencyFundSettingsView: View {
    let currencyCode: String
    let initialTargetAmount: Double
    let onSave: (String, Double) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var iconName: String
    @State private var targetInput: String
    @State private var showsError = false

    init(account: FinanceAccountState, currencyCode: String,
         onSave: @escaping (String, Double) async throws -> Void) {
        self.currencyCode = currencyCode
        self.initialTargetAmount = account.targetAmount ?? account.fundingRule.minimumBalance
        self.onSave = onSave
        _iconName = State(initialValue: account.iconName)
        _targetInput = State(initialValue: CurrencyInputFormatter.sanitized(
            String(account.targetAmount ?? account.fundingRule.minimumBalance)
        ))
    }

    private var targetAmount: Double {
        CurrencyInputFormatter.value(from: targetInput, allowsNegative: false)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SubcategoryIconPickerView(selectedIconName: $iconName)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Целевая сумма").font(.subheadline.weight(.semibold))
                    CurrencyInput(text: $targetInput, placeholder: "Цель подушки", currencyCode: currencyCode,
                                  preservedAmount: initialTargetAmount)
                    Text("Изначально рассчитана при онбординге. Изменение цели не меняет баланс карты. Автоматическое пополнение работает, пока баланс ниже цели.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(AppTheme.appBackground.ignoresSafeArea())
        .navigationTitle("Настройки подушки")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Назад")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Сохранить") {
                    Task { do {
                        try await onSave(iconName, targetAmount)
                        dismiss()
                    } catch {
                        showsError = true
                    } }
                }
                .disabled(targetInput.isEmpty || (targetAmount != initialTargetAmount && !BudgetInputLimit.isValid(targetAmount)) || targetAmount < 0)
            }
        }
        .alert("Не удалось сохранить настройки", isPresented: $showsError) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text("Проверьте целевую сумму и попробуйте ещё раз. Баланс и настройки не изменены.")
        }
    }
}

struct GoalCreationSheetView: View {
    let currencyCode: String
    let onApply: (String, Double) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var targetInput = ""
    @State private var showsError = false

    private var targetAmount: Double {
        CurrencyInputFormatter.value(from: targetInput, allowsNegative: false)
    }

    private var canApply: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && BudgetInputLimit.isValid(targetAmount)
            && targetAmount > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Новая цель")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .center)

            VStack(alignment: .leading, spacing: 6) {
                Text("Название")
                    .font(.subheadline.weight(.semibold))
                TextField("Например, Автомобиль", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.next)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Сумма цели")
                    .font(.subheadline.weight(.semibold))
                CurrencyInput(
                    text: $targetInput,
                    placeholder: "Например, 500 000",
                    currencyCode: currencyCode
                )
            }

            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Text("Отмена")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)

                Button {
                    applyGoal()
                } label: {
                    Text("Применить")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .disabled(!canApply)
            }
        }
        .padding(20)
        .background(AppTheme.appBackground.ignoresSafeArea())
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.hidden)
        .alert("Не удалось добавить цель", isPresented: $showsError) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text("Проверьте название и сумму. Цель не добавлена.")
        }
    }

    private func applyGoal() {
        Task {
        guard canApply else { return }
        do {
            try await onApply(
                name.trimmingCharacters(in: .whitespacesAndNewlines),
                targetAmount
            )
            dismiss()
        } catch {
            showsError = true
        }
    
        }
    }
}

struct GoalEditorSheetView: View {
    let title: String
    let currencyCode: String
    let onSave: (String, Double) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var targetInput: String
    @State private var showsError = false

    init(
        title: String,
        currencyCode: String,
        initialName: String = "",
        initialTargetAmount: Double? = nil,
        onSave: @escaping (String, Double) async throws -> Void
    ) {
        self.title = title
        self.currencyCode = currencyCode
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _targetInput = State(initialValue: initialTargetAmount.map {
            CurrencyInputFormatter.sanitized(String($0))
        } ?? "")
    }

    private var targetAmount: Double {
        CurrencyInputFormatter.value(from: targetInput, allowsNegative: false)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && BudgetInputLimit.isValid(targetAmount) && targetAmount > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Название цели").font(.subheadline.weight(.semibold))
                TextField("Например, Автомобиль", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Сумма цели").font(.subheadline.weight(.semibold))
                CurrencyInput(
                    text: $targetInput,
                    placeholder: "Например, 500 000",
                    currencyCode: currencyCode
                )
                Text("Изменение суммы цели не меняет текущий баланс.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(AppTheme.appBackground.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Назад")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Сохранить") {
                    Task { do {
                        try await onSave(name.trimmingCharacters(in: .whitespacesAndNewlines), targetAmount)
                        dismiss()
                    } catch {
                        showsError = true
                    } }
                }
                .disabled(!canSave)
            }
        }
        .alert("Не удалось сохранить цель", isPresented: $showsError) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text("Проверьте название и сумму. Изменения не сохранены.")
        }
    }
}
