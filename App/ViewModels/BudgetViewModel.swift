import Foundation
import Combine

struct CategoryCoverageCandidate: Identifiable, Hashable {
    let subcategoryID: UUID
    let name: String
    let iconName: String
    let availableAmount: Double

    var id: UUID { subcategoryID }
}

struct CategoryCoverageRequirement: Identifiable, Hashable {
    let id = UUID()
    let categoryType: ExpenseCategoryType
    let shortageAmount: Double
    let totalAvailableAmount: Double
    let automaticCategoryAmount: Double
    let bankContributionAmount: Double
    let candidates: [CategoryCoverageCandidate]

    var canCover: Bool {
        totalAvailableAmount + 0.0001 >= shortageAmount
    }
}

enum ExpenseFundingKind: String, Hashable {
    case selectedCard
    case categoryPool
    case automaticCategoryCard
    case freeCapital
    case confirmedCategoryCard
}

enum ExpenseFundingStrategy: String, CaseIterable, Identifiable, Hashable {
    case categoryFirst
    case freeCapitalFirst

    var id: String { rawValue }

    var title: String {
        switch self {
        case .categoryFirst: return "Карточки сначала"
        case .freeCapitalFirst: return "Капитал сначала"
        }
    }

    var explanation: String {
        switch self {
        case .categoryFirst:
            return "Сначала деньги выбранной категории, затем свободный капитал."
        case .freeCapitalFirst:
            return "Сначала свободный капитал, затем деньги выбранной категории."
        }
    }
}

struct ExpenseFundingLine: Identifiable, Hashable {
    let subcategoryID: UUID?
    let title: String
    let iconName: String
    let amount: Double
    let kind: ExpenseFundingKind

    var id: String {
        "\(kind.rawValue)-\(subcategoryID?.uuidString ?? "free-capital")"
    }
}

struct ExpenseFundingPreview: Hashable {
    let amount: Double
    let immediateLines: [ExpenseFundingLine]
    let confirmationLines: [ExpenseFundingLine]
    let uncoveredAmount: Double

    var canPay: Bool {
        uncoveredAmount <= 0.0001
    }
}

enum AddSubcategoryError: String, Error, Identifiable {
    case invalidParameters
    case categoryNotFound
    case categoryIsFixed
    case percentageLimitExceeded
    case insufficientCoverage
    case coverageSelectionRequired
    case invalidManualAllocation
    case incompleteCoverage
    case invariantViolation

    var id: String { rawValue }

    var userMessage: String {
        switch self {
        case .invalidParameters:
            return "Проверьте название, процент и обязательные поля карточки."
        case .categoryNotFound:
            return "Категория больше недоступна. Закройте форму и попробуйте снова."
        case .categoryIsFixed:
            return "Состав категории «Основные» фиксирован."
        case .percentageLimitExceeded:
            return "Свободный процент категории изменился. Укажите меньшее значение."
        case .insufficientCoverage:
            return "Доступных денег уже недостаточно для покрытия минимальной суммы."
        case .coverageSelectionRequired:
            return "Выберите автоматическое или ручное покрытие минимальной суммы."
        case .invalidManualAllocation:
            return "Ручное покрытие должно точно соответствовать недостающей сумме."
        case .incompleteCoverage:
            return "Не удалось полностью покрыть минимальную сумму карточки."
        case .invariantViolation:
            return "Операция отменена, потому что могла нарушить денежный баланс."
        }
    }
}

private struct BudgetOperationStateSnapshot {
    let income: Double
    let bankBalance: Double
    let categoryPoolAvailableByID: [UUID: Double]
    let categoryReserveAvailableByID: [UUID: Double]
    let monthlyCategoryIncomeByID: [UUID: Double]
    let allocatedBySubcategoryID: [UUID: Double]
    let spentBySubcategoryID: [UUID: Double]
    let monthlyIncomeBySubcategoryID: [UUID: Double]
    let monthlyIncomeDistributionBySubcategoryID: [UUID: Double]
    let monthlyOtherIncomingBySubcategoryID: [UUID: Double]
    let monthlyOtherOutgoingBySubcategoryID: [UUID: Double]
    let categoryTargetBaselineByID: [UUID: Double]
}

private struct BudgetTransactionSnapshot {
    let settings: BudgetSettings
    let operationState: BudgetOperationStateSnapshot
    let lastIncomeAmount: Double
    let lastIncomeToBankByCategoryID: [UUID: Double]
    let lastBankAutoDistributedBySubcategoryID: [UUID: Double]
    let monthlyTrackingMonthKey: String
    let currentMonthExpenseBySubcategoryIDCache: [UUID: Double]
    let currentMonthExpenseCacheKey: String
}

private struct HistoryRevertContext {
    let relatedEventIDs: Set<UUID>
    let events: [BudgetHistoryEvent]
}

enum StorageStartupState: Equatable {
    case missing
    case loaded
    case recoveredFromBackup
    case unrecoverable

    init(_ status: BudgetStateLoadStatus) {
        switch status {
        case .missing: self = .missing
        case .loaded: self = .loaded
        case .recoveredFromBackup: self = .recoveredFromBackup
        case .unrecoverable: self = .unrecoverable
        }
    }

    init(_ status: BudgetHistoryLoadStatus) {
        switch status {
        case .missing: self = .missing
        case .loaded: self = .loaded
        case .recoveredFromBackup: self = .recoveredFromBackup
        case .unrecoverable: self = .unrecoverable
        }
    }
}

struct StorageRecoveryReport: Equatable {
    var budgetState: StorageStartupState
    var history: StorageStartupState

    var hasRecoveredData: Bool {
        budgetState == .recoveredFromBackup || history == .recoveredFromBackup
    }

    var hasUnrecoverableData: Bool {
        budgetState == .unrecoverable || history == .unrecoverable
    }

    var requiresBudgetReset: Bool {
        budgetState == .unrecoverable
    }
}

@MainActor
final class BudgetViewModel: ObservableObject {
    @Published private(set) var income: Double
    @Published private(set) var lastIncomeAmount: Double = 0
    @Published private(set) var settings: BudgetSettings
    @Published private(set) var distribution: BudgetDistribution
    @Published private(set) var historyEvents: [BudgetHistoryEvent]
    @Published private(set) var storageRecoveryReport: StorageRecoveryReport

    private var categoryPoolAvailableByID: [UUID: Double] = [:]
    private var categoryReserveAvailableByID: [UUID: Double] = [:]
    private var monthlyCategoryIncomeByID: [UUID: Double] = [:]
    private var allocatedBySubcategoryID: [UUID: Double] = [:]
    private var categoryTargetBaselineByID: [UUID: Double] = [:]
    private var lastIncomeToBankByCategoryID: [UUID: Double] = [:]
    private var lastBankAutoDistributedBySubcategoryID: [UUID: Double] = [:]
    private var monthlyIncomeBySubcategoryID: [UUID: Double] = [:]
    private var monthlyIncomeDistributionBySubcategoryID: [UUID: Double] = [:]
    private var monthlyOtherIncomingBySubcategoryID: [UUID: Double] = [:]
    private var monthlyOtherOutgoingBySubcategoryID: [UUID: Double] = [:]
    private var monthlyTrackingMonthKey: String = ""
    private var currentMonthExpenseBySubcategoryIDCache: [UUID: Double] = [:]
    private var currentMonthExpenseCacheKey: String = ""
    private var bankBalance: Double = 0
    private let persistenceService: PersistenceService
    private let allocationEngine: BudgetAllocationEngine
    private let historyStorage: BudgetHistoryStorage
    private let calendar = Calendar.current

    init(
        income: Double,
        settings: BudgetSettings,
        persistenceService: PersistenceService,
        allocationEngine: BudgetAllocationEngine,
        historyStorage: BudgetHistoryStorage
    ) {
        let historyLoadResult = historyStorage.loadEventsWithRecovery()
        let budgetLoadResult = persistenceService.loadBudgetStateWithRecovery()

        self.persistenceService = persistenceService
        self.allocationEngine = allocationEngine
        self.historyStorage = historyStorage
        self.income = 0
        self.settings = settings
        self.historyEvents = historyLoadResult.events.sorted { $0.createdAt > $1.createdAt }
        self.storageRecoveryReport = StorageRecoveryReport(
            budgetState: StorageStartupState(budgetLoadResult.status),
            history: StorageStartupState(historyLoadResult.status)
        )
        self.distribution = BudgetDistribution(
            income: 0,
            categoryAllocations: [],
            bankAmount: 0,
            lastBankAutoDistributions: []
        )
        self.currentMonthExpenseCacheKey = Self.makeMonthKey(calendar: calendar)
        self.currentMonthExpenseBySubcategoryIDCache = Self.currentMonthExpenseBySubcategoryID(
            from: historyEvents,
            monthKey: currentMonthExpenseCacheKey,
            calendar: calendar
        )

        normalizePriorityRules()
        syncCategoryPoolStorageWithSettings()
        syncCategoryReserveStorageWithSettings()
        syncAllocationStorageWithSettings()
        syncTargetBaselineStorageWithSettings()
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()
        if let persistedState = budgetLoadResult.state {
            restoreFromPersistedState(persistedState)
            recalculate(persistImmediately: true)
            return
        }

        let initialIncome = max(0, income)
        if initialIncome > 0 {
            self.income = initialIncome
            applyIncomeDelta(initialIncome)
        }

        recalculate(persistImmediately: true)
    }

    convenience init(income: Double = 0, settings: BudgetSettings) {
        self.init(
            income: income,
            settings: settings,
            persistenceService: PersistenceService(),
            allocationEngine: BudgetAllocationEngine(),
            historyStorage: BudgetHistoryStorage()
        )
    }

    convenience init() {
        self.init(income: 0, settings: BudgetSettings())
    }

    func recalculate(persistImmediately: Bool = false) {
        rolloverMonthlyTrackingIfNeeded()
        distribution = buildDistribution()
        persistCurrentState(immediately: persistImmediately)
    }

    func flushPendingPersistence() {
        persistCurrentState(immediately: true)
        historyStorage.flushPendingWrite()
    }

    func setIncome(_ newValue: Double) {
        let normalized = max(0, newValue)

        income = 0
        bankBalance = 0
        lastIncomeAmount = 0
        categoryPoolAvailableByID = [:]
        categoryReserveAvailableByID = [:]
        monthlyCategoryIncomeByID = [:]
        allocatedBySubcategoryID = [:]
        categoryTargetBaselineByID = [:]
        lastIncomeToBankByCategoryID = [:]
        lastBankAutoDistributedBySubcategoryID = [:]
        clearMonthlyTracking()
        monthlyTrackingMonthKey = Self.makeMonthKey()
        syncCategoryPoolStorageWithSettings()
        syncCategoryReserveStorageWithSettings()
        syncAllocationStorageWithSettings()
        syncTargetBaselineStorageWithSettings()
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()
        if normalized > 0 {
            income = normalized
            applyIncomeDelta(normalized)
        }

        recalculate()
    }

    func addIncome(_ value: Double) {
        let normalized = max(0, value)
        guard normalized > 0 else { return }

        let operationBefore = makeOperationSnapshot()
        lastIncomeAmount = normalized
        income += normalized
        lastIncomeToBankByCategoryID = [:]
        lastBankAutoDistributedBySubcategoryID = [:]
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()
        applyIncomeDelta(normalized)
        appendHistoryEvent(
            BudgetHistoryEvent(
                type: .income,
                amount: normalized,
                currencyCode: settings.currencyCode,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        recalculate()
    }

    func resetMoneyData() {
        income = 0
        lastIncomeAmount = 0
        bankBalance = 0

        categoryPoolAvailableByID = [:]
        categoryReserveAvailableByID = [:]
        monthlyCategoryIncomeByID = [:]
        allocatedBySubcategoryID = [:]
        categoryTargetBaselineByID = [:]
        lastIncomeToBankByCategoryID = [:]
        lastBankAutoDistributedBySubcategoryID = [:]
        clearMonthlyTracking()
        monthlyTrackingMonthKey = Self.makeMonthKey()

        for categoryIndex in settings.categories.indices {
            for subcategoryIndex in settings.categories[categoryIndex].subcategories.indices {
                settings.categories[categoryIndex].subcategories[subcategoryIndex].spentAmount = 0
            }
        }

        syncCategoryPoolStorageWithSettings()
        syncCategoryReserveStorageWithSettings()
        syncAllocationStorageWithSettings()
        syncTargetBaselineStorageWithSettings()
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()

        clearHistory()
        persistenceService.clearBudgetState()
        recalculate()
    }

    func resetToInitialSystemState() {
        settings = BudgetSettings()
        resetMoneyData()
        storageRecoveryReport = StorageRecoveryReport(
            budgetState: .missing,
            history: .missing
        )
    }

    func acknowledgeStorageRecovery() {
        if storageRecoveryReport.budgetState == .recoveredFromBackup {
            storageRecoveryReport.budgetState = .loaded
        }
        if storageRecoveryReport.history == .recoveredFromBackup {
            storageRecoveryReport.history = .loaded
        }
    }

    @discardableResult
    func discardUnrecoverableStoredData() -> Bool {
        let requiresBudgetReset = storageRecoveryReport.requiresBudgetReset

        if requiresBudgetReset {
            resetToInitialSystemState()
            return true
        }

        if storageRecoveryReport.history == .unrecoverable {
            clearHistory()
            storageRecoveryReport.history = .missing
        }

        return false
    }

    @discardableResult
    func revertHistoryEvent(id eventID: UUID, now: Date = Date()) -> Bool {
        guard let context = historyRevertContext(for: eventID, now: now) else {
            return false
        }

        let rollbackSnapshot = makeOperationSnapshot()
        for event in context.events {
            guard let undoDelta = event.undoDelta, applyReverseOperationDelta(undoDelta) else {
                restoreOperationSnapshot(rollbackSnapshot)
                return false
            }
        }

        guard hasValidMoneyInvariants() else {
            restoreOperationSnapshot(rollbackSnapshot)
            return false
        }

        for event in context.events {
            updateCurrentMonthExpenseCache(for: event, multiplier: -1)
        }
        historyEvents.removeAll { context.relatedEventIDs.contains($0.id) }
        historyStorage.scheduleReplaceAll(historyEvents.sorted { $0.createdAt < $1.createdAt })
        refreshLastIncomeAmountFromHistory()
        syncCategoryPoolStorageWithSettings()
        syncCategoryReserveStorageWithSettings()
        syncAllocationStorageWithSettings()
        syncTargetBaselineStorageWithSettings()
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()
        recalculate()
        return true
    }

    func canRevertHistoryEvent(id eventID: UUID, now: Date = Date()) -> Bool {
        historyRevertContext(for: eventID, now: now) != nil
    }

    private func historyRevertContext(
        for eventID: UUID,
        now: Date = Date()
    ) -> HistoryRevertContext? {
        guard let requestedEvent = historyEvents.first(where: { $0.id == eventID }) else {
            return nil
        }

        let rootEventID = requestedEvent.parentEventID ?? requestedEvent.id
        guard let latestEntry = BudgetHistoryPresentation.entries(from: historyEvents).first,
              latestEntry.event.id == rootEventID,
              isInsideHistoryRevertWindow(latestEntry.event.createdAt, now: now) else {
            return nil
        }

        let relatedEventIDs = Set(
            [rootEventID] + latestEntry.internalMovementEventIDs
        )
        let events = historyEvents.filter { relatedEventIDs.contains($0.id) }
        guard !events.isEmpty, events.allSatisfy({ $0.undoDelta != nil }) else {
            return nil
        }

        return HistoryRevertContext(
            relatedEventIDs: relatedEventIDs,
            events: events
        )
    }

    private func isInsideHistoryRevertWindow(_ date: Date, now: Date) -> Bool {
        let todayStart = calendar.startOfDay(for: now)
        guard let yesterdayStart = calendar.date(byAdding: .day, value: -1, to: todayStart),
              let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) else {
            return false
        }

        return date >= yesterdayStart && date < tomorrowStart
    }

    func updateSettings(_ newSettings: BudgetSettings) {
        settings = newSettings
        normalizePriorityRules()
        syncCategoryPoolStorageWithSettings()
        syncCategoryReserveStorageWithSettings()
        syncAllocationStorageWithSettings()
        syncTargetBaselineStorageWithSettings()
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()
        recalculate()
    }

    func addExpense(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        useBankIfNeeded: Bool
    ) {
        _ = useBankIfNeeded
        _ = performExpense(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            amount: amount,
            forcedAllocations: nil,
            useAutomaticForcedCoverage: false,
            fundingStrategy: .categoryFirst
        )
    }

    func addExpense(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        fundingStrategy: ExpenseFundingStrategy
    ) {
        _ = performExpense(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            amount: amount,
            forcedAllocations: nil,
            useAutomaticForcedCoverage: false,
            fundingStrategy: fundingStrategy
        )
    }

    func expenseCoverageRequirement(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double
    ) -> CategoryCoverageRequirement? {
        let normalizedAmount = roundToCents(max(0, amount))
        guard normalizedAmount > 0 else { return nil }
        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else { return nil }
        guard let subcategoryIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }) else { return nil }

        let category = settings.categories[categoryIndex]
        let target = category.subcategories[subcategoryIndex]
        guard category.budgetBehavior != .sharedPool else { return nil }
        guard target.participatesInAutomaticAllocation else { return nil }
        let targetRemaining = availableBalance(for: target)
        let automaticCategoryAmount = automaticCategoryCoverageAmount(
            in: category,
            excluding: subcategoryID
        )
        let bankContribution = min(
            bankAvailableAmount,
            max(0, normalizedAmount - targetRemaining - automaticCategoryAmount)
        )
        let shortage = max(0, normalizedAmount - targetRemaining - automaticCategoryAmount - bankContribution)

        guard shortage > 0.0001 else { return nil }

        let candidates = forcedCoverageCandidates(
            in: category,
            excluding: subcategoryID
        )

        return CategoryCoverageRequirement(
            categoryType: categoryType,
            shortageAmount: roundToCents(shortage),
            totalAvailableAmount: roundToCents(candidates.reduce(0) { $0 + $1.availableAmount }),
            automaticCategoryAmount: roundToCents(automaticCategoryAmount),
            bankContributionAmount: roundToCents(bankContribution),
            candidates: candidates
        )
    }

    func expenseFundingPreview(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        fundingStrategy: ExpenseFundingStrategy
    ) -> ExpenseFundingPreview? {
        let normalizedAmount = roundToCents(max(0, amount))
        guard normalizedAmount > 0 else { return nil }
        guard let category = settings.categories.first(where: { $0.type == categoryType }) else { return nil }
        guard let target = category.subcategories.first(where: { $0.id == subcategoryID }) else { return nil }

        if category.budgetBehavior == .sharedPool,
           target.moneyBehavior == .expenseTracker {
            var remainingNeed = normalizedAmount
            var immediateLines: [ExpenseFundingLine] = []

            if category.reserve?.systemKey == target.systemKey {
                let reserveContribution = min(
                    categoryReserveAvailableByID[category.id, default: 0],
                    remainingNeed
                )
                if reserveContribution > 0.0001 {
                    immediateLines.append(
                        ExpenseFundingLine(
                            subcategoryID: target.id,
                            title: target.name,
                            iconName: target.iconName,
                            amount: roundToCents(reserveContribution),
                            kind: .selectedCard
                        )
                    )
                    remainingNeed = max(0, remainingNeed - reserveContribution)
                }
            }

            let poolContribution = min(
                categoryPoolAvailableByID[category.id, default: 0],
                remainingNeed
            )
            if poolContribution > 0.0001 {
                immediateLines.append(
                    ExpenseFundingLine(
                        subcategoryID: nil,
                        title: "Бюджет «\(category.type.title)»",
                        iconName: "square.stack.3d.up.fill",
                        amount: roundToCents(poolContribution),
                        kind: .categoryPool
                    )
                )
                remainingNeed = max(0, remainingNeed - poolContribution)
            }

            return ExpenseFundingPreview(
                amount: normalizedAmount,
                immediateLines: immediateLines,
                confirmationLines: [],
                uncoveredAmount: roundToCents(remainingNeed)
            )
        }

        if !target.participatesInAutomaticAllocation {
            let targetContribution = min(availableBalance(for: target), normalizedAmount)
            let lines = targetContribution > 0.0001
                ? [
                    ExpenseFundingLine(
                        subcategoryID: target.id,
                        title: target.name,
                        iconName: target.iconName,
                        amount: roundToCents(targetContribution),
                        kind: .selectedCard
                    )
                ]
                : []
            return ExpenseFundingPreview(
                amount: normalizedAmount,
                immediateLines: lines,
                confirmationLines: [],
                uncoveredAmount: roundToCents(max(0, normalizedAmount - targetContribution))
            )
        }

        var remainingNeed = normalizedAmount
        var immediateLines: [ExpenseFundingLine] = []

        if fundingStrategy == .freeCapitalFirst {
            appendFreeCapitalFundingLine(
                amount: min(bankAvailableAmount, remainingNeed),
                to: &immediateLines,
                remainingNeed: &remainingNeed
            )
        }

        let targetContribution = min(availableBalance(for: target), remainingNeed)
        if targetContribution > 0.0001 {
            immediateLines.append(
                ExpenseFundingLine(
                    subcategoryID: target.id,
                    title: target.name,
                    iconName: target.iconName,
                    amount: roundToCents(targetContribution),
                    kind: .selectedCard
                )
            )
            remainingNeed = max(0, remainingNeed - targetContribution)
        }

        let categoryRemainingAmount = categoryCurrentRemaining(for: category)
        let priorityOrder = [
            SubcategoryPriorityLevel.low.rawValue,
            SubcategoryPriorityLevel.medium.rawValue,
            SubcategoryPriorityLevel.high.rawValue
        ]

        for level in priorityOrder {
            for donor in category.subcategories
            where donor.participatesInAutomaticAllocation
                && donor.id != subcategoryID
                && donor.priority == level {
                guard remainingNeed > 0.0001 else { break }

                let donorRemaining = availableBalance(for: donor)
                let protectedAmount = minimumCommitment(
                    for: donor,
                    categoryAmount: categoryRemainingAmount
                )
                let transferAmount = min(max(0, donorRemaining - protectedAmount), remainingNeed)
                guard transferAmount > 0.0001 else { continue }

                immediateLines.append(
                    ExpenseFundingLine(
                        subcategoryID: donor.id,
                        title: donor.name,
                        iconName: donor.iconName,
                        amount: roundToCents(transferAmount),
                        kind: .automaticCategoryCard
                    )
                )
                remainingNeed = max(0, remainingNeed - transferAmount)
            }
        }

        if fundingStrategy == .categoryFirst {
            appendFreeCapitalFundingLine(
                amount: min(bankAvailableAmount, remainingNeed),
                to: &immediateLines,
                remainingNeed: &remainingNeed
            )
        }

        let candidates = forcedCoverageCandidates(in: category, excluding: subcategoryID)
        let forcedAllocations = automaticForcedCoverageAllocations(
            candidates: candidates,
            shortageAmount: remainingNeed
        ) ?? Dictionary(uniqueKeysWithValues: candidates.map { ($0.subcategoryID, $0.availableAmount) })

        let confirmationLines = candidates.compactMap { candidate -> ExpenseFundingLine? in
            let contribution = min(candidate.availableAmount, forcedAllocations[candidate.subcategoryID, default: 0])
            guard contribution > 0.0001 else { return nil }

            return ExpenseFundingLine(
                subcategoryID: candidate.subcategoryID,
                title: candidate.name,
                iconName: candidate.iconName,
                amount: roundToCents(contribution),
                kind: .confirmedCategoryCard
            )
        }
        let confirmedAmount = confirmationLines.reduce(0) { $0 + $1.amount }

        return ExpenseFundingPreview(
            amount: normalizedAmount,
            immediateLines: immediateLines,
            confirmationLines: confirmationLines,
            uncoveredAmount: roundToCents(max(0, remainingNeed - confirmedAmount))
        )
    }

    @discardableResult
    func addExpenseWithAutomaticForcedCoverage(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        fundingStrategy: ExpenseFundingStrategy = .categoryFirst
    ) -> Bool {
        performExpense(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            amount: amount,
            forcedAllocations: nil,
            useAutomaticForcedCoverage: true,
            fundingStrategy: fundingStrategy
        )
    }

    @discardableResult
    func addExpenseWithManualForcedCoverage(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        allocations: [UUID: Double],
        fundingStrategy: ExpenseFundingStrategy = .categoryFirst
    ) -> Bool {
        performExpense(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            amount: amount,
            forcedAllocations: allocations,
            useAutomaticForcedCoverage: false,
            fundingStrategy: fundingStrategy
        )
    }

    func transferFromSubcategoryToBank(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double
    ) {
        let normalizedAmount = max(0, amount)
        guard normalizedAmount > 0 else { return }

        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else { return }
        guard let subcategoryIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }) else { return }

        let subcategory = settings.categories[categoryIndex].subcategories[subcategoryIndex]
        guard subcategory.participatesInAutomaticAllocation,
              subcategory.moneyBehavior != .expenseTracker else { return }
        let allocated = allocatedBySubcategoryID[subcategoryID, default: 0]
        let spent = subcategory.spentAmount
        let remaining = max(0, allocated - spent)
        let maxWithdrawable = remaining

        guard normalizedAmount <= maxWithdrawable + 0.0001 else { return }

        let operationBefore = makeOperationSnapshot()
        allocatedBySubcategoryID[subcategoryID] = max(0, allocated - normalizedAmount)
        bankBalance += normalizedAmount
        recordMonthlyOtherOutgoing(for: subcategoryID, amount: normalizedAmount)
        appendHistoryEvent(
            BudgetHistoryEvent(
                type: .transferToFreeCapital,
                amount: normalizedAmount,
                currencyCode: settings.currencyCode,
                categoryType: categoryType,
                categoryTitleSnapshot: categoryType.title,
                subcategoryID: subcategory.id,
                subcategoryNameSnapshot: subcategory.name,
                iconNameSnapshot: subcategory.iconName,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        recalculate()
    }

    func transferFromBankToSubcategory(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double
    ) {
        let normalizedAmount = max(0, amount)
        guard normalizedAmount > 0 else { return }
        guard normalizedAmount <= bankAvailableAmount + 0.0001 else { return }

        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else { return }
        guard let subcategoryIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }) else { return }

        let subcategory = settings.categories[categoryIndex].subcategories[subcategoryIndex]
        guard subcategory.participatesInAutomaticAllocation,
              subcategory.moneyBehavior != .expenseTracker else { return }
        let allocated = allocatedBySubcategoryID[subcategoryID, default: 0]
        let spent = subcategory.spentAmount
        let remaining = max(0, allocated - spent)

        let allowedByMax: Double
        if let maxLimit = subcategory.maxLimit, maxLimit > 0 {
            allowedByMax = max(0, maxLimit - remaining)
        } else {
            allowedByMax = bankAvailableAmount
        }

        guard normalizedAmount <= allowedByMax + 0.0001 else { return }

        let operationBefore = makeOperationSnapshot()
        bankBalance -= normalizedAmount
        allocatedBySubcategoryID[subcategoryID, default: 0] += normalizedAmount
        recordMonthlyOtherIncoming(for: subcategoryID, amount: normalizedAmount)
        appendHistoryEvent(
            BudgetHistoryEvent(
                type: .transferFromFreeCapital,
                amount: normalizedAmount,
                currencyCode: settings.currencyCode,
                categoryType: categoryType,
                categoryTitleSnapshot: categoryType.title,
                subcategoryID: subcategory.id,
                subcategoryNameSnapshot: subcategory.name,
                iconNameSnapshot: subcategory.iconName,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        recalculate()
    }

    @discardableResult
    func addCustomSubcategory(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        requiresMinimumAmount: Bool = false
    ) -> Result<UUID, AddSubcategoryError> {
        performAddCustomSubcategory(
            categoryType: categoryType,
            name: name,
            iconName: iconName,
            percentage: percentage,
            minLimit: minLimit,
            maxLimit: maxLimit,
            priority: priority,
            requiresMinimumAmount: requiresMinimumAmount,
            forcedAllocations: nil,
            useAutomaticForcedCoverage: false
        )
    }

    func newSubcategoryCoverageRequirement(
        categoryType: ExpenseCategoryType,
        minLimit: Double
    ) -> CategoryCoverageRequirement? {
        let normalizedMinLimit = max(0, minLimit)
        guard normalizedMinLimit > 0 else { return nil }
        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else { return nil }

        let category = settings.categories[categoryIndex]
        guard category.budgetBehavior != .sharedPool else { return nil }
        let automaticCategoryAmount = automaticCategoryCoverageAmount(
            in: category,
            excluding: nil
        )
        let bankContribution = min(
            bankAvailableAmount,
            max(0, normalizedMinLimit - automaticCategoryAmount)
        )
        let shortage = max(0, normalizedMinLimit - automaticCategoryAmount - bankContribution)

        guard shortage > 0.0001 else { return nil }

        let candidates = forcedCoverageCandidates(
            in: category,
            excluding: nil
        )

        return CategoryCoverageRequirement(
            categoryType: categoryType,
            shortageAmount: roundToCents(shortage),
            totalAvailableAmount: roundToCents(candidates.reduce(0) { $0 + $1.availableAmount }),
            automaticCategoryAmount: roundToCents(automaticCategoryAmount),
            bankContributionAmount: roundToCents(bankContribution),
            candidates: candidates
        )
    }

    @discardableResult
    func addCustomSubcategoryWithAutomaticForcedCoverage(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        requiresMinimumAmount: Bool = false
    ) -> Result<UUID, AddSubcategoryError> {
        performAddCustomSubcategory(
            categoryType: categoryType,
            name: name,
            iconName: iconName,
            percentage: percentage,
            minLimit: minLimit,
            maxLimit: maxLimit,
            priority: priority,
            requiresMinimumAmount: requiresMinimumAmount,
            forcedAllocations: nil,
            useAutomaticForcedCoverage: true
        )
    }

    @discardableResult
    func addCustomSubcategoryWithManualForcedCoverage(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        allocations: [UUID: Double],
        requiresMinimumAmount: Bool = false
    ) -> Result<UUID, AddSubcategoryError> {
        performAddCustomSubcategory(
            categoryType: categoryType,
            name: name,
            iconName: iconName,
            percentage: percentage,
            minLimit: minLimit,
            maxLimit: maxLimit,
            priority: priority,
            requiresMinimumAmount: requiresMinimumAmount,
            forcedAllocations: allocations,
            useAutomaticForcedCoverage: false
        )
    }

    func updateSubcategory(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        requiresMinimumAmount: Bool? = nil
    ) {
        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else { return }
        guard let subIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }) else { return }

        var sub = settings.categories[categoryIndex].subcategories[subIndex]

        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if sub.moneyBehavior == .expenseTracker {
            guard !normalizedName.isEmpty else { return }
            if !sub.isSystem {
                sub.name = normalizedName
                sub.iconName = SubcategoryIconCatalog.normalized(iconName)
            }
            sub.normalizeBudgetParameters()
            settings.categories[categoryIndex].subcategories[subIndex] = sub
            recalculate()
            return
        }
        let normalizedPercentage = max(0, percentage)
        guard normalizedPercentage > 0 else { return }

        let totalWithoutCurrent = settings.categories[categoryIndex].subcategories
            .enumerated()
            .filter { $0.offset != subIndex }
            .reduce(0.0) { $0 + $1.element.percentage }

        let availablePercentForCard = max(0, 100 - totalWithoutCurrent)
        guard normalizedPercentage <= availablePercentForCard + 0.0001 else { return }

        var normalizedMaxLimit = max(0, maxLimit)
        var requestedMinLimit = max(0, minLimit)
        let effectiveMinimumRequirement = sub.systemKey?.requiresPermanentMinimumAmount == true
            || (requiresMinimumAmount ?? sub.requiresMinimumAmount)
        guard !effectiveMinimumRequirement || requestedMinLimit > 0 else { return }

        if normalizedMaxLimit > 0, requestedMinLimit > normalizedMaxLimit {
            requestedMinLimit = normalizedMaxLimit
        }

        let finalMinLimit = requestedMinLimit

        if normalizedMaxLimit > 0, finalMinLimit > normalizedMaxLimit {
            normalizedMaxLimit = finalMinLimit
        }

        if !sub.isSystem, !normalizedName.isEmpty {
            sub.name = normalizedName
        }

        if !sub.isSystem {
            sub.iconName = SubcategoryIconCatalog.normalized(iconName)
        }
        sub.percentage = normalizedPercentage
        sub.fixedMinimumPercentage = nil
        sub.minLimit = finalMinLimit > 0 ? finalMinLimit : nil
        sub.requiresMinimumAmount = effectiveMinimumRequirement
        sub.maxLimit = normalizedMaxLimit > 0 ? normalizedMaxLimit : nil
        settings.categories[categoryIndex].subcategories[subIndex] = sub
        normalizePriorityRules()
        moveExcessAboveMaxToBank(categoryType: categoryType, subcategoryID: subcategoryID)
        recalculate()
    }

    func applySystemSubcategorySetup(_ setups: [SystemSubcategorySetup]) {
        guard !setups.isEmpty else { return }

        var didChange = false

        for setup in setups {
            guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == setup.categoryType }) else { continue }
            guard let subIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: {
                $0.isSystem && $0.systemKey == setup.systemKey
            }) else { continue }

            let behavior = settings.categories[categoryIndex].subcategories[subIndex].moneyBehavior
            if behavior == .expenseTracker { continue }

            let normalizedPercentage = max(0, setup.percentage)
            var normalizedMinLimit = max(0, setup.minLimit)
            let normalizedMaxLimit = max(0, setup.maxLimit ?? 0)
            guard normalizedPercentage > 0 else { continue }

            if normalizedMaxLimit > 0, normalizedMinLimit > normalizedMaxLimit {
                normalizedMinLimit = normalizedMaxLimit
            }

            var subcategory = settings.categories[categoryIndex].subcategories[subIndex]
            subcategory.percentage = normalizedPercentage
            subcategory.fixedMinimumPercentage = nil
            subcategory.minLimit = normalizedMinLimit > 0 ? normalizedMinLimit : nil
            subcategory.maxLimit = normalizedMaxLimit > 0 ? normalizedMaxLimit : nil
            settings.categories[categoryIndex].subcategories[subIndex] = subcategory
            moveExcessAboveMaxToBank(categoryType: setup.categoryType, subcategoryID: subcategory.id)
            didChange = true
        }

        guard didChange else { return }
        normalizePriorityRules()
        recalculate()
    }

    func applyStartOnboardingConfiguration(_ configuration: StartOnboardingConfiguration) {
        let roundedInput = configuration.input.roundedForInitialFormation()
        settings = configuration.settings
        normalizePriorityRules()
        let initialDistributionAmount = min(
            roundedInput.monthlyIncome,
            roundedInput.positiveCapital
        )
        income = 0
        lastIncomeAmount = initialDistributionAmount
        bankBalance = max(0, roundedInput.positiveCapital - initialDistributionAmount)

        allocatedBySubcategoryID = [:]
        categoryPoolAvailableByID = [:]
        categoryReserveAvailableByID = [:]
        monthlyCategoryIncomeByID = [:]
        categoryTargetBaselineByID = [:]
        lastIncomeToBankByCategoryID = [:]
        lastBankAutoDistributedBySubcategoryID = [:]
        clearMonthlyTracking()
        monthlyTrackingMonthKey = Self.makeMonthKey()

        syncCategoryPoolStorageWithSettings()
        syncCategoryReserveStorageWithSettings()
        syncAllocationStorageWithSettings()
        syncTargetBaselineStorageWithSettings()
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()

        if initialDistributionAmount > 0 {
            income = initialDistributionAmount
            applyIncomeDelta(initialDistributionAmount)
            roundInitialFormationMoneyToWholeHryvnia()
            syncInitialIncomeTrackingToAllocatedBalances()
        }

        if roundedInput.foreignCurrencyAmount > 0,
           let currencyCard = settings.categories
            .flatMap(\.subcategories)
            .first(where: { $0.systemKey == .currency && $0.fundingMode == .manualOnly }) {
            allocatedBySubcategoryID[currencyCard.id] = roundToWholeHryvnia(roundedInput.foreignCurrencyAmount)
        }

        if configuration.fundsEmergencyFromFreeCapital {
            let allocationsBeforeCoverage = allocatedBySubcategoryID
            allocationEngine.applyOnboardingCapital(
                settings: settings,
                policy: configuration.capitalCoveragePolicy,
                allocatedBySubcategoryID: &allocatedBySubcategoryID,
                bankBalance: &bankBalance,
                lastBankAutoDistributedBySubcategoryID: &lastBankAutoDistributedBySubcategoryID
            )
            recordMonthlyOtherIncomingChanges(
                from: allocationsBeforeCoverage,
                to: allocatedBySubcategoryID
            )
        }
        roundInitialFormationMoneyToWholeHryvnia()

        recalculate()
    }

    func deleteSubcategory(categoryType: ExpenseCategoryType, subcategoryID: UUID) {
        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else { return }
        guard let subIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }) else { return }

        let subcategory = settings.categories[categoryIndex].subcategories[subIndex]
        guard !subcategory.isRequired else { return }

        if categoryType == .essentials, subcategory.isSystem {
            settings.categories[categoryIndex].subcategories[subIndex].isVisible = false
            recalculate()
            return
        }

        let allocated = allocatedBySubcategoryID[subcategoryID, default: 0]
        let remaining = max(0, allocated - subcategory.spentAmount)
        if settings.categories[categoryIndex].budgetBehavior == .sharedPool {
            categoryPoolAvailableByID[settings.categories[categoryIndex].id, default: 0] += remaining
        } else {
            bankBalance += remaining
        }

        settings.categories[categoryIndex].subcategories.remove(at: subIndex)
        allocatedBySubcategoryID.removeValue(forKey: subcategoryID)
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()
        recalculate()
    }

    func availableRecommendedCards(
        for categoryType: ExpenseCategoryType
    ) -> [RecommendedCardTemplate] {
        if categoryType == .essentials {
            guard let category = settings.categories.first(where: { $0.type == .essentials }) else {
                return []
            }
            return category.subcategories.compactMap { subcategory in
                guard subcategory.isSystem,
                      !subcategory.isVisible,
                      let systemKey = subcategory.systemKey else {
                    return nil
                }
                return RecommendedCardTemplate(
                    systemKey: systemKey,
                    categoryType: .essentials,
                    name: subcategory.name,
                    iconName: subcategory.iconName,
                    description: hiddenEssentialsCardDescription(for: subcategory),
                    percentage: subcategory.percentage,
                    minLimit: subcategory.minLimit,
                    maxLimit: subcategory.maxLimit,
                    priority: subcategory.priority,
                    fundingMode: subcategory.fundingMode,
                    moneyBehavior: subcategory.moneyBehavior,
                    balanceCurrencyCode: subcategory.balanceCurrencyCode
                )
            }
        }

        let activeKeys = Set(
            settings.categories
                .first(where: { $0.type == categoryType })?
                .subcategories
                .compactMap(\.systemKey) ?? []
        )
        return settings.recommendationTemplates.filter {
            $0.categoryType == categoryType && !activeKeys.contains($0.systemKey)
        }
    }

    @discardableResult
    func addRecommendedSubcategory(systemKey: SystemSubcategoryKey) -> Bool {
        if let categoryIndex = settings.categories.firstIndex(where: { $0.type == .essentials }),
           let subcategoryIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: {
               $0.systemKey == systemKey && !$0.isVisible
           }) {
            settings.categories[categoryIndex].subcategories[subcategoryIndex].isVisible = true
            recalculate()
            return true
        }

        guard let template = settings.recommendationTemplates.first(where: {
            $0.systemKey == systemKey
        }),
        let categoryIndex = settings.categories.firstIndex(where: {
            $0.type == template.categoryType
        }),
        !settings.categories[categoryIndex].subcategories.contains(where: {
            $0.systemKey == systemKey
        }) else {
            return false
        }

        let subcategory = template.makeSubcategory()
        settings.categories[categoryIndex].subcategories.append(subcategory)
        allocatedBySubcategoryID[subcategory.id] = 0
        normalizePriorityRules()
        recalculate()
        return true
    }

    private func hiddenEssentialsCardDescription(for subcategory: Subcategory) -> String {
        switch subcategory.systemKey {
        case .children:
            switch subcategory.name {
            case "Партнер":
                return "Расходы партнёра, кроме питания и здоровья"
            case "Дети":
                return "Все детские расходы, кроме питания и здоровья"
            default:
                return "Общие затраты на семью и обеспечение ребенка"
            }
        case .housing:
            return "Аренда, налоги, коммунальные."
        case let systemKey?:
            return SystemCardCatalog.standard.definition(for: systemKey).description
        case nil:
            return ""
        }
    }

    func remainingForSubcategory(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID
    ) -> Double {
        distribution.categoryAllocations
            .first(where: { $0.type == categoryType })?
            .subcategoryAllocations
            .first(where: { $0.id == subcategoryID })?
            .remainingAmount ?? 0
    }

    var bankAvailableAmount: Double {
        max(0, bankBalance)
    }

    func updateManualCardCurrency(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        currency: ForeignCurrencyType
    ) {
        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }),
              let subcategoryIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }),
              settings.categories[categoryIndex].subcategories[subcategoryIndex].fundingMode == .manualOnly else {
            return
        }

        settings.categories[categoryIndex].subcategories[subcategoryIndex].balanceCurrencyCode = currency.rawValue
        recalculate()
    }

    func depositToManualCard(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double
    ) {
        let normalizedAmount = roundToCents(max(0, amount))
        guard normalizedAmount > 0,
              let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }),
              let subcategory = settings.categories[categoryIndex].subcategories.first(where: { $0.id == subcategoryID }),
              subcategory.fundingMode == .manualOnly else {
            return
        }

        let operationBefore = makeOperationSnapshot()
        allocatedBySubcategoryID[subcategoryID, default: 0] += normalizedAmount
        recordMonthlyOtherIncoming(for: subcategoryID, amount: normalizedAmount)
        appendHistoryEvent(
            BudgetHistoryEvent(
                type: .manualCardDeposit,
                amount: normalizedAmount,
                currencyCode: subcategory.balanceCurrencyCode ?? settings.currencyCode,
                categoryType: categoryType,
                categoryTitleSnapshot: categoryType.title,
                subcategoryID: subcategory.id,
                subcategoryNameSnapshot: subcategory.name,
                iconNameSnapshot: subcategory.iconName,
                affectsStatistics: false,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        recalculate()
    }

    @discardableResult
    func depositToManualCardFromFreeCapital(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        foreignAmount: Double,
        hryvniaAmount: Double,
        exchangeRateToUAH: Double
    ) -> Bool {
        let normalizedForeignAmount = roundToCents(max(0, foreignAmount))
        let normalizedHryvniaAmount = roundToCents(max(0, hryvniaAmount))
        let normalizedRate = max(0, exchangeRateToUAH)

        guard normalizedForeignAmount > 0,
              normalizedHryvniaAmount > 0,
              normalizedRate > 0,
              normalizedHryvniaAmount <= bankAvailableAmount + 0.0001,
              let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }),
              let subcategory = settings.categories[categoryIndex].subcategories.first(where: { $0.id == subcategoryID }),
              subcategory.fundingMode == .manualOnly else {
            return false
        }

        let operationBefore = makeOperationSnapshot()
        bankBalance -= normalizedHryvniaAmount
        allocatedBySubcategoryID[subcategoryID, default: 0] += normalizedForeignAmount
        recordMonthlyOtherIncoming(for: subcategoryID, amount: normalizedForeignAmount)

        let rateText = formattedExchangeRate(normalizedRate)
        let foreignDescription = AppCurrencyFormatter.string(
            normalizedForeignAmount,
            currencyCode: subcategory.balanceCurrencyCode ?? ForeignCurrencyType.usd.rawValue
        )
        appendHistoryEvent(
            BudgetHistoryEvent(
                type: .transferFromFreeCapital,
                amount: normalizedHryvniaAmount,
                currencyCode: settings.currencyCode,
                categoryType: categoryType,
                categoryTitleSnapshot: categoryType.title,
                subcategoryID: subcategory.id,
                subcategoryNameSnapshot: subcategory.name,
                iconNameSnapshot: subcategory.iconName,
                counterpartyNameSnapshot: "\(foreignDescription), курс \(rateText)",
                affectsStatistics: false,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        recalculate()
        return true
    }

    @discardableResult
    func convertManualCardToFreeCapital(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        exchangeRateToUAH: Double
    ) -> Bool {
        let normalizedAmount = roundToCents(max(0, amount))
        let normalizedRate = max(0, exchangeRateToUAH)
        guard normalizedAmount > 0, normalizedRate > 0,
              let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }),
              let subcategory = settings.categories[categoryIndex].subcategories.first(where: { $0.id == subcategoryID }),
              subcategory.fundingMode == .manualOnly,
              availableBalance(for: subcategory) + 0.0001 >= normalizedAmount else {
            return false
        }

        let creditedUAH = roundToCents(normalizedAmount * normalizedRate)
        guard creditedUAH > 0 else { return false }

        let operationBefore = makeOperationSnapshot()
        allocatedBySubcategoryID[subcategoryID, default: 0] -= normalizedAmount
        bankBalance += creditedUAH
        recordMonthlyOtherOutgoing(for: subcategoryID, amount: normalizedAmount)

        let rateText = formattedExchangeRate(normalizedRate)
        let resultDescription = "\(AppCurrencyFormatter.string(creditedUAH, currencyCode: settings.currencyCode)), курс \(rateText)"
        appendHistoryEvent(
            BudgetHistoryEvent(
                type: .currencyConversion,
                amount: normalizedAmount,
                currencyCode: subcategory.balanceCurrencyCode ?? ForeignCurrencyType.usd.rawValue,
                categoryType: categoryType,
                categoryTitleSnapshot: categoryType.title,
                subcategoryID: subcategory.id,
                subcategoryNameSnapshot: subcategory.name,
                iconNameSnapshot: subcategory.iconName,
                counterpartyNameSnapshot: resultDescription,
                affectsStatistics: false,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        recalculate()
        return true
    }

    private func formattedExchangeRate(_ rate: Double) -> String {
        String(format: "%.4f", rate)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
    }

    @discardableResult
    private func performExpense(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        forcedAllocations: [UUID: Double]?,
        useAutomaticForcedCoverage: Bool,
        fundingStrategy: ExpenseFundingStrategy
    ) -> Bool {
        let normalizedAmount = roundToCents(max(0, amount))
        guard normalizedAmount > 0 else { return false }
        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else { return false }
        guard let subcategoryIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }) else { return false }

        let category = settings.categories[categoryIndex]
        let target = category.subcategories[subcategoryIndex]
        if category.budgetBehavior == .sharedPool,
           target.moneyBehavior == .expenseTracker {
            return performSharedPoolExpense(
                categoryIndex: categoryIndex,
                subcategoryIndex: subcategoryIndex,
                amount: normalizedAmount
            )
        }

        if !target.participatesInAutomaticAllocation {
            guard availableBalance(for: target) + 0.0001 >= normalizedAmount else { return false }

            let operationBefore = makeOperationSnapshot()
            settings.categories[categoryIndex].subcategories[subcategoryIndex].spentAmount += normalizedAmount
            appendHistoryEvent(
                BudgetHistoryEvent(
                    type: .expense,
                    amount: normalizedAmount,
                    currencyCode: target.balanceCurrencyCode ?? settings.currencyCode,
                    categoryType: categoryType,
                    categoryTitleSnapshot: categoryType.title,
                    subcategoryID: target.id,
                    subcategoryNameSnapshot: target.name,
                    iconNameSnapshot: target.iconName,
                    affectsStatistics: false,
                    undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
                )
            )
            recalculate()
            return true
        }

        let operationID = UUID()
        let operationStartSnapshot = makeOperationSnapshot()
        var didCompleteOperation = false
        defer {
            if !didCompleteOperation {
                restoreOperationSnapshot(operationStartSnapshot)
                historyEvents.removeAll { $0.parentEventID == operationID }
                historyStorage.scheduleReplaceAll(historyEvents.sorted { $0.createdAt < $1.createdAt })
            }
        }

        let upfrontBankContribution = fundingStrategy == .freeCapitalFirst
            ? min(bankAvailableAmount, normalizedAmount)
            : 0
        let categoryChargeAmount = normalizedAmount - upfrontBankContribution

        let currentRemaining = availableBalance(for: target)
        if categoryChargeAmount > currentRemaining + 0.0001 {
            let autoNeeded = categoryChargeAmount - currentRemaining
            _ = autoReallocateExcessWithinCategory(
                categoryIndex: categoryIndex,
                targetSubcategoryID: subcategoryID,
                neededAmount: autoNeeded,
                parentEventID: operationID
            )
        }

        var remainingAfterAuto = availableBalance(for: settings.categories[categoryIndex].subcategories[subcategoryIndex])
        var shortageAfterAuto = max(0, categoryChargeAmount - remainingAfterAuto)

        if fundingStrategy == .categoryFirst, shortageAfterAuto > 0.0001 {
            let bankContribution = min(bankAvailableAmount, shortageAfterAuto)
            shortageAfterAuto = max(0, shortageAfterAuto - bankContribution)
        }

        if shortageAfterAuto > 0.0001 {
            if useAutomaticForcedCoverage {
                guard applyForcedAutomaticCoverage(
                    categoryIndex: categoryIndex,
                    targetSubcategoryID: subcategoryID,
                    shortageAmount: shortageAfterAuto,
                    parentEventID: operationID
                ) else {
                    return false
                }
            } else if let forcedAllocations {
                guard applyManualForcedCoverage(
                    categoryIndex: categoryIndex,
                    targetSubcategoryID: subcategoryID,
                    allocations: forcedAllocations,
                    parentEventID: operationID
                ) else {
                    return false
                }
            } else {
                return false
            }
        }

        remainingAfterAuto = availableBalance(for: settings.categories[categoryIndex].subcategories[subcategoryIndex])
        let operationBefore = makeOperationSnapshot()

        switch fundingStrategy {
        case .categoryFirst:
            let bankShortage = max(0, normalizedAmount - remainingAfterAuto)
            guard bankShortage <= bankAvailableAmount + 0.0001 else { return false }
            bankBalance -= bankShortage
            allocatedBySubcategoryID[subcategoryID, default: 0] += bankShortage
            recordMonthlyOtherIncoming(for: subcategoryID, amount: bankShortage)
        case .freeCapitalFirst:
            guard remainingAfterAuto + 0.0001 >= categoryChargeAmount else { return false }
            bankBalance -= upfrontBankContribution
            allocatedBySubcategoryID[subcategoryID, default: 0] += upfrontBankContribution
            recordMonthlyOtherIncoming(for: subcategoryID, amount: upfrontBankContribution)
        }

        let subcategory = settings.categories[categoryIndex].subcategories[subcategoryIndex]
        settings.categories[categoryIndex].subcategories[subcategoryIndex].spentAmount += normalizedAmount
        appendHistoryEvent(
            BudgetHistoryEvent(
                id: operationID,
                type: .expense,
                amount: normalizedAmount,
                currencyCode: settings.currencyCode,
                categoryType: categoryType,
                categoryTitleSnapshot: categoryType.title,
                subcategoryID: subcategory.id,
                subcategoryNameSnapshot: subcategory.name,
                iconNameSnapshot: subcategory.iconName,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        didCompleteOperation = true
        recalculate()
        return true
    }

    @discardableResult
    private func performSharedPoolExpense(
        categoryIndex: Int,
        subcategoryIndex: Int,
        amount: Double
    ) -> Bool {
        let category = settings.categories[categoryIndex]
        let target = category.subcategories[subcategoryIndex]
        let reserveContribution = category.reserve?.systemKey == target.systemKey
            ? min(categoryReserveAvailableByID[category.id, default: 0], amount)
            : 0
        let poolContribution = roundToCents(max(0, amount - reserveContribution))
        let availablePool = categoryPoolAvailableByID[category.id, default: 0]
        guard poolContribution <= availablePool + 0.0001 else { return false }

        let operationBefore = makeOperationSnapshot()
        categoryReserveAvailableByID[category.id] = max(
            0,
            categoryReserveAvailableByID[category.id, default: 0] - reserveContribution
        )
        categoryPoolAvailableByID[category.id] = max(0, availablePool - poolContribution)
        allocatedBySubcategoryID[target.id, default: 0] += amount
        settings.categories[categoryIndex].subcategories[subcategoryIndex].spentAmount += amount

        guard hasValidMoneyInvariants() else {
            restoreOperationSnapshot(operationBefore)
            return false
        }

        appendHistoryEvent(
            BudgetHistoryEvent(
                type: .expense,
                amount: amount,
                currencyCode: settings.currencyCode,
                categoryType: category.type,
                categoryTitleSnapshot: category.type.title,
                subcategoryID: target.id,
                subcategoryNameSnapshot: target.name,
                iconNameSnapshot: target.iconName,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
            )
        )
        recalculate()
        return true
    }

    private func appendFreeCapitalFundingLine(
        amount: Double,
        to lines: inout [ExpenseFundingLine],
        remainingNeed: inout Double
    ) {
        guard amount > 0.0001 else { return }

        lines.append(
            ExpenseFundingLine(
                subcategoryID: nil,
                title: "Свободный капитал",
                iconName: "building.columns.fill",
                amount: roundToCents(amount),
                kind: .freeCapital
            )
        )
        remainingNeed = max(0, remainingNeed - amount)
    }

    @discardableResult
    private func performAddCustomSubcategory(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        requiresMinimumAmount: Bool,
        forcedAllocations: [UUID: Double]?,
        useAutomaticForcedCoverage: Bool
    ) -> Result<UUID, AddSubcategoryError> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPercentage = max(0, percentage)
        guard let categoryIndex = settings.categories.firstIndex(where: { $0.type == categoryType }) else {
            return .failure(.categoryNotFound)
        }
        let category = settings.categories[categoryIndex]
        guard category.type.allowsUserCreatedCards || category.budgetBehavior != .sharedPool else {
            return .failure(.categoryIsFixed)
        }
        let usesSharedPoolTracker = category.budgetBehavior == .sharedPool
            && categoryType.defaultCardMoneyBehavior() == .expenseTracker
        let effectiveRequiresMinimumAmount = usesSharedPoolTracker ? false : requiresMinimumAmount
        let requestedMinLimit = usesSharedPoolTracker ? 0 : max(0, minLimit)
        guard !trimmedName.isEmpty,
              (usesSharedPoolTracker || normalizedPercentage > 0),
              (!effectiveRequiresMinimumAmount || requestedMinLimit > 0) else {
            return .failure(.invalidParameters)
        }

        let currentTotal = settings.categories[categoryIndex].subcategories.reduce(0) { $0 + $1.percentage }
        let freePercent = max(0, 100 - currentTotal)
        guard usesSharedPoolTracker || normalizedPercentage <= freePercent + 0.0001 else {
            return .failure(.percentageLimitExceeded)
        }

        let normalizedMaxLimit = usesSharedPoolTracker ? 0 : max(0, maxLimit)
        var normalizedMinLimit = requestedMinLimit
        if normalizedMaxLimit > 0, normalizedMinLimit > normalizedMaxLimit {
            normalizedMinLimit = normalizedMaxLimit
        }

        let requirement = newSubcategoryCoverageRequirement(
            categoryType: categoryType,
            minLimit: normalizedMinLimit
        )
        if let requirement {
            guard requirement.canCover else { return .failure(.insufficientCoverage) }
            if !useAutomaticForcedCoverage && forcedAllocations == nil {
                return .failure(.coverageSelectionRequired)
            }
        }

        let transactionSnapshot = makeTransactionSnapshot()
        let domesticMoneyBefore = domesticMoneyTotal()
        var pendingHistoryEvents: [BudgetHistoryEvent] = []
        let historyRecorder: (BudgetHistoryEvent) -> Void = { event in
            pendingHistoryEvents.append(event)
        }
        var didCommit = false
        defer {
            if !didCommit {
                restoreTransactionSnapshot(transactionSnapshot)
            }
        }

        let newSubcategoryID = UUID()
        let subcategory = Subcategory(
            id: newSubcategoryID,
            name: trimmedName,
            iconName: SubcategoryIconCatalog.normalized(iconName),
            percentage: normalizedPercentage,
            fixedMinimumPercentage: nil,
            minLimit: normalizedMinLimit > 0 ? normalizedMinLimit : nil,
            requiresMinimumAmount: effectiveRequiresMinimumAmount,
            maxLimit: normalizedMaxLimit > 0 ? normalizedMaxLimit : nil,
            priority: SubcategoryPriorityLevel.low.rawValue,
            moneyBehavior: categoryType.defaultCardMoneyBehavior()
        )

        settings.categories[categoryIndex].subcategories.append(subcategory)
        normalizePriorityRules()
        allocatedBySubcategoryID[newSubcategoryID] = 0
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()

        if !usesSharedPoolTracker {
            _ = autoReallocateExcessWithinCategory(
                categoryIndex: categoryIndex,
                targetSubcategoryID: newSubcategoryID,
                neededAmount: normalizedMinLimit,
                historyRecorder: historyRecorder
            )

            let currentAllocated = allocatedBySubcategoryID[newSubcategoryID, default: 0]
            let bankTopUp = min(bankAvailableAmount, max(0, normalizedMinLimit - currentAllocated))
            if bankTopUp > 0 {
                let operationBefore = makeOperationSnapshot()
                bankBalance -= bankTopUp
                allocatedBySubcategoryID[newSubcategoryID, default: 0] += bankTopUp
                recordMonthlyOtherIncoming(for: newSubcategoryID, amount: bankTopUp)
                historyRecorder(
                    BudgetHistoryEvent(
                        type: .transferFromFreeCapital,
                        amount: roundToCents(bankTopUp),
                        currencyCode: settings.currencyCode,
                        categoryType: categoryType,
                        categoryTitleSnapshot: categoryType.title,
                        subcategoryID: newSubcategoryID,
                        subcategoryNameSnapshot: trimmedName,
                        iconNameSnapshot: subcategory.iconName,
                        undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot())
                    )
                )
            }

            let shortageAfterNormal = max(0, normalizedMinLimit - allocatedBySubcategoryID[newSubcategoryID, default: 0])
            if shortageAfterNormal > 0.0001 {
                let forcedApplied: Bool
                if useAutomaticForcedCoverage {
                    forcedApplied = applyForcedAutomaticCoverage(
                        categoryIndex: categoryIndex,
                        targetSubcategoryID: newSubcategoryID,
                        shortageAmount: shortageAfterNormal,
                        historyRecorder: historyRecorder
                    )
                } else if let forcedAllocations {
                    let manualCoverageTotal = forcedAllocations.values.reduce(0.0) { partialResult, amount in
                        partialResult + roundToCents(max(0, amount))
                    }
                    guard abs(manualCoverageTotal - shortageAfterNormal) <= 0.01 else {
                        return .failure(.invalidManualAllocation)
                    }
                    forcedApplied = applyManualForcedCoverage(
                        categoryIndex: categoryIndex,
                        targetSubcategoryID: newSubcategoryID,
                        allocations: forcedAllocations,
                        historyRecorder: historyRecorder
                    )
                } else {
                    forcedApplied = false
                }

                if !forcedApplied {
                    return .failure(
                        useAutomaticForcedCoverage
                            ? .insufficientCoverage
                            : .invalidManualAllocation
                    )
                }
            }

            guard let createdSubcategory = settings.categories[categoryIndex].subcategories.first(where: {
                $0.id == newSubcategoryID
            }),
            availableBalance(for: createdSubcategory) + 0.01 >= normalizedMinLimit else {
                return .failure(.incompleteCoverage)
            }
        }

        guard hasValidMoneyInvariants(),
              abs(domesticMoneyTotal() - domesticMoneyBefore) <= 0.01 else {
            return .failure(.invariantViolation)
        }

        appendHistoryEvents(pendingHistoryEvents)
        didCommit = true
        recalculate()
        return .success(newSubcategoryID)
    }

    private func automaticCategoryCoverageAmount(
        in category: ExpenseCategory,
        excluding subcategoryID: UUID?
    ) -> Double {
        let categoryRemainingAmount = categoryCurrentRemaining(for: category)
        return category.subcategories
            .filter { $0.participatesInAutomaticAllocation && $0.id != subcategoryID }
            .reduce(0.0) { partialResult, subcategory in
                let remaining = availableBalance(for: subcategory)
                let protectedAmount = minimumCommitment(
                    for: subcategory,
                    categoryAmount: categoryRemainingAmount
                )
                return partialResult + max(0, remaining - protectedAmount)
            }
    }

    private func forcedCoverageCandidates(
        in category: ExpenseCategory,
        excluding subcategoryID: UUID?
    ) -> [CategoryCoverageCandidate] {
        let categoryRemainingAmount = categoryCurrentRemaining(for: category)

        return category.subcategories.compactMap { subcategory in
            guard subcategory.participatesInAutomaticAllocation,
                  subcategory.id != subcategoryID else { return nil }
            let remaining = availableBalance(for: subcategory)
            guard remaining > 0.0001 else { return nil }

            let protectedAmount = minimumCommitment(
                for: subcategory,
                categoryAmount: categoryRemainingAmount
            )
            let alreadyFreeAmount = max(0, remaining - protectedAmount)
            let forcedAmount = max(0, remaining - alreadyFreeAmount)
            guard forcedAmount > 0.0001 else { return nil }

            return CategoryCoverageCandidate(
                subcategoryID: subcategory.id,
                name: subcategory.name,
                iconName: subcategory.iconName,
                availableAmount: roundToCents(forcedAmount)
            )
        }
        .sorted { $0.availableAmount > $1.availableAmount }
    }

    @discardableResult
    private func autoReallocateExcessWithinCategory(
        categoryIndex: Int,
        targetSubcategoryID: UUID,
        neededAmount: Double,
        parentEventID: UUID? = nil,
        historyRecorder: ((BudgetHistoryEvent) -> Void)? = nil
    ) -> Double {
        guard settings.categories.indices.contains(categoryIndex) else { return 0 }
        guard neededAmount > 0.0001 else { return 0 }

        let category = settings.categories[categoryIndex]
        let categoryRemainingAmount = categoryCurrentRemaining(for: category)
        var remainingNeed = neededAmount
        var transferred: Double = 0
        let priorityOrder = [SubcategoryPriorityLevel.low.rawValue, SubcategoryPriorityLevel.medium.rawValue, SubcategoryPriorityLevel.high.rawValue]

        for level in priorityOrder {
            for donor in category.subcategories
            where donor.participatesInAutomaticAllocation
                && donor.id != targetSubcategoryID
                && donor.priority == level {
                guard remainingNeed > 0.0001 else { break }

                let donorRemaining = availableBalance(for: donor)
                let protectedAmount = minimumCommitment(
                    for: donor,
                    categoryAmount: categoryRemainingAmount
                )
                let freeAmount = max(0, donorRemaining - protectedAmount)
                let transferAmount = min(freeAmount, remainingNeed)
                guard transferAmount > 0.0001 else { continue }

                let operationBefore = makeOperationSnapshot()
                allocatedBySubcategoryID[donor.id, default: 0] -= transferAmount
                allocatedBySubcategoryID[targetSubcategoryID, default: 0] += transferAmount
                recordMonthlyOtherIncoming(for: targetSubcategoryID, amount: transferAmount)
                recordMonthlyOtherOutgoing(for: donor.id, amount: transferAmount)
                appendCategoryTransferHistory(
                    categoryType: category.type,
                    from: donor,
                    to: settings.categories[categoryIndex].subcategories.first(where: { $0.id == targetSubcategoryID }) ?? donor,
                    amount: transferAmount,
                    undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot()),
                    parentEventID: parentEventID,
                    historyRecorder: historyRecorder
                )
                transferred += transferAmount
                remainingNeed -= transferAmount
            }
        }

        return roundToCents(transferred)
    }

    private func applyForcedAutomaticCoverage(
        categoryIndex: Int,
        targetSubcategoryID: UUID,
        shortageAmount: Double,
        parentEventID: UUID? = nil,
        historyRecorder: ((BudgetHistoryEvent) -> Void)? = nil
    ) -> Bool {
        let category = settings.categories[categoryIndex]
        let candidates = forcedCoverageCandidates(
            in: category,
            excluding: targetSubcategoryID
        )
        let totalAvailable = candidates.reduce(0) { $0 + $1.availableAmount }
        guard totalAvailable + 0.0001 >= shortageAmount else { return false }
        guard let target = settings.categories[categoryIndex].subcategories.first(where: { $0.id == targetSubcategoryID }) else { return false }
        guard let allocations = automaticForcedCoverageAllocations(
            candidates: candidates,
            shortageAmount: shortageAmount
        ) else { return false }
        return applyForcedCoverageAllocations(
            categoryIndex: categoryIndex,
            target: target,
            allocations: allocations,
            parentEventID: parentEventID,
            historyRecorder: historyRecorder
        )
    }

    private func automaticForcedCoverageAllocations(
        candidates: [CategoryCoverageCandidate],
        shortageAmount: Double
    ) -> [UUID: Double]? {
        let normalizedShortage = roundToCents(max(0, shortageAmount))
        guard normalizedShortage > 0.0001 else { return [:] }

        let totalAvailable = candidates.reduce(0) { $0 + $1.availableAmount }
        guard totalAvailable + 0.0001 >= normalizedShortage else { return nil }

        var remainingNeed = normalizedShortage
        var allocations: [UUID: Double] = [:]

        for (index, candidate) in candidates.enumerated() where remainingNeed > 0.0001 {
            let proposedAmount: Double
            if index == candidates.count - 1 {
                proposedAmount = remainingNeed
            } else {
                proposedAmount = roundToCents(normalizedShortage * (candidate.availableAmount / totalAvailable))
            }

            let amount = min(candidate.availableAmount, remainingNeed, max(0, proposedAmount))
            guard amount > 0.0001 else { continue }
            allocations[candidate.subcategoryID] = amount
            remainingNeed = max(0, remainingNeed - amount)
        }

        if remainingNeed > 0.0001 {
            for candidate in candidates where remainingNeed > 0.0001 {
                let current = allocations[candidate.subcategoryID, default: 0]
                let spare = max(0, candidate.availableAmount - current)
                guard spare > 0.0001 else { continue }
                let extra = min(spare, remainingNeed)
                allocations[candidate.subcategoryID] = current + extra
                remainingNeed = max(0, remainingNeed - extra)
            }
        }

        guard remainingNeed <= 0.0001 else { return nil }
        return allocations.mapValues(roundToCents)
    }

    private func applyManualForcedCoverage(
        categoryIndex: Int,
        targetSubcategoryID: UUID,
        allocations: [UUID: Double],
        parentEventID: UUID? = nil,
        historyRecorder: ((BudgetHistoryEvent) -> Void)? = nil
    ) -> Bool {
        guard let target = settings.categories[categoryIndex].subcategories.first(where: { $0.id == targetSubcategoryID }) else { return false }
        return applyForcedCoverageAllocations(
            categoryIndex: categoryIndex,
            target: target,
            allocations: allocations,
            parentEventID: parentEventID,
            historyRecorder: historyRecorder
        )
    }

    private func applyForcedCoverageAllocations(
        categoryIndex: Int,
        target: Subcategory,
        allocations: [UUID: Double],
        parentEventID: UUID? = nil,
        historyRecorder: ((BudgetHistoryEvent) -> Void)? = nil
    ) -> Bool {
        guard settings.categories.indices.contains(categoryIndex) else { return false }
        let category = settings.categories[categoryIndex]
        let availableByID = Dictionary(
            uniqueKeysWithValues: forcedCoverageCandidates(in: category, excluding: target.id).map {
                ($0.subcategoryID, $0.availableAmount)
            }
        )

        var totalApplied: Double = 0

        for (donorID, rawAmount) in allocations {
            let amount = roundToCents(max(0, rawAmount))
            guard amount > 0.0001 else { continue }
            guard let available = availableByID[donorID], amount <= available + 0.0001 else { return false }
            guard let donor = settings.categories[categoryIndex].subcategories.first(where: { $0.id == donorID }) else { return false }

            let operationBefore = makeOperationSnapshot()
            allocatedBySubcategoryID[donorID, default: 0] -= amount
            allocatedBySubcategoryID[target.id, default: 0] += amount
            recordMonthlyOtherIncoming(for: target.id, amount: amount)
            recordMonthlyOtherOutgoing(for: donorID, amount: amount)
            appendCategoryTransferHistory(
                categoryType: category.type,
                from: donor,
                to: target,
                amount: amount,
                undoDelta: makeOperationDelta(from: operationBefore, to: makeOperationSnapshot()),
                parentEventID: parentEventID,
                historyRecorder: historyRecorder
            )
            totalApplied += amount
        }

        return totalApplied > 0.0001
    }

    private func appendCategoryTransferHistory(
        categoryType: ExpenseCategoryType,
        from source: Subcategory,
        to target: Subcategory,
        amount: Double,
        undoDelta: BudgetOperationDelta?,
        parentEventID: UUID? = nil,
        historyRecorder: ((BudgetHistoryEvent) -> Void)? = nil
    ) {
        let event = BudgetHistoryEvent(
            type: .categoryReallocation,
            amount: roundToCents(amount),
            currencyCode: settings.currencyCode,
            categoryType: categoryType,
            categoryTitleSnapshot: categoryType.title,
            subcategoryID: source.id,
            subcategoryNameSnapshot: source.name,
            iconNameSnapshot: source.iconName,
            counterpartyNameSnapshot: target.name,
            undoDelta: undoDelta,
            parentEventID: parentEventID
        )
        if let historyRecorder {
            historyRecorder(event)
        } else {
            appendHistoryEvent(event)
        }
    }

    private func availableBalance(for subcategory: Subcategory) -> Double {
        let allocated = allocatedBySubcategoryID[subcategory.id, default: 0]
        return max(0, allocated - subcategory.spentAmount)
    }

    private func syncCategoryPoolStorageWithSettings() {
        // Возвращаем остаток, сохранённый предыдущей версией в «Финансах»,
        // в свободный капитал при отмене этой возможности.
        for category in settings.categories where category.budgetBehavior != .sharedPool {
            bankBalance += max(0, categoryPoolAvailableByID.removeValue(forKey: category.id) ?? 0)
        }
        let validCategoryIDs = Set(
            settings.categories
                .filter { $0.budgetBehavior == .sharedPool }
                .map(\.id)
        )

        categoryPoolAvailableByID = categoryPoolAvailableByID
            .filter { validCategoryIDs.contains($0.key) }
        monthlyCategoryIncomeByID = monthlyCategoryIncomeByID
            .filter { validCategoryIDs.contains($0.key) }

        for id in validCategoryIDs where categoryPoolAvailableByID[id] == nil {
            categoryPoolAvailableByID[id] = 0
        }
    }

    private func syncCategoryReserveStorageWithSettings() {
        let categoriesByID = Dictionary(uniqueKeysWithValues: settings.categories.map { ($0.id, $0) })

        for (categoryID, amount) in categoryReserveAvailableByID
        where categoriesByID[categoryID] == nil {
            bankBalance += max(0, amount)
        }
        categoryReserveAvailableByID = categoryReserveAvailableByID.filter {
            categoriesByID[$0.key] != nil
        }

        for category in settings.categories {
            guard category.budgetBehavior == .sharedPool,
                  let reserve = category.reserve else {
                let released = max(0, categoryReserveAvailableByID.removeValue(forKey: category.id) ?? 0)
                if category.budgetBehavior == .sharedPool {
                    categoryPoolAvailableByID[category.id, default: 0] += released
                } else {
                    bankBalance += released
                }
                continue
            }

            let current = max(0, categoryReserveAvailableByID[category.id, default: 0])
            let target = max(0, reserve.targetAmount)
            if current > target {
                categoryReserveAvailableByID[category.id] = target
                categoryPoolAvailableByID[category.id, default: 0] += current - target
            } else {
                let availablePool = max(0, categoryPoolAvailableByID[category.id, default: 0])
                let transfer = min(availablePool, target - current)
                categoryReserveAvailableByID[category.id] = current + transfer
                categoryPoolAvailableByID[category.id] = availablePool - transfer
            }
        }
    }

    private func syncAllocationStorageWithSettings() {
        let validIDs = Set(settings.categories.flatMap { $0.subcategories.map(\.id) })

        allocatedBySubcategoryID = allocatedBySubcategoryID
            .filter { validIDs.contains($0.key) }

        for id in validIDs where allocatedBySubcategoryID[id] == nil {
            allocatedBySubcategoryID[id] = 0
        }
    }

    private func syncTargetBaselineStorageWithSettings() {
        let validCategoryIDs = Set(settings.categories.map(\.id))

        categoryTargetBaselineByID = categoryTargetBaselineByID
            .filter { validCategoryIDs.contains($0.key) }

        for id in validCategoryIDs where categoryTargetBaselineByID[id] == nil {
            categoryTargetBaselineByID[id] = 0
        }
    }

    private func syncLastIncomeToBankStorageWithSettings() {
        let validCategoryIDs = Set(settings.categories.map(\.id))

        lastIncomeToBankByCategoryID = lastIncomeToBankByCategoryID
            .filter { validCategoryIDs.contains($0.key) }

        for id in validCategoryIDs where lastIncomeToBankByCategoryID[id] == nil {
            lastIncomeToBankByCategoryID[id] = 0
        }
    }

    private func syncLastBankAutoDistributionStorageWithSettings() {
        let validSubcategoryIDs = Set(settings.categories.flatMap { $0.subcategories.map(\.id) })

        lastBankAutoDistributedBySubcategoryID = lastBankAutoDistributedBySubcategoryID
            .filter { validSubcategoryIDs.contains($0.key) }
    }

    private func syncMonthlyIncomeStorageWithSettings() {
        let validSubcategoryIDs = Set(settings.categories.flatMap { $0.subcategories.map(\.id) })

        monthlyIncomeBySubcategoryID = monthlyIncomeBySubcategoryID
            .filter { validSubcategoryIDs.contains($0.key) }
        monthlyIncomeDistributionBySubcategoryID = monthlyIncomeDistributionBySubcategoryID
            .filter { validSubcategoryIDs.contains($0.key) }
        monthlyOtherIncomingBySubcategoryID = monthlyOtherIncomingBySubcategoryID
            .filter { validSubcategoryIDs.contains($0.key) }
        monthlyOtherOutgoingBySubcategoryID = monthlyOtherOutgoingBySubcategoryID
            .filter { validSubcategoryIDs.contains($0.key) }
    }

    private func applyIncomeDelta(_ deltaIncome: Double) {
        let allocationsBefore = allocatedBySubcategoryID
        let categoryTargetsBefore = categoryTargetBaselineByID
        allocationEngine.applyIncomeDelta(
            deltaIncome,
            settings: settings,
            categoryTargetBaselineByID: &categoryTargetBaselineByID,
            categoryPoolAvailableByID: &categoryPoolAvailableByID,
            categoryReserveAvailableByID: &categoryReserveAvailableByID,
            allocatedBySubcategoryID: &allocatedBySubcategoryID,
            bankBalance: &bankBalance,
            lastIncomeToBankByCategoryID: &lastIncomeToBankByCategoryID,
            lastBankAutoDistributedBySubcategoryID: &lastBankAutoDistributedBySubcategoryID
        )
        recordMonthlyIncomeDistributionChanges(from: allocationsBefore, to: allocatedBySubcategoryID)
        recordMonthlyCategoryIncomeChanges(
            from: categoryTargetsBefore,
            to: categoryTargetBaselineByID
        )
    }

    private func buildDistribution() -> BudgetDistribution {
        let monthlyExpenseBySubcategoryID = currentMonthExpenseBySubcategoryID()

        let categoryAllocations: [CategoryAllocation] = settings.categories.map { category in
            let categoryAllocatedAmount = categoryCurrentAllocated(for: category)

            let subcategoryAllocations: [SubcategoryAllocation] = category.subcategories.map { subcategory in
                let allocated = allocatedBySubcategoryID[subcategory.id, default: 0]
                let spent = subcategory.spentAmount
                let remaining = max(0, allocated - spent)
                let minimumTarget = minimumFloorForRebalance(for: subcategory)
                let deficit = max(0, minimumTarget - remaining)
                let monthlyIncome = monthlyIncomeBySubcategoryID[subcategory.id, default: 0]
                let monthlyIncomeDistribution = monthlyIncomeDistributionBySubcategoryID[subcategory.id, default: 0]
                let storedMonthlyOtherIncoming = monthlyOtherIncomingBySubcategoryID[subcategory.id, default: 0]
                let monthlyOtherIncoming = monthlyIncomeDistribution > 0.0001 || storedMonthlyOtherIncoming > 0.0001
                    ? storedMonthlyOtherIncoming
                    : monthlyIncome
                let monthlyOtherOutgoing = monthlyOtherOutgoingBySubcategoryID[subcategory.id, default: 0]
                let monthlyExpense = monthlyExpenseBySubcategoryID[subcategory.id, default: 0]

                return SubcategoryAllocation(
                    id: subcategory.id,
                    name: subcategory.name,
                    isSystem: subcategory.isSystem,
                    isRequired: subcategory.isRequired,
                    isVisible: subcategory.isVisible,
                    systemKey: subcategory.systemKey,
                    iconName: subcategory.iconName,
                    basePercentage: subcategory.percentage,
                    fixedMinimumPercentage: subcategory.fixedMinimumPercentage,
                    minLimit: subcategory.minLimit,
                    requiresMinimumAmount: subcategory.requiresMinimumAmount,
                    maxLimit: subcategory.maxLimit,
                    priority: subcategory.priority,
                    fundingMode: subcategory.fundingMode,
                    moneyBehavior: subcategory.moneyBehavior,
                    balanceCurrencyCode: subcategory.balanceCurrencyCode,
                    percentage: subcategory.participatesInAutomaticAllocation && categoryAllocatedAmount > 0
                        ? (allocated / categoryAllocatedAmount) * 100.0
                        : 0,
                    allocatedAmount: roundToCents(allocated),
                    spentAmount: roundToCents(spent),
                    remainingAmount: roundToCents(remaining),
                    deficitAmount: roundToCents(deficit),
                    monthlyIncomeAmount: roundToCents(monthlyIncome),
                    monthlyIncomeDistributionAmount: roundToCents(monthlyIncomeDistribution),
                    monthlyOtherIncomingAmount: roundToCents(monthlyOtherIncoming),
                    monthlyExpenseAmount: roundToCents(monthlyExpense),
                    monthlyOtherOutgoingAmount: roundToCents(monthlyOtherOutgoing)
                )
            }

            let categoryDeficit = subcategoryAllocations.reduce(0) { $0 + $1.deficitAmount }
            let cardRemainingAmount = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.remainingAmount }
            let poolAvailableAmount = category.budgetBehavior == .sharedPool
                ? categoryPoolAvailableByID[category.id, default: 0]
                : 0
            let reservedAmount = categoryReserveAvailableByID[category.id, default: 0]
            let spentAmount = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.spentAmount }
            let cardMonthlyIncome = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.monthlyIncomeAmount }
            let cardMonthlyOtherIncoming = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.monthlyOtherIncomingAmount }
            let monthlyExpenseAmount = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.monthlyExpenseAmount }
            let monthlyOtherOutgoingAmount = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.monthlyOtherOutgoingAmount }
            let categoryMonthlyIncome = category.budgetBehavior == .sharedPool
                ? monthlyCategoryIncomeByID[category.id, default: 0] + cardMonthlyOtherIncoming
                : cardMonthlyIncome

            return CategoryAllocation(
                id: category.id,
                type: category.type,
                percentage: category.percentage,
                budgetBehavior: category.budgetBehavior,
                reserveSystemKey: category.reserve?.systemKey,
                allocatedAmount: roundToCents(categoryAllocatedAmount),
                availableAmount: roundToCents(
                    category.budgetBehavior == .sharedPool
                        ? poolAvailableAmount
                        : cardRemainingAmount
                ),
                reservedAmount: roundToCents(reservedAmount),
                spentAmount: roundToCents(spentAmount),
                remainingAmount: roundToCents(poolAvailableAmount + reservedAmount + cardRemainingAmount),
                monthlyIncomeAmount: roundToCents(categoryMonthlyIncome),
                monthlyExpenseAmount: roundToCents(monthlyExpenseAmount),
                monthlyOtherOutgoingAmount: roundToCents(monthlyOtherOutgoingAmount),
                lastIncomeToBankAmount: roundToCents(lastIncomeToBankByCategoryID[category.id, default: 0]),
                subcategoryAllocations: subcategoryAllocations,
                deficitAmount: roundToCents(categoryDeficit)
            )
        }

        let subcategoryNameByID: [UUID: String] = settings.categories
            .flatMap(\.subcategories)
            .reduce(into: [:]) { partialResult, subcategory in
                partialResult[subcategory.id] = subcategory.name
            }

        let bankAutoLines = lastBankAutoDistributedBySubcategoryID
            .compactMap { (subcategoryID, amount) -> BankAutoDistributionLine? in
                guard amount > 0.0001, let name = subcategoryNameByID[subcategoryID] else { return nil }
                return BankAutoDistributionLine(
                    id: subcategoryID,
                    name: name,
                    amount: roundToCents(amount)
                )
            }
            .sorted { $0.amount > $1.amount }

        return BudgetDistribution(
            income: roundToCents(income),
            categoryAllocations: categoryAllocations,
            bankAmount: roundToCents(max(0, bankBalance)),
            lastBankAutoDistributions: bankAutoLines
        )
    }

    private func categoryCurrentAllocated(for category: ExpenseCategory) -> Double {
        let cardAllocated = category.subcategories
            .filter(\.participatesInAutomaticAllocation)
            .reduce(0) { partialResult, subcategory in
            partialResult + allocatedBySubcategoryID[subcategory.id, default: 0]
        }
        let poolAvailable = category.budgetBehavior == .sharedPool
            ? categoryPoolAvailableByID[category.id, default: 0]
            : 0
        let reserveAvailable = categoryReserveAvailableByID[category.id, default: 0]
        return cardAllocated + poolAvailable + reserveAvailable
    }

    private func categoryCurrentRemaining(for category: ExpenseCategory) -> Double {
        let cardRemaining = category.subcategories
            .filter(\.participatesInAutomaticAllocation)
            .reduce(0) { partialResult, subcategory in
            let allocated = allocatedBySubcategoryID[subcategory.id, default: 0]
            let remaining = max(0, allocated - subcategory.spentAmount)
            return partialResult + remaining
        }
        let poolAvailable = category.budgetBehavior == .sharedPool
            ? categoryPoolAvailableByID[category.id, default: 0]
            : 0
        let reserveAvailable = categoryReserveAvailableByID[category.id, default: 0]
        return cardRemaining + poolAvailable + reserveAvailable
    }

    private func availableMoneyForNewMinLimit(categoryIndex: Int) -> Double {
        let category = settings.categories[categoryIndex]
        let categoryRemainingAmount = categoryCurrentRemaining(for: category)

        let committedMinimums = category.subcategories.reduce(0.0) { partialResult, subcategory in
            partialResult + minimumCommitment(for: subcategory, categoryAmount: categoryRemainingAmount)
        }

        let freeInsideCategory = max(0, categoryRemainingAmount - committedMinimums)
        return freeInsideCategory + bankAvailableAmount
    }

    private func availableMoneyForEditedMinLimit(categoryIndex: Int, excludingSubcategoryID: UUID) -> Double {
        let category = settings.categories[categoryIndex]
        let categoryRemainingAmount = categoryCurrentRemaining(for: category)

        let committedMinimumsWithoutCurrent = category.subcategories
            .filter { $0.id != excludingSubcategoryID }
            .reduce(0.0) { partialResult, subcategory in
                partialResult + minimumCommitment(for: subcategory, categoryAmount: categoryRemainingAmount)
            }

        let freeInsideCategory = max(0, categoryRemainingAmount - committedMinimumsWithoutCurrent)
        return freeInsideCategory + bankAvailableAmount
    }

    private func rebalanceForNewSubcategoryMinimum(in categoryIndex: Int, newSubcategoryID: UUID) {
        allocationEngine.rebalanceForNewSubcategoryMinimum(
            in: categoryIndex,
            newSubcategoryID: newSubcategoryID,
            settings: settings,
            allocatedBySubcategoryID: &allocatedBySubcategoryID
        )
    }

    private func minimumCommitment(
        for subcategory: Subcategory,
        categoryAmount _: Double
    ) -> Double {
        guard subcategory.moneyBehavior != .expenseTracker else { return 0 }
        let cap = maxCap(for: subcategory)
        return min(max(0, subcategory.minLimit ?? 0), cap)
    }

    private func minimumFloorForRebalance(for subcategory: Subcategory) -> Double {
        allocationEngine.minimumFloorForRebalance(for: subcategory)
    }

    private func moveExcessAboveMaxToBank(categoryType: ExpenseCategoryType, subcategoryID: UUID) {
        allocationEngine.moveExcessAboveMaxToBank(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            settings: settings,
            allocatedBySubcategoryID: &allocatedBySubcategoryID,
            bankBalance: &bankBalance
        )
    }

    private func maxCap(for subcategory: Subcategory) -> Double {
        guard let maxLimit = subcategory.maxLimit, maxLimit > 0 else {
            return .greatestFiniteMagnitude
        }
        return maxLimit
    }

    private func roundToCents(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    private func roundToWholeHryvnia(_ value: Double) -> Double {
        value.rounded()
    }

    private func roundInitialFormationMoneyToWholeHryvnia() {
        let allocationTotalBefore = allocatedBySubcategoryID.values.reduce(0, +)
            + categoryPoolAvailableByID.values.reduce(0, +)
            + categoryReserveAvailableByID.values.reduce(0, +)

        InitialFormationMoneyRounder.roundAllocations(
            settings: settings,
            allocations: &allocatedBySubcategoryID
        )
        categoryPoolAvailableByID = categoryPoolAvailableByID.mapValues(roundToWholeHryvnia)
        categoryReserveAvailableByID = categoryReserveAvailableByID.mapValues(roundToWholeHryvnia)

        let allocationTotalAfter = allocatedBySubcategoryID.values.reduce(0, +)
            + categoryPoolAvailableByID.values.reduce(0, +)
            + categoryReserveAvailableByID.values.reduce(0, +)
        bankBalance = roundToWholeHryvnia(max(0, bankBalance + allocationTotalBefore - allocationTotalAfter))
        categoryTargetBaselineByID = categoryTargetBaselineByID.mapValues(roundToWholeHryvnia)
        monthlyCategoryIncomeByID = monthlyCategoryIncomeByID.mapValues(roundToWholeHryvnia)
        lastIncomeToBankByCategoryID = lastIncomeToBankByCategoryID.mapValues(roundToWholeHryvnia)
        lastBankAutoDistributedBySubcategoryID = lastBankAutoDistributedBySubcategoryID.mapValues(roundToWholeHryvnia)
        monthlyIncomeBySubcategoryID = monthlyIncomeBySubcategoryID.mapValues(roundToWholeHryvnia)
        monthlyIncomeDistributionBySubcategoryID = monthlyIncomeDistributionBySubcategoryID.mapValues(roundToWholeHryvnia)
        monthlyOtherIncomingBySubcategoryID = monthlyOtherIncomingBySubcategoryID.mapValues(roundToWholeHryvnia)
        monthlyOtherOutgoingBySubcategoryID = monthlyOtherOutgoingBySubcategoryID.mapValues(roundToWholeHryvnia)
    }

    private func syncInitialIncomeTrackingToAllocatedBalances() {
        for subcategory in settings.categories
            .flatMap(\.subcategories)
            .filter(\.participatesInAutomaticAllocation) {
            let amount = allocatedBySubcategoryID[subcategory.id, default: 0]
            monthlyIncomeBySubcategoryID[subcategory.id] = amount
            monthlyIncomeDistributionBySubcategoryID[subcategory.id] = amount
        }
    }

    private func makeOperationSnapshot() -> BudgetOperationStateSnapshot {
        BudgetOperationStateSnapshot(
            income: income,
            bankBalance: bankBalance,
            categoryPoolAvailableByID: categoryPoolAvailableByID,
            categoryReserveAvailableByID: categoryReserveAvailableByID,
            monthlyCategoryIncomeByID: monthlyCategoryIncomeByID,
            allocatedBySubcategoryID: allocatedBySubcategoryID,
            spentBySubcategoryID: currentSpentBySubcategoryID(),
            monthlyIncomeBySubcategoryID: monthlyIncomeBySubcategoryID,
            monthlyIncomeDistributionBySubcategoryID: monthlyIncomeDistributionBySubcategoryID,
            monthlyOtherIncomingBySubcategoryID: monthlyOtherIncomingBySubcategoryID,
            monthlyOtherOutgoingBySubcategoryID: monthlyOtherOutgoingBySubcategoryID,
            categoryTargetBaselineByID: categoryTargetBaselineByID
        )
    }

    private func makeTransactionSnapshot() -> BudgetTransactionSnapshot {
        BudgetTransactionSnapshot(
            settings: settings,
            operationState: makeOperationSnapshot(),
            lastIncomeAmount: lastIncomeAmount,
            lastIncomeToBankByCategoryID: lastIncomeToBankByCategoryID,
            lastBankAutoDistributedBySubcategoryID: lastBankAutoDistributedBySubcategoryID,
            monthlyTrackingMonthKey: monthlyTrackingMonthKey,
            currentMonthExpenseBySubcategoryIDCache: currentMonthExpenseBySubcategoryIDCache,
            currentMonthExpenseCacheKey: currentMonthExpenseCacheKey
        )
    }

    private func restoreTransactionSnapshot(_ snapshot: BudgetTransactionSnapshot) {
        settings = snapshot.settings
        restoreOperationSnapshot(snapshot.operationState)
        lastIncomeAmount = snapshot.lastIncomeAmount
        lastIncomeToBankByCategoryID = snapshot.lastIncomeToBankByCategoryID
        lastBankAutoDistributedBySubcategoryID = snapshot.lastBankAutoDistributedBySubcategoryID
        monthlyTrackingMonthKey = snapshot.monthlyTrackingMonthKey
        currentMonthExpenseBySubcategoryIDCache = snapshot.currentMonthExpenseBySubcategoryIDCache
        currentMonthExpenseCacheKey = snapshot.currentMonthExpenseCacheKey
    }

    private func restoreOperationSnapshot(_ snapshot: BudgetOperationStateSnapshot) {
        income = snapshot.income
        bankBalance = snapshot.bankBalance
        categoryPoolAvailableByID = snapshot.categoryPoolAvailableByID
        categoryReserveAvailableByID = snapshot.categoryReserveAvailableByID
        monthlyCategoryIncomeByID = snapshot.monthlyCategoryIncomeByID
        allocatedBySubcategoryID = snapshot.allocatedBySubcategoryID
        monthlyIncomeBySubcategoryID = snapshot.monthlyIncomeBySubcategoryID
        monthlyIncomeDistributionBySubcategoryID = snapshot.monthlyIncomeDistributionBySubcategoryID
        monthlyOtherIncomingBySubcategoryID = snapshot.monthlyOtherIncomingBySubcategoryID
        monthlyOtherOutgoingBySubcategoryID = snapshot.monthlyOtherOutgoingBySubcategoryID
        categoryTargetBaselineByID = snapshot.categoryTargetBaselineByID

        for categoryIndex in settings.categories.indices {
            for subcategoryIndex in settings.categories[categoryIndex].subcategories.indices {
                let subcategoryID = settings.categories[categoryIndex].subcategories[subcategoryIndex].id
                settings.categories[categoryIndex].subcategories[subcategoryIndex].spentAmount =
                    snapshot.spentBySubcategoryID[subcategoryID, default: settings.categories[categoryIndex].subcategories[subcategoryIndex].spentAmount]
            }
        }
    }

    private func domesticMoneyTotal() -> Double {
        let automaticSubcategoryIDs = Set(
            settings.categories
                .flatMap(\.subcategories)
                .filter(\.participatesInAutomaticAllocation)
                .map(\.id)
        )
        let allocatedTotal = allocatedBySubcategoryID.reduce(0.0) { partialResult, entry in
            guard automaticSubcategoryIDs.contains(entry.key) else { return partialResult }
            return partialResult + entry.value
        }
        let sharedPoolTotal = categoryPoolAvailableByID.values.reduce(0, +)
        let sharedReserveTotal = categoryReserveAvailableByID.values.reduce(0, +)
        return bankBalance + allocatedTotal + sharedPoolTotal + sharedReserveTotal
    }

    private func makeOperationDelta(
        from before: BudgetOperationStateSnapshot,
        to after: BudgetOperationStateSnapshot
    ) -> BudgetOperationDelta? {
        let delta = BudgetOperationDelta(
            incomeDelta: after.income - before.income,
            bankBalanceDelta: after.bankBalance - before.bankBalance,
            categoryPoolAvailableByIDDelta: encodeUUIDMapDelta(
                before: before.categoryPoolAvailableByID,
                after: after.categoryPoolAvailableByID
            ),
            categoryReserveAvailableByIDDelta: encodeUUIDMapDelta(
                before: before.categoryReserveAvailableByID,
                after: after.categoryReserveAvailableByID
            ),
            monthlyCategoryIncomeByIDDelta: encodeUUIDMapDelta(
                before: before.monthlyCategoryIncomeByID,
                after: after.monthlyCategoryIncomeByID
            ),
            allocatedBySubcategoryIDDelta: encodeUUIDMapDelta(
                before: before.allocatedBySubcategoryID,
                after: after.allocatedBySubcategoryID
            ),
            spentBySubcategoryIDDelta: encodeUUIDMapDelta(
                before: before.spentBySubcategoryID,
                after: after.spentBySubcategoryID
            ),
            monthlyIncomeBySubcategoryIDDelta: encodeUUIDMapDelta(
                before: before.monthlyIncomeBySubcategoryID,
                after: after.monthlyIncomeBySubcategoryID
            ),
            monthlyIncomeDistributionBySubcategoryIDDelta: encodeUUIDMapDelta(
                before: before.monthlyIncomeDistributionBySubcategoryID,
                after: after.monthlyIncomeDistributionBySubcategoryID
            ),
            monthlyOtherIncomingBySubcategoryIDDelta: encodeUUIDMapDelta(
                before: before.monthlyOtherIncomingBySubcategoryID,
                after: after.monthlyOtherIncomingBySubcategoryID
            ),
            monthlyOtherOutgoingBySubcategoryIDDelta: encodeUUIDMapDelta(
                before: before.monthlyOtherOutgoingBySubcategoryID,
                after: after.monthlyOtherOutgoingBySubcategoryID
            ),
            categoryTargetBaselineByIDDelta: encodeUUIDMapDelta(
                before: before.categoryTargetBaselineByID,
                after: after.categoryTargetBaselineByID
            )
        )

        return delta.isEmpty ? nil : delta
    }

    private func applyReverseOperationDelta(_ delta: BudgetOperationDelta) -> Bool {
        let nextIncome = income - delta.incomeDelta
        let nextBankBalance = bankBalance - delta.bankBalanceDelta
        guard nextIncome >= -0.0001, nextBankBalance >= -0.0001 else { return false }

        income = max(0, nextIncome)
        bankBalance = max(0, nextBankBalance)

        guard applyReverseUUIDDelta(delta.categoryPoolAvailableByIDDelta, to: &categoryPoolAvailableByID),
              applyReverseUUIDDelta(delta.categoryReserveAvailableByIDDelta, to: &categoryReserveAvailableByID),
              applyReverseUUIDDelta(delta.monthlyCategoryIncomeByIDDelta, to: &monthlyCategoryIncomeByID),
              applyReverseUUIDDelta(delta.allocatedBySubcategoryIDDelta, to: &allocatedBySubcategoryID),
              applyReverseUUIDDelta(delta.monthlyIncomeBySubcategoryIDDelta, to: &monthlyIncomeBySubcategoryID),
              applyReverseUUIDDelta(delta.monthlyIncomeDistributionBySubcategoryIDDelta, to: &monthlyIncomeDistributionBySubcategoryID),
              applyReverseUUIDDelta(delta.monthlyOtherIncomingBySubcategoryIDDelta, to: &monthlyOtherIncomingBySubcategoryID),
              applyReverseUUIDDelta(delta.monthlyOtherOutgoingBySubcategoryIDDelta, to: &monthlyOtherOutgoingBySubcategoryID),
              applyReverseUUIDDelta(delta.categoryTargetBaselineByIDDelta, to: &categoryTargetBaselineByID),
              applyReverseSpentDelta(delta.spentBySubcategoryIDDelta) else {
            return false
        }

        return true
    }

    private func hasValidMoneyInvariants() -> Bool {
        let tolerance = 0.0001
        guard income.isFinite, income >= -tolerance,
              bankBalance.isFinite, bankBalance >= -tolerance else {
            return false
        }

        let subcategories = settings.categories.flatMap(\.subcategories)
        let validSubcategoryIDs = Set(subcategories.map(\.id))
        let validCategoryIDs = Set(settings.categories.map(\.id))

        guard moneyMapIsValid(
            categoryPoolAvailableByID,
            validIDs: validCategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            categoryReserveAvailableByID,
            validIDs: validCategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            monthlyCategoryIncomeByID,
            validIDs: validCategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            allocatedBySubcategoryID,
            validIDs: validSubcategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            monthlyIncomeBySubcategoryID,
            validIDs: validSubcategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            monthlyIncomeDistributionBySubcategoryID,
            validIDs: validSubcategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            monthlyOtherIncomingBySubcategoryID,
            validIDs: validSubcategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            monthlyOtherOutgoingBySubcategoryID,
            validIDs: validSubcategoryIDs,
            tolerance: tolerance
        ),
        moneyMapIsValid(
            categoryTargetBaselineByID,
            validIDs: validCategoryIDs,
            tolerance: tolerance
        ) else {
            return false
        }

        return subcategories.allSatisfy { subcategory in
            let spent = subcategory.spentAmount
            let allocated = allocatedBySubcategoryID[subcategory.id, default: 0]
            let hasValidTrackerBalance = subcategory.moneyBehavior != .expenseTracker
                || abs(allocated - spent) <= tolerance
            return spent.isFinite
                && spent >= -tolerance
                && allocated + tolerance >= spent
                && hasValidTrackerBalance
        }
    }

    private func moneyMapIsValid(
        _ values: [UUID: Double],
        validIDs: Set<UUID>,
        tolerance: Double
    ) -> Bool {
        values.allSatisfy { id, value in
            validIDs.contains(id) && value.isFinite && value >= -tolerance
        }
    }

    private func applyReverseUUIDDelta(_ deltaByStringID: [String: Double], to values: inout [UUID: Double]) -> Bool {
        for (idString, delta) in deltaByStringID {
            guard let id = UUID(uuidString: idString) else { return false }
            let nextValue = values[id, default: 0] - delta
            guard nextValue >= -0.0001 else { return false }
            values[id] = max(0, nextValue)
        }

        return true
    }

    private func applyReverseSpentDelta(_ deltaByStringID: [String: Double]) -> Bool {
        for (idString, delta) in deltaByStringID {
            guard let id = UUID(uuidString: idString),
                  let indexPath = subcategoryIndexPath(for: id) else {
                return false
            }

            let currentSpent = settings.categories[indexPath.categoryIndex].subcategories[indexPath.subcategoryIndex].spentAmount
            let nextSpent = currentSpent - delta
            guard nextSpent >= -0.0001 else { return false }
            settings.categories[indexPath.categoryIndex].subcategories[indexPath.subcategoryIndex].spentAmount = max(0, nextSpent)
        }

        return true
    }

    private func currentSpentBySubcategoryID() -> [UUID: Double] {
        settings.categories.reduce(into: [:]) { partialResult, category in
            for subcategory in category.subcategories {
                partialResult[subcategory.id] = subcategory.spentAmount
            }
        }
    }

    private func encodeUUIDMapDelta(before: [UUID: Double], after: [UUID: Double]) -> [String: Double] {
        let allIDs = Set(before.keys).union(after.keys)
        return allIDs.reduce(into: [:]) { partialResult, id in
            let delta = after[id, default: 0] - before[id, default: 0]
            guard abs(delta) > 0.0001 else { return }
            partialResult[id.uuidString] = delta
        }
    }

    private func subcategoryIndexPath(for subcategoryID: UUID) -> (categoryIndex: Int, subcategoryIndex: Int)? {
        for categoryIndex in settings.categories.indices {
            if let subcategoryIndex = settings.categories[categoryIndex].subcategories.firstIndex(where: { $0.id == subcategoryID }) {
                return (categoryIndex, subcategoryIndex)
            }
        }

        return nil
    }

    private func refreshLastIncomeAmountFromHistory() {
        lastIncomeAmount = historyEvents
            .sorted { $0.createdAt > $1.createdAt }
            .first(where: { $0.type == .income })?
            .amount ?? 0
    }

    private func persistCurrentState(immediately: Bool = false) {
        let state = BudgetPersistedState(
            income: income,
            lastIncomeAmount: lastIncomeAmount,
            settings: settings,
            categoryPoolAvailableByID: encodeUUIDMap(categoryPoolAvailableByID),
            categoryReserveAvailableByID: encodeUUIDMap(categoryReserveAvailableByID),
            monthlyCategoryIncomeByID: encodeUUIDMap(monthlyCategoryIncomeByID),
            allocatedBySubcategoryID: encodeUUIDMap(allocatedBySubcategoryID),
            categoryTargetBaselineByID: encodeUUIDMap(categoryTargetBaselineByID),
            lastIncomeToBankByCategoryID: encodeUUIDMap(lastIncomeToBankByCategoryID),
            lastBankAutoDistributedBySubcategoryID: encodeUUIDMap(lastBankAutoDistributedBySubcategoryID),
            monthlyIncomeBySubcategoryID: encodeUUIDMap(monthlyIncomeBySubcategoryID),
            monthlyIncomeDistributionBySubcategoryID: encodeUUIDMap(monthlyIncomeDistributionBySubcategoryID),
            monthlyOtherIncomingBySubcategoryID: encodeUUIDMap(monthlyOtherIncomingBySubcategoryID),
            monthlyOtherOutgoingBySubcategoryID: encodeUUIDMap(monthlyOtherOutgoingBySubcategoryID),
            monthlyTrackingMonthKey: monthlyTrackingMonthKey,
            bankBalance: bankBalance
        )

        if immediately {
            persistenceService.saveBudgetState(state)
        } else {
            persistenceService.scheduleSaveBudgetState(state)
        }
    }

    private func restoreFromPersistedState(_ persistedState: BudgetPersistedState) {
        income = max(0, persistedState.income)
        lastIncomeAmount = max(0, persistedState.lastIncomeAmount)
        settings = persistedState.settings
        normalizePriorityRules()

        categoryPoolAvailableByID = decodeUUIDMap(persistedState.categoryPoolAvailableByID)
        categoryReserveAvailableByID = decodeUUIDMap(persistedState.categoryReserveAvailableByID)
        monthlyCategoryIncomeByID = decodeUUIDMap(persistedState.monthlyCategoryIncomeByID)
        allocatedBySubcategoryID = decodeUUIDMap(persistedState.allocatedBySubcategoryID)
        categoryTargetBaselineByID = decodeUUIDMap(persistedState.categoryTargetBaselineByID)
        lastIncomeToBankByCategoryID = decodeUUIDMap(persistedState.lastIncomeToBankByCategoryID)
        lastBankAutoDistributedBySubcategoryID = [:]
        monthlyIncomeBySubcategoryID = decodeUUIDMap(persistedState.monthlyIncomeBySubcategoryID)
        monthlyIncomeDistributionBySubcategoryID = decodeUUIDMap(persistedState.monthlyIncomeDistributionBySubcategoryID)
        monthlyOtherIncomingBySubcategoryID = decodeUUIDMap(persistedState.monthlyOtherIncomingBySubcategoryID)
        monthlyOtherOutgoingBySubcategoryID = decodeUUIDMap(persistedState.monthlyOtherOutgoingBySubcategoryID)
        monthlyTrackingMonthKey = persistedState.monthlyTrackingMonthKey
        bankBalance = max(0, persistedState.bankBalance)

        syncCategoryPoolStorageWithSettings()
        syncCategoryReserveStorageWithSettings()
        syncAllocationStorageWithSettings()
        syncTargetBaselineStorageWithSettings()
        syncLastIncomeToBankStorageWithSettings()
        syncLastBankAutoDistributionStorageWithSettings()
        syncMonthlyIncomeStorageWithSettings()
        rolloverMonthlyTrackingIfNeeded()
    }

    private func encodeUUIDMap(_ map: [UUID: Double]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: map.map { ($0.key.uuidString, $0.value) })
    }

    private func decodeUUIDMap(_ map: [String: Double]) -> [UUID: Double] {
        map.reduce(into: [:]) { partialResult, pair in
            guard let id = UUID(uuidString: pair.key) else { return }
            partialResult[id] = pair.value
        }
    }

    private func appendHistoryEvent(_ event: BudgetHistoryEvent) {
        historyEvents.insert(event, at: 0)
        updateCurrentMonthExpenseCache(for: event, multiplier: 1)
        historyStorage.scheduleReplaceAll(historyEvents.sorted { $0.createdAt < $1.createdAt })
    }

    private func appendHistoryEvents(_ events: [BudgetHistoryEvent]) {
        guard !events.isEmpty else { return }
        for event in events {
            updateCurrentMonthExpenseCache(for: event, multiplier: 1)
        }
        historyEvents.append(contentsOf: events)
        historyEvents.sort { $0.createdAt > $1.createdAt }
        historyStorage.scheduleReplaceAll(historyEvents.sorted { $0.createdAt < $1.createdAt })
    }

    private func clearHistory() {
        historyEvents = []
        currentMonthExpenseBySubcategoryIDCache = [:]
        historyStorage.clear()
    }

    private func currentMonthExpenseBySubcategoryID(now: Date = Date()) -> [UUID: Double] {
        let currentMonthKey = Self.makeMonthKey(for: now, calendar: calendar)
        guard currentMonthExpenseCacheKey == currentMonthKey else {
            currentMonthExpenseCacheKey = currentMonthKey
            currentMonthExpenseBySubcategoryIDCache = [:]
            return currentMonthExpenseBySubcategoryIDCache
        }

        return currentMonthExpenseBySubcategoryIDCache
    }

    private static func currentMonthExpenseBySubcategoryID(
        from events: [BudgetHistoryEvent],
        monthKey: String,
        calendar: Calendar
    ) -> [UUID: Double] {
        events.reduce(into: [:]) { partialResult, event in
            guard event.type == .expense,
                  let subcategoryID = event.subcategoryID,
                  makeMonthKey(for: event.createdAt, calendar: calendar) == monthKey else { return }
            partialResult[subcategoryID, default: 0] += event.amount
        }
    }

    private func updateCurrentMonthExpenseCache(for event: BudgetHistoryEvent, multiplier: Double) {
        guard event.type == .expense,
              let subcategoryID = event.subcategoryID,
              Self.makeMonthKey(for: event.createdAt, calendar: calendar) == currentMonthExpenseCacheKey else { return }

        let nextAmount = currentMonthExpenseBySubcategoryIDCache[subcategoryID, default: 0]
            + (event.amount * multiplier)
        if nextAmount > 0.0001 {
            currentMonthExpenseBySubcategoryIDCache[subcategoryID] = roundToCents(nextAmount)
        } else {
            currentMonthExpenseBySubcategoryIDCache.removeValue(forKey: subcategoryID)
        }
    }

    private func recordMonthlyIncome(for subcategoryID: UUID, amount: Double) {
        let normalized = roundToCents(max(0, amount))
        guard normalized > 0.0001 else { return }
        rolloverMonthlyTrackingIfNeeded()
        monthlyIncomeBySubcategoryID[subcategoryID, default: 0] += normalized
    }

    private func recordMonthlyIncomeDistribution(for subcategoryID: UUID, amount: Double) {
        let normalized = roundToCents(max(0, amount))
        guard normalized > 0.0001 else { return }
        recordMonthlyIncome(for: subcategoryID, amount: normalized)
        monthlyIncomeDistributionBySubcategoryID[subcategoryID, default: 0] += normalized
    }

    private func recordMonthlyOtherIncoming(for subcategoryID: UUID, amount: Double) {
        let normalized = roundToCents(max(0, amount))
        guard normalized > 0.0001 else { return }
        recordMonthlyIncome(for: subcategoryID, amount: normalized)
        monthlyOtherIncomingBySubcategoryID[subcategoryID, default: 0] += normalized
    }

    private func recordMonthlyOtherOutgoing(for subcategoryID: UUID, amount: Double) {
        let normalized = roundToCents(max(0, amount))
        guard normalized > 0.0001 else { return }
        rolloverMonthlyTrackingIfNeeded()
        monthlyOtherOutgoingBySubcategoryID[subcategoryID, default: 0] += normalized
    }

    private func recordMonthlyIncomeDistributionChanges(from before: [UUID: Double], to after: [UUID: Double]) {
        recordMonthlyIncomingChanges(from: before, to: after, recorder: recordMonthlyIncomeDistribution)
    }

    private func recordMonthlyCategoryIncomeChanges(
        from before: [UUID: Double],
        to after: [UUID: Double]
    ) {
        rolloverMonthlyTrackingIfNeeded()

        for category in settings.categories where category.budgetBehavior == .sharedPool {
            let delta = roundToCents(after[category.id, default: 0] - before[category.id, default: 0])
            guard delta > 0.0001 else { continue }
            monthlyCategoryIncomeByID[category.id, default: 0] += delta
        }
    }

    private func recordMonthlyOtherIncomingChanges(from before: [UUID: Double], to after: [UUID: Double]) {
        recordMonthlyIncomingChanges(from: before, to: after, recorder: recordMonthlyOtherIncoming)
    }

    private func recordMonthlyIncomingChanges(
        from before: [UUID: Double],
        to after: [UUID: Double],
        recorder: (UUID, Double) -> Void
    ) {
        let allIDs = Set(before.keys).union(after.keys)

        for id in allIDs {
            let delta = after[id, default: 0] - before[id, default: 0]
            if delta > 0.0001 {
                recorder(id, delta)
            }
        }
    }

    private func rolloverMonthlyTrackingIfNeeded(now: Date = Date()) {
        let currentMonthKey = Self.makeMonthKey(for: now, calendar: calendar)
        guard monthlyTrackingMonthKey != currentMonthKey else { return }
        monthlyTrackingMonthKey = currentMonthKey
        clearMonthlyTracking()
        currentMonthExpenseCacheKey = currentMonthKey
        currentMonthExpenseBySubcategoryIDCache = [:]
    }

    private func clearMonthlyTracking() {
        monthlyCategoryIncomeByID = [:]
        monthlyIncomeBySubcategoryID = [:]
        monthlyIncomeDistributionBySubcategoryID = [:]
        monthlyOtherIncomingBySubcategoryID = [:]
        monthlyOtherOutgoingBySubcategoryID = [:]
    }

    private static func makeMonthKey(for date: Date = Date(), calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", components.year ?? 0, components.month ?? 0)
    }

    private func normalizePriorityRules() {
        for categoryIndex in settings.categories.indices {
            let category = settings.categories[categoryIndex]

            for subcategoryIndex in settings.categories[categoryIndex].subcategories.indices {
                settings.categories[categoryIndex].subcategories[subcategoryIndex].normalizeBudgetParameters()
                let subcategory = settings.categories[categoryIndex].subcategories[subcategoryIndex]
                settings.categories[categoryIndex].subcategories[subcategoryIndex].priority =
                    canonicalPriority(for: subcategory, in: category).rawValue
            }
        }
    }

    private func canonicalPriority(
        for subcategory: Subcategory,
        in category: ExpenseCategory
    ) -> SubcategoryPriorityLevel {
        guard subcategory.isSystem else { return .low }

        switch category.type {
        case .essentials:
            let housingPercentage = category.subcategories.first(where: { $0.systemKey == .housing })?.percentage ?? 0
            let shouldPrioritizeFood = housingPercentage <= 10.0001
            if shouldPrioritizeFood {
                return subcategory.systemKey == .food ? .high : .medium
            }
            return subcategory.systemKey == .housing ? .high : .medium
        case .wants:
            return subcategory.systemKey == .shopping ? .high : .medium
        case .savings:
            let hasDebt = category.subcategories.contains(where: { $0.systemKey == .debt })
            if hasDebt {
                return subcategory.systemKey == .debt ? .high : .medium
            }
            return subcategory.systemKey == .emergencyFund ? .high : .medium
        }
    }
}
