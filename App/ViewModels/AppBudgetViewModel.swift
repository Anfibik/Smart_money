import Combine
import Foundation
import UIKit

enum AppBudgetViewModelError: Error, Equatable {
    case onboardingUnavailable
    case budgetNotLoaded
    case saveFailed
    case operationInProgress
    case resetFailed
}

struct AppIncomeResult: Equatable {
    let categories: IncomeDistributionResult
    let finance: FinanceAllocationResult
}

/// Оркестрация нового ядра, подключённая к рабочему UI через слой представления.
/// Денежные правила принадлежат движку, сериализация — хранилищу.
/// Доход распределяется между категориями и финансовыми счетами одной записью.
@MainActor
final class AppBudgetViewModel: ObservableObject {
    @Published private(set) var state: AppBudgetState?
    @Published private(set) var loadStatus: AppBudgetStateLoadStatus
    @Published private(set) var isSaving = false
    @Published var operationError: String?
    private var isPreparingAction = false
    private var preparedState: AppBudgetState?

    /// Runs only while the scene is active. Recheck at midnight, and at least
    /// once a minute for clock/time-zone changes and an in-flight save retry.
    func monitorReportingMonth(
        now: () -> Date = { Date() },
        sleep: (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(for: .seconds(seconds))
        }
    ) async {
        while !Task.isCancelled {
            let date = now()
            do {
                try await refreshReportingMonth(now: date)
            } catch {
                if operationError == nil { showOperationError(error) }
            }
            let nextMinute = Calendar.current.dateInterval(of: .minute, for: date)?.end
            let delay = min(60, max(0.1, nextMinute?.timeIntervalSince(now()) ?? 60))
            do { try await sleep(delay) } catch { return }
        }
    }

    /// Passive calendar checks never move the budget backwards or interrupt a
    /// monetary operation. A skipped/failed check is retried by the monitor.
    func refreshReportingMonth(now: Date = Date()) async throws {
        let period = BudgetPeriod(date: now)
        guard let state, !period.isBefore(state.period), !isSaving, loadStatus != .resetIncomplete,
              state.period.isBefore(period) || nextDue(in: state, through: now) != nil else { return }
        try await performSavedAction(now: now) {
            try rolloverIfNeeded(to: period)
        }
    }

    /// A UI action prepares exactly one state. It is published only after the
    /// serial writer confirms durability. Concurrent submissions are rejected.
    func performSavedAction(now: Date = Date(), _ action: () throws -> Void) async throws {
        guard !isSaving else { throw AppBudgetViewModelError.operationInProgress }
        guard loadStatus != .resetIncomplete else { throw AppBudgetViewModelError.resetFailed }
        if let state, BudgetPeriod(date: now).isBefore(state.period) {
            throw CoreBudgetEngineError.dateBeforeBudgetPeriod
        }
        let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Сохранение бюджета")
        defer { if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask) } }
        isSaving = true
        preparedState = nil
        defer { isSaving = false; isPreparingAction = false; preparedState = nil }
        // Close the month before even a non-monetary edit can change its cards.
        let period = BudgetPeriod(date: now)
        if var updated = state, updated.period.isBefore(period) || nextDue(in: updated, through: now) != nil {
            try processScheduledExpenses(through: now, in: &updated)
            engine.rolloverIfNeeded(to: period, in: &updated)
            guard await store.saveAsync(updated) else { throw AppBudgetViewModelError.saveFailed }
            state = updated
        }
        isPreparingAction = true
        try action()
        isPreparingAction = false
        guard let updated = preparedState else { return }
        guard await store.saveAsync(updated) else { throw AppBudgetViewModelError.saveFailed }
        state = updated
        if loadStatus == .missing { loadStatus = .loaded }
    }

    func showOperationError(_ error: Error) {
        switch error {
        case CoreBudgetEngineError.dateBeforeBudgetPeriod:
            operationError = AppLocalization.text("Your phone’s date is earlier than the budget month. Check the date. You can view data, but new transactions are temporarily blocked.")
        case AppBudgetHistoryError.closedMonth:
            operationError = AppLocalization.text("Transactions from a closed month cannot be undone.")
        case CoreBudgetEngineError.invalidAmount, FinanceEngineError.invalidAmount:
            operationError = AppLocalization.format("Enter a positive amount up to %@.",
                                                    AppCurrencyFormatter.numberString(BudgetInputLimit.maximumAmount))
        case FinanceEngineError.targetExceeded:
            operationError = AppLocalization.text("The amount exceeds what is needed to reach the selected goal.")
        case FinanceEngineError.insufficientFunds:
            operationError = AppLocalization.text("You cannot withdraw more than the card’s current balance.")
        case AppBudgetViewModelError.operationInProgress:
            operationError = AppLocalization.text("Wait for the previous transaction to be saved.")
        case AppBudgetViewModelError.resetFailed:
            operationError = AppLocalization.text("Could not finish resetting data. Some files may have been deleted. Retry the reset before creating a new budget.")
        default:
            operationError = AppLocalization.text("Could not save changes. No data was changed. Try again.")
        }
    }

    private let store: any AppBudgetStateStoring
    private let engine = CoreBudgetEngine()
    private let financeEngine = FinanceEngine()
    private let historyService = AppBudgetHistoryService()
    private let cardManagementService = ExpenseCardManagementService()
    private let onboardingFactory = OnboardingBudgetStateFactory()

    var needsOnboarding: Bool {
        state == nil && loadStatus == .missing
    }

    /// Для экрана истории: новые операции отображаются первыми, а в файле
    /// сохраняются в хронологическом порядке для однозначной отмены.
    var historyEntries: [AppBudgetHistoryEntry] {
        Array((state?.history ?? []).reversed())
    }

    func expenseCards(
        in category: SharedExpenseCategoryKind,
        visible: Bool
    ) -> [ExpenseCardState] {
        guard let state else { return [] }
        return cardManagementService.cards(
            in: category,
            state: state,
            visible: visible
        )
    }

    func canHideExpenseCard(
        id: UUID,
        in category: SharedExpenseCategoryKind
    ) -> Bool {
        guard let state else { return false }
        return cardManagementService.canHide(
            cardID: id,
            in: category,
            state: state
        )
    }

    /// Управляет появлением кнопки `+`: она нужна только тогда, когда в
    /// категории действительно есть карточки, которые можно восстановить.
    func hasHiddenExpenseCards(in category: SharedExpenseCategoryKind) -> Bool {
        guard let state else { return false }
        return cardManagementService.hasHiddenCards(in: category, state: state)
    }

    init(store: (any AppBudgetStateStoring)? = nil) {
        let resolvedStore = store ?? AppBudgetStateStore()
        self.store = resolvedStore
        let result = resolvedStore.loadWithRecovery()
        state = result.state
        loadStatus = result.status
    }

    func completeOnboarding(
        _ preview: StartOnboardingPreview,
        for period: BudgetPeriod
    ) throws {
        // Повторное подтверждение и повреждённое хранилище не должны
        // незаметно заменять уже существующий бюджет новой установкой.
        guard needsOnboarding else {
            throw AppBudgetViewModelError.onboardingUnavailable
        }
        let finalized = preview.isFinalized ? preview : StartOnboardingBuilder().buildPreview(input: preview.configuration.input, finalizesBudget: true)
        let initialState = try onboardingFactory.makeState(from: finalized, for: period)
        try commit(initialState)
        if !isPreparingAction { loadStatus = .loaded }
    }

    @discardableResult
    func addIncome(
        _ amount: Double,
        for period: BudgetPeriod,
        createdAt: Date = Date()
    ) throws -> AppIncomeResult {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        guard !period.isBefore(updated.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        engine.rolloverIfNeeded(to: period, in: &updated)
        let before = updated
        let categories = try engine.distributeIncome(amount, for: period, in: &updated)
        let finance = try financeEngine.distributeAvailableIncome(in: &updated)
        updated.essentials.periodIncomeAmount = CoreBudgetValue.amount(updated.essentials.periodIncomeAmount + finance.essentialsAmount)
        updated.wants.periodIncomeAmount = CoreBudgetValue.amount(updated.wants.periodIncomeAmount + finance.wantsAmount)
        let incomeCategoryAllocations = [
            AppBudgetIncomeAllocation(
                category: .essentials,
                amount: updated.essentials.availableAmount - before.essentials.availableAmount
            ),
            AppBudgetIncomeAllocation(
                category: .wants,
                amount: updated.wants.availableAmount - before.wants.availableAmount
            ),
            AppBudgetIncomeAllocation(
                category: .finance,
                amount: updated.finance.domesticBalanceAmount(baseCurrencyCode: updated.currencyCode)
                    - before.finance.domesticBalanceAmount(baseCurrencyCode: before.currencyCode)
            )
        ].filter { $0.amount > 0 }
        try historyService.append(
            operation: AppBudgetHistoryOperation(
                kind: .income,
                amount: categories.incomeAmount,
                currencyCode: updated.currencyCode,
                title: AppLocalization.text("Income"),
                iconName: "plus.circle.fill",
                incomeCategoryAllocations: incomeCategoryAllocations.isEmpty
                    ? nil
                    : incomeCategoryAllocations
            ),
            createdAt: createdAt,
            before: before,
            after: &updated
        )
        try commit(updated)
        return AppIncomeResult(categories: categories, finance: finance)
    }

    @discardableResult
    func performFinanceOperation(
        _ operation: FinanceOperation,
        for period: BudgetPeriod,
        createdAt: Date = Date()
    ) throws -> FinanceOperationResult {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        guard !period.isBefore(updated.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        engine.rolloverIfNeeded(to: period, in: &updated)
        let before = updated
        let result = try financeEngine.perform(operation, in: &updated)
        if let historyOperation = financeHistoryOperation(
            operation,
            result: result,
            state: updated
        ) {
            try historyService.append(
                operation: historyOperation,
                createdAt: createdAt,
                before: before,
                after: &updated
            )
        }
        try commit(updated)
        return result
    }

    @discardableResult
    func registerExpense(
        category: SharedExpenseCategoryKind,
        cardID: UUID,
        amount: Double,
        for period: BudgetPeriod,
        createdAt: Date = Date()
    ) throws -> ExpenseRegistrationResult {
        guard var updatedState = state else {
            throw AppBudgetViewModelError.budgetNotLoaded
        }
        let result = try recordExpense(category: category, cardID: cardID, amount: amount,
                                       for: period, createdAt: createdAt, scheduled: false, in: &updatedState)
        try commit(updatedState)
        return result
    }

    @discardableResult
    private func recordExpense(category: SharedExpenseCategoryKind, cardID: UUID, amount: Double,
                               for period: BudgetPeriod, createdAt: Date, scheduled: Bool,
                               in updatedState: inout AppBudgetState) throws -> ExpenseRegistrationResult {
        guard !period.isBefore(updatedState.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        engine.rolloverIfNeeded(to: period, in: &updatedState)
        let before = updatedState
        let result = try engine.registerExpense(
            category: category,
            cardID: cardID,
            amount: amount,
            for: period,
            scheduled: scheduled,
            in: &updatedState
        )
        let categoryState = category == .essentials
            ? updatedState.essentials
            : updatedState.wants
        guard let card = categoryState.cards.first(where: { $0.id == cardID }) else {
            throw CoreBudgetEngineError.cardNotFound
        }
        try historyService.append(
            operation: AppBudgetHistoryOperation(
                kind: .expense,
                amount: result.amount,
                currencyCode: updatedState.currencyCode,
                title: card.name,
                iconName: card.iconName,
                category: category,
                cardID: card.id
            ),
            createdAt: createdAt,
            before: before,
            after: &updatedState
        )
        return result
    }

    private func nextDue(in state: AppBudgetState, through now: Date) -> (index: Int, date: Date)? {
        var earliest: (index: Int, date: Date)?
        for (index, schedule) in state.scheduledExpenses.enumerated() where !schedule.isPaused {
            guard let date = schedule.nextDate(), date <= now,
                  date < (earliest?.date ?? .distantFuture) else { continue }
            earliest = (index, date)
        }
        return earliest
    }

    private func processScheduledExpenses(through now: Date, in updated: inout AppBudgetState) throws {
        while let due = nextDue(in: updated, through: now) {
            let item = updated.scheduledExpenses[due.index]
            guard let category = updated.sharedCategories.first(where: {
                $0.cards.contains { $0.id == item.cardID }
            }) else { throw CoreBudgetEngineError.cardNotFound }
            try recordExpense(category: category.kind, cardID: item.cardID, amount: item.amount,
                              for: BudgetPeriod(date: due.date), createdAt: due.date, scheduled: true, in: &updated)
            if let next = item.following() {
                updated.scheduledExpenses[due.index] = next
            } else {
                updated.scheduledExpenses.remove(at: due.index)
            }
        }
    }

    func schedules(for cardID: UUID) -> [ScheduledExpense] {
        (state?.scheduledExpenses ?? []).filter { $0.cardID == cardID }
            .sorted { ($0.nextDate() ?? .distantFuture) < ($1.nextDate() ?? .distantFuture) }
    }

    func saveSchedule(_ item: ScheduledExpense, replacing original: ScheduledExpense? = nil,
                      now: Date = Date()) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        guard item.isValid, ScheduledExpense.selectableHours(for: original).contains(item.hour),
              !item.isPaused, let date = item.nextDate(), date > now,
              !BudgetPeriod(date: date).isBefore(updated.period),
              updated.sharedCategories.flatMap(\.cards).contains(where: { $0.id == item.cardID && $0.isVisible })
        else { throw CoreBudgetEngineError.invalidState }
        if let original {
            guard let index = updated.scheduledExpenses.firstIndex(of: original),
                  original.id == item.id, original.cardID == item.cardID else { throw CoreBudgetEngineError.invalidState }
            updated.scheduledExpenses[index] = item
        } else {
            guard !updated.scheduledExpenses.contains(where: { $0.id == item.id }) else {
                throw CoreBudgetEngineError.invalidState
            }
            updated.scheduledExpenses.append(item)
        }
        try commit(updated)
    }

    func deleteSchedule(_ item: ScheduledExpense) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        updated.scheduledExpenses.removeAll { $0.id == item.id && $0.cardID == item.cardID }
        try commit(updated)
    }

    func canUndoHistoryEntry(
        id: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard let state else { return false }
        return historyService.canUndo(
            entryID: id,
            in: state,
            now: now,
            calendar: calendar
        )
    }

    @discardableResult
    func undoHistoryEntry(
        id: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> AppBudgetHistoryEntry {
        guard var updated = state else {
            throw AppBudgetViewModelError.budgetNotLoaded
        }
        let entry = try historyService.undo(
            entryID: id,
            in: &updated,
            now: now,
            calendar: calendar
        )
        try commit(updated)
        return entry
    }

    @discardableResult
    func setExpenseCardVisibility(
        _ isVisible: Bool,
        cardID: UUID,
        in category: SharedExpenseCategoryKind,
        pauseSchedules: Bool = false,
        now: Date = Date()
    ) throws -> Bool {
        guard var updated = state else {
            throw AppBudgetViewModelError.budgetNotLoaded
        }
        guard try cardManagementService.setVisibility(
            isVisible,
            cardID: cardID,
            in: category,
            state: &updated
        ) else {
            return false
        }
        updated.scheduledExpenses = updated.scheduledExpenses.compactMap { item in
            guard item.cardID == cardID else { return item }
            if isVisible { return item.isPaused ? item.resumed(after: now) : item }
            var hidden = item
            hidden.isPaused = pauseSchedules
            return hidden
        }
        try commit(updated)
        return true
    }

    @discardableResult
    func rolloverIfNeeded(to period: BudgetPeriod) throws -> Bool {
        guard var updatedState = state else {
            throw AppBudgetViewModelError.budgetNotLoaded
        }
        guard !period.isBefore(updatedState.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        guard engine.rolloverIfNeeded(to: period, in: &updatedState) else { return false }
        try commit(updatedState)
        return true
    }

    func flushPendingPersistence() {
        _ = (store as? AppBudgetStateFlushing)?.flushPendingSave()
    }

    func updateEmergencyFund(accountID: UUID, iconName: String, targetAmount: Double) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        guard let index = updated.finance.accounts.firstIndex(where: { $0.id == accountID }),
              updated.finance.accounts[index].kind == .emergencyFund else {
            throw FinanceEngineError.incompatibleAccount
        }
        // An automatically calculated target may exceed the manual input limit.
        // Preserve it when only the icon is edited; new amounts still obey the limit.
        let existingTarget = updated.finance.accounts[index].targetAmount
            ?? updated.finance.accounts[index].fundingRule.minimumBalance
        guard targetAmount.isFinite,
              (targetAmount == existingTarget || BudgetInputLimit.isValid(targetAmount)), targetAmount >= 0,
              targetAmount * 100 <= Double(Int64(1) << 52),
              !iconName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FinanceEngineError.invalidAmount
        }
        updated.finance.accounts[index].iconName = iconName
        updated.finance.accounts[index].targetAmount = CoreBudgetValue.amount(targetAmount)
        try commit(updated)
    }

    @discardableResult
    func addGoal(name: String, targetAmount: Double, iconName: String = "target") throws -> UUID {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try validateGoal(name: normalizedName, targetAmount: targetAmount)
        let id = UUID()
        updated.finance.accounts.append(
            FinanceAccountState(
                id: id,
                kind: .goal,
                name: normalizedName,
                iconName: iconName,
                targetAmount: targetAmount,
                fundingRule: FinanceFundingRule(isAutomatic: true)
            )
        )
        try commit(updated)
        return id
    }

    func updateGoal(accountID: UUID, name: String, targetAmount: Double) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try validateGoal(name: normalizedName, targetAmount: targetAmount)
        guard let index = updated.finance.accounts.firstIndex(where: { $0.id == accountID }),
              updated.finance.accounts[index].kind == .goal else {
            throw FinanceEngineError.incompatibleAccount
        }
        updated.finance.accounts[index].name = normalizedName
        updated.finance.accounts[index].targetAmount = CoreBudgetValue.amount(targetAmount)
        try commit(updated)
    }

    /// Завершённая цель удаляется вместе со своим балансом: деньги считаются
    /// использованными по назначению и больше не входят в общий баланс.
    @discardableResult
    func completeGoal(
        accountID: UUID,
        for period: BudgetPeriod,
        createdAt: Date = Date()
    ) throws -> FinanceAccountState {
        guard var updated = state else {
            throw AppBudgetViewModelError.budgetNotLoaded
        }
        guard !period.isBefore(updated.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        engine.rolloverIfNeeded(to: period, in: &updated)
        let before = updated
        let completedGoal = try financeEngine.completeGoal(
            accountID: accountID,
            in: &updated
        )
        if completedGoal.balanceAmount > 0 {
            try historyService.append(
                operation: AppBudgetHistoryOperation(
                    kind: .goalCompletion,
                    amount: completedGoal.balanceAmount,
                    currencyCode: updated.currencyCode,
                    title: completedGoal.name,
                    iconName: completedGoal.iconName,
                    accountID: completedGoal.id
                ),
                createdAt: createdAt,
                before: before,
                after: &updated
            )
        }
        try commit(updated)
        return completedGoal
    }

    private func validateGoal(name: String, targetAmount: Double) throws {
        guard !name.isEmpty,
              BudgetInputLimit.isValid(targetAmount),
              targetAmount > 0,
              targetAmount * 100 <= Double(Int64(1) << 52) else {
            throw FinanceEngineError.invalidAmount
        }
    }

    var accountRequiringRate: FinanceAccountState? {
        state?.finance.foreignCurrencyAccounts.first { $0.balanceAmount > 0 && $0.exchangeRate == nil }
    }

    func selectAccountCurrency(accountID: UUID, currency: ForeignCurrencyType, exchangeRate: Double,
                               now: Date = Date()) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        guard let index = updated.finance.accounts.firstIndex(where: { $0.id == accountID }),
              updated.finance.accounts[index].kind == .currencySavings else {
            throw FinanceEngineError.incompatibleAccount
        }
        guard currency.rawValue != updated.currencyCode else { throw FinanceEngineError.incompatibleAccount }
        guard ForeignHolding.validRate(exchangeRate) else { throw FinanceEngineError.invalidExchangeRate }
        let period = BudgetPeriod(date: now)
        guard !period.isBefore(updated.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        engine.rolloverIfNeeded(to: period, in: &updated)
        updated.finance.accounts[index].currencyCode = currency.rawValue
        updated.finance.accounts[index].exchangeRate = exchangeRate
        try commit(updated)
    }

    func acknowledgeStorageRecovery() {
        if loadStatus == .recoveredFromBackup {
            loadStatus = .loaded
        }
    }

    func orderedCardIDs(in category: ExpenseCategoryType) -> [UUID] {
        guard let state else { return [] }
        let ids: [UUID]
        switch category {
        case .essentials: ids = state.essentials.cards.map(\.id)
        case .wants: ids = state.wants.cards.map(\.id)
        case .savings: ids = state.finance.accounts.map(\.id)
        }
        return BudgetMonthDetails.orderedIDs(ids, preferred: state.cardDisplayOrder[category] ?? [])
    }

    func moveCard(_ cardID: UUID, to targetID: UUID, in category: ExpenseCategoryType) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        var ids = orderedCardIDs(in: category)
        guard let source = ids.firstIndex(of: cardID),
              let destination = ids.firstIndex(of: targetID), source != destination else { return }
        ids.remove(at: source)
        ids.insert(cardID, at: destination)
        updated.cardDisplayOrder[category] = ids
        try commit(updated)
    }

    func updateExpenseCard(category: SharedExpenseCategoryKind, id: UUID, name: String, icon: String) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        var value = category == .essentials ? updated.essentials : updated.wants
        guard let index = value.cards.firstIndex(where: { $0.id == id && !$0.isArchived }) else {
            throw CoreBudgetEngineError.cardNotFound
        }
        if value.cards[index].kind == .custom {
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CoreBudgetEngineError.invalidState }
            value.cards[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            value.cards[index].iconName = SubcategoryIconCatalog.normalized(icon)
        }
        if category == .essentials { updated.essentials = value } else { updated.wants = value }
        try commit(updated)
    }

    func removeExpenseCard(category: SharedExpenseCategoryKind, id: UUID, now: Date = Date()) throws {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        let period = BudgetPeriod(date: now)
        guard !period.isBefore(updated.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        engine.rolloverIfNeeded(to: period, in: &updated)
        var value = category == .essentials ? updated.essentials : updated.wants
        guard let index = value.cards.firstIndex(where: { $0.id == id && !$0.isArchived }) else {
            throw CoreBudgetEngineError.cardNotFound
        }
        guard !value.cards[index].isRequired else { throw ExpenseCardManagementError.requiredCardCannotBeHidden }
        value.cards[index].isVisible = false
        if value.cards[index].kind == .custom {
            value.cards[index].isArchived = true
            updated.scheduledExpenses.removeAll { $0.cardID == id }
        }
        if category == .essentials { updated.essentials = value } else { updated.wants = value }
        try commit(updated)
    }

    @discardableResult
    func resetToInitialSystemState() -> Bool {
        guard !isSaving else {
            showOperationError(AppBudgetViewModelError.operationInProgress)
            return false
        }
        guard let clearingStore = store as? AppBudgetStateClearing else {
            showOperationError(AppBudgetViewModelError.resetFailed)
            return false
        }
        guard clearingStore.clear() else {
            loadStatus = .resetIncomplete
            showOperationError(AppBudgetViewModelError.resetFailed)
            return false
        }
        state = nil
        loadStatus = .missing
        operationError = nil
        return true
    }

    @discardableResult
    func discardUnrecoverableStoredData() -> Bool {
        switch loadStatus {
        case .unsupportedSchema, .unrecoverable, .resetIncomplete:
            return resetToInitialSystemState()
        case .missing, .loaded, .recoveredFromBackup:
            return false
        }
    }

    private func commit(_ updatedState: AppBudgetState) throws {
        guard loadStatus != .resetIncomplete else { throw AppBudgetViewModelError.resetFailed }
        if isPreparingAction {
            guard preparedState == nil else { throw AppBudgetViewModelError.operationInProgress }
            preparedState = updatedState
            return
        }
        guard !isSaving else { throw AppBudgetViewModelError.operationInProgress }
        guard updatedState.finance.unallocatedAmount == 0, store.save(updatedState) else {
            throw AppBudgetViewModelError.saveFailed
        }
        // Публикуем только после успешной записи: ошибка диска не должна
        // выглядеть как успешно проведённая денежная операция.
        state = updatedState
    }

    @discardableResult
    func addCustomSubcategory(categoryType: ExpenseCategoryType, name: String, iconName: String) throws -> UUID {
        guard var updated = state else { throw AppBudgetViewModelError.budgetNotLoaded }
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty else { throw AddSubcategoryError.invalidParameters }
        guard categoryType == .wants else { throw AddSubcategoryError.categoryIsFixed }
        let card = ExpenseCardState(kind: .custom, name: normalizedName, iconName: iconName)
        updated.wants.cards.append(card)
        try commit(updated)
        return card.id
    }

    private func financeHistoryOperation(
        _ operation: FinanceOperation,
        result: FinanceOperationResult,
        state: AppBudgetState
    ) -> AppBudgetHistoryOperation? {
        let amount = abs(result.accountAmount)
        guard amount > 0,
              let account = state.finance.accounts.first(where: { $0.id == result.accountID }) else {
            return nil
        }

        let kind: AppBudgetHistoryKind
        let counterAmount: Double?
        let counterCurrencyCode: String?
        switch operation {
        case .depositEmergencyFund:
            kind = .emergencyFundDeposit
            counterAmount = nil
            counterCurrencyCode = nil
        case .withdrawEmergencyFund:
            kind = .emergencyFundWithdrawal
            counterAmount = result.distributedAmount
            counterCurrencyCode = state.currencyCode
        case .redistribute:
            kind = .redistribution
            counterAmount = result.distributedAmount
            counterCurrencyCode = state.currencyCode
        case .depositCurrency:
            kind = .currencyDeposit
            counterAmount = nil
            counterCurrencyCode = nil
        case .withdrawCurrency:
            kind = .currencyWithdrawal
            counterAmount = nil
            counterCurrencyCode = nil
        case .sellCurrency:
            kind = .currencySale
            counterAmount = result.distributedAmount
            counterCurrencyCode = state.currencyCode
        case .depositGoal:
            kind = .goalDeposit
            counterAmount = nil
            counterCurrencyCode = nil
        case .withdrawGoal:
            kind = .goalWithdrawal
            counterAmount = result.distributedAmount
            counterCurrencyCode = result.distributedAmount > 0 ? state.currencyCode : nil
        case .depositSavings:
            kind = .savingsDeposit
            counterAmount = nil
            counterCurrencyCode = nil
        case let .withdrawSavings(_, _, destination):
            switch destination {
            case .financeAccounts:
                kind = .savingsWithdrawalToFinance
            case .expenseCategories:
                kind = .savingsWithdrawalToExpenses
            case let .expense(category, cardID):
                let cards = category == .essentials ? state.essentials.cards : state.wants.cards
                guard let card = cards.first(where: { $0.id == cardID }) else { return nil }
                return AppBudgetHistoryOperation(
                    kind: .expense,
                    amount: amount,
                    currencyCode: state.currencyCode,
                    title: card.name,
                    iconName: card.iconName,
                    category: category,
                    cardID: card.id,
                    savingsSourceID: account.id
                )
            }
            counterAmount = result.distributedAmount
            counterCurrencyCode = result.distributedAmount > 0 ? state.currencyCode : nil
        }

        let positiveCounterAmount = counterAmount.flatMap { $0 > 0 ? $0 : nil }
        return AppBudgetHistoryOperation(
            kind: kind,
            amount: amount,
            currencyCode: result.currencyCode,
            title: account.name,
            iconName: account.iconName,
            accountID: account.id,
            exchangeRate: result.exchangeRate,
            counterAmount: positiveCounterAmount,
            counterCurrencyCode: positiveCounterAmount == nil ? nil : counterCurrencyCode
        )
    }
}
