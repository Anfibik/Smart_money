import XCTest
import SwiftUI
@testable import Smart_money

@MainActor
final class EmergencyFundTests: XCTestCase {
    private let engine = FinanceEngine()
    private let period = BudgetPeriod(year: 2026, month: 9)

    func testManualDepositCanExceedTargetWithoutTakingCategoryMoney() throws {
        var state = makeState(balance: 90, target: 100)
        let original = state
        let id = try XCTUnwrap(state.finance.emergencyFund?.id)
        try engine.perform(.depositEmergencyFund(accountID: id, amount: 200.25), in: &state)
        XCTAssertEqual(state.finance.emergencyFund?.balanceAmount, 290.25)
        XCTAssertEqual(state.finance.emergencyFund?.targetAmount, 100)
        XCTAssertEqual(state.essentials, original.essentials)
        XCTAssertEqual(state.wants, original.wants)
        XCTAssertEqual(state.periodIncomeAmount, original.periodIncomeAmount + 200.25)
        XCTAssertEqual(state.domesticRemainingAmount, original.domesticRemainingAmount + 200.25)
    }

    func testWithdrawalMovesEntireAmountOnlyToEssentialsIncludingLastCent() throws {
        var state = makeState(balance: 100.01, target: 200)
        let original = state
        let id = try XCTUnwrap(state.finance.emergencyFund?.id)
        try engine.perform(.withdrawEmergencyFund(accountID: id, amount: 100.01), in: &state)
        XCTAssertEqual(state.finance.emergencyFund?.balanceAmount, 0)
        XCTAssertEqual(state.essentials.availableAmount, original.essentials.availableAmount + 100.01, accuracy: 0.0001)
        XCTAssertEqual(state.essentials.periodIncomeAmount, original.essentials.periodIncomeAmount)
        XCTAssertEqual(state.wants, original.wants)
        XCTAssertEqual(state.periodSpentAmount, original.periodSpentAmount)
        XCTAssertEqual(state.domesticRemainingAmount, original.domesticRemainingAmount, accuracy: 0.0001)
        XCTAssertEqual(state.finance.unallocatedAmount, 0)
    }

    func testInvalidAmountsAndOverdraftAreAtomic() throws {
        let initial = makeState(balance: 100, target: 200)
        let id = try XCTUnwrap(initial.finance.emergencyFund?.id)
        for amount in [0, -1, Double.nan, Double.infinity, Double.greatestFiniteMagnitude] {
            var state = initial
            XCTAssertThrowsError(try engine.perform(.depositEmergencyFund(accountID: id, amount: amount), in: &state))
            XCTAssertEqual(state, initial)
            XCTAssertThrowsError(try engine.perform(.withdrawEmergencyFund(accountID: id, amount: amount), in: &state))
            XCTAssertEqual(state, initial)
        }
        var state = initial
        XCTAssertThrowsError(try engine.perform(.withdrawEmergencyFund(accountID: id, amount: 100.01), in: &state)) {
            XCTAssertEqual($0 as? FinanceEngineError, .insufficientFunds)
        }
        XCTAssertEqual(state, initial)
    }

    func testEmergencyOperationsCannotTargetOtherAccounts() throws {
        var state = makeState(balance: 100, target: 200)
        let goal = FinanceAccountState(kind: .goal, name: "Цель", iconName: "star", balanceAmount: 100)
        state.finance.accounts.append(goal)
        let original = state
        XCTAssertThrowsError(try engine.perform(.depositEmergencyFund(accountID: goal.id, amount: 10), in: &state))
        XCTAssertThrowsError(try engine.perform(.withdrawEmergencyFund(accountID: goal.id, amount: 10), in: &state))
        XCTAssertEqual(state, original)
    }

    func testAutomaticFundingStopsAboveTargetAndResumesAfterWithdrawal() throws {
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: makeState(balance: 120, target: 100)))
        let id = try XCTUnwrap(vm.state?.finance.emergencyFund?.id)
        try vm.addIncome(100, for: period)
        XCTAssertEqual(vm.state?.finance.emergencyFund?.balanceAmount, 120)
        try vm.performFinanceOperation(.withdrawEmergencyFund(accountID: id, amount: 50), for: period)
        XCTAssertEqual(vm.state?.finance.emergencyFund?.balanceAmount, 70)
        try vm.addIncome(200, for: period)
        XCTAssertEqual(vm.state?.finance.emergencyFund?.balanceAmount, 100)
        try vm.addIncome(100, for: period)
        XCTAssertEqual(vm.state?.finance.emergencyFund?.balanceAmount, 100)
    }

    func testChangingTargetAndIconDoesNotMoveMoneyAndControlsNextIncome() throws {
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: makeState(balance: 100, target: 100)))
        let id = try XCTUnwrap(vm.state?.finance.emergencyFund?.id)
        let before = try XCTUnwrap(vm.state)
        try vm.updateEmergencyFund(accountID: id, iconName: "heart.fill", targetAmount: 130)
        XCTAssertEqual(vm.state?.finance.emergencyFund?.iconName, "heart.fill")
        XCTAssertEqual(vm.state?.finance.emergencyFund?.targetAmount, 130)
        XCTAssertEqual(vm.state?.domesticRemainingAmount, before.domesticRemainingAmount)
        XCTAssertEqual(vm.state?.history, before.history)
        try vm.addIncome(200, for: period)
        XCTAssertEqual(vm.state?.finance.emergencyFund?.balanceAmount, 130)
        try vm.updateEmergencyFund(accountID: id, iconName: "heart.fill", targetAmount: 0)
        try vm.addIncome(200, for: period)
        XCTAssertEqual(vm.state?.finance.emergencyFund?.balanceAmount, 130)
    }

    func testDepositsAndWithdrawalsPersistAndUndoAsSingleOperations() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppBudgetStateStore(directoryURL: directory)
        let initial = makeState(balance: 100, target: 100)
        XCTAssertTrue(store.save(initial))
        let vm = AppBudgetViewModel(store: store)
        let id = try XCTUnwrap(initial.finance.emergencyFund?.id)
        try vm.performFinanceOperation(.depositEmergencyFund(accountID: id, amount: 200), for: period)
        let afterDeposit = try XCTUnwrap(vm.state)
        try vm.performFinanceOperation(.withdrawEmergencyFund(accountID: id, amount: 70), for: period)
        XCTAssertEqual(vm.historyEntries.count, 2)
        XCTAssertEqual(vm.historyEntries.first?.operation.kind, .emergencyFundWithdrawal)
        XCTAssertEqual(vm.historyEvents.first?.type, .categoryReallocation)
        XCTAssertFalse(try XCTUnwrap(vm.historyEvents.first).affectsStatistics)
        XCTAssertEqual(AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory)).state, vm.state)
        try vm.undoHistoryEntry(id: XCTUnwrap(vm.historyEntries.first?.id))
        XCTAssertEqual(vm.state, afterDeposit)
        XCTAssertEqual(vm.historyEvents.first?.type, .income)
        try vm.undoHistoryEntry(id: XCTUnwrap(vm.historyEntries.first?.id))
        XCTAssertEqual(vm.state, initial)
    }

    func testSaveFailureDoesNotPublishOperationsOrSettings() throws {
        let store = RejectingStore(state: makeState(balance: 100, target: 100))
        let vm = AppBudgetViewModel(store: store)
        let before = try XCTUnwrap(vm.state)
        let id = try XCTUnwrap(before.finance.emergencyFund?.id)
        XCTAssertThrowsError(try vm.performFinanceOperation(.depositEmergencyFund(accountID: id, amount: 10), for: period))
        XCTAssertThrowsError(try vm.performFinanceOperation(.withdrawEmergencyFund(accountID: id, amount: 10), for: period))
        XCTAssertThrowsError(try vm.updateEmergencyFund(accountID: id, iconName: "star", targetAmount: 200))
        XCTAssertEqual(vm.state, before)
    }

    func testSettingsRejectInvalidTargetsAndOldSettingsCannotModifyFinance() throws {
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: makeState(balance: 100, target: 100)))
        let before = try XCTUnwrap(vm.state)
        let id = try XCTUnwrap(before.finance.emergencyFund?.id)
        for target in [-1, Double.nan, Double.infinity] {
            XCTAssertThrowsError(try vm.updateEmergencyFund(accountID: id, iconName: "star", targetAmount: target))
        }
        XCTAssertThrowsError(try vm.updateEmergencyFund(accountID: id, iconName: " ", targetAmount: 20))
        vm.updateSubcategory(categoryType: .savings, subcategoryID: id, name: "Changed",
            iconName: "star", percentage: 100, minLimit: 1, maxLimit: 1, priority: .low)
        vm.deleteSubcategory(categoryType: .savings, subcategoryID: id)
        XCTAssertEqual(vm.state, before)
    }

    func testMonthlyHistoryUsesOnlyThisAccountsDeltaIncludingAutomaticIncome() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 15)))
        let monthStart = try XCTUnwrap(calendar.dateInterval(of: .month, for: now)?.start)
        let nextMonth = try XCTUnwrap(calendar.date(byAdding: .month, value: 1, to: monthStart))
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: makeState(balance: 0, target: 1_000)))
        let id = try XCTUnwrap(vm.state?.finance.emergencyFund?.id)
        try vm.performFinanceOperation(.depositEmergencyFund(accountID: id, amount: 10), for: period,
                                      createdAt: monthStart.addingTimeInterval(-1))
        try vm.addIncome(100, for: period, createdAt: monthStart)
        try vm.performFinanceOperation(.depositEmergencyFund(accountID: id, amount: 15), for: period,
                                      createdAt: now)
        try vm.performFinanceOperation(.withdrawEmergencyFund(accountID: id, amount: 5), for: period,
                                      createdAt: now.addingTimeInterval(1))
        try vm.performFinanceOperation(.depositEmergencyFund(accountID: id, amount: 100), for: period,
                                      createdAt: nextMonth)
        let service = CardHistoryService()
        let rows = service.rows(from: vm.historyEntries, cardID: id, now: now, calendar: calendar)
        XCTAssertEqual(rows.map(\.amount), [-5, 15, 25])
        XCTAssertEqual(rows.map(\.title), ["Извлечение в Основные", "Ручное пополнение", "Автоматическое пополнение"])
        XCTAssertTrue(service.rows(from: vm.historyEntries, cardID: UUID(), now: now, calendar: calendar).isEmpty)
    }

    private func makeState(balance: Double, target: Double) -> AppBudgetState {
        var state = makeTestBudgetState()
        state.period = period
        state.essentials.availableAmount = 500
        state.wants.availableAmount = 200
        state.finance.accounts = [
            FinanceAccountState(kind: .emergencyFund, name: "Подушка", iconName: "shield.fill",
                balanceAmount: balance, targetAmount: target,
                fundingRule: FinanceFundingRule(minimumBalance: target))
        ]
        return state
    }

    func testEmergencyFundScreenRendersAtCompactSize() throws {
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: makeState(balance: 12_000, target: 100_000)))
        let id = try XCTUnwrap(vm.state?.finance.emergencyFund?.id)
        try vm.performFinanceOperation(.depositEmergencyFund(accountID: id, amount: 2_000), for: period)
        try vm.performFinanceOperation(.withdrawEmergencyFund(accountID: id, amount: 500), for: period)
        let controller = UIHostingController(rootView:
            FinanceAccountSheetView(viewModel: vm, accountID: id).preferredColorScheme(.dark))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.frame = frame
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            window.resignKey()
            window.isHidden = true
            window.rootViewController = nil
        }
        controller.view.frame = frame
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        let snapshot = UIGraphicsImageRenderer(size: frame.size).image { _ in
            controller.view.drawHierarchy(in: frame, afterScreenUpdates: true)
        }
        XCTAssertEqual(snapshot.size, frame.size)
        let attachment = XCTAttachment(image: snapshot)
        attachment.name = "Emergency fund compact screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private final class RejectingStore: AppBudgetStateStoring {
        let state: AppBudgetState
        init(state: AppBudgetState) { self.state = state }
        func loadWithRecovery() -> AppBudgetStateLoadResult { .init(state: state, status: .loaded) }
        func save(_ state: AppBudgetState) -> Bool { false }
    }
}
