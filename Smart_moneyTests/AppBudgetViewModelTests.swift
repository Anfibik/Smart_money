import XCTest
@testable import Smart_money

@MainActor
final class AppBudgetViewModelTests: XCTestCase {
    private let period = BudgetPeriod(year: 2026, month: 9)

    private func localDate(_ month: Int, _ day: Int, _ hour: Int = 0, year: Int = 2026) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testMonthlyScheduleClampsToMonthEndAndKeepsAnchorAfterEdit() throws {
        for (year, last) in [(2026, 28), (2028, 29)] {
            let item = ScheduledExpense(cardID: UUID(), amount: 100, date: localDate(1, 31, year: year),
                                        hour: 22, frequency: .monthly)
            let feb = try XCTUnwrap(item.following())
            XCTAssertEqual(feb.nextDate(), localDate(2, last, 22, year: year))
            let edit = ScheduledExpense(cardID: item.cardID, amount: 150, date: try XCTUnwrap(feb.nextDate()),
                                        hour: 0, frequency: .monthly, replacing: feb)
            XCTAssertEqual(edit.following()?.nextDate(), localDate(3, 31, year: year))
            XCTAssertEqual(edit.following()?.following()?.nextDate(), localDate(4, 30, year: year))
        }
    }

    func testSchedulesUseLocalHourAfterTravelAndDST() throws {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        var other = berlin
        other.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let day = try XCTUnwrap(berlin.date(from: DateComponents(year: 2026, month: 3, day: 28)))
        let item = ScheduledExpense(cardID: UUID(), amount: 10, date: day, hour: 2, frequency: .daily, calendar: berlin)
        XCTAssertEqual(other.component(.hour, from: try XCTUnwrap(item.nextDate(calendar: other))), 2)
        let dst = try XCTUnwrap(item.following(calendar: berlin))
        XCTAssertEqual(berlin.component(.hour, from: try XCTUnwrap(dst.nextDate(calendar: berlin))), 3)
        let next = try XCTUnwrap(dst.following(calendar: berlin)?.nextDate(calendar: berlin))
        XCTAssertEqual(berlin.component(.hour, from: next), 2)
        XCTAssertEqual(berlin.component(.day, from: next), 30)
    }

    func testCatchUpOrdersPaymentsBeforeClosingMonthsAndDoesNotRepeatOnReload() async throws {
        var state = makeTestBudgetState()
        state.period = period
        state.essentials.availableAmount = 100
        let id = state.essentials.cards[0].id
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let daily = ScheduledExpense(cardID: id, amount: 20, date: localDate(9, 30), hour: 20, frequency: .daily)
        let once = ScheduledExpense(cardID: id, amount: 5.25, date: localDate(9, 30), hour: 8, frequency: .once)
        try model.saveSchedule(daily, now: localDate(9, 29))
        try model.saveSchedule(once, now: localDate(9, 29))
        try await model.refreshReportingMonth(now: localDate(9, 30, 4))
        XCTAssertEqual(model.state?.domesticRemainingAmount, 100)
        XCTAssertEqual(model.schedules(for: id), [once, daily])
        let now = localDate(10, 2, 20)
        try await model.refreshReportingMonth(now: now)
        let after = try XCTUnwrap(model.state)
        XCTAssertEqual(after.history.map(\.createdAt), [localDate(9, 30, 8), localDate(9, 30, 20),
                                                        localDate(10, 1, 20), now])
        XCTAssertEqual(after.monthlySnapshots.first?.expenseAmount, 25.25)
        let september = try XCTUnwrap(after.monthlySnapshots.first)
        XCTAssertEqual(september.details?.essentials.cards.first?.periodSpentAmount, 25.25)
        XCTAssertEqual(CardHistoryService().archivedRows(from: after.history, cardID: id, snapshot: september)
            .map(\.amount), [-20, -5.25])
        XCTAssertEqual(after.periodOpeningAmount, 74.75)
        XCTAssertEqual(after.periodSpentAmount, 40)
        XCTAssertEqual(after.domesticRemainingAmount, 34.75)
        XCTAssertEqual(after.scheduledExpenses.count, 1)
        XCTAssertEqual(after.scheduledExpenses.first?.nextDate(), localDate(10, 3, 20))
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(after))
        XCTAssertTrue(decoded.hasValidInvariants)
        let reloaded = AppBudgetViewModel(store: BudgetTestStore(state: decoded))
        try await reloaded.refreshReportingMonth(now: now)
        XCTAssertEqual(reloaded.state, after)
        try reloaded.undoHistoryEntry(id: try XCTUnwrap(after.history.last?.id), now: now)
        try await reloaded.refreshReportingMonth(now: now)
        XCTAssertEqual(reloaded.state?.periodSpentAmount, 20)
    }

    func testHiddenCardCanKeepChargingOrPauseWithoutBackfill() async throws {
        for pause in [false, true] {
            var state = makeTestBudgetState()
            state.period = period
            state.essentials.availableAmount = 100
            let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
            let id = try model.addCustomSubcategory(categoryType: .wants, name: "Test", iconName: "star")
            let weekly = ScheduledExpense(cardID: id, amount: 10, date: localDate(9, 2), hour: 0, frequency: .weekly)
            let once = ScheduledExpense(cardID: id, amount: 2, date: localDate(9, 2), hour: 0, frequency: .once)
            try model.saveSchedule(weekly, now: localDate(9, 1))
            try model.saveSchedule(once, now: localDate(9, 1))
            try model.setExpenseCardVisibility(false, cardID: id, in: .wants, pauseSchedules: pause)
            XCTAssertThrowsError(try model.registerExpense(category: .wants, cardID: id, amount: 5, for: period))
            try await model.refreshReportingMonth(now: localDate(9, 10))
            XCTAssertEqual(model.state?.wants.periodSpentAmount, pause ? 0 : 22)
            XCTAssertEqual(model.state?.essentials.availableAmount, pause ? 100 : 78)
            XCTAssertEqual(model.state?.wants.cards.last?.isVisible, false)
            try model.setExpenseCardVisibility(true, cardID: id, in: .wants, now: localDate(9, 10))
            XCTAssertEqual(model.schedules(for: id).count, 1)
            XCTAssertEqual(model.schedules(for: id).first?.nextDate(), localDate(9, 16))
            try await model.refreshReportingMonth(now: localDate(9, 16))
            XCTAssertEqual(model.state?.wants.periodSpentAmount, pause ? 10 : 32)
            try model.removeExpenseCard(category: .wants, id: id, now: localDate(9, 17))
            XCTAssertTrue(model.schedules(for: id).isEmpty)
            XCTAssertTrue(model.state?.hasValidInvariants == true)
        }
    }

    func testScheduleEditingAndDeletionValidateInputsAndKeepHistoryUntouched() throws {
        var state = makeTestBudgetState()
        state.period = period
        let id = state.essentials.cards[0].id
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let now = localDate(9, 1)
        XCTAssertEqual(ScheduledExpense.selectableHours(for: nil), [0, 4, 8, 12, 16, 20])
        for (amount, hour) in [(0.0, 4), (1, 2), (1, 3), (1, 24), (1, 0), (1_000_000_001, 4), (0.001, 4)] {
            XCTAssertThrowsError(try model.saveSchedule(ScheduledExpense(cardID: id, amount: amount, date: now,
                                                                         hour: hour, frequency: .once), now: now))
        }
        let original = ScheduledExpense(cardID: id, amount: 1, date: now, hour: 8, frequency: .once)
        try model.saveSchedule(original, now: now)
        let updated = ScheduledExpense(cardID: id, amount: 2, date: now, hour: 4, frequency: .weekly, replacing: original)
        try model.saveSchedule(updated, replacing: original, now: now)
        XCTAssertEqual(model.schedules(for: id), [updated])
        try model.deleteSchedule(updated)
        XCTAssertEqual(model.state, state)
        XCTAssertThrowsError(try model.saveSchedule(updated, replacing: original, now: now))
    }

    func testLegacyScheduleKeepsItsHourWhenEditingAmount() throws {
        var state = makeTestBudgetState()
        state.period = period
        let id = state.essentials.cards[0].id
        let day = localDate(9, 4)
        let legacy = ScheduledExpense(cardID: id, amount: 20, date: day, hour: 10, frequency: .weekly)
        state.scheduledExpenses = [legacy]
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(state))
        XCTAssertTrue(decoded.hasValidInvariants)
        XCTAssertEqual(ScheduledExpense.selectableHours(for: legacy), [0, 4, 8, 10, 12, 16, 20])
        let model = AppBudgetViewModel(store: BudgetTestStore(state: decoded))
        let changed = ScheduledExpense(cardID: id, amount: 35, date: day, hour: 10, frequency: .weekly, replacing: legacy)
        try model.saveSchedule(changed, replacing: legacy, now: localDate(9, 1))
        XCTAssertEqual(model.schedules(for: id), [changed])
        XCTAssertEqual(changed.nextDate(), localDate(9, 4, 10))
    }

    func testScheduleRetriesFailedSaveBeforeManualOperation() async throws {
        var initial = makeTestBudgetState()
        initial.period = period
        let id = initial.essentials.cards[0].id
        initial.scheduledExpenses = [ScheduledExpense(cardID: id, amount: 15, date: localDate(9, 2),
                                                      hour: 2, frequency: .once)]
        let store = MemoryStore()
        store.loadResult = .init(state: initial, status: .loaded)
        let model = AppBudgetViewModel(store: store)
        let now = localDate(9, 2, 4)
        store.acceptsWrites = false
        do {
            try await model.refreshReportingMonth(now: now)
            XCTFail("Expected save to fail")
        } catch { XCTAssertEqual(error as? AppBudgetViewModelError, .saveFailed) }
        XCTAssertEqual(model.state, initial)
        store.acceptsWrites = true
        try await model.performSavedAction(now: now) {
            try model.registerExpense(category: .essentials, cardID: id, amount: 5, for: period, createdAt: now)
        }
        XCTAssertEqual(store.savedState?.history.map { $0.operation.amount }, [15, 5])
        XCTAssertEqual(store.savedState?.scheduledExpenses, [])
    }

    func testCustomCardCreationFailureKeepsStateAndCanRetry() throws {
        let store = MemoryStore()
        store.loadResult = .init(state: makeTestBudgetState(), status: .loaded)
        let model = AppBudgetViewModel(store: store)
        let before = model.state
        store.acceptsWrites = false
        XCTAssertThrowsError(try model.addCustomSubcategory(categoryType: .wants, name: "Тест", iconName: "star")) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertEqual(model.state, before)
        store.acceptsWrites = true
        let id = try model.addCustomSubcategory(categoryType: .wants, name: "  Тест  ", iconName: "star")
        XCTAssertEqual(model.state?.wants.cards.filter { $0.id == id }.count, 1)
        XCTAssertEqual(model.state?.wants.cards.last?.name, "Тест")
        XCTAssertEqual(model.state?.domesticRemainingAmount, before?.domesticRemainingAmount)
        XCTAssertEqual(model.state?.history, before?.history)
        XCTAssertEqual(model.state, store.savedState)
    }

    func testCustomCardCreationRejectsUnloadedBudget() {
        let store = MemoryStore()
        let model = AppBudgetViewModel(store: store)
        XCTAssertThrowsError(try model.addCustomSubcategory(categoryType: .wants, name: "Тест", iconName: "star")) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .budgetNotLoaded)
        }
        XCTAssertNil(model.state)
        XCTAssertEqual(store.saveCalls, 0)
    }

    func testCustomCardCreationAndVisibilityDoNotRequireCoverage() throws {
        let initial = makeTestBudgetState()
        let store = BudgetTestStore(state: initial)
        let model = AppBudgetViewModel(store: store)
        let id = try model.addCustomSubcategory(categoryType: .wants, name: "Тест", iconName: "star")
        XCTAssertTrue(model.expenseCards(in: .wants, visible: true).contains { $0.id == id })
        try model.setExpenseCardVisibility(false, cardID: id, in: .wants)
        XCTAssertTrue(model.expenseCards(in: .wants, visible: false).contains { $0.id == id })
        try model.setExpenseCardVisibility(true, cardID: id, in: .wants)
        XCTAssertTrue(model.expenseCards(in: .wants, visible: true).contains { $0.id == id })
        XCTAssertEqual(model.state?.domesticRemainingAmount, initial.domesticRemainingAmount)
        XCTAssertEqual(model.state?.history, initial.history)
        for category in [ExpenseCategoryType.essentials, .savings] {
            let before = model.state
            XCTAssertThrowsError(try model.addCustomSubcategory(categoryType: category, name: "Тест", iconName: "star")) {
                XCTAssertEqual($0 as? AddSubcategoryError, .categoryIsFixed)
            }
            XCTAssertEqual(model.state, before)
        }
        let before = model.state
        XCTAssertThrowsError(try model.addCustomSubcategory(categoryType: .wants, name: "  ", iconName: "star")) {
            XCTAssertEqual($0 as? AddSubcategoryError, .invalidParameters)
        }
        XCTAssertEqual(model.state, before)
        XCTAssertEqual(model.state, store.state)
        XCTAssertEqual(AddSubcategoryError.invalidParameters.userMessage, AppLocalization.text("Check the card name."))
    }

    func testCustomCardCanBeHiddenRestoredAndStillDeletedWithoutChangingReports() throws {
        var initial = makeTestBudgetState()
        initial.period = BudgetPeriod(date: Date())
        initial.wants.availableAmount = 1_000
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let id = try model.addCustomSubcategory(categoryType: .wants, name: "Reading", iconName: "book.fill")
        let otherID = try model.addCustomSubcategory(categoryType: .wants, name: "Other", iconName: "star")
        try model.moveCard(id, to: otherID, in: .wants)
        try model.registerExpense(category: .wants, cardID: id, amount: 250, for: initial.period)
        let before = try XCTUnwrap(model.state)
        try model.setExpenseCardVisibility(false, cardID: id, in: .wants)
        let hidden = try XCTUnwrap(model.state)
        XCTAssertFalse(hidden.wants.cards.first { $0.id == id }?.isArchived ?? true)
        XCTAssertTrue(model.expenseCards(in: .wants, visible: false).contains { $0.id == id })
        XCTAssertEqual(hidden.wants.cards.first { $0.id == id }?.periodSpentAmount, 250)
        XCTAssertEqual(hidden.domesticRemainingAmount, before.domesticRemainingAmount)
        XCTAssertEqual(hidden.periodSpentAmount, before.periodSpentAmount)
        XCTAssertEqual(hidden.cardDisplayOrder, before.cardDisplayOrder)
        XCTAssertEqual(hidden.history, before.history)

        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(hidden))
        let restored = AppBudgetViewModel(store: BudgetTestStore(state: decoded))
        XCTAssertTrue(restored.expenseCards(in: .wants, visible: false).contains { $0.id == id })
        try restored.setExpenseCardVisibility(true, cardID: id, in: .wants)
        XCTAssertEqual(restored.state, before)
        try restored.removeExpenseCard(category: .wants, id: id)
        XCTAssertTrue(restored.state?.wants.cards.first { $0.id == id }?.isArchived == true)
        XCTAssertFalse(restored.expenseCards(in: .wants, visible: false).contains { $0.id == id })
        XCTAssertEqual(restored.state?.history, before.history)
        XCTAssertEqual(restored.state?.periodSpentAmount, 250)
    }

    func testCustomCardHideAndRestoreFailuresKeepTheSavedVisibility() throws {
        let store = MemoryStore()
        store.loadResult = .init(state: makeTestBudgetState(), status: .loaded)
        let model = AppBudgetViewModel(store: store)
        let id = try model.addCustomSubcategory(categoryType: .wants, name: "Reading", iconName: "book.fill")
        let before = model.state
        store.acceptsWrites = false
        XCTAssertThrowsError(try model.setExpenseCardVisibility(false, cardID: id, in: .wants))
        XCTAssertEqual(model.state, before)
        store.acceptsWrites = true
        try model.setExpenseCardVisibility(false, cardID: id, in: .wants)
        let hidden = model.state
        store.acceptsWrites = false
        XCTAssertThrowsError(try model.setExpenseCardVisibility(true, cardID: id, in: .wants))
        XCTAssertEqual(model.state, hidden)
    }

    func testArchiveFreezesCardSettingsOrderAndHistoryBeforeFirstEditOfNewMonth() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppBudgetStateStore(directoryURL: directory)
        var initial = makeTestBudgetState()
        initial.period = period
        initial.wants.availableAmount = 500
        let goal = FinanceAccountState(kind: .goal, name: "Bicycle", iconName: "bicycle",
                                       balanceAmount: 120, targetAmount: 300)
        let savings = FinanceAccountState(kind: .savings, name: "Savings", iconName: "banknote", balanceAmount: 600)
        initial.finance.accounts = [goal, savings]
        XCTAssertTrue(store.save(initial))
        let model = AppBudgetViewModel(store: store)
        let books = try model.addCustomSubcategory(categoryType: .wants, name: "Books", iconName: "book")
        let music = try model.addCustomSubcategory(categoryType: .wants, name: "Music", iconName: "music.note")
        let hidden = try model.addCustomSubcategory(categoryType: .wants, name: "Hidden", iconName: "star")
        try model.setExpenseCardVisibility(false, cardID: hidden, in: .wants, now: localDate(9, 10))
        try model.moveCard(music, to: books, in: .wants)
        try model.registerExpense(category: .wants, cardID: books, amount: 100, for: period, createdAt: localDate(9, 15))
        try model.performFinanceOperation(.withdrawSavings(accountID: savings.id, amount: 250,
            destination: .expense(category: .wants, cardID: books)), for: period, createdAt: localDate(9, 30, 23))
        let before = model.distribution

        let october = localDate(10, 1)
        try await model.performSavedAction(now: october) {
            try model.updateExpenseCard(category: .wants, id: books, name: "New title", icon: "star")
        }
        try model.moveCard(books, to: music, in: .wants)
        try model.updateGoal(accountID: goal.id, name: "New goal", targetAmount: 500)
        try model.registerExpense(category: .wants, cardID: books, amount: 50,
                                  for: BudgetPeriod(date: october), createdAt: october)
        try model.removeExpenseCard(category: .wants, id: books, now: october)
        try model.setExpenseCardVisibility(true, cardID: hidden, in: .wants, now: october)
        model.flushPendingPersistence()
        let restored = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
        let state = try XCTUnwrap(restored.state)
        let snapshot = try XCTUnwrap(state.monthlySnapshots.first)
        let details = try XCTUnwrap(snapshot.details)
        XCTAssertEqual(details.orderedCardIDs(in: .wants), [music, books, hidden])
        XCTAssertEqual(details.finance.accounts[0], goal)
        XCTAssertEqual(details.finance.accounts[1].balanceAmount, 350)
        let archive = AppBudgetPresentationAdapter.distribution(details: details, income: snapshot.incomeAmount)
        XCTAssertEqual(archive, before)
        let wants = try XCTUnwrap(archive.categoryAllocations.first { $0.type == .wants })
        XCTAssertEqual(wants.monthlyExpenseAmount, 350)
        XCTAssertEqual(wants.remainingAmount, 400)
        XCTAssertEqual(CategoryBudgetIndicatorMetrics(category: wants).remainingFraction, 0.8, accuracy: 0.001)
        XCTAssertEqual(wants.subcategoryAllocations.filter(\.isVisible).map(\.name), ["Books", "Music"])
        let service = CardHistoryService()
        XCTAssertEqual(service.archivedRows(from: state.history, cardID: books, snapshot: snapshot).map(\.amount), [-250, -100])
        XCTAssertEqual(service.archivedRows(from: state.history, cardID: savings.id, snapshot: snapshot).first?.title,
                       AppLocalization.format("Expense → %@", "Books"))
        XCTAssertEqual(state.wants.availableAmount, 350)
        XCTAssertEqual(state.periodSpentAmount, 50)
        XCTAssertNotEqual(restored.distribution, before)
    }

    func testSkippedMonthsKeepBalancesButNotCoveredOverrunsAndSpending() throws {
        var state = makeTestBudgetState()
        state.period = period
        state.essentials.availableAmount = 100
        state.wants.availableAmount = 30
        state.wants.cards = [.init(kind: .custom, name: "Trip", iconName: "airplane")]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let cardID = state.wants.cards[0].id
        try model.registerExpense(category: .wants, cardID: cardID, amount: 80, for: period, createdAt: localDate(9, 30))
        let before = model.distribution
        try model.rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 12))
        let saved = try XCTUnwrap(model.state)
        XCTAssertEqual(saved.monthlySnapshots.count, 3)
        let first = try XCTUnwrap(saved.monthlySnapshots.first?.details)
        XCTAssertEqual(AppBudgetPresentationAdapter.distribution(details: first, income: 0), before)
        XCTAssertEqual(first.wants.remainingAmount, -50)
        XCTAssertEqual(first.essentials.availableAmount, 50)
        XCTAssertEqual(first.budgets[.essentials], 100)
        for snapshot in saved.monthlySnapshots.dropFirst() {
            let details = try XCTUnwrap(snapshot.details)
            XCTAssertEqual(details.wants.remainingAmount, 0)
            XCTAssertEqual(details.wants.cards.first?.periodSpentAmount, 0)
            XCTAssertEqual(details.essentials.availableAmount, 50)
            XCTAssertEqual(details.budgets[.essentials], 50)
            XCTAssertEqual(AppBudgetPresentationAdapter.distribution(details: details, income: 0), model.distribution)
            XCTAssertTrue(CardHistoryService().archivedRows(from: saved.history, cardID: cardID, snapshot: snapshot).isEmpty)
        }
    }

    func testOlderSnapshotsRemainSummaryOnlyAfterNewMonthIsArchived() throws {
        var state = makeTestBudgetState()
        state.period = period
        let old = BudgetMonthlySnapshot(period: .init(year: 2026, month: 8), openingAmount: 10,
                                        incomeAmount: 50, expenseAmount: 30, closingAmount: 30)
        state.monthlySnapshots = [old]
        state.essentials.availableAmount = -70
        let data = try JSONEncoder().encode(state)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"details\""))
        var decoded = try JSONDecoder().decode(AppBudgetState.self, from: data)
        CoreBudgetEngine().rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 11), in: &decoded)
        XCTAssertTrue(decoded.hasValidInvariants)
        XCTAssertEqual(decoded.monthlySnapshots.first, old)
        XCTAssertEqual(decoded.dashboardArchive(for: old.period, isExpanded: true), old)
        XCTAssertEqual(decoded.dashboardArchive(for: period, isExpanded: true)?.details?.essentials.remainingAmount, -70)
        XCTAssertNil(decoded.dashboardArchive(for: period, isExpanded: false))
        XCTAssertNil(decoded.dashboardArchive(for: decoded.period, isExpanded: true))
        XCTAssertNil(decoded.dashboardArchive(for: nil, isExpanded: true))
        XCTAssertNil(decoded.dashboardArchive(for: BudgetPeriod(year: 2025, month: 9), isExpanded: true))
        XCTAssertEqual(DashboardMonthTimeline(state: decoded).summary(for: old.period)?.balanceAmount, 30)
        XCTAssertEqual(decoded.monthlySnapshots.compactMap { $0.details?.essentials.remainingAmount }, [-70, -70])
    }

    func testActiveMonitorCrossesMidnightWithoutUserOperationAndSavesOnlyOnce() async throws {
        let store = MemoryStore()
        let model = AppBudgetViewModel(store: store)
        try model.completeOnboarding(makePreview(), for: period)
        let card = try XCTUnwrap(model.state?.essentials.cards.first)
        try model.registerExpense(category: .essentials, cardID: card.id, amount: 100, for: period)
        let before = try XCTUnwrap(model.state)
        let writes = store.saveCalls
        var clock = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 23, minute: 59, second: 59))!
        var ticks = 0
        await model.monitorReportingMonth(now: { clock }, sleep: { delay in
            ticks += 1
            if ticks == 1 {
                XCTAssertEqual(delay, 1, accuracy: 0.01)
                clock = clock.addingTimeInterval(1)
            } else if ticks == 2 {
                clock = clock.addingTimeInterval(60)
            } else { throw CancellationError() }
        })
        let after = try XCTUnwrap(model.state)
        XCTAssertEqual(after.period, BudgetPeriod(year: 2026, month: 10))
        XCTAssertEqual(after.periodOpeningAmount, before.domesticRemainingAmount)
        XCTAssertEqual(after.periodIncomeAmount, 0)
        XCTAssertEqual(after.periodSpentAmount, 0)
        XCTAssertEqual(after.domesticRemainingAmount, before.domesticRemainingAmount)
        XCTAssertEqual(after.finance, before.finance)
        XCTAssertEqual(after.history, before.history)
        let snapshot = try XCTUnwrap(after.monthlySnapshots.first { $0.period == period })
        XCTAssertEqual(snapshot.incomeAmount, before.periodIncomeAmount)
        XCTAssertEqual(snapshot.expenseAmount, 100)
        XCTAssertEqual(snapshot.closingAmount, before.domesticRemainingAmount)
        XCTAssertEqual(store.saveCalls, writes + 1)
        XCTAssertEqual(store.savedState, after)
    }

    func testPassiveCalendarCheckIgnoresMissingSameAndEarlierPeriods() async throws {
        let store = MemoryStore()
        let model = AppBudgetViewModel(store: store)
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 1))!
        try await model.refreshReportingMonth(now: date)
        XCTAssertEqual(store.saveCalls, 0)
        try model.completeOnboarding(makePreview(), for: period)
        let before = model.state
        let writes = store.saveCalls
        try await model.refreshReportingMonth(now: date)
        try await model.refreshReportingMonth(now: date.addingTimeInterval(-86400))
        XCTAssertEqual(model.state, before)
        XCTAssertEqual(store.saveCalls, writes)
    }

    func testMonitorRetriesFailedSaveWithoutPublishingPartialRollover() async throws {
        let store = MemoryStore()
        let model = AppBudgetViewModel(store: store)
        try model.completeOnboarding(makePreview(), for: period)
        let before = model.state
        let date = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        store.acceptsWrites = false
        var ticks = 0
        await model.monitorReportingMonth(now: { date }, sleep: { _ in
            ticks += 1
            if ticks == 1 {
                XCTAssertEqual(model.state, before)
                store.acceptsWrites = true
            } else { throw CancellationError() }
        })
        XCTAssertEqual(model.state?.period, BudgetPeriod(year: 2027, month: 1))
        XCTAssertEqual(model.state?.monthlySnapshots.count, 4)
        XCTAssertEqual(model.state?.domesticRemainingAmount, before?.domesticRemainingAmount)
        XCTAssertEqual(model.state, store.savedState)
    }

    func testOnboardingAndExpenseSurviveReloadFromRealStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let viewModel = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
        XCTAssertTrue(viewModel.needsOnboarding)
        try viewModel.completeOnboarding(makePreview(), for: period)
        XCTAssertFalse(viewModel.needsOnboarding)
        let housing = try XCTUnwrap(viewModel.state?.essentials.cards.first { $0.kind == .housing })
        let expense = try viewModel.registerExpense(category: .essentials, cardID: housing.id, amount: 5_000, for: period)
        XCTAssertEqual(expense.categoryPoolAmount, 5_000)
        XCTAssertEqual(viewModel.state?.essentials.availableAmount, 50_000)
        XCTAssertEqual(viewModel.state?.periodSpentAmount, 5_000)
        let health = try XCTUnwrap(viewModel.state?.essentials.cards.first { $0.kind == .health })
        try viewModel.setExpenseCardVisibility(
            false,
            cardID: health.id,
            in: .essentials
        )

        let reloaded = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
        XCTAssertEqual(reloaded.state, viewModel.state)
        XCTAssertEqual(reloaded.loadStatus, .loaded)
        XCTAssertEqual(reloaded.historyEntries.count, 1)
        XCTAssertEqual(reloaded.historyEntries.first?.operation.kind, .expense)
        XCTAssertEqual(reloaded.historyEntries.first?.operation.title, housing.name)
        XCTAssertFalse(reloaded.state?.essentials.cards.first { $0.id == health.id }?.isVisible ?? true)
    }

    func testFailedOnboardingSaveLeavesFirstLaunchRetryable() throws {
        let store = MemoryStore()
        store.acceptsWrites = false
        let viewModel = AppBudgetViewModel(store: store)
        XCTAssertThrowsError(try viewModel.completeOnboarding(makePreview(), for: period)) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertNil(viewModel.state)
        XCTAssertTrue(viewModel.needsOnboarding)
        store.acceptsWrites = true
        try viewModel.completeOnboarding(makePreview(), for: period)
        XCTAssertFalse(viewModel.needsOnboarding)
    }

    func testFailedExpenseSaveDoesNotPublishOrPersistChangedBalance() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let original = try XCTUnwrap(viewModel.state)
        let food = try XCTUnwrap(original.essentials.cards.first { $0.kind == .food })
        store.acceptsWrites = false
        XCTAssertThrowsError(try viewModel.registerExpense(category: .essentials, cardID: food.id, amount: 100, for: period)) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertEqual(viewModel.state, original)
        XCTAssertEqual(store.savedState, original)
    }

    func testOverdraftExpenseIsSavedAndCanBeUndone() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let original = try XCTUnwrap(viewModel.state)
        let food = try XCTUnwrap(original.essentials.cards.first { $0.kind == .food })
        let calls = store.saveCalls
        let expense = try viewModel.registerExpense(
            category: .essentials, cardID: food.id,
            amount: original.essentials.availableAmount + 1, for: period
        )

        XCTAssertEqual(viewModel.state?.essentials.availableAmount, 0)
        XCTAssertEqual(viewModel.state?.essentials.periodCoverageAmount, 1)
        XCTAssertEqual(viewModel.state?.domesticRemainingAmount,
                       original.domesticRemainingAmount - expense.amount)
        XCTAssertEqual(viewModel.distribution.categoryAllocations
            .first(where: { $0.type == .essentials })?.remainingAmount, -1)
        XCTAssertEqual(store.saveCalls, calls + 1)
        let historyEntry = try XCTUnwrap(viewModel.state?.history.last)
        XCTAssertEqual(historyEntry.operation.amount, expense.amount)

        try viewModel.undoHistoryEntry(id: historyEntry.id)
        XCTAssertEqual(viewModel.state, original)
    }

    func testExistingAndUnreadableBudgetsCannotBeOverwrittenByOnboarding() throws {
        let saved = try OnboardingBudgetStateFactory().makeState(from: makePreview(), for: period)
        for status in [AppBudgetStateLoadStatus.loaded, .recoveredFromBackup, .unsupportedSchema(found: 99), .unrecoverable, .resetIncomplete] {
            let store = MemoryStore()
            store.loadResult = AppBudgetStateLoadResult(
                state: status == .loaded || status == .recoveredFromBackup ? saved : nil,
                status: status
            )
            let viewModel = AppBudgetViewModel(store: store)
            XCTAssertEqual(viewModel.loadStatus, status)
            XCTAssertFalse(viewModel.needsOnboarding)
            XCTAssertThrowsError(try viewModel.completeOnboarding(makePreview(), for: period)) {
                XCTAssertEqual($0 as? AppBudgetViewModelError, .onboardingUnavailable)
            }
            XCTAssertEqual(store.saveCalls, 0)
        }
    }

    func testRolloverIsSavedOnceAndRollsBackIfSaveFails() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let housing = try XCTUnwrap(viewModel.state?.essentials.cards.first { $0.kind == .housing })
        try viewModel.registerExpense(category: .essentials, cardID: housing.id, amount: 100, for: period)
        let original = viewModel.state
        let next = BudgetPeriod(year: 2026, month: 10)
        store.acceptsWrites = false
        XCTAssertThrowsError(try viewModel.rolloverIfNeeded(to: next))
        XCTAssertEqual(viewModel.state, original)
        store.acceptsWrites = true
        XCTAssertTrue(try viewModel.rolloverIfNeeded(to: next))
        XCTAssertEqual(viewModel.state?.periodSpentAmount, 0)
        XCTAssertEqual(viewModel.state?.domesticRemainingAmount, original?.domesticRemainingAmount)
        let calls = store.saveCalls
        XCTAssertFalse(try viewModel.rolloverIfNeeded(to: next))
        XCTAssertEqual(store.saveCalls, calls)
        XCTAssertEqual(viewModel.state, store.savedState)
    }

    func testExpenseBeforeOnboardingIsRejected() {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        XCTAssertThrowsError(try viewModel.registerExpense(category: .wants, cardID: UUID(), amount: 1, for: period)) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .budgetNotLoaded)
        }
        XCTAssertEqual(store.saveCalls, 0)
    }

    func testIncomeIsDistributedToFinancialAccountsAndSavedOnce() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let before = try XCTUnwrap(viewModel.state)
        let cushion = try XCTUnwrap(before.finance.emergencyFund)
        let calls = store.saveCalls
        let result = try viewModel.addIncome(1_000, for: period)
        XCTAssertEqual(result.categories.essentialsAmount, 550)
        XCTAssertEqual(result.categories.wantsAmount, 200)
        XCTAssertEqual(result.finance.accountAmounts, [cushion.id: 250])
        XCTAssertEqual(viewModel.state?.finance.unallocatedAmount, 0)
        XCTAssertEqual(viewModel.state?.domesticRemainingAmount, before.domesticRemainingAmount + 1_000)
        XCTAssertEqual(viewModel.state?.finance.emergencyFund?.balanceAmount, cushion.balanceAmount + 250)
        XCTAssertEqual(store.saveCalls, calls + 1)
        XCTAssertEqual(store.savedState, viewModel.state)
    }

    func testIncomeAndFinancialOperationsDoNotPublishWhenSaveFails() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let before = try XCTUnwrap(viewModel.state)
        let cushion = try XCTUnwrap(before.finance.emergencyFund)
        store.acceptsWrites = false
        XCTAssertThrowsError(try viewModel.addIncome(1_000, for: BudgetPeriod(year: 2026, month: 10))) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertThrowsError(try viewModel.performFinanceOperation(.redistribute(accountID: cushion.id, amount: 100), for: BudgetPeriod(year: 2026, month: 10))) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertThrowsError(try viewModel.performFinanceOperation(.withdrawEmergencyFund(accountID: cushion.id, amount: 100), for: BudgetPeriod(year: 2026, month: 10))) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertEqual(viewModel.state, before)
        XCTAssertEqual(store.savedState, before)
    }

    func testFinanceCalculationFailureDoesNotCommitCategoryPartOfIncome() throws {
        let store = MemoryStore()
        var state = try OnboardingBudgetStateFactory().makeState(from: makePreview(), for: period)
        state.finance.accounts[0].fundingRule.minimumBalance = .greatestFiniteMagnitude
        store.loadResult = AppBudgetStateLoadResult(state: state, status: .loaded)
        let viewModel = AppBudgetViewModel(store: store)
        XCTAssertThrowsError(try viewModel.addIncome(1_000, for: period))
        XCTAssertEqual(viewModel.state, state)
        XCTAssertEqual(store.saveCalls, 0)
    }

    func testFinancialOperationStartsNewMonthAndSurvivesReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let viewModel = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
        try viewModel.completeOnboarding(makePreview(), for: period)
        let before = try XCTUnwrap(viewModel.state)
        let october = BudgetPeriod(year: 2026, month: 10)
        try viewModel.performFinanceOperation(.redistribute(accountID: before.finance.accounts[0].id, amount: 100), for: october)
        let reloaded = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
        XCTAssertEqual(reloaded.state, viewModel.state)
        XCTAssertEqual(reloaded.state?.period, october)
        XCTAssertEqual(reloaded.state?.periodIncomeAmount, 0)
        XCTAssertEqual(reloaded.state?.domesticRemainingAmount, before.domesticRemainingAmount)
        XCTAssertEqual(reloaded.state?.finance.emergencyFund?.fundingRule, before.finance.emergencyFund?.fundingRule)
    }

    func testIncomeHistoryIsSavedAtomicallyAndUndoRestoresExactState() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let before = try XCTUnwrap(viewModel.state)
        let now = Date(timeIntervalSince1970: 1_788_800_000)

        try viewModel.addIncome(1_234.56, for: period, createdAt: now)

        let entry = try XCTUnwrap(viewModel.historyEntries.first)
        XCTAssertEqual(entry.operation.kind, .income)
        XCTAssertEqual(entry.operation.amount, 1_234.56)
        XCTAssertEqual(entry.operation.currencyCode, "UAH")
        XCTAssertEqual(
            entry.operation.incomeCategoryAllocations,
            [
                AppBudgetIncomeAllocation(category: .essentials, amount: 679.01),
                AppBudgetIncomeAllocation(category: .wants, amount: 246.91),
                AppBudgetIncomeAllocation(category: .finance, amount: 308.64)
            ]
        )
        XCTAssertTrue(viewModel.canUndoHistoryEntry(id: entry.id, now: now))

        let calls = store.saveCalls
        let undone = try viewModel.undoHistoryEntry(id: entry.id, now: now)
        XCTAssertEqual(undone, entry)
        XCTAssertEqual(viewModel.state, before)
        XCTAssertEqual(store.savedState, before)
        XCTAssertEqual(store.saveCalls, calls + 1)
    }

    func testOnlyLatestHistoryEntryCanBeUndone() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let now = Date(timeIntervalSince1970: 1_788_800_000)
        try viewModel.addIncome(1_000, for: period, createdAt: now.addingTimeInterval(-60))
        let afterIncome = try XCTUnwrap(viewModel.state)
        let food = try XCTUnwrap(afterIncome.essentials.cards.first { $0.kind == .food })
        try viewModel.registerExpense(
            category: .essentials,
            cardID: food.id,
            amount: 100,
            for: period,
            createdAt: now
        )
        let entries = viewModel.historyEntries
        XCTAssertEqual(entries.map(\.operation.kind), [.expense, .income])
        XCTAssertFalse(viewModel.canUndoHistoryEntry(id: entries[1].id, now: now))
        XCTAssertThrowsError(try viewModel.undoHistoryEntry(id: entries[1].id, now: now)) {
            XCTAssertEqual(
                $0 as? AppBudgetHistoryError,
                .onlyLatestOperationCanBeUndone
            )
        }

        try viewModel.undoHistoryEntry(id: entries[0].id, now: now)
        XCTAssertEqual(viewModel.state, afterIncome)
    }

    func testUndoIsAvailableTodayAndYesterdayButNotEarlier() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026, month: 9, day: 8, hour: 12
        )))

        for (ageInDays, isAllowed) in [(1, true), (2, false)] {
            let store = MemoryStore()
            let viewModel = AppBudgetViewModel(store: store)
            try viewModel.completeOnboarding(makePreview(), for: period)
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -ageInDays, to: now))
            try viewModel.addIncome(100, for: period, createdAt: date)
            let entry = try XCTUnwrap(viewModel.historyEntries.first)
            XCTAssertEqual(
                viewModel.canUndoHistoryEntry(id: entry.id, now: now, calendar: calendar),
                isAllowed
            )
            if isAllowed {
                XCTAssertNoThrow(try viewModel.undoHistoryEntry(
                    id: entry.id,
                    now: now,
                    calendar: calendar
                ))
            } else {
                XCTAssertThrowsError(try viewModel.undoHistoryEntry(
                    id: entry.id,
                    now: now,
                    calendar: calendar
                )) {
                    XCTAssertEqual($0 as? AppBudgetHistoryError, .undoPeriodExpired)
                }
            }
        }
    }

    func testUndoOfFirstExpenseKeepsClosedMonthArchived() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let housing = try XCTUnwrap(viewModel.state?.essentials.cards.first { $0.kind == .housing })
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 12))!
        try viewModel.registerExpense(
            category: .essentials,
            cardID: housing.id,
            amount: 100,
            for: period,
            createdAt: now.addingTimeInterval(-86_400)
        )
        let beforeOctoberExpense = try XCTUnwrap(viewModel.state)

        try viewModel.registerExpense(
            category: .essentials,
            cardID: housing.id,
            amount: 200,
            for: BudgetPeriod(year: 2026, month: 10),
            createdAt: now
        )
        let octoberEntry = try XCTUnwrap(viewModel.historyEntries.first)
        XCTAssertEqual(viewModel.state?.period, BudgetPeriod(year: 2026, month: 10))
        XCTAssertEqual(viewModel.state?.periodSpentAmount, 200)

        try viewModel.undoHistoryEntry(id: octoberEntry.id, now: now)
        XCTAssertEqual(viewModel.state?.domesticRemainingAmount, beforeOctoberExpense.domesticRemainingAmount)
        XCTAssertEqual(viewModel.state?.period, BudgetPeriod(year: 2026, month: 10))
        XCTAssertEqual(viewModel.state?.monthlySnapshots.last?.expenseAmount, 100)
        XCTAssertEqual(viewModel.state?.periodSpentAmount, 0)
    }

    func testFinanceTransferAndCurrencyOperationsCreateMeaningfulHistory() throws {
        let store = MemoryStore()
        var initial = try OnboardingBudgetStateFactory().makeState(
            from: makePreview(),
            for: period
        )
        let currencyID = UUID()
        initial.finance.accounts.append(FinanceAccountState(
            id: currencyID,
            kind: .currencySavings,
            name: "Валютные накопления",
            iconName: "dollarsign.circle.fill",
            currencyCode: "USD"
        ))
        initial.finance.accounts[initial.finance.accounts.count - 1].balanceAmount = 100
        store.loadResult = AppBudgetStateLoadResult(state: initial, status: .loaded)
        let viewModel = AppBudgetViewModel(store: store)
        let now = Date(timeIntervalSince1970: 1_788_800_000)

        try viewModel.performFinanceOperation(
            .sellCurrency(accountID: currencyID, amount: 100, exchangeRate: 41),
            for: period,
            createdAt: now
        )

        let entry = try XCTUnwrap(viewModel.historyEntries.first)
        XCTAssertEqual(entry.operation.kind, .currencySale)
        XCTAssertEqual(entry.operation.amount, 100)
        XCTAssertEqual(entry.operation.currencyCode, "USD")
        XCTAssertEqual(entry.operation.counterAmount, 4_100)
        XCTAssertEqual(entry.operation.counterCurrencyCode, "UAH")
        XCTAssertEqual(entry.operation.exchangeRate, 41)
        try viewModel.undoHistoryEntry(id: entry.id, now: now)
        XCTAssertEqual(viewModel.state, initial)
    }

    func testFailedHistoryUndoSaveDoesNotPublishChangedMoneyOrJournal() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let now = Date(timeIntervalSince1970: 1_788_800_000)
        try viewModel.addIncome(1_000, for: period, createdAt: now)
        let beforeFailedUndo = try XCTUnwrap(viewModel.state)
        let entry = try XCTUnwrap(viewModel.historyEntries.first)
        store.acceptsWrites = false

        XCTAssertThrowsError(try viewModel.undoHistoryEntry(id: entry.id, now: now)) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertEqual(viewModel.state, beforeFailedUndo)
        XCTAssertEqual(store.savedState, beforeFailedUndo)
    }

    func testEssentialCatalogIsFixedAndVisibilityKeepsCardIdentityAndOrder() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let initial = try XCTUnwrap(viewModel.state)
        let health = try XCTUnwrap(initial.essentials.cards.first { $0.kind == .health })
        let originalOrder = initial.essentials.cards.map(\.id)
        let historyBefore = initial.history
        let calls = store.saveCalls

        XCTAssertEqual(initial.essentials.cards.map(\.kind), ExpenseCardKind.essentialsCatalog)
        XCTAssertTrue(viewModel.canHideExpenseCard(id: health.id, in: .essentials))
        XCTAssertTrue(try viewModel.setExpenseCardVisibility(
            false,
            cardID: health.id,
            in: .essentials
        ))

        XCTAssertEqual(viewModel.state?.essentials.cards.map(\.id), originalOrder)
        XCTAssertFalse(viewModel.state?.essentials.cards.first { $0.id == health.id }?.isVisible ?? true)
        XCTAssertTrue(viewModel.hasHiddenExpenseCards(in: .essentials))
        XCTAssertTrue(viewModel.expenseCards(in: .essentials, visible: false).contains { $0.id == health.id })
        XCTAssertEqual(viewModel.state?.history, historyBefore)
        XCTAssertEqual(store.saveCalls, calls + 1)

        let callsAfterHide = store.saveCalls
        XCTAssertFalse(try viewModel.setExpenseCardVisibility(
            false,
            cardID: health.id,
            in: .essentials
        ))
        XCTAssertEqual(store.saveCalls, callsAfterHide)

        XCTAssertTrue(try viewModel.setExpenseCardVisibility(
            true,
            cardID: health.id,
            in: .essentials
        ))
        XCTAssertEqual(viewModel.state?.essentials.cards.map(\.id), originalOrder)
        XCTAssertTrue(viewModel.state?.essentials.cards.first { $0.id == health.id }?.isVisible ?? false)
    }

    func testHousingAndFoodCannotBeHidden() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let state = try XCTUnwrap(viewModel.state)
        let calls = store.saveCalls

        for kind in [ExpenseCardKind.housing, .food] {
            let card = try XCTUnwrap(state.essentials.cards.first { $0.kind == kind })
            XCTAssertFalse(viewModel.canHideExpenseCard(id: card.id, in: .essentials))
            XCTAssertThrowsError(try viewModel.setExpenseCardVisibility(
                false,
                cardID: card.id,
                in: .essentials
            )) {
                XCTAssertEqual(
                    $0 as? ExpenseCardManagementError,
                    .requiredCardCannotBeHidden
                )
            }
        }
        XCTAssertEqual(viewModel.state, state)
        XCTAssertEqual(store.saveCalls, calls)
    }

    func testHiddenWantStaysInPlaceAndKeepsRecordedExpense() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(
            makePreview(selectedRecommendations: [.shopping, .entertainment]),
            for: period
        )
        let initial = try XCTUnwrap(viewModel.state)
        let entertainment = try XCTUnwrap(
            initial.wants.cards.first { $0.kind == .entertainment }
        )
        let originalOrder = initial.wants.cards.map(\.id)
        try viewModel.registerExpense(
            category: .wants,
            cardID: entertainment.id,
            amount: 100,
            for: period
        )
        let historyAfterExpense = viewModel.state?.history

        XCTAssertTrue(try viewModel.setExpenseCardVisibility(
            false,
            cardID: entertainment.id,
            in: .wants
        ))

        let hidden = try XCTUnwrap(
            viewModel.state?.wants.cards.first { $0.id == entertainment.id }
        )
        XCTAssertFalse(hidden.isVisible)
        XCTAssertEqual(hidden.periodSpentAmount, 100)
        XCTAssertEqual(viewModel.state?.wants.cards.map(\.id), originalOrder)
        XCTAssertEqual(viewModel.state?.history, historyAfterExpense)
        XCTAssertTrue(viewModel.hasHiddenExpenseCards(in: .wants))

        XCTAssertTrue(try viewModel.setExpenseCardVisibility(
            true,
            cardID: entertainment.id,
            in: .wants
        ))
        XCTAssertEqual(viewModel.state?.wants.cards.map(\.id), originalOrder)
        XCTAssertEqual(
            viewModel.state?.wants.cards.first { $0.id == entertainment.id }?.periodSpentAmount,
            100
        )
    }

    func testCardVisibilitySaveFailureIsAtomic() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        try viewModel.completeOnboarding(makePreview(), for: period)
        let before = try XCTUnwrap(viewModel.state)
        let health = try XCTUnwrap(before.essentials.cards.first { $0.kind == .health })
        store.acceptsWrites = false

        XCTAssertThrowsError(try viewModel.setExpenseCardVisibility(
            false,
            cardID: health.id,
            in: .essentials
        )) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertEqual(viewModel.state, before)
        XCTAssertEqual(store.savedState, before)
    }

    func testWorkingUIPresentationIsDrivenByNewStateAndHistory() throws {
        let store = MemoryStore()
        let viewModel = AppBudgetViewModel(store: store)
        let currentPeriod = BudgetPeriod(date: Date())
        try viewModel.completeOnboarding(makePreview(), for: currentPeriod)

        let firstSettings = viewModel.settings
        let secondSettings = viewModel.settings
        XCTAssertEqual(firstSettings.categories.map(\.id), secondSettings.categories.map(\.id))
        XCTAssertEqual(firstSettings.categories.map(\.type), [.essentials, .wants, .savings])
        XCTAssertEqual(viewModel.distribution.categoryAllocations.count, 3)

        let food = try XCTUnwrap(
            viewModel.state?.essentials.cards.first { $0.kind == .food }
        )
        try viewModel.addIncome(1_000, for: BudgetPeriod(date: Date()))
        try viewModel.registerExpense(
            category: .essentials,
            cardID: food.id,
            amount: 100, for: BudgetPeriod(date: Date()))

        XCTAssertEqual(viewModel.historyEvents.map(\.type), [.expense, .income, .income])
        XCTAssertEqual(viewModel.distribution.income, 101_000)
        XCTAssertEqual(
            viewModel.distribution.categoryAllocations
                .first { $0.type == .essentials }?
                .subcategoryAllocations.first { $0.id == food.id }?
                .spentAmount,
            100
        )
        XCTAssertEqual(viewModel.state, store.savedState)
    }

    func testFullFinancialTargetsRedistributeIncomeAndUndoEntireOperation() throws {
        var initial = makeTestBudgetState()
        initial.finance.accounts = [
            FinanceAccountState(kind: .emergencyFund, name: "Подушка", iconName: "shield",
                balanceAmount: 1_000, targetAmount: 1_000),
            FinanceAccountState(kind: .goal, name: "Цель", iconName: "target",
                balanceAmount: 100, targetAmount: 100)
        ]
        let store = BudgetTestStore(state: initial)
        let viewModel = AppBudgetViewModel(store: store)
        let now = Date()
        try viewModel.addIncome(1_000, for: initial.period, createdAt: now)
        let state = try XCTUnwrap(viewModel.state)
        XCTAssertEqual(state.essentials.availableAmount, 733.33, accuracy: 0.0001)
        XCTAssertEqual(state.wants.availableAmount, 266.67, accuracy: 0.0001)
        XCTAssertEqual(state.finance.accounts, initial.finance.accounts)
        XCTAssertEqual(state.finance.unallocatedAmount, 0)
        XCTAssertEqual(state.domesticRemainingAmount, 2_100, accuracy: 0.0001)
        XCTAssertEqual(state.history.count, 1)
        let entry = try XCTUnwrap(state.history.first)
        XCTAssertEqual(entry.operation.incomeCategoryAllocations, [
            AppBudgetIncomeAllocation(category: .essentials, amount: 733.33),
            AppBudgetIncomeAllocation(category: .wants, amount: 266.67)
        ])
        XCTAssertEqual(state.essentials.periodIncomeAmount, 733.33, accuracy: 0.0001)
        try viewModel.undoHistoryEntry(id: entry.id, now: now)
        XCTAssertEqual(viewModel.state, initial)
        XCTAssertEqual(store.state, initial)
    }

    func testSavingsReceivesRemainingFinancialShare() throws {
        var initial = makeTestBudgetState()
        initial.finance.accounts = [
            FinanceAccountState(kind: .emergencyFund, name: "Подушка", iconName: "shield",
                balanceAmount: 1_000, targetAmount: 1_000),
            FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote")
        ]
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        try viewModel.addIncome(1_000, for: initial.period)
        let state = try XCTUnwrap(viewModel.state)
        XCTAssertEqual(state.finance.accounts.last?.balanceAmount, 250)
        XCTAssertEqual(state.essentials.availableAmount, 550, accuracy: 0.0001)
        XCTAssertEqual(state.wants.availableAmount, 200, accuracy: 0.0001)
        XCTAssertEqual(state.domesticRemainingAmount, 2_000)
        XCTAssertEqual(state.history.first?.operation.incomeCategoryAllocations?.last,
            AppBudgetIncomeAllocation(category: .finance, amount: 250))
    }

    func testExpenseCardRemovalCannotDeleteFinancialAccounts() throws {
        var initial = makeTestBudgetState()
        let account = FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote", balanceAmount: 999)
        initial.finance.accounts = [account]
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        XCTAssertThrowsError(try viewModel.removeExpenseCard(category: .essentials, id: account.id))
        let state = try XCTUnwrap(viewModel.state)
        XCTAssertEqual(state, initial)
    }

    func testGoalsCanBeCreatedRepeatedlyEditedAndFinanceRejectsGenericCustomCards() throws {
        let initial = makeTestBudgetState()
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let firstID = try viewModel.addGoal(name: "Авто", targetAmount: 100_000)
        let secondID = try viewModel.addGoal(name: "Учёба", targetAmount: 200_000)
        XCTAssertNotEqual(firstID, secondID)
        XCTAssertEqual(viewModel.state?.finance.accounts.filter { $0.kind == .goal }.count, 2)

        try viewModel.performFinanceOperation(
            .depositGoal(accountID: firstID, amount: 80_000),
            for: initial.period
        )
        try viewModel.updateGoal(accountID: firstID, name: "Новая машина", targetAmount: 50_000)
        let first = try XCTUnwrap(viewModel.state?.finance.accounts.first { $0.id == firstID })
        XCTAssertEqual(first.name, "Новая машина")
        XCTAssertEqual(first.targetAmount, 50_000)
        XCTAssertEqual(first.balanceAmount, 80_000)
        XCTAssertThrowsError(try viewModel.performFinanceOperation(
            .depositGoal(accountID: firstID, amount: 1),
            for: initial.period
        ))

        XCTAssertThrowsError(try viewModel.addCustomSubcategory(
            categoryType: .savings,
            name: "Проект",
            iconName: "star")) {
            XCTAssertEqual($0 as? AddSubcategoryError, .categoryIsFixed)
        }
    }

    func testGoalTransferToSavingsCreatesSingleUndoableHistoryEntry() throws {
        var initial = makeTestBudgetState()
        let goal = FinanceAccountState(
            kind: .goal, name: "Дом", iconName: "house", balanceAmount: 100,
            targetAmount: 200, fundingRule: FinanceFundingRule(isAutomatic: true)
        )
        let savings = FinanceAccountState(
            kind: .savings, name: "Накопления", iconName: "banknote", balanceAmount: 10,
            fundingRule: FinanceFundingRule(isAutomatic: false)
        )
        initial.finance.accounts = [goal, savings]
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()

        try viewModel.performFinanceOperation(
            .withdrawGoal(accountID: goal.id, amount: 40, destination: .savings),
            for: initial.period,
            createdAt: now
        )
        let changed = try XCTUnwrap(viewModel.state)
        XCTAssertEqual(changed.finance.accounts.map(\.balanceAmount), [60, 50])
        XCTAssertEqual(changed.history.count, 1)
        XCTAssertEqual(changed.history[0].operation.kind, .goalWithdrawal)
        let goalRows = CardHistoryService().rows(
            from: viewModel.historyEntries,
            cardID: goal.id,
            now: now
        )
        let savingsRows = CardHistoryService().rows(
            from: viewModel.historyEntries,
            cardID: savings.id,
            now: now
        )
        XCTAssertEqual(goalRows.first?.amount, -40)
        XCTAssertEqual(goalRows.first?.title, AppLocalization.text("Withdrawal"))
        XCTAssertEqual(savingsRows.first?.amount, 40)
        XCTAssertEqual(savingsRows.first?.title, AppLocalization.text("Deposit from goal"))
        try viewModel.undoHistoryEntry(id: changed.history[0].id, now: now)
        XCTAssertEqual(viewModel.state, initial)
    }

    func testCompletingGoalRemovesItAndPersistsUpdatedState() throws {
        var initial = makeTestBudgetState()
        let now = Date()
        let goal = FinanceAccountState(
            kind: .goal,
            name: "Дом",
            iconName: "house",
            balanceAmount: 100,
            targetAmount: 200,
            fundingRule: FinanceFundingRule(isAutomatic: true)
        )
        let savings = FinanceAccountState(
            kind: .savings,
            name: "Накопления",
            iconName: "banknote",
            balanceAmount: 10,
            fundingRule: FinanceFundingRule(isAutomatic: false)
        )
        initial.finance.accounts = [goal, savings]
        let store = BudgetTestStore(state: initial)
        let viewModel = AppBudgetViewModel(store: store)

        let completed = try viewModel.completeGoal(
            accountID: goal.id,
            for: initial.period,
            createdAt: now
        )

        XCTAssertEqual(completed, goal)
        XCTAssertEqual(viewModel.state?.finance.accounts, [savings])
        XCTAssertEqual(store.state?.finance.accounts, [savings])
        XCTAssertEqual(viewModel.state?.periodExternalFinanceExpenseAmount, 100)
        XCTAssertEqual(viewModel.state?.periodSpentAmount, 100)
        XCTAssertEqual(viewModel.historyEntries.first?.operation.kind, .goalCompletion)
        XCTAssertEqual(viewModel.historyEvents.first?.type, .expense)
        XCTAssertEqual(viewModel.historyEvents.first?.affectsStatistics, true)
        let summary = BudgetStatisticsService().buildSummary(from: viewModel.historyEvents)
        XCTAssertEqual(summary.totalExpense, 100)

        let completionID = try XCTUnwrap(viewModel.historyEntries.first?.id)
        try viewModel.undoHistoryEntry(id: completionID, now: now)
        XCTAssertEqual(viewModel.state, initial)
        XCTAssertEqual(store.state, initial)
    }

    func testGoalCompletionUndoAfterAddingGoalsSurvivesReloadAndPreservesNewCards() throws {
        for position in 0...2 {
            var initial = makeTestBudgetState()
            let now = Date()
            let goal = FinanceAccountState(kind: .goal, name: "Дом", iconName: "house",
                balanceAmount: 100, targetAmount: position == 0 ? 100 : 200)
            initial.finance.accounts = [
                FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote", balanceAmount: 10),
                FinanceAccountState(kind: .goal, name: "Отпуск", iconName: "sun.max", targetAmount: 500)
            ]
            initial.finance.accounts.insert(goal, at: position)
            let store = MemoryStore()
            store.loadResult = .init(state: initial, status: .loaded)
            let model = AppBudgetViewModel(store: store)
            try model.completeGoal(accountID: goal.id, for: initial.period, createdAt: now)
            let entry = try XCTUnwrap(model.historyEntries.first)
            let newID = try model.addGoal(name: "Машина", targetAmount: 1_000)
            try model.addGoal(name: "Ремонт", targetAmount: 2_000)
            try model.updateGoal(accountID: newID, name: "Новая машина", targetAmount: 1_500)
            let newCards = try XCTUnwrap(model.state).finance.accounts.suffix(2)
            var expected = initial
            expected.finance.accounts.append(contentsOf: newCards)

            // Exercise the persisted delta, not only the in-memory operation.
            let encoded = try JSONEncoder().encode(XCTUnwrap(store.savedState))
            let reloaded = try JSONDecoder().decode(AppBudgetState.self, from: encoded)
            store.loadResult = .init(state: reloaded, status: .loaded)
            let loaded = AppBudgetViewModel(store: store)
            XCTAssertTrue(loaded.canUndoHistoryEntry(id: entry.id, now: now))
            try loaded.undoHistoryEntry(id: entry.id, now: now)
            XCTAssertEqual(loaded.state, expected)
            XCTAssertEqual(store.savedState, expected)
            XCTAssertEqual(loaded.state?.periodSpentAmount, 0)
            XCTAssertEqual(loaded.state?.domesticRemainingAmount, initial.domesticRemainingAmount)
            XCTAssertFalse(loaded.canUndoHistoryEntry(id: entry.id, now: now))
            XCTAssertThrowsError(try loaded.undoHistoryEntry(id: entry.id, now: now))
            XCTAssertEqual(loaded.state, expected)
        }
    }

    func testGoalCompletionUndoFailurePreservesAllCardsAndCanRetry() throws {
        var initial = makeTestBudgetState()
        let goal = FinanceAccountState(kind: .goal, name: "Дом", iconName: "house",
            balanceAmount: 100, targetAmount: 200)
        initial.finance.accounts = [goal]
        let store = MemoryStore()
        store.loadResult = .init(state: initial, status: .loaded)
        let model = AppBudgetViewModel(store: store)
        let now = Date()
        try model.completeGoal(accountID: goal.id, for: initial.period, createdAt: now)
        let entry = try XCTUnwrap(model.historyEntries.first)
        try model.addGoal(name: "Машина", targetAmount: 500)
        let beforeUndo = try XCTUnwrap(model.state)
        store.acceptsWrites = false
        XCTAssertThrowsError(try model.undoHistoryEntry(id: entry.id, now: now)) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertEqual(model.state, beforeUndo)
        XCTAssertEqual(store.savedState, beforeUndo)
        store.acceptsWrites = true
        try model.undoHistoryEntry(id: entry.id, now: now)
        XCTAssertEqual(model.state?.finance.accounts, [goal] + beforeUndo.finance.accounts)
        XCTAssertEqual(model.state?.history, [])
        XCTAssertEqual(model.state, store.savedState)
    }

    func testGoalCompletionUndoStillRejectsConflictingOrMissingAccounts() throws {
        var initial = makeTestBudgetState()
        let goal = FinanceAccountState(kind: .goal, name: "Дом", iconName: "house",
            balanceAmount: 100, targetAmount: 200)
        let savings = FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote")
        initial.finance.accounts = [goal, savings]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.completeGoal(accountID: goal.id, for: initial.period, createdAt: now)
        let entry = try XCTUnwrap(model.historyEntries.first)
        let completed = try XCTUnwrap(model.state)
        for accounts in [[savings, goal], [], [savings, savings]] {
            var conflicting = completed
            conflicting.finance.accounts = accounts
            let before = conflicting
            XCTAssertFalse(AppBudgetHistoryService().canUndo(entryID: entry.id, in: conflicting, now: now))
            XCTAssertThrowsError(try AppBudgetHistoryService().undo(entryID: entry.id, in: &conflicting, now: now)) {
                XCTAssertEqual($0 as? AppBudgetHistoryError, .stateChanged)
            }
            XCTAssertEqual(conflicting, before)
        }
    }

    func testGoalCompletionUndoRequiresUndoingLaterDepositFirst() throws {
        var initial = makeTestBudgetState()
        let goal = FinanceAccountState(kind: .goal, name: "Дом", iconName: "house",
            balanceAmount: 100, targetAmount: 200)
        initial.finance.accounts = [goal]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.completeGoal(accountID: goal.id, for: initial.period, createdAt: now)
        let completion = try XCTUnwrap(model.historyEntries.first)
        let newID = try model.addGoal(name: "Машина", targetAmount: 500)
        try model.performFinanceOperation(.depositGoal(accountID: newID, amount: 50), for: initial.period, createdAt: now)
        let funded = model.state
        XCTAssertFalse(model.canUndoHistoryEntry(id: completion.id, now: now))
        XCTAssertThrowsError(try model.undoHistoryEntry(id: completion.id, now: now)) {
            XCTAssertEqual($0 as? AppBudgetHistoryError, .onlyLatestOperationCanBeUndone)
        }
        XCTAssertEqual(model.state, funded)
        try model.undoHistoryEntry(id: XCTUnwrap(model.historyEntries.first).id, now: now)
        XCTAssertTrue(model.canUndoHistoryEntry(id: completion.id, now: now))
        try model.undoHistoryEntry(id: completion.id, now: now)
        XCTAssertEqual(model.state?.finance.accounts.first, goal)
        XCTAssertEqual(model.state?.finance.accounts.last?.id, newID)
        XCTAssertEqual(model.state?.finance.accounts.last?.balanceAmount, 0)
        XCTAssertEqual(model.state?.domesticRemainingAmount, initial.domesticRemainingAmount)
        XCTAssertEqual(model.state?.periodIncomeAmount, initial.periodIncomeAmount)
        XCTAssertEqual(model.state?.periodSpentAmount, 0)
    }

    func testSavingsExpenseIsOneReversibleExpenseWithoutChangingProgress() async throws {
        let now = Date()
        var initial = makeTestBudgetState()
        let savings = FinanceAccountState(kind: .savings, name: "Savings", iconName: "banknote", balanceAmount: 100_000)
        initial.finance.accounts = [savings]
        initial.wants.availableAmount = 25_000
        initial.wants.cards = [.init(kind: .custom, name: "Travel", iconName: "airplane", periodSpentAmount: 5_000)]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let id = try model.addCustomSubcategory(categoryType: .wants, name: "Books", iconName: "book")
        let before = try XCTUnwrap(model.state)
        let original = try XCTUnwrap(model.distribution.categoryAllocations.first { $0.type == .wants })
        try await model.performSavedAction(now: now) {
            try model.performFinanceOperation(.withdrawSavings(accountID: savings.id, amount: 20_000,
                destination: .expense(category: .wants, cardID: id)), for: initial.period, createdAt: now)
        }
        let saved = try XCTUnwrap(model.state)
        XCTAssertEqual(saved.finance.accounts.first?.balanceAmount, 80_000)
        XCTAssertEqual(saved.wants.availableAmount, 25_000)
        XCTAssertEqual(saved.wants.cards.last?.periodSpentAmount, 20_000)
        XCTAssertEqual(saved.periodSpentAmount, 25_000)
        XCTAssertEqual(saved.periodIncomeAmount, before.periodIncomeAmount)
        XCTAssertEqual(saved.wants.periodIncomeAmount, before.wants.periodIncomeAmount)
        XCTAssertEqual(saved.domesticRemainingAmount, before.domesticRemainingAmount - 20_000)
        XCTAssertEqual(saved.history.count, 1)
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(saved))
        let reloaded = AppBudgetViewModel(store: BudgetTestStore(state: decoded))
        let wants = try XCTUnwrap(reloaded.distribution.categoryAllocations.first { $0.type == .wants })
        XCTAssertEqual(wants.allocatedAmount, 50_000)
        XCTAssertEqual(wants.monthlyExpenseAmount, 25_000)
        XCTAssertEqual(CategoryBudgetIndicatorMetrics(category: wants), CategoryBudgetIndicatorMetrics(category: original))
        let event = try XCTUnwrap(reloaded.historyEvents.first)
        XCTAssertEqual(event.displayTitle, "Books")
        XCTAssertEqual(event.displaySubtitle, AppLocalization.text("From savings"))
        XCTAssertTrue(event.hasInternalMovements)
        let stats = BudgetStatisticsService().buildSummary(from: reloaded.historyEvents)
        XCTAssertEqual(stats.totalExpense, 20_000)
        XCTAssertEqual(stats.totalIncome, 0)
        XCTAssertEqual(stats.expenseOperationsCount, 1)
        let expense = try XCTUnwrap(CardHistoryService().rows(from: decoded.history, cardID: id, now: now).first)
        XCTAssertNil(expense.categoryName)
        XCTAssertEqual(expense.transfers.map(\.amount), [20_000])
        XCTAssertEqual(expense.transfers.first?.sourceName, SystemSubcategoryKey.savings.localizedName())
        let source = try XCTUnwrap(CardHistoryService().rows(from: decoded.history, cardID: savings.id, now: now).first)
        XCTAssertEqual(source.title, AppLocalization.format("Expense → %@", "Books"))
        XCTAssertEqual(source.amount, -20_000)
        try reloaded.undoHistoryEntry(id: event.id, now: now)
        XCTAssertEqual(reloaded.state, before)

        var rolled = saved
        let next = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 1, to: now))
        CoreBudgetEngine().rolloverIfNeeded(to: BudgetPeriod(date: next), in: &rolled)
        XCTAssertEqual(rolled.periodSpentAmount, 0)
        XCTAssertEqual(rolled.wants.availableAmount, 25_000)
        XCTAssertEqual(rolled.periodCategoryBudgetAmounts[.wants], 25_000)
        XCTAssertTrue(rolled.periodCategoryFunding.fromSavings.isEmpty)
    }

    func testSavingsExpenseRechecksBalanceAfterDuePayment() async throws {
        let now = Date()
        var initial = makeTestBudgetState()
        let savings = FinanceAccountState(kind: .savings, name: "Savings", iconName: "banknote", balanceAmount: 100)
        initial.finance.accounts = [savings]
        initial.scheduledExpenses = [
            ScheduledExpense(cardID: initial.essentials.cards[0].id, amount: 30, date: now, hour: 0, frequency: .daily)
        ]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        do {
            try await model.performSavedAction(now: now) {
                try model.performFinanceOperation(.withdrawSavings(accountID: savings.id, amount: 90,
                    destination: .expense(category: .essentials, cardID: initial.essentials.cards[0].id)),
                    for: initial.period, createdAt: now)
            }
            XCTFail("Only 70 left after the scheduled payment")
        } catch FinanceEngineError.insufficientFunds {}
        XCTAssertEqual(model.state?.finance.accounts.first?.balanceAmount, 70)
        XCTAssertEqual(model.state?.periodSpentAmount, 30)
        XCTAssertEqual(model.historyEntries.count, 1)
        XCTAssertNil(model.historyEntries.first?.operation.savingsSourceID)
        XCTAssertTrue(model.state?.periodCategoryFunding.fromSavings.isEmpty == true)
    }

    func testSavingsExpenseDoesNotPublishPartialChangesOnSaveFailure() async throws {
        var initial = makeTestBudgetState()
        let savings = FinanceAccountState(kind: .savings, name: "Savings", iconName: "banknote", balanceAmount: 50)
        initial.finance.accounts = [savings]
        let store = MemoryStore()
        store.loadResult = .init(state: initial, status: .loaded)
        store.acceptsWrites = false
        let model = AppBudgetViewModel(store: store)
        do {
            try await model.performSavedAction {
                try model.performFinanceOperation(.withdrawSavings(accountID: savings.id, amount: 50,
                    destination: .expense(category: .essentials, cardID: initial.essentials.cards[0].id)), for: initial.period)
            }
            XCTFail("Expected failed write")
        } catch AppBudgetViewModelError.saveFailed {}
        XCTAssertEqual(store.saveCalls, 1)
        XCTAssertEqual(model.state, initial)
    }

    func testLegacySavingsWithdrawalStillDisplaysAndCanBeUndone() throws {
        var initial = makeTestBudgetState()
        let cushion = FinanceAccountState(
            kind: .emergencyFund,
            name: "Подушка",
            iconName: "shield",
            balanceAmount: 40,
            targetAmount: 50
        )
        let savings = FinanceAccountState(
            kind: .savings,
            name: "Накопления",
            iconName: "banknote",
            balanceAmount: 100
        )
        initial.finance.accounts = [cushion, savings]
        var viewModel = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()

        try viewModel.performFinanceOperation(
            .withdrawSavings(accountID: savings.id, amount: 20, destination: .financeAccounts),
            for: initial.period,
            createdAt: now.addingTimeInterval(-2)
        )
        try viewModel.performFinanceOperation(
            .withdrawSavings(accountID: savings.id, amount: 10, destination: .expenseCategories),
            for: initial.period,
            createdAt: now.addingTimeInterval(-1)
        )
        let before = try XCTUnwrap(viewModel.state)
        var legacy = before
        legacy.finance.accounts[1].balanceAmount -= 10
        try AppBudgetHistoryService().append(
            operation: .init(kind: .savingsWithdrawalExternal, amount: 10, currencyCode: before.currencyCode,
                             title: savings.name, iconName: savings.iconName, accountID: savings.id),
            createdAt: now, before: before, after: &legacy)
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(legacy))
        viewModel = AppBudgetViewModel(store: BudgetTestStore(state: decoded))

        let state = try XCTUnwrap(viewModel.state)
        XCTAssertEqual(state.history.map(\.operation.kind), [
            .savingsWithdrawalToFinance,
            .savingsWithdrawalToExpenses,
            .savingsWithdrawalExternal
        ])
        let rows = CardHistoryService().rows(
            from: viewModel.historyEntries,
            cardID: savings.id,
            now: now
        )
        XCTAssertEqual(rows.map(\.title), [
            "Withdrawal → External",
            "Withdrawal → Needs and Wants",
            "Withdrawal → Finances"
        ].map { AppLocalization.text($0) })
        XCTAssertEqual(state.periodExternalFinanceExpenseAmount, 10)
        XCTAssertEqual(state.periodSpentAmount, 10)
        let statistics = BudgetStatisticsService().buildSummary(
            from: viewModel.historyEvents
        )
        XCTAssertEqual(statistics.totalExpense, 10)
        XCTAssertEqual(statistics.expenseOperationsCount, 1)

        let externalWithdrawalID = try XCTUnwrap(viewModel.historyEntries.first?.id)
        try viewModel.undoHistoryEntry(id: externalWithdrawalID, now: now)
        XCTAssertEqual(viewModel.state?.periodExternalFinanceExpenseAmount, 0)
        XCTAssertEqual(viewModel.state?.periodSpentAmount, 0)
    }

    func testManualFinanceDepositsAppearInOverallMonthlyIncomeAndStatistics() throws {
        var initial = makeTestBudgetState()
        let cushion = FinanceAccountState(
            kind: .emergencyFund,
            name: "Подушка",
            iconName: "shield",
            targetAmount: 1_000
        )
        let goal = FinanceAccountState(
            kind: .goal,
            name: "Дом",
            iconName: "house",
            targetAmount: 1_000
        )
        let savings = FinanceAccountState(
            kind: .savings,
            name: "Накопления",
            iconName: "banknote"
        )
        initial.finance.accounts = [cushion, goal, savings]
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()

        try viewModel.performFinanceOperation(
            .depositEmergencyFund(accountID: cushion.id, amount: 10),
            for: initial.period,
            createdAt: now.addingTimeInterval(-2)
        )
        try viewModel.performFinanceOperation(
            .depositGoal(accountID: goal.id, amount: 20),
            for: initial.period,
            createdAt: now.addingTimeInterval(-1)
        )
        try viewModel.performFinanceOperation(
            .depositSavings(accountID: savings.id, amount: 30),
            for: initial.period,
            createdAt: now
        )

        XCTAssertEqual(viewModel.state?.periodIncomeAmount, 60)
        let summary = BudgetStatisticsService().buildSummary(
            from: viewModel.historyEvents
        )
        XCTAssertEqual(summary.totalIncome, 60)
        XCTAssertEqual(summary.incomeOperationsCount, 3)

        let latestID = try XCTUnwrap(viewModel.historyEntries.first?.id)
        try viewModel.undoHistoryEntry(id: latestID, now: now)
        XCTAssertEqual(viewModel.state?.periodIncomeAmount, 30)
    }

    func testResetCannotSucceedIfStoreDoesNotSupportDeletion() {
        let store = MemoryStore()
        let state = makeTestBudgetState()
        store.loadResult = .init(state: state, status: .loaded)
        let model = AppBudgetViewModel(store: store)
        XCTAssertFalse(model.resetToInitialSystemState())
        XCTAssertEqual(model.state, state)
        XCTAssertEqual(model.loadStatus, .loaded)
        XCTAssertFalse(model.needsOnboarding)
        XCTAssertNotNil(model.operationError)
    }

    private func makePreview(
        selectedRecommendations: [Smart_money.SystemSubcategoryKey] = []
    ) -> StartOnboardingPreview {
        StartOnboardingBuilder().buildPreview(input: StartOnboardingInput(
            monthlyIncome: 100_000, capital: 200_000, housingType: .rented,
            housingCost: 20_000, hasCar: false, childrenCount: 0, petsCount: 0,
            strategy: .balance,
            selectedRecommendationKeys: selectedRecommendations
        ))
    }

    private final class MemoryStore: AppBudgetStateStoring {
        var loadResult = AppBudgetStateLoadResult(state: nil, status: .missing)
        var savedState: AppBudgetState?
        var acceptsWrites = true
        var saveCalls = 0

        func loadWithRecovery() -> AppBudgetStateLoadResult { loadResult }

        func save(_ state: AppBudgetState) -> Bool {
            saveCalls += 1
            guard acceptsWrites else { return false }
            savedState = state
            return true
        }
    }
}
