import XCTest
@testable import Smart_money

@MainActor
final class ReleaseReadinessTests: XCTestCase {
    func testPrivacyPolicyLinkIsHTTPSLocalizedAndHasNoPersonalParameters() throws {
        for language in AppLanguage.allCases {
            let url = AppPrivacyPolicy.url(language: language)
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.scheme, "https")
            XCTAssertEqual(components.host, "anfibik.github.io")
            XCTAssertEqual(components.path, "/smart-money-privacy/")
            XCTAssertEqual(components.fragment, language.rawValue)
            XCTAssertNil(components.query)
            XCTAssertNil(components.user)
            XCTAssertNil(components.password)
        }
        XCTAssertEqual(AppPrivacyPolicy.url(), AppPrivacyPolicy.url(language: .current))
    }

    func testPrivacyPolicyMenuTitleIsTranslatedInShippingBundle() {
        XCTAssertEqual(AppLocalization.text("Privacy policy", language: .russian), "Политика конфиденциальности")
        XCTAssertEqual(AppLocalization.text("Privacy policy", language: .ukrainian), "Політика конфіденційності")
        XCTAssertEqual(AppLocalization.text("Privacy policy", language: .english), "Privacy policy")
    }

    func testShippingBundleIncludesPrivacyManifestForLocalUserDefaults() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let data = try Data(contentsOf: url)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual(plist["NSPrivacyTrackingDomains"] as? [String], [])
        XCTAssertEqual((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
        let apis = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        XCTAssertEqual(apis.count, 1)
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPIType"] as? String, "NSPrivacyAccessedAPICategoryUserDefaults")
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String], ["CA92.1"])
    }

    func testShippingSceneManifestIsDictionaryAndLanguagesArePresent() throws {
        let manifest = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") as? [String: Any])
        XCTAssertEqual(manifest["UIApplicationSupportsMultipleScenes"] as? Bool, false)
        XCTAssertTrue(Set(["ru", "uk", "en"]).isSubset(of: Set(Bundle.main.localizations)))
    }

    private let september = BudgetPeriod(year: 2026, month: 9)
    private let october = BudgetPeriod(year: 2026, month: 10)

    private func date(_ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    private func input(base: BaseCurrencyType = .uah, income: Double = 100_000,
                       capital: Double = 200_000, foreignAmount: Double = 0) -> StartOnboardingInput {
        StartOnboardingInput(baseCurrency: base, monthlyIncome: income, capital: capital,
            housingType: .rented, housingCost: 20_000, hasCar: false, childrenCount: 0,
            petsCount: 0, strategy: .balance,
            foreignCurrency: ForeignCurrencyType.available(excluding: base.rawValue)[0],
            foreignCurrencyAmount: foreignAmount, foreignExchangeRate: foreignAmount > 0 ? 1.25 : nil)
    }

    private func model(store: GateStore = GateStore()) throws -> AppBudgetViewModel {
        let model = AppBudgetViewModel(store: store)
        try model.completeOnboarding(StartOnboardingBuilder().buildPreview(input: input()), for: september)
        return model
    }

    func testEveryBaseCurrencyCanCompleteOnboardingWithSeparateSavings() throws {
        for base in BaseCurrencyType.allCases {
            XCTAssertFalse(ForeignCurrencyType.available(excluding: base.rawValue).contains { $0.rawValue == base.rawValue })
            let preview = StartOnboardingBuilder().buildPreview(input: input(base: base, foreignAmount: 123))
            XCTAssertNil(preview.validationMessage)
            let state = try OnboardingBudgetStateFactory().makeState(from: preview, for: september)
            XCTAssertEqual(state.domesticRemainingAmount, 200_000)
            XCTAssertEqual(state.finance.foreignCurrencyAccounts.first?.balanceAmount, 123)
        }
    }

    func testMalformedRegionalInputCannotChangeMoneyOrHistory() throws {
        let model = try model()
        let before = try XCTUnwrap(model.state)
        let expenseID = try XCTUnwrap(before.essentials.cards.first?.id)
        let savingsID = try XCTUnwrap(before.finance.accounts.first { $0.kind == .savings }?.id)
        for identifier in ["en_US", "uk_UA", "ru_RU", "de_DE"] {
            let locale = Locale(identifier: identifier)
            for raw in ["-500", "1,234.567", "1.234,567", "123abc", "1e3", "100\n200"] {
                let edited = CurrencyInputFormatter.sanitized(raw, locale: locale)
                let amount = CurrencyInputFormatter.value(from: edited, allowsNegative: false, locale: locale)
                XCTAssertTrue(amount.isNaN)
                XCTAssertThrowsError(try model.addIncome(amount, for: september))
                XCTAssertThrowsError(try model.registerExpense(category: .essentials, cardID: expenseID, amount: amount, for: september))
                XCTAssertThrowsError(try model.performFinanceOperation(.depositSavings(accountID: savingsID, amount: amount), for: september))
                XCTAssertEqual(model.state, before)
            }
        }
    }

    func testInformationalCurrencyNeverChangesDomesticBalanceEvenIfCodesMatch() throws {
        var state = try XCTUnwrap(model().state)
        state.currencyCode = "USD"
        let index = try XCTUnwrap(state.finance.accounts.firstIndex { $0.kind == .currencySavings })
        state.finance.accounts[index].currencyCode = "USD"
        let before = state.domesticRemainingAmount
        state.finance.accounts[index].balanceAmount = 500
        XCTAssertEqual(state.domesticRemainingAmount, before)
        state.finance.accounts[index].currencyCode = "EUR"
        XCTAssertEqual(state.domesticRemainingAmount, before)
    }

    func testSelectingBaseCurrencyIsRejectedWithoutChangingState() throws {
        let model = try model()
        var state = try XCTUnwrap(model.state)
        state.currencyCode = "USD"
        let store = GateStore()
        store.saved = state
        let loaded = AppBudgetViewModel(store: store)
        let id = try XCTUnwrap(state.finance.foreignCurrencyAccounts.first?.id)
        XCTAssertThrowsError(try loaded.selectAccountCurrency(accountID: id, currency: .usd, exchangeRate: 1))
        XCTAssertEqual(loaded.state, state)
    }

    func testCustomSpendingCardIsDeletedImmediatelyWithoutChangingPastReports() throws {
        let model = try model()
        let id = try model.addCustomSubcategory(categoryType: .wants, name: "Проверка", iconName: "star")
        try model.registerExpense(category: .wants, cardID: id, amount: 1_000,
            for: september, createdAt: date(9, 30))
        let balance = model.state?.domesticRemainingAmount
        try model.removeExpenseCard(category: .wants, id: id, now: date(9, 30))
        XCTAssertEqual(model.state?.periodSpentAmount, 1_000)
        XCTAssertEqual(model.state?.domesticRemainingAmount, balance)
        XCTAssertFalse(model.expenseCards(in: .wants, visible: false).contains { $0.id == id })
        XCTAssertTrue(model.state?.wants.cards.first { $0.id == id }?.isArchived == true)
        XCTAssertTrue(model.canUndoHistoryEntry(id: model.historyEntries[0].id, now: date(9, 30)))
        try model.rolloverIfNeeded(to: BudgetPeriod(date: date(10, 1)))
        XCTAssertTrue(model.state?.wants.cards.first { $0.id == id }?.isArchived == true)
        XCTAssertFalse(model.expenseCards(in: .wants, visible: false).contains { $0.id == id })
        XCTAssertFalse(model.settings.categories.flatMap(\.subcategories).contains { $0.id == id })
        XCTAssertEqual(model.state?.monthlySnapshots.last?.expenseAmount, 1_000)
        XCTAssertEqual(BudgetStatisticsService().buildSummary(from: model.historyEvents).totalExpense, 1_000)
        XCTAssertEqual(model.state?.domesticRemainingAmount, balance)
        XCTAssertThrowsError(try model.setExpenseCardVisibility(true, cardID: id, in: .wants))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppBudgetStateStore(directoryURL: directory)
        XCTAssertTrue(store.save(try XCTUnwrap(model.state)))
        let reload = AppBudgetViewModel(store: store)
        XCTAssertEqual(reload.state, model.state)
    }

    func testPriorMonthCannotBeUndoneEvenBeforeAutomaticRollover() throws {
        let model = try model()
        let food = try XCTUnwrap(model.state?.essentials.cards.first { $0.kind == .food })
        try model.registerExpense(category: .essentials, cardID: food.id, amount: 100,
            for: september, createdAt: date(9, 30))
        let id = model.historyEntries[0].id
        let before = model.state
        XCTAssertFalse(model.canUndoHistoryEntry(id: id, now: date(10, 1)))
        XCTAssertThrowsError(try model.undoHistoryEntry(id: id, now: date(10, 1))) {
            XCTAssertEqual($0 as? AppBudgetHistoryError, .closedMonth)
        }
        XCTAssertEqual(model.state, before)
    }

    func testFirstNewMonthExpenseHistoryUsesOperationAmountAndUndoKeepsArchive() throws {
        let model = try model()
        let food = try XCTUnwrap(model.state?.essentials.cards.first { $0.kind == .food })
        try model.registerExpense(category: .essentials, cardID: food.id, amount: 1_000,
            for: september, createdAt: date(9, 30))
        try model.registerExpense(category: .essentials, cardID: food.id, amount: 100,
            for: october, createdAt: date(10, 1))
        let rows = CardHistoryService().rows(from: model.historyEntries, cardID: food.id, now: date(10, 1))
        XCTAssertEqual(rows.map(\.amount), [-100])
        try model.undoHistoryEntry(id: model.historyEntries[0].id, now: date(10, 1))
        XCTAssertEqual(model.state?.period, october)
        XCTAssertEqual(model.state?.monthlySnapshots.last?.expenseAmount, 1_000)
        XCTAssertEqual(model.state?.periodSpentAmount, 0)
    }

    func testBackwardDateRejectsOperationsAndDoesNotModifyArchive() throws {
        let model = try model()
        try model.rolloverIfNeeded(to: october)
        let before = model.state
        let food = try XCTUnwrap(before?.essentials.cards.first { $0.kind == .food })
        XCTAssertThrowsError(try model.rolloverIfNeeded(to: september))
        XCTAssertThrowsError(try model.addIncome(100, for: september))
        XCTAssertThrowsError(try model.registerExpense(category: .essentials, cardID: food.id,
            amount: 100, for: september))
        let savings = try XCTUnwrap(before?.finance.accounts.first { $0.kind == .savings })
        XCTAssertThrowsError(try model.performFinanceOperation(.depositSavings(accountID: savings.id, amount: 100), for: september))
        XCTAssertEqual(model.state, before)
    }

    func testInputLimitAndInvalidOnboardingNeverTrap() throws {
        for invalid in [1_000_000_001.0, 1e100, Double.infinity, Double.nan] {
            let preview = StartOnboardingBuilder().buildPreview(input: input(income: invalid))
            XCTAssertNotNil(preview.validationMessage)
            XCTAssertThrowsError(try OnboardingBudgetStateFactory().makeState(from: preview, for: september))
        }
        let maximum = StartOnboardingBuilder().buildPreview(input: input(income: 1_000_000_000, capital: 1_000_000_000))
        XCTAssertNil(maximum.validationMessage)
        let state = try OnboardingBudgetStateFactory().makeState(from: maximum, for: september)
        XCTAssertEqual(state.domesticRemainingAmount, 1_000_000_000)
        XCTAssertGreaterThan(try XCTUnwrap(state.finance.emergencyFund?.targetAmount), BudgetInputLimit.maximumAmount)
        let model = AppBudgetViewModel(store: GateStore())
        try model.completeOnboarding(maximum, for: september)
        let fund = try XCTUnwrap(model.state?.finance.emergencyFund)
        let target = try XCTUnwrap(fund.targetAmount)
        try model.updateEmergencyFund(accountID: fund.id, iconName: "shield", targetAmount: target)
        XCTAssertEqual(model.state?.finance.emergencyFund?.targetAmount, target)
        XCTAssertEqual(model.state?.finance.emergencyFund?.iconName, "shield")
        XCTAssertThrowsError(try model.updateEmergencyFund(accountID: fund.id, iconName: "shield", targetAmount: target + 1))
        XCTAssertTrue(BudgetInputLimit.isValid(-1_000_000_000, allowsNegative: true))
        XCTAssertFalse(BudgetInputLimit.isValid(-1_000_000_001, allowsNegative: true))
    }

    func testLimitRejectsOversizedOperationsButNotCumulativeBalances() throws {
        let model = try model()
        let initial = model.state
        let savings = try XCTUnwrap(model.state?.finance.accounts.first { $0.kind == .savings })
        XCTAssertThrowsError(try model.addIncome(1_000_000_001, for: september))
        XCTAssertThrowsError(try model.addGoal(name: "Слишком много", targetAmount: 1_000_000_001))
        XCTAssertThrowsError(try model.performFinanceOperation(.depositSavings(accountID: savings.id, amount: 1_000_000_001), for: september))
        XCTAssertEqual(model.state, initial)
        for _ in 0..<2 {
            try model.performFinanceOperation(.depositSavings(accountID: savings.id, amount: 1_000_000_000), for: september)
        }
        XCTAssertGreaterThan(model.state?.domesticRemainingAmount ?? 0, 2_000_000_000)
    }

    func testAsyncSaveIsNotPublishedBeforeConfirmationAndRejectsDuplicate() async throws {
        let store = GateStore()
        let model = try model(store: store)
        let before = model.state
        store.suspendsAsyncWrites = true
        let task = Task {
            try await model.performSavedAction(now: date(9, 15)) { try model.addIncome(100, for: september) }
        }
        await waitForSave(store)
        XCTAssertTrue(model.isSaving)
        XCTAssertEqual(model.state, before)
        XCTAssertFalse(model.resetToInitialSystemState())
        XCTAssertEqual(model.state, before)
        do {
            try await model.performSavedAction(now: date(9, 15)) { try model.addIncome(200, for: september) }
            XCTFail("Duplicate action was accepted")
        } catch { XCTAssertEqual(error as? AppBudgetViewModelError, .operationInProgress) }
        store.finish(success: true)
        try await task.value
        XCTAssertFalse(model.isSaving)
        XCTAssertEqual(model.state?.periodIncomeAmount, 100_100)
        XCTAssertEqual(model.state, store.saved)
        XCTAssertEqual(model.state?.history.count, 1)
    }

    func testAsyncFailureKeepsStateAndAllowsRetry() async throws {
        let store = GateStore()
        let model = try model(store: store)
        let before = model.state
        store.suspendsAsyncWrites = true
        let task = Task { try await model.performSavedAction(now: date(9, 15)) { try model.addIncome(100, for: september) } }
        await waitForSave(store)
        store.finish(success: false)
        do { try await task.value; XCTFail("Expected save failure") }
        catch { XCTAssertEqual(error as? AppBudgetViewModelError, .saveFailed) }
        XCTAssertEqual(model.state, before)
        XCTAssertFalse(model.isSaving)
        store.suspendsAsyncWrites = false
        try await model.performSavedAction(now: date(9, 15)) { try model.addIncome(100, for: september) }
        XCTAssertEqual(model.state?.periodIncomeAmount, 100_100)
    }

    func testCancelledUITaskStillPublishesConfirmedWrite() async throws {
        let store = GateStore()
        let model = try model(store: store)
        store.suspendsAsyncWrites = true
        let task = Task { try await model.performSavedAction(now: date(9, 15)) { try model.addIncome(100, for: september) } }
        await waitForSave(store)
        task.cancel()
        store.finish(success: true)
        try await task.value
        XCTAssertEqual(model.state, store.saved)
        XCTAssertEqual(model.state?.periodIncomeAmount, 100_100)
    }

    func testFailedAsyncOnboardingRemainsRetryable() async throws {
        let store = GateStore()
        let model = AppBudgetViewModel(store: store)
        store.suspendsAsyncWrites = true
        let task = Task {
            try await model.performSavedAction {
                try model.completeOnboarding(StartOnboardingBuilder().buildPreview(input: input()), for: september)
            }
        }
        await waitForSave(store)
        XCTAssertTrue(model.needsOnboarding)
        store.finish(success: false)
        do { try await task.value; XCTFail("Expected failure") } catch {}
        XCTAssertTrue(model.needsOnboarding)
        XCTAssertNil(model.state)
    }

    func testRealAsyncStoreWritesOffMainThreadAndReloadsIdenticalState() async throws {
        let state = try XCTUnwrap(model().state)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = ThreadRecordingFileManager()
        let store = AppBudgetStateStore(fileManager: manager, directoryURL: directory)
        let success = await store.saveAsync(state)
        XCTAssertTrue(success)
        XCTAssertFalse(manager.createdOnMainThread)
        XCTAssertEqual(store.load(), state)
    }

    func testCustomCardIsPublishedOnlyAfterSuccessfulAsyncSave() async throws {
        let store = GateStore()
        let model = try model(store: store)
        let before = model.state
        store.suspendsAsyncWrites = true
        let task = Task {
            try await model.performSavedAction(now: date(9, 15)) {
                _ = try model.addCustomSubcategory(categoryType: .wants, name: "Проверка", iconName: "star")
            }
        }
        await waitForSave(store)
        XCTAssertEqual(model.state, before)
        XCTAssertThrowsError(try model.addCustomSubcategory(categoryType: .wants, name: "Дубликат", iconName: "star")) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .operationInProgress)
        }
        store.finish(success: true)
        try await task.value
        XCTAssertEqual(model.state?.wants.cards.count, (before?.wants.cards.count ?? 0) + 1)
        XCTAssertEqual(model.state?.wants.cards.last?.name, "Проверка")
        XCTAssertEqual(model.state?.domesticRemainingAmount, before?.domesticRemainingAmount)
        XCTAssertEqual(model.state, store.saved)
    }

    private func waitForSave(_ store: GateStore) async {
        for _ in 0..<1_000 {
            if store.continuation != nil { return }
            await Task.yield()
        }
        XCTFail("The asynchronous save did not start")
    }

    func testMonthMonitorRetriesAfterAnInFlightIncomeSave() async throws {
        let store = GateStore()
        let model = try model(store: store)
        store.suspendsAsyncWrites = true
        let income = Task {
            try await model.performSavedAction(now: date(9, 30)) {
                try model.addIncome(100, for: september)
            }
        }
        await waitForSave(store)
        var ticks = 0
        await model.monitorReportingMonth(now: { self.date(10, 1) }, sleep: { _ in
            ticks += 1
            if ticks == 1 {
                XCTAssertEqual(model.state?.period, self.september)
                XCTAssertNil(model.operationError)
                store.finish(success: true)
                try await income.value
                store.suspendsAsyncWrites = false
            } else { throw CancellationError() }
        })
        XCTAssertEqual(model.state?.period, october)
        XCTAssertEqual(model.state?.periodIncomeAmount, 0)
        XCTAssertEqual(model.state?.monthlySnapshots.first?.incomeAmount, 100_100)
        XCTAssertEqual(model.state, store.saved)
    }
}

private final class GateStore: AppBudgetStateStoring {
    var saved: AppBudgetState?
    var suspendsAsyncWrites = false
    var continuation: CheckedContinuation<Bool, Never>?
    var pending: AppBudgetState?
    func loadWithRecovery() -> AppBudgetStateLoadResult {
        AppBudgetStateLoadResult(state: saved, status: saved == nil ? .missing : .loaded)
    }
    func save(_ state: AppBudgetState) -> Bool {
        guard state.hasValidInvariants, state.hasValidAllocationPlan, state.finance.unallocatedAmount == 0 else { return false }
        saved = state
        return true
    }
    func saveAsync(_ state: AppBudgetState) async -> Bool {
        guard suspendsAsyncWrites else { return save(state) }
        pending = state
        return await withCheckedContinuation { continuation = $0 }
    }
    @MainActor func finish(success: Bool) {
        if success { saved = pending }
        continuation?.resume(returning: success)
        continuation = nil
        pending = nil
    }
}

private final class ThreadRecordingFileManager: FileManager {
    private(set) var createdOnMainThread = true
    override func createDirectory(at url: URL, withIntermediateDirectories: Bool,
                                  attributes: [FileAttributeKey: Any]? = nil) throws {
        createdOnMainThread = Thread.isMainThread
        try super.createDirectory(at: url, withIntermediateDirectories: withIntermediateDirectories, attributes: attributes)
    }
}
