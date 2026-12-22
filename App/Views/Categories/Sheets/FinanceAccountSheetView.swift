import SwiftUI

/// Финансовые карты не используют экран расходов и общие настройки карточек.
struct FinanceAccountSheetView: View {
    @ObservedObject var viewModel: AppBudgetViewModel
    let accountID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var amountInput = ""
    @State private var showsSettings: Bool
    @State private var errorMessage: String?
    @State private var rateCurrency: ForeignCurrencyType?
    @State private var showsWithdrawalDestination = false
    @State private var showsSavingsExpense = false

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
                        AppLocalization.text("Card unavailable"),
                        systemImage: "banknote"
                    )
                }
            }
            .background(AppTheme.appBackground.ignoresSafeArea())
            .budgetOperationStatus(viewModel)
            .navigationTitle(account?.localizedName() ?? AppLocalization.text("Finances"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(AppLocalization.text("Back"))
                }
                if account?.kind == .currencySavings {
                    ToolbarItem(placement: .confirmationAction) {
                        Menu {
                            Menu(AppLocalization.text("Choose a currency"), systemImage: "banknote") {
                                ForEach(ForeignCurrencyType.available(excluding: viewModel.state?.currencyCode ?? "UAH")) { currency in
                                    Button(currency.displayName) { rateCurrency = currency }
                                }
                            }
                            Button(AppLocalization.text("Set exchange rate"), systemImage: "arrow.left.arrow.right") {
                                rateCurrency = ForeignCurrencyType(rawValue: currencyCode)
                            }
                        } label: {
                            Image(systemName: "gearshape").frame(width: 44, height: 44)
                                .accessibilityLabel(AppLocalization.text("Settings"))
                        }
                        .menuOrder(.fixed)
                    }
                } else if account?.kind == .emergencyFund || account?.kind == .goal {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { showsSettings = true } label: {
                            Image(systemName: "gearshape").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(AppLocalization.text("Settings"))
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
                            title: AppLocalization.text("Goal settings"),
                            currencyCode: currencyCode,
                            initialName: account.name,
                            initialTargetAmount: account.targetAmount
                        ) { name, target in
                            try await viewModel.performSavedAction { try viewModel.updateGoal(accountID: accountID, name: name, targetAmount: target) }
                        }
                    }
                }
            }
            .alert(AppLocalization.text("Transaction failed"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(AppLocalization.text("OK")) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .sheet(item: $rateCurrency) { currency in
                if let account {
                    ExchangeRateEditor(model: viewModel, account: account, currency: currency) {
                        if currency.rawValue != account.currencyCode { amountInput = "" }
                    }
                }
            }
            .sheet(isPresented: $showsSavingsExpense) {
                SavingsExpenseSheetView(model: viewModel, savingsID: accountID, amount: enteredAmount) {
                    showsSavingsExpense = false
                    amountInput = ""
                }
            }
            .confirmationDialog(
                account?.kind == .goal ? AppLocalization.text("Where should the money go?") : AppLocalization.text("How would you like to withdraw?"),
                isPresented: $showsWithdrawalDestination,
                titleVisibility: .visible
            ) {
                if account?.kind == .goal {
                    Button(AppLocalization.text("To Savings")) {
                        performGoalWithdrawal(destination: .savings)
                    }
                    Button(AppLocalization.text("Allocate to Needs and Wants")) {
                        performGoalWithdrawal(destination: .expenseCategories)
                    }
                } else if account?.kind == .savings {
                    Button(AppLocalization.text("Allocate within Finances")) {
                        performSavingsWithdrawal(destination: .financeAccounts)
                    }
                    Button(AppLocalization.text("Allocate to Needs and Wants")) {
                        performSavingsWithdrawal(destination: .expenseCategories)
                    }
                    Button(AppLocalization.text("Record as expense")) {
                        showsSavingsExpense = true
                    }
                }
                Button(AppLocalization.text("Cancel"), role: .cancel) {}
            }
        }
    }

    private func accountContent(_ account: FinanceAccountState) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 5) {
                Text(AppCurrencyFormatter.string(account.balanceAmount, currencyCode: currencyCode))
                    .font(.title.monospacedDigit().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                if account.kind == .currencySavings {
                    if let rate = account.exchangeRate, let base = viewModel.state?.currencyCode {
                        Text("1 \(currencyCode) = \(CurrencyInputFormatter.string(rate, maximumFractionDigits: 6)) \(base)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Button(AppLocalization.text("Set exchange rate")) {
                            rateCurrency = ForeignCurrencyType(rawValue: currencyCode)
                        }
                        .font(.subheadline)
                    }
                }
                if account.kind == .goal, let targetAmount = account.targetAmount {
                    Text(AppLocalization.format("Target: %@", AppCurrencyFormatter.string(targetAmount, currencyCode: currencyCode)))
                        .font(.subheadline.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text(AppLocalization.format("Still needed: %@", AppCurrencyFormatter.string(goalRemainingAmount(account), currencyCode: currencyCode)))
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
            .accessibilityLabel(account.kind == .goal ? AppLocalization.text("Saved and target amounts") : AppLocalization.text("Card balance"))

            if account.kind == .goal {
                Button {
                    completeGoal()
                } label: {
                    Text(
                        isGoalReached(account)
                            ? AppLocalization.text("Confirm completion")
                            : AppLocalization.text("Complete early")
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
                .accessibilityHint(AppLocalization.text("Complete the goal and remove its card"))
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
                submitTitle: AppLocalization.text("Deposit"),
                disabledSubmitTitle: AppLocalization.text("Deposit"),
                onSubmit: { perform(withdrawing: false) },
                secondaryTitle: AppLocalization.text("Withdraw"),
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
        CardHistoryService().rows(from: viewModel.historyEntries, cardID: accountID, state: viewModel.state)
    }

    private func perform(withdrawing: Bool) {
        if account?.kind == .currencySavings, account?.exchangeRate == nil {
            rateCurrency = ForeignCurrencyType(rawValue: currencyCode)
            return
        }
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
                guard !withdrawing else { return }
                operation = .depositSavings(accountID: accountID, amount: enteredAmount)
            } else {
                operation = withdrawing
                    ? .withdrawEmergencyFund(accountID: accountID, amount: enteredAmount)
                    : .depositEmergencyFund(accountID: accountID, amount: enteredAmount)
            }
            try await viewModel.performSavedAction { try viewModel.performFinanceOperation(operation, for: BudgetPeriod(date: Date())) }
            amountInput = ""
        } catch FinanceEngineError.insufficientFunds {
            errorMessage = AppLocalization.text("You cannot withdraw more than the card’s current balance.")
        } catch FinanceEngineError.invalidAmount {
            errorMessage = AppLocalization.text("Enter a valid amount.")
        } catch FinanceEngineError.targetExceeded {
            errorMessage = AppLocalization.text("The amount exceeds what is needed to reach the goal.")
        } catch {
            errorMessage = AppLocalization.text("Could not save changes. The balance is unchanged. Try again.")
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
            errorMessage = AppLocalization.text("Could not complete the goal. Try again.")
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
            errorMessage = AppLocalization.text("You cannot withdraw more than the card’s current balance.")
        } catch {
            errorMessage = AppLocalization.text("Could not save changes. The balance is unchanged. Try again.")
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
        _targetInput = State(initialValue: CurrencyInputFormatter.string(
            account.targetAmount ?? account.fundingRule.minimumBalance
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
                    Text(AppLocalization.text("Target amount")).font(.subheadline.weight(.semibold))
                    CurrencyInput(text: $targetInput, placeholder: AppLocalization.text("Emergency fund target"), currencyCode: currencyCode,
                                  preservedAmount: initialTargetAmount)
                    Text(AppLocalization.text("Initially calculated during setup. Changing the target does not change the card balance. Automatic deposits continue until the target is reached."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(AppTheme.appBackground.ignoresSafeArea())
        .navigationTitle(AppLocalization.text("Emergency fund settings"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel(AppLocalization.text("Back"))
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppLocalization.text("Save")) {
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
        .alert(AppLocalization.text("Could not save settings"), isPresented: $showsError) {
            Button(AppLocalization.text("OK"), role: .cancel) {}
        } message: {
            Text(AppLocalization.text("Check the target amount and try again. The balance and settings are unchanged."))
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
            Text(AppLocalization.text("New goal"))
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .center)

            VStack(alignment: .leading, spacing: 6) {
                Text(AppLocalization.text("Name"))
                    .font(.subheadline.weight(.semibold))
                TextField(AppLocalization.text("For example, a car"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.next)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(AppLocalization.text("Goal amount"))
                    .font(.subheadline.weight(.semibold))
                CurrencyInput(
                    text: $targetInput,
                    placeholder: AppLocalization.text("For example, 500 000"),
                    currencyCode: currencyCode
                )
            }

            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Text(AppLocalization.text("Cancel"))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)

                Button {
                    applyGoal()
                } label: {
                    Text(AppLocalization.text("Apply"))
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
        .alert(AppLocalization.text("Could not add goal"), isPresented: $showsError) {
            Button(AppLocalization.text("OK"), role: .cancel) {}
        } message: {
            Text(AppLocalization.text("Check the name and amount. The goal was not added."))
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
            CurrencyInputFormatter.string($0)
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
                Text(AppLocalization.text("Goal name")).font(.subheadline.weight(.semibold))
                TextField(AppLocalization.text("For example, a car"), text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(AppLocalization.text("Goal amount")).font(.subheadline.weight(.semibold))
                CurrencyInput(
                    text: $targetInput,
                    placeholder: AppLocalization.text("For example, 500 000"),
                    currencyCode: currencyCode
                )
                Text(AppLocalization.text("Changing the target amount does not change the current balance."))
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
                    .accessibilityLabel(AppLocalization.text("Back"))
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppLocalization.text("Save")) {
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
        .alert(AppLocalization.text("Could not save goal"), isPresented: $showsError) {
            Button(AppLocalization.text("OK"), role: .cancel) {}
        } message: {
            Text(AppLocalization.text("Check the name and amount. Changes were not saved."))
        }
    }
}
