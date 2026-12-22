import XCTest
import SwiftUI
import UIKit
@testable import Smart_money

@MainActor
final class HistoryPresentationTests: XCTestCase {
    func testAllocatedFundsUseCurrentCategoryBudgetsAndAreHiddenForOtherPeriods() throws {
        let now = Date()
        let period = BudgetPeriod(date: now)
        let previousDate = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: -1, to: now))
        let previous = BudgetPeriod(date: previousDate)
        var state = makeTestBudgetState()
        state.period = period
        state.essentials.availableAmount = 50_000
        state.wants.availableAmount = 18_000
        state.wants.cards = [ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart")]
        state.finance.accounts = []
        state.monthlySnapshots = [BudgetMonthlySnapshot(period: previous, openingAmount: 0,
            incomeAmount: 0, expenseAmount: 0, closingAmount: 0)]
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)

        try budget.registerExpense(category: .wants, cardID: state.wants.cards[0].id, amount: 20_000,
                                   for: period, createdAt: now)
        XCTAssertEqual(budget.state?.essentials.availableAmount, 48_000)
        XCTAssertEqual(statistics.allocatedFunds, [.essentials: 50_000, .wants: 18_000])
        statistics.periodMode = .year
        XCTAssertTrue(statistics.allocatedFunds.isEmpty)
        statistics.periodMode = .month
        statistics.selectCalendarMonth(HistoryMonthOption(year: previous.year, month: previous.month))
        XCTAssertTrue(statistics.allocatedFunds.isEmpty)
        statistics.selectCalendarMonth(HistoryMonthOption(year: period.year, month: period.month))
        XCTAssertEqual(statistics.allocatedFunds, [.essentials: 50_000, .wants: 18_000])
    }

    func testOrdinaryExpenseAlwaysShowsItsCategoryAfterReloadWithoutTransfers() throws {
        for category in SharedExpenseCategoryKind.allCases {
            var initial = makeTestBudgetState()
            initial.essentials.availableAmount = 30_000
            initial.wants.availableAmount = 30_000
            initial.finance.accounts = []
            initial.wants.cards = [ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart")]
            let cardID = category == .essentials ? initial.essentials.cards[0].id : initial.wants.cards[0].id
            let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
            let now = Date()
            try model.registerExpense(category: category, cardID: cardID, amount: 5_000,
                                      for: initial.period, createdAt: now)
            let saved = try XCTUnwrap(model.state)
            let reloaded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(saved))
            for language in AppLanguage.allCases {
                let rows = CardHistoryService().rows(from: reloaded.history, cardID: cardID,
                    now: now, language: language)
                let row = try XCTUnwrap(rows.first)
                let type: ExpenseCategoryType = category == .essentials ? .essentials : .wants
                XCTAssertEqual(row.categoryName, type.localizedName(language: language))
                XCTAssertEqual(row.displayedAmount, -5_000)
                XCTAssertTrue(row.transfers.isEmpty)
                XCTAssertEqual(rows.count, 1)
                if category == .essentials && language == .russian {
                    let host = UIHostingController(rootView: CardMonthlyHistoryView(rows: rows))
                    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 300))
                    window.rootViewController = host
                    window.makeKeyAndVisible()
                    defer { window.isHidden = true }
                    host.view.layoutIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                    let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                        host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
                    }
                    let attachment = XCTAttachment(image: image)
                    attachment.name = "Ordinary expense with source category"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
            XCTAssertEqual(model.state, saved)
            XCTAssertEqual(reloaded, saved)
        }
    }

    func testExpenseHistorySplitsScreenshotAmountsWithoutChangingJournalOrBalances() throws {
        var initial = makeTestBudgetState()
        initial.essentials.availableAmount = 60_000
        initial.wants.availableAmount = 18_000
        initial.finance.accounts = []
        let card = ExpenseCardState(kind: .entertainment, name: "Leisure", iconName: "sparkles")
        initial.wants.cards = [card]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.registerExpense(category: .wants, cardID: card.id, amount: 20_000,
                                  for: initial.period, createdAt: now)
        let saved = try XCTUnwrap(model.state)
        for language in AppLanguage.allCases {
            let row = try XCTUnwrap(CardHistoryService().rows(from: saved.history,
                cardID: card.id, now: now, language: language).first)
            XCTAssertEqual(row.id, saved.history[0].id)
            XCTAssertEqual(row.amount, -20_000, "The journal expense remains the full amount")
            XCTAssertEqual(row.displayedAmount, -18_000)
            XCTAssertEqual(row.categoryName, ExpenseCategoryType.wants.localizedName(language: language))
            XCTAssertEqual(row.transfers.map(\.amount), [2_000])
            XCTAssertEqual(row.transfers.map(\.sourceName), [ExpenseCategoryType.essentials.localizedName(language: language)])
            XCTAssertEqual(row.previousOverrunCoverage, 0)
        }
        try model.registerExpense(category: .wants, cardID: card.id, amount: 10_000,
            for: initial.period, createdAt: now.addingTimeInterval(1))
        let rows = CardHistoryService().rows(from: model.historyEntries, cardID: card.id, now: now)
        XCTAssertEqual(rows.map(\.displayedAmount), [0, -18_000])
        XCTAssertEqual(rows.map { $0.transfers.map(\.amount) }, [[10_000], [2_000]])
        XCTAssertEqual(model.state?.essentials.availableAmount, 48_000)
        XCTAssertEqual(model.state?.wants.remainingAmount, -12_000)
        XCTAssertEqual(model.historyEntries.count, 2)
        try model.undoHistoryEntry(id: rows[0].id, now: now.addingTimeInterval(1))
        XCTAssertEqual(model.state, saved)
    }

    func testExpenseHistoryListsEveryFundingSourceInPriorityOrderAndRendersAtNarrowWidth() throws {
        var initial = makeTestBudgetState()
        initial.essentials.availableAmount = 200
        initial.wants.availableAmount = 500
        let card = ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart")
        initial.wants.cards = [card]
        initial.finance.accounts = [
            FinanceAccountState(kind: .emergencyFund, name: "Fund", iconName: "shield", balanceAmount: 200),
            FinanceAccountState(kind: .goal, name: "A long user-entered goal name", iconName: "target", balanceAmount: 150),
            FinanceAccountState(kind: .savings, name: "Savings", iconName: "banknote", balanceAmount: 100)
        ]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.registerExpense(category: .wants, cardID: card.id, amount: 1_000,
                                  for: initial.period, createdAt: now)
        let saved = try XCTUnwrap(model.state)
        let reloaded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(saved))
        for language in AppLanguage.allCases {
            let rows = CardHistoryService().rows(from: reloaded.history, cardID: card.id, now: now,
                language: language, financeAccounts: reloaded.finance.accounts)
            let row = try XCTUnwrap(rows.first)
            XCTAssertEqual(row.displayedAmount, -500)
            XCTAssertEqual(row.transfers.map(\.amount), [100, 200, 150, 50])
            XCTAssertEqual(row.transfers.map(\.sourceName), [
                initial.finance.accounts[2].localizedName(language: language),
                ExpenseCategoryType.essentials.localizedName(language: language),
                initial.finance.accounts[1].name,
                initial.finance.accounts[0].localizedName(language: language)
            ])
            XCTAssertEqual(Set(row.transfers.map(\.id)).count, 4)
            XCTAssertEqual(row.displayedAmount - row.transfers.reduce(0) { $0 + $1.amount }, row.amount)
            let anotherExpense = CardHistoryRow(id: UUID(), createdAt: now,
                title: AppLocalization.text("Expense", language: language), amount: -200,
                currencyCode: "UAH", categoryName: ExpenseCategoryType.essentials.localizedName(language: language))
            let root = CardMonthlyHistoryView(rows: rows + [anotherExpense])
                .environment(\.locale, language.locale)
                .frame(width: 320, height: 400)
            let host = UIHostingController(rootView: root)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "Expense and funding sources - \(language.rawValue)"
            attachment.lifetime = .keepAlways
            add(attachment)
            window.isHidden = true
        }
        XCTAssertEqual(model.state, saved, "Rendering never changes the ledger")
    }

    func testExpenseHistoryKeepsUncoveredDebtInExpenseAndDoesNotInventTransfers() throws {
        var initial = makeTestBudgetState()
        initial.essentials.availableAmount = 0
        initial.wants.availableAmount = 500
        initial.finance.accounts = []
        let card = ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart")
        initial.wants.cards = [card]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.registerExpense(category: .wants, cardID: card.id, amount: 1_000,
                                  for: initial.period, createdAt: now)
        let row = try XCTUnwrap(CardHistoryService().rows(from: model.historyEntries, cardID: card.id, now: now).first)
        XCTAssertEqual(row.displayedAmount, -1_000)
        XCTAssertTrue(row.transfers.isEmpty)
        XCTAssertEqual(row.categoryName, ExpenseCategoryType.wants.localizedName())
        XCTAssertEqual(row.previousOverrunCoverage, 0)
    }

    func testExpenseHistoryDistinguishesFundingOfEarlierDebtFromCurrentExpense() throws {
        var initial = makeTestBudgetState()
        initial.wants.availableAmount = -500
        initial.essentials.availableAmount = 1_000
        initial.finance.accounts = []
        let card = ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart")
        initial.wants.cards = [card]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.registerExpense(category: .wants, cardID: card.id, amount: 100,
                                  for: initial.period, createdAt: now)
        let row = try XCTUnwrap(CardHistoryService().rows(from: model.historyEntries, cardID: card.id, now: now).first)
        XCTAssertEqual(row.amount, -100)
        XCTAssertEqual(row.displayedAmount, 0)
        XCTAssertEqual(row.transfers.map(\.amount), [600])
        XCTAssertEqual(row.previousOverrunCoverage, 500)
    }

    func testExpenseHistoryKeepsPartiallyUncoveredAmountAndNamesCompletedGoal() throws {
        var initial = makeTestBudgetState()
        initial.essentials.availableAmount = 500
        initial.wants.availableAmount = 100
        let foodID = initial.essentials.cards[0].id
        let goal = FinanceAccountState(kind: .goal, name: "Моя машина", iconName: "target",
                                       balanceAmount: 500, targetAmount: 500)
        initial.finance.accounts = [goal]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.registerExpense(category: .essentials, cardID: foodID, amount: 800,
                                  for: initial.period, createdAt: now)
        try model.completeGoal(accountID: goal.id, for: initial.period, createdAt: now)
        let saved = try XCTUnwrap(model.state)
        XCTAssertTrue(saved.finance.accounts.isEmpty)
        let reloaded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(saved))
        let row = try XCTUnwrap(CardHistoryService().rows(from: reloaded.history,
            cardID: foodID, now: now, language: .russian, financeAccounts: reloaded.finance.accounts).first)
        XCTAssertEqual(row.displayedAmount, -500)
        XCTAssertEqual(row.transfers.map(\.sourceName), [ExpenseCategoryType.wants.localizedName(language: .russian), goal.name])
        XCTAssertEqual(row.transfers.map(\.amount), [100, 200])

        var partial = initial
        partial.finance.accounts = []
        let partialModel = AppBudgetViewModel(store: BudgetTestStore(state: partial))
        try partialModel.registerExpense(category: .essentials, cardID: foodID, amount: 800,
                                         for: initial.period, createdAt: now)
        let partialRow = try XCTUnwrap(CardHistoryService().rows(from: partialModel.historyEntries,
            cardID: foodID, now: now).first)
        XCTAssertEqual(partialRow.displayedAmount, -700, "500 own cash plus 200 uncovered debt")
        XCTAssertEqual(partialRow.transfers.map(\.amount), [100])
        XCTAssertEqual(partialRow.previousOverrunCoverage, 0)
    }

    func testFinanceDepositDoesNotShowPreviousOverrunNote() {
        let row = CardHistoryRow(id: UUID(), createdAt: Date(), title: "Deposit", amount: 100, currencyCode: "UAH")
        XCTAssertEqual(row.displayedAmount, 100)
        XCTAssertEqual(row.previousOverrunCoverage, 0)
    }

    func testAutomaticCoverageKeepsVisibleOverrunAndShowsOnlyCarriedDebtNextMonth() throws {
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: 2026, month: 9)
        state.essentials.availableAmount = 2_000
        state.wants.availableAmount = 500
        let card = ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart")
        state.wants.cards = [card]
        let engine = CoreBudgetEngine()
        try engine.registerExpense(category: .wants, cardID: card.id, amount: 1_000, for: state.period, in: &state)
        let covered = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: state)
            .categoryAllocations.first { $0.type == .wants })
        XCTAssertEqual(covered.allocatedAmount, 500)
        XCTAssertEqual(covered.remainingAmount, -500)
        XCTAssertEqual(covered.availableAmount, 0)
        let header = CategoryHeaderView(category: covered, currencyCode: "UAH",
            isExpanded: false, isInteractive: true, onTap: {})
        XCTAssertEqual(header.remainingTitle, AppLocalization.text("Over limit"))
        var debt = state
        debt.essentials.availableAmount = 0
        try engine.registerExpense(category: .wants, cardID: card.id, amount: 300, for: debt.period, in: &debt)
        engine.rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 10), in: &debt)
        let carried = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: debt)
            .categoryAllocations.first { $0.type == .wants })
        XCTAssertEqual(carried.allocatedAmount, -300)
        XCTAssertEqual(carried.remainingAmount, -300)
        XCTAssertEqual(carried.monthlyExpenseAmount, 0)
        let root = VStack(spacing: 20) {
            ForEach(Array([covered, carried].enumerated()), id: \.offset) { _, category in
                CategoryHeaderView(category: category, currencyCode: "UAH", isExpanded: false,
                    isInteractive: true, onTap: {})
                    .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12))
            }
        }.padding(16).background(AppTheme.appBackground)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Covered monthly overrun and carried uncovered debt"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTwoLineCategoryHeaderRendersLargeAmountsInBothStates() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 99_000_000
        state.essentials.cards[0].periodSpentAmount = 99_000_000
        state.wants.availableAmount = -99_000_000
        state.wants.cards = [
            ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart", periodSpentAmount: 99_000_000)
        ]
        let categories = AppBudgetPresentationAdapter.distribution(from: state)
            .categoryAllocations.filter { $0.budgetBehavior == .sharedPool }
        let root = VStack(spacing: 12) {
            ForEach(categories) { category in
                ForEach([false, true], id: \.self) { isExpanded in
                    CategoryHeaderView(category: category, currencyCode: "UAH", isExpanded: isExpanded,
                        isInteractive: true, onTap: {})
                        .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }.padding(16).background(AppTheme.appBackground)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Two-line category headers with 99 million"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testExpenseCardMenuPermissionsAndNarrowLayout() {
        let card = ExpenseCardState(kind: .custom, name: "Custom", iconName: "star")
        XCTAssertEqual(ExpenseCardAction.options(for: card), [.hide, .icon, .rename, .delete])
        let required = ExpenseCardState(kind: .food, name: "Food", iconName: "fork.knife")
        XCTAssertEqual(ExpenseCardAction.options(for: required), [])
        let optional = ExpenseCardState(kind: .sport, name: "Sport", iconName: "figure.run")
        XCTAssertEqual(ExpenseCardAction.options(for: optional), [.hide])
        let root = CardManagementActionsView(card: card) { _ in }
            .padding(16)
            .background(AppTheme.appBackground)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 220))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.view.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Expense card menu"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(host.view.bounds.width, 320, accuracy: 0.01)
    }

    func testScheduledExpenseEditorAndListRender() throws {
        var state = makeTestBudgetState()
        let id = try XCTUnwrap(state.essentials.cards.first?.id)
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: Date()))
        for empty in [true, false] {
            if !empty {
                state.scheduledExpenses = [
                    ScheduledExpense(cardID: id, amount: 75.50, date: tomorrow, hour: 10, frequency: .weekly),
                    ScheduledExpense(cardID: id, amount: 250, date: tomorrow, hour: 20, frequency: .monthly)
                ]
            }
            let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
            let root = Group {
                if empty {
                    NavigationStack {
                        ScheduleEditor(model: model, cardID: id, currencyCode: "UAH", amount: 12345.67)
                    }
                } else {
                    ScheduledExpensesView(model: model, cardID: id, currencyCode: "UAH") { _ in }
                }
            }
                .environment(\.colorScheme, .dark)
                .tint(AppTheme.accent)
            let host = UIHostingController(rootView: root)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 800))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            host.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = empty ? "Schedule editor" : "Schedule list"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertEqual(host.view.bounds.width, 375, accuracy: 0.01)
            XCTAssertEqual(model.state, state)
        }
    }

    func testReorderStartsWithOnlyTheTouchedCardMeasured() {
        let ids = (0..<20).map { _ in UUID() }
        var session = CardReorderSession()
        let frame = CGRect(x: 10, y: 6, width: 100, height: 110)
        XCTAssertTrue(session.begin(cardID: ids[0], order: ids, frames: [ids[0]: frame]))
        XCTAssertEqual(session.phase, .dragging)
        XCTAssertEqual(session.previewOrder, ids)
        XCTAssertEqual(session.origin, frame)
    }

    func testReorderAfterAddingCustomCardWorksWithUnmeasuredOffscreenCards() throws {
        var state = makeTestBudgetState()
        state.wants.cards = (0..<6).map {
            ExpenseCardState(kind: .custom, name: "Existing \($0)", iconName: "star")
        }
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let newID = try model.addCustomSubcategory(categoryType: .wants, name: "New", iconName: "book.fill")
        let ids = model.orderedCardIDs(in: .wants)
        let target = try XCTUnwrap(ids.first { $0 != newID })
        var session = CardReorderSession()
        XCTAssertTrue(session.begin(cardID: newID, order: ids, frames: [
            target: CGRect(x: 0, y: 0, width: 100, height: 110),
            newID: CGRect(x: 108, y: 0, width: 100, height: 110)
        ]))
        let translation = CGSize(width: -108, height: 0)
        session.update(translation: translation)
        let move = try XCTUnwrap(session.finish(translation: translation, cancelled: false))
        XCTAssertEqual(move, CardReorderSession.Move(cardID: newID, targetID: target))
        XCTAssertEqual(session.phase, .settling)
        XCTAssertTrue(session.isActive)
        XCTAssertEqual(session.previewOrder.first, newID)
        XCTAssertNotEqual(session.previewOrder, ids)
        let before = try XCTUnwrap(model.state)
        try model.moveCard(move.cardID, to: move.targetID, in: .wants)
        XCTAssertEqual(model.orderedCardIDs(in: .wants), session.previewOrder)
        XCTAssertEqual(model.state?.wants, before.wants)
        XCTAssertEqual(model.state?.finance, before.finance)
        XCTAssertEqual(model.state?.history, before.history)
    }

    func testReorderUsesRealSlotIndicesWhenEarlierRowsAreNotMeasured() throws {
        let ids = (0..<6).map { _ in UUID() }
        var session = CardReorderSession()
        XCTAssertTrue(session.begin(cardID: ids[5], order: ids, frames: [
            ids[4]: CGRect(x: 0, y: 118, width: 100, height: 110),
            ids[5]: CGRect(x: 108, y: 118, width: 100, height: 110)
        ]))
        let translation = CGSize(width: -108, height: 0)
        session.update(translation: translation)
        XCTAssertEqual(session.previewOrder, Array(ids.prefix(4)) + [ids[5], ids[4]])
        let move = try XCTUnwrap(session.finish(translation: translation, cancelled: false))
        XCTAssertEqual(move.targetID, ids[4])
        XCTAssertEqual(session.landingFrame, CGRect(x: 0, y: 118, width: 100, height: 110))
        session.rollback()
        XCTAssertTrue(session.isActive)
        XCTAssertEqual(session.previewOrder, ids)
        XCTAssertEqual(session.landingFrame, session.origin)
        session.reset()
        XCTAssertFalse(session.isActive)
    }

    func testReorderCancellationAndOutsideDropReturnToOriginalSlotWithoutSaving() {
        let ids = [UUID(), UUID()]
        for cancelled in [true, false] {
            var session = CardReorderSession()
            let origin = CGRect(x: 0, y: 0, width: 100, height: 110)
            XCTAssertTrue(session.begin(cardID: ids[0], order: ids, frames: [
                ids[0]: origin, ids[1]: CGRect(x: 108, y: 0, width: 100, height: 110)
            ]))
            session.update(translation: CGSize(width: 108, height: 0))
            XCTAssertEqual(session.previewOrder, ids.reversed())
            let release = cancelled ? CGSize(width: 108, height: 0) : CGSize(width: 1_000, height: 0)
            XCTAssertNil(session.finish(translation: release, cancelled: cancelled))
            XCTAssertEqual(session.phase, .settling)
            XCTAssertEqual(session.previewOrder, ids)
            XCTAssertEqual(session.landingFrame, origin)
        }
    }

    func testReorderIgnoresMissingOrInvalidSourceGeometryAndCanStartNextAttempt() {
        let id = UUID()
        var session = CardReorderSession()
        XCTAssertFalse(session.begin(cardID: id, order: [id], frames: [:]))
        XCTAssertFalse(session.begin(cardID: id, order: [id], frames: [id: .zero]))
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(session.begin(cardID: id, order: [id], frames: [
            id: CGRect(x: 0, y: 0, width: 100, height: 110)
        ]))
    }

    func testHoldOnlyEndsAnAcceptedDragAndRestoresScrolling() {
        var accepted = false
        var endings: [Bool] = []
        var translations: [CGSize] = []
        let surface = CardTouchSurface(onTap: {}, onBegin: { accepted },
            onMove: { translations.append($0) }, onEnd: { endings.append($0) })
        let coordinator = surface.makeCoordinator()
        let scroll = UIScrollView()
        let touch = UIView()
        scroll.addSubview(touch)
        let gesture = ReorderTestHoldGesture(target: nil, action: nil)
        touch.addGestureRecognizer(gesture)

        gesture.testState = .failed
        coordinator.hold(gesture)
        XCTAssertTrue(endings.isEmpty)
        gesture.testState = .began
        coordinator.hold(gesture)
        gesture.testState = .ended
        coordinator.hold(gesture)
        XCTAssertTrue(endings.isEmpty)
        XCTAssertTrue(scroll.isScrollEnabled)

        accepted = true
        gesture.testLocation = CGPoint(x: 10, y: 20)
        gesture.testState = .began
        coordinator.hold(gesture)
        XCTAssertFalse(scroll.isScrollEnabled)
        XCTAssertTrue(coordinator.gestureRecognizer(gesture,
            shouldRecognizeSimultaneouslyWith: scroll.panGestureRecognizer))
        gesture.testLocation = CGPoint(x: 40, y: 60)
        gesture.testState = .changed
        coordinator.hold(gesture)
        gesture.testState = .ended
        coordinator.hold(gesture)
        XCTAssertEqual(translations.last, CGSize(width: 30, height: 40))
        XCTAssertEqual(endings, [false])
        XCTAssertTrue(scroll.isScrollEnabled)
        gesture.testState = .failed
        coordinator.hold(gesture)
        XCTAssertEqual(endings, [false])

        gesture.testState = .began
        coordinator.hold(gesture)
        coordinator.cancelActiveHold()
        XCTAssertEqual(endings, [false, true])
        XCTAssertTrue(scroll.isScrollEnabled)
    }

    func testLazyGridHoldWorksImmediatelyAfterAddingCardWithOffscreenCells() async throws {
        var state = makeTestBudgetState()
        state.wants.cards = (0..<60).map {
            ExpenseCardState(kind: .custom, name: "Card \($0)", iconName: "book.fill")
        }
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        _ = try model.addCustomSubcategory(categoryType: .wants, name: "New", iconName: "books.vertical.fill")
        let category = try XCTUnwrap(model.distribution.categoryAllocations.first { $0.type == .wants })
        let ids = model.orderedCardIDs(in: .wants)
        let moved = expectation(description: "Hold starts and drop requests reordering")
        let root = ScrollView {
            CategoryExpandedContentView(category: category, currencyCode: "UAH",
                showsAddSubcategoryButton: true, canAddSubcategory: true,
                onSubcategoryTap: { _ in }, orderedCardIDs: ids,
                onMoveCard: { source, target in
                    XCTAssertEqual(source, ids[0])
                    XCTAssertEqual(target, ids[1])
                    moved.fulfill()
                    return false
                }, onAddTap: {})
        }.background(AppTheme.appBackground)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 360, height: 300))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        func descendants(_ view: UIView) -> [UIView] {
            view.subviews.flatMap { [$0] + descendants($0) }
        }
        let surfaces = descendants(host.view).filter { view in
            view.gestureRecognizers?.contains {
                ($0 as? UILongPressGestureRecognizer)?.minimumPressDuration == 0.35
            } == true
        }.sorted { left, right in
            let a = left.convert(left.bounds, to: window)
            let b = right.convert(right.bounds, to: window)
            return abs(a.minY - b.minY) > 1 ? a.minY < b.minY : a.minX < b.minX
        }
        XCTAssertLessThan(surfaces.count, ids.count)
        XCTAssertGreaterThanOrEqual(surfaces.count, 2)
        let first = try XCTUnwrap(surfaces.first)
        let second = try XCTUnwrap(surfaces.dropFirst().first)
        let hold = try XCTUnwrap(first.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first)
        let coordinator = try XCTUnwrap(hold.delegate as? CardTouchSurface.Coordinator)
        let firstFrame = first.convert(first.bounds, to: window)
        let secondFrame = second.convert(second.bounds, to: window)
        let gesture = ReorderTestHoldGesture(target: nil, action: nil)
        first.addGestureRecognizer(gesture)
        gesture.testLocation = CGPoint(x: firstFrame.midX, y: firstFrame.midY)
        gesture.testState = .began
        coordinator.hold(gesture)
        gesture.testLocation = CGPoint(x: secondFrame.midX, y: secondFrame.midY)
        gesture.testState = .changed
        coordinator.hold(gesture)
        gesture.testState = .ended
        coordinator.hold(gesture)
        await fulfillment(of: [moved], timeout: 2)
    }

    func testSwitchingDisplayModeCancelsDragWithoutSavingOrChangingMoney() async throws {
        var state = makeTestBudgetState()
        state.wants.cards = (0..<6).map {
            ExpenseCardState(kind: .custom, name: "Card \($0)", iconName: "book.fill")
        }
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let category = try XCTUnwrap(model.distribution.categoryAllocations.first { $0.type == .wants })
        let order = ReorderTestOrder(ids: state.wants.cards.map(\.id))
        let root = ReorderTestGrid(category: category, order: order, onMove: { _, _ in
            XCTFail("Changing layout must not save a drag")
            return false
        }).environment(\.dynamicTypeSize, .large)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 360, height: 500))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        func descendants(_ view: UIView) -> [UIView] {
            view.subviews.flatMap { [$0] + descendants($0) }
        }
        let identifier = "category.card.\(order.ids[0].uuidString)"
        let first = try XCTUnwrap(descendants(host.view).first { $0.accessibilityIdentifier == identifier })
        let hold = try XCTUnwrap(first.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first)
        let coordinator = try XCTUnwrap(hold.delegate as? CardTouchSurface.Coordinator)
        let frame = first.convert(first.bounds, to: window)
        let gesture = ReorderTestHoldGesture(target: nil, action: nil)
        first.addGestureRecognizer(gesture)
        gesture.testLocation = CGPoint(x: frame.midX, y: frame.midY)
        gesture.testState = .began
        coordinator.hold(gesture)
        order.mode = .compact
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        gesture.testState = .ended
        coordinator.hold(gesture)
        try await Task.sleep(for: .milliseconds(100))
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Display mode changed during card hold"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(order.mode, .compact)
        XCTAssertEqual(order.ids, state.wants.cards.map(\.id))
        XCTAssertEqual(model.state, state)
        let frames = try order.ids.prefix(4).map { id in
            let view = try XCTUnwrap(descendants(host.view).first {
                $0.accessibilityIdentifier == "category.card.\(id.uuidString)"
            })
            return view.convert(view.bounds, to: window)
        }
        XCTAssertEqual(frames.count, 4)
        for frame in frames {
            XCTAssertEqual(frame.minY, frames[0].minY, accuracy: 1)
            XCTAssertEqual(frame.width, (360 - 20 - 18) / 4, accuracy: 1)
        }
    }

    func testDroppedCardKeepsItsDestinationWhilePersistenceIsDelayed() async throws {
        var state = makeTestBudgetState()
        state.wants.cards = (0..<6).map {
            ExpenseCardState(kind: .custom, name: "Card \($0)", iconName: "book.fill")
        }
        let category = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: state)
            .categoryAllocations.first { $0.type == .wants })
        let order = ReorderTestOrder(ids: state.wants.cards.map(\.id))
        let initialOrder = order.ids
        var saveContinuation: CheckedContinuation<Void, Never>?
        let saving = expectation(description: "Drop awaits persistence")
        let root = ReorderTestGrid(category: category, order: order, onMove: { source, target in
            await withCheckedContinuation { continuation in
                saveContinuation = continuation
                saving.fulfill()
            }
            var ids = order.ids
            let from = ids.firstIndex(of: source)!
            let to = ids.firstIndex(of: target)!
            ids.remove(at: from)
            ids.insert(source, at: to)
            order.ids = ids
            return true
        })
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 360, height: 500))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            saveContinuation?.resume()
            window.isHidden = true
        }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        func descendants(_ view: UIView) -> [UIView] {
            view.subviews.flatMap { [$0] + descendants($0) }
        }
        let surfaces = descendants(host.view).filter { view in
            view.gestureRecognizers?.contains {
                ($0 as? UILongPressGestureRecognizer)?.minimumPressDuration == 0.35
            } == true
        }.sorted { left, right in
            let a = left.convert(left.bounds, to: window)
            let b = right.convert(right.bounds, to: window)
            return abs(a.minY - b.minY) > 1 ? a.minY < b.minY : a.minX < b.minX
        }
        let first = try XCTUnwrap(surfaces.first)
        let second = try XCTUnwrap(surfaces.dropFirst().first)
        let hold = try XCTUnwrap(first.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first)
        let coordinator = try XCTUnwrap(hold.delegate as? CardTouchSurface.Coordinator)
        let sourceFrame = first.convert(first.bounds, to: window)
        let targetFrame = second.convert(second.bounds, to: window)
        let gesture = ReorderTestHoldGesture(target: nil, action: nil)
        first.addGestureRecognizer(gesture)
        gesture.testLocation = CGPoint(x: sourceFrame.midX, y: sourceFrame.midY)
        gesture.testState = .began
        coordinator.hold(gesture)
        try await Task.sleep(for: .milliseconds(80))
        gesture.testLocation = CGPoint(x: targetFrame.midX + 12, y: targetFrame.midY + 8)
        gesture.testState = .changed
        coordinator.hold(gesture)
        try await Task.sleep(for: .milliseconds(80))
        gesture.testState = .ended
        coordinator.hold(gesture)
        await fulfillment(of: [saving], timeout: 2)
        try await Task.sleep(for: .milliseconds(650))
        host.view.layoutIfNeeded()
        XCTAssertEqual(order.ids, initialOrder)
        let identifier = "category.card.\(initialOrder[0].uuidString)"
        let landingSurface = try XCTUnwrap(descendants(host.view).first { $0.accessibilityIdentifier == identifier })
        let renderer = UIGraphicsImageRenderer(bounds: host.view.bounds)
        let image = renderer.image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Reorder while persistence is pending"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(landingSurface.convert(landingSurface.bounds, to: window).midX, targetFrame.midX, accuracy: 1)

        saveContinuation?.resume()
        saveContinuation = nil
        try await Task.sleep(for: .milliseconds(100))
        host.view.layoutIfNeeded()
        XCTAssertEqual(Array(order.ids.prefix(2)), [initialOrder[1], initialOrder[0]])
        let savedSurface = try XCTUnwrap(descendants(host.view).first { $0.accessibilityIdentifier == identifier })
        XCTAssertEqual(savedSurface.convert(savedSurface.bounds, to: window).midX, targetFrame.midX, accuracy: 1)
    }

    func testCustomCardIconsIncludeBooksAndLibraryAndAllSymbolsRender() {
        let symbols = SubcategoryIconCatalog.selectableSymbols
        XCTAssertTrue(symbols.contains("book.fill"))
        XCTAssertTrue(symbols.contains("books.vertical.fill"))
        XCTAssertGreaterThanOrEqual(symbols.count, 70)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        for symbol in symbols {
            XCTAssertNotNil(UIImage(systemName: symbol), "Unavailable symbol: \(symbol)")
            XCTAssertEqual(SubcategoryIconCatalog.normalized(symbol), symbol)
        }
    }

    func testCustomCardPreservesBookAndLibraryIconsAfterSavingAndEditing() throws {
        let model = AppBudgetViewModel(store: BudgetTestStore(state: makeTestBudgetState()))
        let id = try model.addCustomSubcategory(categoryType: .wants, name: "Reading", iconName: "book.fill")
        var state = try XCTUnwrap(model.state)
        XCTAssertEqual(state.wants.cards.first { $0.id == id }?.iconName, "book.fill")
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.wants.cards.first { $0.id == id }?.iconName, "book.fill")
        try model.updateExpenseCard(category: .wants, id: id, name: "Library", icon: "books.vertical.fill")
        state = try XCTUnwrap(model.state)
        XCTAssertEqual(state.wants.cards.first { $0.id == id }?.iconName, "books.vertical.fill")
    }

    func testOnboardingFinancialGoalsRendersEmptyAndMultipleGoalsAtNarrowWidth() {
        let cases: [[StartGoalInput]] = [[], [
            StartGoalInput(name: "Apartment", targetAmount: 2_000_000),
            StartGoalInput(name: "Car", targetAmount: 750_000)
        ]]
        for goals in cases {
            let root = OnboardingFinancialGoalsView(goals: goals, currencyCode: "UAH", onAddGoal: {})
                .padding(16)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(AppTheme.appBackground)
            let host = UIHostingController(rootView: root)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.view.layoutIfNeeded()
            XCTAssertEqual(host.view.bounds.width, 320, accuracy: 0.01)
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = goals.isEmpty ? "Onboarding without goals" : "Onboarding with multiple goals"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testIncomeDraftCancelDiscardsAmount() {
        var draft = IncomeEntryDraft()
        draft.show()
        draft.amountInput = "1250"
        XCTAssertEqual(draft.submissionAmount, 1_250)

        draft.cancel()
        XCTAssertFalse(draft.isVisible)
        XCTAssertTrue(draft.amountInput.isEmpty)
        XCTAssertNil(draft.submissionAmount)

        draft.show()
        XCTAssertTrue(draft.isVisible)
        XCTAssertTrue(draft.amountInput.isEmpty)
        XCTAssertFalse(draft.canSubmit)
    }

    func testIncomeDraftRejectsInvalidAmountsAndKeepsInputWhenShownAgain() {
        var draft = IncomeEntryDraft()
        draft.show()
        for input in ["", "0", "-10", "12a3", "1000000001"] {
            draft.amountInput = input
            XCTAssertFalse(draft.canSubmit, input)
            XCTAssertNil(draft.submissionAmount, input)
        }
        draft.amountInput = "1250"
        draft.show()
        XCTAssertEqual(draft.amountInput, "1250")
        XCTAssertTrue(draft.canSubmit)
        XCTAssertEqual(draft.submissionAmount, 1_250)
        draft.amountInput = "1500"
        XCTAssertEqual(draft.submissionAmount, 1_500)
    }

    func testIncomeDraftClearingDoesNotSubmitOrCloseInput() {
        var draft = IncomeEntryDraft()
        draft.show()
        draft.amountInput = "100"
        draft.amountInput = ""
        XCTAssertTrue(draft.isVisible)
        XCTAssertFalse(draft.canSubmit)
        XCTAssertNil(draft.submissionAmount)
    }

    func testIncomePanelRendersSharedAmountCardAndKeypadAtNarrowWidth() {
        var draft = IncomeEntryDraft()
        draft.show()
        draft.amountInput = "1250"
        let root = IncomeEntryPanelView(
            draft: .constant(draft), currencyCode: "UAH", onSubmit: {}, onCancel: {}
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AppTheme.appBackground)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.view.layoutIfNeeded()
        XCTAssertEqual(host.view.bounds.width, 320, accuracy: 0.01)
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Income amount card with cancel and deposit"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDashboardMonthsRunFromOlderOnLeftToNewerOnRightAcrossYears() {
        var state = makeTestBudgetState()
        let october = BudgetPeriod(year: 2026, month: 10)
        let december = BudgetPeriod(year: 2026, month: 12)
        let january = BudgetPeriod(year: 2027, month: 1)
        state.period = january
        state.monthlySnapshots = [dashboardSnapshot(december), dashboardSnapshot(october)]
        let timeline = DashboardMonthTimeline(state: state)

        XCTAssertEqual(timeline.summaries.map(\.period), [october, december, january])
        XCTAssertEqual(timeline.neighbor(of: january, offset: -1), december)
        XCTAssertEqual(timeline.neighbor(of: december, offset: -1), october)
        XCTAssertEqual(timeline.neighbor(of: december, offset: 1), january)
        XCTAssertNil(timeline.neighbor(of: october, offset: -1))
        XCTAssertNil(timeline.neighbor(of: january, offset: 1))
        XCTAssertNil(timeline.summary(for: BudgetPeriod(year: 2026, month: 11)))
    }

    func testDashboardKeepsSnapshotValuesAndUsesLiveValuesForCurrentMonth() throws {
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: 2026, month: 10)
        state.periodOpeningAmount = 200
        state.periodIncomeAmount = 300
        let previous = BudgetPeriod(year: 2026, month: 9)
        state.monthlySnapshots = [dashboardSnapshot(previous)]
        let originalState = state
        let timeline = DashboardMonthTimeline(state: state)
        let archive = try XCTUnwrap(timeline.summary(for: previous))

        XCTAssertEqual(archive.openingAmount, 100)
        XCTAssertEqual(archive.incomeAmount, 50)
        XCTAssertEqual(archive.expenseAmount, 25)
        XCTAssertEqual(archive.balanceAmount, 125)
        XCTAssertEqual(timeline.currentSummary.openingAmount, 200)
        XCTAssertEqual(timeline.currentSummary.incomeAmount, 300)
        XCTAssertEqual(timeline.currentSummary.expenseAmount, state.periodSpentAmount)
        XCTAssertEqual(timeline.currentSummary.balanceAmount, state.domesticRemainingAmount)
        XCTAssertEqual(state, originalState)
    }

    func testDashboardShowsOnlyRealUniqueMonthsAndHasNoNeighborsWithoutArchive() {
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: 2026, month: 10)
        state.monthlySnapshots = []
        let singleMonth = DashboardMonthTimeline(state: state)
        XCTAssertEqual(singleMonth.summaries.count, 1)
        XCTAssertNil(singleMonth.neighbor(of: state.period, offset: -1))
        XCTAssertNil(singleMonth.neighbor(of: state.period, offset: 1))

        let previous = BudgetPeriod(year: 2026, month: 9)
        state.monthlySnapshots = [dashboardSnapshot(previous), dashboardSnapshot(previous),
            dashboardSnapshot(state.period), dashboardSnapshot(BudgetPeriod(year: 2026, month: 11))]
        let timeline = DashboardMonthTimeline(state: state)
        XCTAssertEqual(timeline.summaries.map(\.period), [previous, state.period])
        XCTAssertEqual(timeline.summaries.last, timeline.currentSummary)
    }

    func testDashboardExpandedSummaryUsesInteractiveNativePagingAtNarrowWidth() {
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: 2026, month: 10)
        state.monthlySnapshots = [dashboardSnapshot(BudgetPeriod(year: 2026, month: 8)),
                                 dashboardSnapshot(BudgetPeriod(year: 2026, month: 9))]
        let view = DashboardMonthSummaryView(
            timeline: DashboardMonthTimeline(state: state), currencyCode: "UAH",
            isExpanded: .constant(true),
            selectedPeriod: .constant(BudgetPeriod(year: 2026, month: 9))
        )
        let host = UIHostingController(rootView: view.background(AppTheme.appBackground))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 240, height: 220))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.view.layoutIfNeeded()

        func descendants(_ view: UIView) -> [UIView] {
            view.subviews.flatMap { [$0] + descendants($0) }
        }
        let pagers = descendants(host.view).compactMap { $0 as? UIScrollView }
            .filter(\.isPagingEnabled)
        XCTAssertFalse(pagers.isEmpty)
        XCTAssertTrue(pagers.allSatisfy { $0.isScrollEnabled && $0.panGestureRecognizer.isEnabled })
        XCTAssertTrue(pagers.allSatisfy { $0.bounds.width > 0 && $0.bounds.width <= 240 })

        let cases: [(String, [BudgetMonthlySnapshot], BudgetPeriod)] = [
            ("Both neighbors", state.monthlySnapshots, BudgetPeriod(year: 2026, month: 9)),
            ("Previous only", state.monthlySnapshots, state.period),
            ("Next only", state.monthlySnapshots, BudgetPeriod(year: 2026, month: 8)),
            ("No neighbors", [], state.period)
        ]
        for (name, snapshots, period) in cases {
            state.monthlySnapshots = snapshots
            host.rootView = DashboardMonthSummaryView(
                timeline: DashboardMonthTimeline(state: state), currencyCode: "UAH",
                isExpanded: .constant(true), selectedPeriod: .constant(period)
            ).background(AppTheme.appBackground)
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "Dashboard centered month - \(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private func dashboardSnapshot(_ period: BudgetPeriod) -> BudgetMonthlySnapshot {
        BudgetMonthlySnapshot(period: period, openingAmount: 100, incomeAmount: 50,
                              expenseAmount: 25, closingAmount: 125)
    }

    func testLocalizedHistoryPreservesUserSnapshotsMoneyAndStoredState() throws {
        var state = makeTestBudgetState()
        let food = ExpenseCardState(kind: .food, name: "Питание", iconName: "fork.knife")
        let custom = ExpenseCardState(kind: .custom, name: "Питание", iconName: "star")
        let fund = FinanceAccountState(kind: .emergencyFund, name: "Подушка", iconName: "shield", targetAmount: 1_000)
        let goal = FinanceAccountState(kind: .goal, name: "Подушка", iconName: "target", balanceAmount: 100, targetAmount: 200)
        let foodIndex = try XCTUnwrap(state.essentials.cards.firstIndex { $0.kind == .food })
        state.essentials.cards[foodIndex] = food
        state.wants.cards = [custom]
        state.finance.accounts = [fund, goal]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let now = Date()
        try model.registerExpense(category: .essentials, cardID: food.id, amount: 20, for: state.period, createdAt: now)
        try model.registerExpense(category: .wants, cardID: custom.id, amount: 30, for: state.period, createdAt: now)
        try model.performFinanceOperation(.depositEmergencyFund(accountID: fund.id, amount: 50), for: state.period, createdAt: now)
        try model.completeGoal(accountID: goal.id, for: state.period, createdAt: now)
        var saved = try XCTUnwrap(model.state)
        // The live name changed, but a user-entered history snapshot must not.
        saved.wants.cards[0].name = "Другое имя"
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(saved))
        for language in AppLanguage.allCases {
            let events = AppBudgetPresentationAdapter.historyEvents(from: decoded, language: language)
            XCTAssertEqual(events.first { $0.subcategoryID == food.id }?.subcategoryNameSnapshot,
                           SystemSubcategoryKey.food.localizedName(language: language))
            XCTAssertEqual(events.first { $0.subcategoryID == custom.id }?.subcategoryNameSnapshot, "Питание")
            XCTAssertEqual(events.first { $0.subcategoryID == goal.id }?.subcategoryNameSnapshot, "Подушка")
            XCTAssertEqual(events.first { $0.subcategoryID == fund.id }?.subcategoryNameSnapshot,
                           SystemSubcategoryKey.emergencyFund.localizedName(language: language))
            XCTAssertEqual(events.first { $0.subcategoryID == fund.id }?.counterpartyNameSnapshot,
                           AppLocalization.text("Manual emergency fund deposit", language: language))
            let summary = BudgetStatisticsService().buildSummary(from: events)
            XCTAssertEqual(summary.totalIncome, 50)
            // The two expenses have already used 50 from the goal. Completing
            // it consumes only its remaining 50, not its original 100 again.
            XCTAssertEqual(summary.totalExpense, 100)
            XCTAssertEqual(decoded, saved)
            let rows = CardHistoryService().rows(from: decoded.history, cardID: food.id, now: now, language: language)
            XCTAssertEqual(rows.first?.title, AppLocalization.text("Expense", language: language))
            XCTAssertEqual(rows.first?.amount, -20)
        }
    }

    func testAllCardHistoryOperationTitlesAreLocalizedWithoutChangingValues() throws {
        var state = makeTestBudgetState()
        let account = FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote", balanceAmount: 100)
        state.finance.accounts = [account]
        var changed = state
        changed.finance.accounts[0].balanceAmount = 90
        let delta = try XCTUnwrap(AppBudgetOperationDelta(before: state, after: changed))
        let kinds: [AppBudgetHistoryKind] = [.emergencyFundDeposit, .emergencyFundWithdrawal, .income,
            .financeExpense, .redistribution, .currencyDeposit, .currencyWithdrawal, .currencySale,
            .goalDeposit, .goalWithdrawal, .goalCompletion, .savingsDeposit, .savingsWithdrawal,
            .savingsWithdrawalToFinance, .savingsWithdrawalToExpenses, .savingsWithdrawalExternal]
        let now = Date()
        for kind in kinds {
            let entry = AppBudgetHistoryEntry(createdAt: now, operation: AppBudgetHistoryOperation(
                kind: kind, amount: 10, currencyCode: "UAH", title: "Старое название", iconName: "star",
                accountID: account.id), undoDelta: delta)
            let russian = CardHistoryService().rows(from: [entry], cardID: account.id, now: now, language: .russian)
            let english = CardHistoryService().rows(from: [entry], cardID: account.id, now: now, language: .english)
            let ukrainian = CardHistoryService().rows(from: [entry], cardID: account.id, now: now, language: .ukrainian)
            XCTAssertEqual(english.first?.amount, -10)
            XCTAssertEqual(ukrainian.first?.amount, -10)
            XCTAssertEqual(english.first?.id, entry.id)
            XCTAssertNotEqual(english.first?.title, russian.first?.title, kind.rawValue)
            XCTAssertFalse(try XCTUnwrap(ukrainian.first?.title).isEmpty)
        }
    }

    func testExpenseFormValidatesAmountWithoutRequiringBudgetCoverage() {
        let id = UUID()
        let target = ExpenseTarget(id: id, category: .essentials)
        for balance in [100.0, 0, -100] {
            for (input, expected) in [("", false), ("0", false), ("0,01", true),
                ("200", true), ("1000000000", true), ("1000000001", false),
                ("-500", false), ("12a3", false), ("1,234.567", false), ("12.3456", false)] {
                var state = makeTestBudgetState()
                state.essentials.availableAmount = balance
                let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
                let form = ExpenseSheetView(model: model, target: target, currencyCode: "UAH",
                                            expenseInput: .constant(input), onCancel: {})
                XCTAssertEqual(form.canPay, expected, "Input: \(input); balance: \(balance)")
                XCTAssertEqual(form.customKeyboard.canPerformSecondary, expected)
                XCTAssertEqual(form.customKeyboard.secondaryTitle, AppLocalization.text("Schedule expense"))
                XCTAssertNotNil(form.customKeyboard.onSecondary)
            }
        }
    }

    func testCurrencyOperationsStayInCardHistoryButNotInGeneralStatistics() throws {
        for currencyCode in ["USD", "UAH"] {
            var state = makeTestBudgetState()
            let currency = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "banknote",
                balanceAmount: 100, currencyCode: currencyCode, exchangeRate: currencyCode == "USD" ? 42 : 1)
            state.finance.accounts = [currency]
            let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
            let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
            let now = Date()
            try budget.performFinanceOperation(.depositCurrency(accountID: currency.id, amount: 50), for: state.period, createdAt: now)
            try budget.performFinanceOperation(.withdrawCurrency(accountID: currency.id, amount: 20), for: state.period, createdAt: now)
            XCTAssertEqual(statistics.summary.operationCount, 0)
            XCTAssertEqual(statistics.summary.transferOperationsCount, 0)
            XCTAssertEqual(statistics.summary.totalIncome, 0)
            XCTAssertEqual(statistics.summary.totalExpense, 0)
            XCTAssertTrue(statistics.historySections.isEmpty)
            XCTAssertEqual(budget.state?.domesticRemainingAmount, state.domesticRemainingAmount)
            XCTAssertEqual(budget.historyEvents.count, 2)
            XCTAssertEqual(CardHistoryService().rows(from: budget.historyEntries, cardID: currency.id, now: now).count, 2)
            let direct = BudgetStatisticsService().buildSummary(from: budget.historyEvents)
            XCTAssertEqual(direct.operationCount, 0)
            XCTAssertEqual(direct.transferOperationsCount, 0)
            let saved = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(XCTUnwrap(budget.state)))
            let restored = AppBudgetViewModel(store: BudgetTestStore(state: saved))
            XCTAssertTrue(HistoryAndStatisticsViewModel(appBudgetViewModel: restored).historySections.isEmpty)
            XCTAssertEqual(CardHistoryService().rows(from: restored.historyEntries, cardID: currency.id, now: now).count, 2)
            try restored.undoHistoryEntry(id: XCTUnwrap(restored.historyEntries.first).id, now: now)
            XCTAssertEqual(restored.state?.finance.accounts.first?.balanceAmount, 150)
        }
    }

    func testCurrencyEntriesDoNotHideRealIncomeExpenseOrInternalTransfer() throws {
        var state = makeTestBudgetState()
        let currency = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "banknote", currencyCode: "USD", exchangeRate: 42)
        let savings = FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote")
        state.finance.accounts = [currency, savings]
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let now = Date()
        try budget.performFinanceOperation(.depositSavings(accountID: savings.id, amount: 100), for: state.period, createdAt: now)
        try budget.performFinanceOperation(.withdrawSavings(accountID: savings.id, amount: 50, destination: .expenseCategories), for: state.period, createdAt: now)
        try budget.registerExpense(category: .essentials, cardID: state.essentials.cards[0].id, amount: 10, for: state.period, createdAt: now)
        let before = BudgetStatisticsService().buildSummary(from: budget.historyEvents)
        try budget.performFinanceOperation(.depositCurrency(accountID: currency.id, amount: 500), for: state.period, createdAt: now)
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
        XCTAssertEqual(statistics.summary.totalIncome, 100)
        XCTAssertEqual(statistics.summary.totalExpense, 10)
        XCTAssertEqual(statistics.summary.operationCount, before.operationCount)
        XCTAssertEqual(statistics.summary.transferOperationsCount, before.transferOperationsCount)
        XCTAssertEqual(statistics.historySections.flatMap(\.events).count, 3)
        statistics.periodMode = .year
        XCTAssertEqual(statistics.summary.operationCount, 3)
        statistics.periodMode = .allTime
        XCTAssertEqual(statistics.summary.operationCount, 3)
    }

    func testMonthsWithoutHistoryRemainSelectableAfterRolloverAndReload() throws {
        let calendar = Calendar.current
        let now = Date()
        let start = try XCTUnwrap(calendar.date(byAdding: .month, value: -14, to: now))
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(date: start)
        state.periodOpeningAmount = 500
        state.essentials.availableAmount = 500
        state.essentials.periodOpeningAmount = 500
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        try budget.rolloverIfNeeded(to: BudgetPeriod(date: now))
        let encoded = try JSONEncoder().encode(XCTUnwrap(budget.state))
        let saved = try JSONDecoder().decode(AppBudgetState.self, from: encoded)
        let reloaded = AppBudgetViewModel(store: BudgetTestStore(state: saved))
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: reloaded)
        XCTAssertEqual(statistics.availableMonths.count, 15)
        XCTAssertEqual(statistics.availableMonths.last, HistoryMonthOption(year: state.period.year, month: state.period.month))
        XCTAssertEqual(Set(statistics.availableYears), Set(statistics.availableMonths.map(\.year)))
        for month in statistics.availableMonths {
            statistics.selectCalendarMonth(month)
            XCTAssertEqual(statistics.selectedMonth, month)
            XCTAssertTrue(statistics.historySections.isEmpty)
            XCTAssertEqual(statistics.summary.totalIncome, 0)
            XCTAssertEqual(statistics.summary.totalExpense, 0)
        }
        XCTAssertEqual(reloaded.state, saved)
        XCTAssertTrue(saved.monthlySnapshots.allSatisfy { $0.openingAmount == 500 && $0.closingAmount == 500 })
    }

    func testDeletingOnlyTransactionDoesNotRemoveBudgetStartMonth() throws {
        let calendar = Calendar.current
        let now = Date()
        let start = try XCTUnwrap(calendar.date(byAdding: .month, value: -2, to: now))
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(date: start)
        state.essentials.availableAmount = 100
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        try budget.rolloverIfNeeded(to: BudgetPeriod(date: now))
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
        let firstMonth = try XCTUnwrap(statistics.availableMonths.last)
        let card = try XCTUnwrap(state.essentials.cards.first)
        try budget.registerExpense(category: .essentials, cardID: card.id, amount: 20, for: BudgetPeriod(date: now), createdAt: now)
        XCTAssertEqual(statistics.summary.totalExpense, 20)
        try budget.undoHistoryEntry(id: XCTUnwrap(budget.historyEntries.first).id, now: now)
        XCTAssertEqual(statistics.availableMonths.count, 3)
        XCTAssertEqual(statistics.availableMonths.last, firstMonth)
        XCTAssertEqual(statistics.summary.totalExpense, 0)
        XCTAssertTrue(statistics.historySections.isEmpty)
        statistics.selectCalendarMonth(firstMonth)
        XCTAssertEqual(statistics.selectedMonth, firstMonth)
    }

    func testCalendarRangeUsesSavedBudgetWithoutEventsOrFuturePadding() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 10)))
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: 2025, month: 12)
        let service = BudgetStatisticsService(calendar: calendar)
        XCTAssertEqual(service.availableMonths(from: [], state: state, now: now), [
            HistoryMonthOption(year: 2026, month: 2),
            HistoryMonthOption(year: 2026, month: 1),
            HistoryMonthOption(year: 2025, month: 12)
        ])
        XCTAssertEqual(service.availableYears(from: [], state: state, now: now), [2026, 2025])
        XCTAssertEqual(service.availableMonths(from: [], now: now), [HistoryMonthOption(year: 2026, month: 2)])
        // A backwards device clock must not hide an already saved reporting month.
        state.monthlySnapshots = [.init(period: state.period, openingAmount: 50, incomeAmount: 0, expenseAmount: 0, closingAmount: 50)]
        state.period = BudgetPeriod(year: 2026, month: 3)
        XCTAssertEqual(service.availableMonths(from: [], state: state, now: now).first, HistoryMonthOption(year: 2026, month: 3))
    }

    func testCardReorderingPersistsWithoutChangingMoneyOrCoreOrder() throws {
        let state = makeTestBudgetState()
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        for category in ExpenseCategoryType.allCases {
            let ids = model.orderedCardIDs(in: category)
            guard ids.count > 1 else { continue }
            try model.moveCard(ids[0], to: ids[1], in: category)
            XCTAssertEqual(Array(model.orderedCardIDs(in: category).prefix(2)), [ids[1], ids[0]])
        }
        let updated = try XCTUnwrap(model.state)
        XCTAssertEqual(updated.essentials, state.essentials)
        XCTAssertEqual(updated.wants, state.wants)
        XCTAssertEqual(updated.finance, state.finance)
        XCTAssertEqual(updated.history, state.history)
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(updated))
        let restored = AppBudgetViewModel(store: BudgetTestStore(state: decoded))
        for category in ExpenseCategoryType.allCases {
            XCTAssertEqual(restored.orderedCardIDs(in: category), model.orderedCardIDs(in: category))
        }
        let before = model.state
        try model.moveCard(state.essentials.cards[0].id, to: UUID(), in: .wants)
        XCTAssertEqual(model.state, before)
    }

    func testCalendarScrollSelectionUpdatesSummaryAndHistoryTogether() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 1_000
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let card = try XCTUnwrap(state.essentials.cards.first)
        let now = Date()
        let earlier = try XCTUnwrap(Calendar.current.date(byAdding: .year, value: -1, to: now))
        for (date, amount) in [(earlier, 100.0), (now, 200.0)] {
            try budget.registerExpense(
                category: .essentials, cardID: card.id, amount: amount,
                for: state.period, createdAt: date
            )
        }
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
        XCTAssertEqual(statistics.summary.totalExpense, 200)
        let previousYear = Calendar.current.component(.year, from: earlier)
        statistics.selectCalendarYear(previousYear)
        XCTAssertEqual(statistics.selectedMonth?.year, previousYear)
        XCTAssertEqual(statistics.selectedMonth?.month, Calendar.current.component(.month, from: now))
        XCTAssertEqual(statistics.summary.totalExpense, 100)
        XCTAssertEqual(statistics.historySections.flatMap(\.events).count, 1)
        XCTAssertTrue(statistics.historySections.flatMap(\.events).allSatisfy {
            Calendar.current.component(.year, from: $0.createdAt) == previousYear
                && Calendar.current.component(.month, from: $0.createdAt) == statistics.selectedMonth?.month
        })

        let emptyMonth = try XCTUnwrap(statistics.monthsInSelectedYear.last)
        statistics.selectCalendarMonth(emptyMonth)
        if emptyMonth.month != Calendar.current.component(.month, from: earlier) {
            XCTAssertEqual(statistics.summary.totalExpense, 0)
            XCTAssertTrue(statistics.historySections.isEmpty)
        }

        statistics.selectCalendarYear(Calendar.current.component(.year, from: now))
        XCTAssertEqual(statistics.selectedMonth?.month, Calendar.current.component(.month, from: now))
        XCTAssertEqual(statistics.summary.totalExpense, 200)
        let selection = statistics.selectedMonth
        XCTAssertEqual(statistics.historySections.flatMap(\.events).map(\.amount), [200])
        statistics.selectCalendarYear(previousYear - 10)
        XCTAssertEqual(statistics.selectedMonth, selection)
    }

    func testYearResultsAggregateAllMonthsAndFollowSelectedYearWithoutResettingMode() throws {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date()) - 1
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 10_000
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let cardID = try XCTUnwrap(state.essentials.cards.first?.id)
        for (eventYear, month, income, expense) in [
            (year - 1, 12, 700.0, 70.0),
            (year, 1, 1_000.0, 100.0),
            (year, 3, 500.0, 200.0)
        ] {
            let date = try XCTUnwrap(calendar.date(from: DateComponents(
                year: eventYear, month: month, day: 15, hour: 12
            )))
            try budget.addIncome(income, for: state.period, createdAt: date)
            try budget.registerExpense(category: .essentials, cardID: cardID,
                                       amount: expense, for: state.period, createdAt: date)
        }
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
        let march = HistoryMonthOption(year: year, month: 3)
        statistics.selectCalendarMonth(march)
        XCTAssertEqual(statistics.summary.totalIncome, 500)
        XCTAssertEqual(statistics.summary.totalExpense, 200)

        statistics.periodMode = .year
        XCTAssertEqual(statistics.selectedYear, year)
        XCTAssertEqual(statistics.summary.totalIncome, 1_500)
        XCTAssertEqual(statistics.summary.totalExpense, 300)
        XCTAssertEqual(statistics.summary.netResult, 1_200)
        XCTAssertEqual(statistics.summary.incomeOperationsCount, 2)
        XCTAssertEqual(statistics.summary.expenseOperationsCount, 2)
        XCTAssertEqual(statistics.historySections.flatMap(\.events).count, 4)

        let annualSummary = statistics.summary
        let annualHistory = statistics.historySections
        let january = HistoryMonthOption(year: year, month: 1)
        statistics.selectCalendarMonth(january)
        XCTAssertEqual(statistics.periodMode, .year)
        XCTAssertEqual(statistics.selectedYear, year)
        XCTAssertEqual(statistics.selectedMonth, january)
        XCTAssertEqual(statistics.summary, annualSummary)
        XCTAssertEqual(statistics.historySections, annualHistory)

        statistics.periodMode = .month
        XCTAssertEqual(statistics.summary.totalIncome, 1_000)
        XCTAssertEqual(statistics.summary.totalExpense, 100)
        statistics.periodMode = .year

        statistics.selectCalendarYear(year - 1)
        XCTAssertEqual(statistics.periodMode, .year)
        XCTAssertEqual(statistics.selectedYear, year - 1)
        XCTAssertEqual(statistics.selectedMonth?.year, year - 1)
        XCTAssertEqual(statistics.summary.totalIncome, 700)
        XCTAssertEqual(statistics.summary.totalExpense, 70)
        XCTAssertEqual(statistics.summary.netResult, 630)
        XCTAssertTrue(statistics.historySections.flatMap(\.events).allSatisfy {
            calendar.component(.year, from: $0.createdAt) == year - 1
        })

        statistics.selectCalendarYear(year - 10)
        XCTAssertEqual(statistics.selectedYear, year - 1)
        XCTAssertEqual(statistics.summary.netResult, 630)
        statistics.selectCalendarMonth(march)
        XCTAssertEqual(statistics.periodMode, .year)
        XCTAssertEqual(statistics.selectedYear, year - 1)
        XCTAssertEqual(statistics.summary.netResult, 630)
        statistics.periodMode = .month
        statistics.selectCalendarMonth(march)
        XCTAssertEqual(statistics.periodMode, .month)
        XCTAssertEqual(statistics.selectedYear, year)
        XCTAssertEqual(statistics.summary.totalIncome, 500)
        XCTAssertEqual(statistics.summary.totalExpense, 200)
    }

    func testYearResultsAreZeroForSelectedYearWithoutTransactions() {
        let year = Calendar.current.component(.year, from: Date()) - 1
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: year, month: 1)
        let statistics = HistoryAndStatisticsViewModel(
            appBudgetViewModel: AppBudgetViewModel(store: BudgetTestStore(state: state))
        )
        statistics.periodMode = .year
        statistics.selectCalendarYear(year)
        XCTAssertEqual(statistics.periodMode, .year)
        XCTAssertEqual(statistics.selectedYear, year)
        XCTAssertEqual(statistics.summary, .empty)
        XCTAssertTrue(statistics.historySections.isEmpty)
    }

    func testFinanceCannotRegisterExpenseThroughSharedCardAPI() throws {
        let viewModel = makeViewModel()
        let before = try XCTUnwrap(viewModel.state)
        let targetID = try XCTUnwrap(before.finance.accounts.first?.id)
        for category in [SharedExpenseCategoryKind.essentials, .wants] {
            XCTAssertThrowsError(try viewModel.registerExpense(
                category: category, cardID: targetID, amount: 100, for: before.period)) {
                XCTAssertEqual($0 as? CoreBudgetEngineError, .cardNotFound)
            }
        }
        XCTAssertEqual(viewModel.state, before)
        XCTAssertTrue(viewModel.historyEntries.isEmpty)
    }

    func testSharedPoolExpenseHasNoInternalCardFundingIndicator() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 1_000
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let cardID = try XCTUnwrap(state.essentials.cards.first?.id)
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials, cardID: cardID, amount: 500, for: BudgetPeriod(date: Date())))
        let entries = BudgetHistoryPresentation.entries(from: viewModel.historyEvents)
        XCTAssertEqual(entries.count, 1)
        XCTAssertFalse(try XCTUnwrap(entries.first).hasInternalMovements)
    }

    func testExpenseCardHistoryContainsOnlyCurrentMonthOperationsForThatCard() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 1_000
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let first = try XCTUnwrap(state.essentials.cards.first)
        let second = try XCTUnwrap(state.essentials.cards.dropFirst().first)
        let now = Date()
        let previousMonth = Calendar.current.date(byAdding: .month, value: -1, to: now)!

        try viewModel.registerExpense(
            category: .essentials,
            cardID: first.id,
            amount: 100,
            for: state.period,
            createdAt: previousMonth
        )
        try viewModel.registerExpense(
            category: .essentials,
            cardID: second.id,
            amount: 200,
            for: state.period,
            createdAt: now
        )
        try viewModel.registerExpense(
            category: .essentials,
            cardID: first.id,
            amount: 300,
            for: state.period,
            createdAt: now
        )

        let rows = CardHistoryService().rows(
            from: viewModel.historyEntries,
            cardID: first.id,
            now: now
        )
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.title, AppLocalization.text("Expense"))
        XCTAssertEqual(rows.first?.amount, -300)
        XCTAssertEqual(rows.first?.currencyCode, "UAH")
    }

    func testStandaloneTransferIsNotMergedWithNearbyExpense() {
        let now = Date()
        let transfer = BudgetHistoryEvent(createdAt: now.addingTimeInterval(-0.1),
            type: .categoryReallocation, amount: 250, currencyCode: "UAH",
            categoryType: .savings, subcategoryNameSnapshot: "Цель")
        let expense = BudgetHistoryEvent(createdAt: now, type: .expense, amount: 500,
            currencyCode: "UAH", categoryType: .savings, subcategoryNameSnapshot: "Цель")
        let entries = BudgetHistoryPresentation.entries(from: [transfer, expense])
        XCTAssertEqual(entries.map { $0.event.id }, [expense.id, transfer.id])
        XCTAssertTrue(entries.allSatisfy { !$0.hasInternalMovements })
    }

    private func makeViewModel() -> AppBudgetViewModel {
        var state = makeTestBudgetState()
        state.finance.accounts = [
            FinanceAccountState(kind: .goal, name: "Цель", iconName: "star", balanceAmount: 500),
            FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote",
                balanceAmount: 500, fundingRule: FinanceFundingRule(minimumBalance: 100))
        ]
        return AppBudgetViewModel(store: BudgetTestStore(state: state))
    }
}

private final class ReorderTestHoldGesture: UILongPressGestureRecognizer {
    var testState = UIGestureRecognizer.State.possible
    var testLocation = CGPoint.zero

    override var state: UIGestureRecognizer.State {
        get { testState }
        set { testState = newValue }
    }

    override func location(in view: UIView?) -> CGPoint { testLocation }
}

@MainActor
private final class ReorderTestOrder: ObservableObject {
    @Published var ids: [UUID]
    @Published var mode: CategoryDisplayMode = .standard
    init(ids: [UUID]) { self.ids = ids }
}

private struct ReorderTestGrid: View {
    let category: CategoryAllocation
    @ObservedObject var order: ReorderTestOrder
    let onMove: (UUID, UUID) async -> Bool

    var body: some View {
        ScrollView {
            CategoryExpandedContentView(category: category, currencyCode: "UAH",
                showsAddSubcategoryButton: false, canAddSubcategory: false,
                onSubcategoryTap: { _ in }, orderedCardIDs: order.ids,
                onMoveCard: onMove, onAddTap: {})
        }
        .background(AppTheme.appBackground)
        .environment(\.categoryDisplayMode, order.mode)
    }
}
