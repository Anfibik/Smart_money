import Foundation
import Combine

struct BudgetHistoryDaySection: Identifiable, Hashable {
    let date: Date
    let title: String
    let events: [BudgetHistoryEvent]

    var id: Date { date }
}

@MainActor
final class HistoryAndStatisticsViewModel: ObservableObject {
    @Published private(set) var currencyCode: String
    @Published private(set) var summary: BudgetStatisticsSummary = .empty
    @Published private(set) var availableMonths: [HistoryMonthOption] = []
    @Published private(set) var availableYears: [Int] = []
    @Published private(set) var historySections: [BudgetHistoryDaySection] = []

    @Published var periodMode: HistoryPeriodMode = .month {
        didSet {
            guard !isAdjustingSelection else { return }
            refreshOutputs()
        }
    }

    @Published var selectedMonth: HistoryMonthOption? {
        didSet {
            guard !isAdjustingSelection, periodMode == .month else { return }
            refreshOutputs()
        }
    }

    @Published var selectedYear: Int? {
        didSet {
            guard !isAdjustingSelection, periodMode == .year else { return }
            refreshOutputs()
        }
    }

    @Published var entryFilter: HistoryEntryFilter = .all {
        didSet {
            rebuildHistorySections()
        }
    }

    private let statisticsService: BudgetStatisticsService
    private let calendar: Calendar
    private let locale: Locale
    private var allEvents: [BudgetHistoryEvent] = []
    private var currentPeriodEvents: [BudgetHistoryEvent] = []
    private var currentBudgetPeriod: BudgetPeriod?
    private var timeline: DashboardMonthTimeline?
    private var currentCategoryFunding: [SharedExpenseCategoryKind: Double] = [:]
    private var isAdjustingSelection = false
    private var cancellables = Set<AnyCancellable>()

    var balanceSummary: DashboardMonthSummary? {
        switch periodMode {
        case .month:
            guard let selectedMonth else { return nil }
            return timeline?.summary(for: BudgetPeriod(year: selectedMonth.year, month: selectedMonth.month))
        case .year:
            return timeline?.summaries.last { $0.period.year == selectedYear }
        case .allTime:
            return timeline?.currentSummary
        }
    }

    var allocatedFunds: [SharedExpenseCategoryKind: Double] {
        guard periodMode == .month, let period = currentBudgetPeriod,
              selectedMonth?.year == period.year, selectedMonth?.month == period.month else { return [:] }
        return currentCategoryFunding
    }

    var monthsInSelectedYear: [HistoryMonthOption] {
        availableMonths.filter { $0.year == selectedMonth?.year }
            .sorted { $0.month < $1.month }
    }

    func selectCalendarYear(_ year: Int) {
        let months = availableMonths.filter { $0.year == year }
        let preferredMonth = selectedMonth?.month ?? 1
        guard let nearest = months.min(by: {
            abs($0.month - preferredMonth) < abs($1.month - preferredMonth)
        }) else { return }
        isAdjustingSelection = true
        selectedMonth = nearest
        selectedYear = year
        isAdjustingSelection = false
        refreshOutputs()
    }

    func selectCalendarMonth(_ month: HistoryMonthOption) {
        guard availableMonths.contains(month), month != selectedMonth else { return }
        if periodMode == .year {
            guard month.year == selectedYear else { return }
            selectedMonth = month
            return
        }
        isAdjustingSelection = true
        selectedMonth = month
        selectedYear = month.year
        periodMode = .month
        isAdjustingSelection = false
        refreshOutputs()
    }

    init(
        appBudgetViewModel: AppBudgetViewModel,
        statisticsService: BudgetStatisticsService? = nil,
        calendar: Calendar = .current,
        locale: Locale = AppLocale.dates
    ) {
        self.statisticsService = statisticsService ?? BudgetStatisticsService(calendar: calendar)
        self.calendar = calendar
        self.locale = locale
        self.currencyCode = appBudgetViewModel.state?.currencyCode ?? "UAH"

        let currentComponents = calendar.dateComponents([.year, .month], from: Date())
        self.selectedMonth = HistoryMonthOption(
            year: currentComponents.year ?? 0,
            month: currentComponents.month ?? 1
        )
        self.selectedYear = currentComponents.year

        bind(to: appBudgetViewModel)
    }

    private func bind(to budgetViewModel: AppBudgetViewModel) {
        budgetViewModel.$state
            .sink { [weak self] state in
                self?.handleHistoryUpdate(state: state)
            }
            .store(in: &cancellables)
    }

    private func handleHistoryUpdate(state: AppBudgetState?) {
        currentBudgetPeriod = state?.period
        timeline = state.map(DashboardMonthTimeline.init)
        currentCategoryFunding = state?.periodCategoryBudgetAmounts ?? [:]
        self.currencyCode = state?.currencyCode ?? "UAH"
        let events = AppBudgetPresentationAdapter.historyEvents(from: state)
        allEvents = events.filter { $0.isInformational != true }.sorted { $0.createdAt > $1.createdAt }
        availableMonths = statisticsService.availableMonths(from: allEvents, state: state)
        availableYears = Array(Set(availableMonths.map(\.year))).sorted(by: >)
        normalizeSelection()
        refreshOutputs()
    }

    private func normalizeSelection() {
        let currentComponents = calendar.dateComponents([.year, .month], from: Date())
        let fallbackMonth = HistoryMonthOption(
            year: currentComponents.year ?? 0,
            month: currentComponents.month ?? 1
        )
        let fallbackYear = currentComponents.year ?? 0

        isAdjustingSelection = true
        defer { isAdjustingSelection = false }

        if let selectedMonth, availableMonths.contains(selectedMonth) {
            self.selectedMonth = selectedMonth
        } else {
            self.selectedMonth = availableMonths.first ?? fallbackMonth
        }

        if let selectedYear, availableYears.contains(selectedYear) {
            self.selectedYear = selectedYear
        } else {
            self.selectedYear = availableYears.first ?? fallbackYear
        }
    }

    private func refreshOutputs() {
        currentPeriodEvents = statisticsService.eventsForSelectedPeriod(
            from: allEvents,
            mode: periodMode,
            selectedMonth: selectedMonth,
            selectedYear: selectedYear
        )

        summary = statisticsService.buildSummary(from: currentPeriodEvents)

        rebuildHistorySections()
    }

    private func rebuildHistorySections() {
        let filteredEvents = currentPeriodEvents.filter { entryFilter.matches($0) }
        let grouped = Dictionary(grouping: filteredEvents) { event in
            calendar.startOfDay(for: event.createdAt)
        }

        historySections = grouped.keys
            .sorted(by: >)
            .map { date in
                BudgetHistoryDaySection(
                    date: date,
                    title: daySectionTitle(for: date),
                    events: grouped[date, default: []].sorted { $0.createdAt > $1.createdAt }
                )
            }
    }

    private func daySectionTitle(for date: Date) -> String {
        AppDateFormatter.string(date, style: .day, locale: locale, calendar: calendar)
            .capitalized(with: locale)
    }
}
