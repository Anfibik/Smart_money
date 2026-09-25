import SwiftUI
import UIKit
import XCTest
@testable import Smart_money

@MainActor
final class AppPerformanceTests: XCTestCase {
    func testLargeBudgetAllocationPerformance() {
        var fixture = makeTestBudgetState()
        fixture.wants.cards = (0..<200).map { _ in
            ExpenseCardState(kind: .custom, name: "Card", iconName: "circle")
        }
        fixture.finance.accounts = (0..<200).map { index in
            FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote",
                targetAmount: index.isMultiple(of: 7) ? 15_000 : nil,
                fundingRule: FinanceFundingRule(weight: Double(index % 10 + 1),
                    minimumBalance: Double(index % 5 * 100)))
        }
        var allocatedTotal = 0.0
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()],
                options: measureOptions(iterations: 10)) {
            var state = fixture
            try! CoreBudgetEngine().distributeIncome(1_000_000, for: fixture.period, in: &state)
            try! FinanceEngine().distributeAvailableIncome(in: &state)
            allocatedTotal = state.domesticRemainingAmount
        }
        XCTAssertEqual(allocatedTotal, 1_000_000, accuracy: 0.01)
    }

    func testStatisticsAggregationPerformance() {
        let events = makeHistoryEvents(count: 10_000)
        let service = Smart_money.BudgetStatisticsService(calendar: performanceCalendar)
        let options = measureOptions(iterations: 10)
        var summary = Smart_money.BudgetStatisticsSummary.empty

        measure(
            metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()],
            options: options
        ) {
            summary = service.buildSummary(from: events)
        }

        XCTAssertEqual(summary.operationCount, events.count)
        XCTAssertEqual(summary.incomeOperationsCount + summary.expenseOperationsCount, events.count)
    }

    func testBudgetViewModelColdStartPerformance() throws {
        let state = makeStateWithHistory(count: 3_000)
        let directory = makeTemporaryDirectory(named: "cold-start")
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = AppBudgetStateStore(directoryURL: directory)
        XCTAssertTrue(writer.save(state))
        XCTAssertTrue(writer.flushPendingSave())
        var loadedEventCount = 0
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()],
                options: measureOptions(iterations: 5)) {
            let viewModel = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
            loadedEventCount = viewModel.historyEvents.count
        }
        XCTAssertEqual(loadedEventCount, state.history.count)
    }

    func testStatisticsInterfaceLayoutPerformance() {
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: makeStateWithHistory(count: 600)))
        let options = measureOptions(iterations: 1)
        var renderedSize = CGSize.zero

        measure(
            metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()],
            options: options
        ) {
            autoreleasepool {
                let controller = UIHostingController(
                    rootView: NavigationStack {
                        Smart_money.HistoryAndStatisticsView(budgetViewModel: viewModel)
                    }
                )
                let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
                let window = UIWindow(frame: frame)
                window.rootViewController = controller
                window.makeKeyAndVisible()
                controller.view.frame = frame
                controller.view.setNeedsLayout()
                controller.view.layoutIfNeeded()

                let renderer = UIGraphicsImageRenderer(size: frame.size)
                _ = renderer.image { _ in
                    controller.view.drawHierarchy(in: frame, afterScreenUpdates: true)
                }
                renderedSize = controller.view.bounds.size
                window.resignKey()
                window.isHidden = true
                window.rootViewController = nil
            }
        }

        XCTAssertEqual(renderedSize.width, 390, accuracy: 0.01)
        XCTAssertEqual(renderedSize.height, 844, accuracy: 0.01)
    }

    private var performanceCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func measureOptions(iterations: Int) -> XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = iterations
        return options
    }

    private func makeHistoryEvents(count: Int) -> [Smart_money.BudgetHistoryEvent] {
        let calendar = performanceCalendar
        let now = Date()
        let components = calendar.dateComponents([.year, .month], from: now)
        let monthStart = calendar.date(
            from: DateComponents(year: components.year, month: components.month, day: 1)
        )!
        let cardIDs = (0..<30).map { _ in UUID() }

        return (0..<count).map { index in
            let isIncome = index.isMultiple(of: 5)
            let categoryType = Smart_money.ExpenseCategoryType.allCases[index % 3]
            return Smart_money.BudgetHistoryEvent(
                createdAt: monthStart.addingTimeInterval(Double(index % (27 * 24 * 60 * 60))),
                type: isIncome ? .income : .expense,
                amount: Double((index % 500) + 1),
                currencyCode: "UAH",
                categoryType: isIncome ? nil : categoryType,
                categoryTitleSnapshot: isIncome ? nil : categoryType.title,
                subcategoryID: isIncome ? nil : cardIDs[index % cardIDs.count],
                subcategoryNameSnapshot: isIncome ? nil : "Card \(index % cardIDs.count)",
                iconNameSnapshot: isIncome ? nil : "creditcard.fill"
            )
        }
    }

    private func makeStateWithHistory(count: Int) -> AppBudgetState {
        var state = makeTestBudgetState()
        let period = state.period
        var entries: [AppBudgetHistoryEntry] = []
        let now = Date()
        for index in 0..<count {
            let before = state
            try! CoreBudgetEngine().distributeIncome(100, for: period, in: &state)
            try! FinanceEngine().distributeAvailableIncome(in: &state)
            entries.append(AppBudgetHistoryEntry(
                createdAt: now.addingTimeInterval(Double(index - count)),
                operation: AppBudgetHistoryOperation(kind: .income, amount: 100,
                    currencyCode: "UAH", title: "Доход", iconName: "plus"),
                undoDelta: AppBudgetOperationDelta(before: before, after: state)!
            ))
        }
        state.history = entries
        return state
    }

    private func makeTemporaryDirectory(named name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("AppPerformanceTests-\(name)-\(UUID().uuidString)", isDirectory: true)
    }
}
