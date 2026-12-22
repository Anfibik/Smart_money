import SwiftUI

struct HistoryAndStatisticsView: View {
    @StateObject private var viewModel: HistoryAndStatisticsViewModel
    @State private var expandedHistoryDays: Set<Date> = []

    init(budgetViewModel: AppBudgetViewModel) {
        _viewModel = StateObject(
            wrappedValue: HistoryAndStatisticsViewModel(appBudgetViewModel: budgetViewModel)
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                periodControlsCard
                summaryGrid
                if !viewModel.allocatedFunds.isEmpty {
                    allocatedFundsCard
                }
                historyCard
            }
            .padding()
        }
        .background(AppTheme.appBackground.ignoresSafeArea())
        .navigationTitle(AppLocalization.text("Statistics"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: viewModel.selectedMonth) { _, _ in
            if viewModel.periodMode == .month {
                expandedHistoryDays.removeAll()
            }
        }
        .onChange(of: viewModel.periodMode) { _, _ in
            expandedHistoryDays.removeAll()
        }
        .onChange(of: viewModel.selectedYear) { _, _ in
            expandedHistoryDays.removeAll()
        }
    }

    private var periodControlsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            StatisticsPeriodScrollRow(
                values: viewModel.availableYears.sorted(),
                selection: Binding(
                    get: { viewModel.selectedYear },
                    set: { if let year = $0 { viewModel.selectCalendarYear(year) } }
                ),
                accessibilityTitle: AppLocalization.text("Year"),
                title: { String($0) }
            )
            Divider().overlay(AppTheme.mutedIcon.opacity(0.2))
            StatisticsPeriodScrollRow(
                values: viewModel.monthsInSelectedYear.map(\.month),
                selection: Binding(
                    get: { viewModel.selectedMonth?.month },
                    set: { value in
                        if let month = viewModel.monthsInSelectedYear.first(where: { $0.month == value }) {
                            viewModel.selectCalendarMonth(month)
                        }
                    }
                ),
                accessibilityTitle: AppLocalization.text("Month"),
                title: { month in
                    AppDateFormatter.monthName(month)
                }
            )
            .id(viewModel.selectedMonth?.year)
        }
        .padding()
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var summaryGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(viewModel.periodMode == .year
                     ? AppLocalization.text("Yearly results")
                     : AppLocalization.text("Monthly results"))
                    .font(.headline)
                Spacer()
                if viewModel.periodMode == .year, let year = viewModel.selectedYear {
                    Text(String(year))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            Picker(AppLocalization.text("Statistics"), selection: $viewModel.periodMode) {
                Text(AppLocalization.text("Month")).tag(HistoryPeriodMode.month)
                Text(AppLocalization.text("Year")).tag(HistoryPeriodMode.year)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("statistics.resultsPeriod")

            if let balance = viewModel.balanceSummary {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent(AppLocalization.text("Balance"), value: currency(balance.balanceAmount))
                        .font(.headline.monospacedDigit())
                    ForEach(balance.foreignHoldings) { holding in
                        Text(holding.summaryText)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(AppTheme.accent)
                    }
                }
                .padding(12)
                .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            }

            StatisticsSummaryGrid {
                summaryCard(
                    title: AppLocalization.text("Income transactions"),
                    value: currency(viewModel.summary.totalIncome),
                    tint: AppTheme.positive,
                    footnote: AppLocalization.format("Transactions: %@", String(viewModel.summary.incomeOperationsCount))
                )
                summaryCard(
                    title: AppLocalization.text("Expenses"),
                    value: currency(viewModel.summary.totalExpense),
                    tint: AppTheme.negative,
                    footnote: AppLocalization.format("Transactions: %@", String(viewModel.summary.expenseOperationsCount))
                )
                summaryCard(
                    title: AppLocalization.text("Result"),
                    value: currency(viewModel.summary.netResult),
                    tint: viewModel.summary.netResult >= 0 ? AppTheme.info : AppTheme.warning,
                    footnote: AppLocalization.text("Income minus expenses")
                )
                summaryCard(
                    title: AppLocalization.text("Transactions"),
                    value: "\(viewModel.summary.operationCount)",
                    tint: .secondary,
                    footnote: AppLocalization.format("Transfers: %@", String(viewModel.summary.transferOperationsCount))
                )
            }

        }
        .padding()
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }


    private var allocatedFundsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppLocalization.text("Allocated funds"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    allocatedFundsAmount(.essentials, type: .essentials)
                    allocatedFundsAmount(.wants, type: .wants)
                }
                VStack(spacing: 12) {
                    allocatedFundsAmount(.essentials, type: .essentials)
                    allocatedFundsAmount(.wants, type: .wants)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func allocatedFundsAmount(_ kind: SharedExpenseCategoryKind, type: ExpenseCategoryType) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(type.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(currency(viewModel.allocatedFunds[kind, default: 0]))
                .font(.subheadline.monospacedDigit().weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppLocalization.text("History"))
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(HistoryEntryFilter.allCases) { filter in
                        Button {
                            viewModel.entryFilter = filter
                        } label: {
                            Text(filter.title)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(viewModel.entryFilter == filter ? AppTheme.accent.opacity(0.18) : AppTheme.cardBackground)
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(viewModel.entryFilter == filter ? AppTheme.accent : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if viewModel.historySections.isEmpty {
                emptyBlock(text: AppLocalization.text("No transactions for the selected period."))
            } else {
                VStack(spacing: 12) {
                    ForEach(viewModel.historySections) { section in
                        DisclosureGroup(isExpanded: Binding(
                            get: { expandedHistoryDays.contains(section.id) },
                            set: { isExpanded in
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    if isExpanded {
                                        expandedHistoryDays.insert(section.id)
                                    } else {
                                        expandedHistoryDays.remove(section.id)
                                    }
                                }
                            }
                        )) {
                            VStack(spacing: 0) {
                                ForEach(Array(section.events.enumerated()), id: \.element.id) { index, event in
                                    historyRow(for: event)

                                    if index < section.events.count - 1 {
                                        Divider()
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .background(AppTheme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        } label: {
                            HStack {
                                Text(section.title)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(section.events.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .foregroundStyle(AppTheme.primaryText)
                        }
                        .tint(AppTheme.accent)
                    }
                }
            }
        }
        .padding()
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func summaryCard(title: String, value: String, tint: Color, footnote: String) -> some View {
        StatisticsSummaryCard(title: title, value: value, tint: tint, footnote: footnote)
    }


    private func historyRow(for event: BudgetHistoryEvent) -> some View {
        HStack(spacing: 12) {
            Image(systemName: event.displayIconName)
                .font(.title3)
                .foregroundStyle(eventColor(for: event))
                .frame(width: 34, height: 34)
                .background(eventColor(for: event).opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(event.displayTitle)
                    .font(.subheadline.weight(.semibold))

                if let subtitle = event.displaySubtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(AppDateFormatter.string(event.createdAt, style: .time))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(eventAmountText(for: event))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(eventColor(for: event))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func emptyBlock(text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(AppTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: viewModel.currencyCode)
    }


    private func eventAmountText(for event: BudgetHistoryEvent) -> String {
        let prefix: String
        switch event.type {
        case .income, .manualCardDeposit:
            prefix = "+"
        case .expense, .currencyWithdrawal:
            prefix = "-"
        case .categoryReallocation, .currencyConversion:
            prefix = ""
        }
        return "\(prefix)\(AppCurrencyFormatter.string(event.amount, currencyCode: event.currencyCode))"
    }

    private func eventColor(for event: BudgetHistoryEvent) -> Color {
        switch event.type {
        case .income, .manualCardDeposit:
            return AppTheme.positive
        case .expense, .currencyWithdrawal:
            return AppTheme.negative
        case .categoryReallocation, .currencyConversion:
            return AppTheme.info
        }
    }
}

struct StatisticsSummaryGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ViewBuilder let content: Content

    var body: some View {
        StatisticsSummaryLayout(columns: dynamicTypeSize.isAccessibilitySize ? 1 : 2) {
            content
        }
    }
}

/// All result cards share the tallest intrinsic height, including wrapped amounts.
/// Unlike fixed-height cells, this keeps large text visible without changing the data.
struct StatisticsSummaryLayout: Layout {
    let columns: Int
    private let spacing: CGFloat = 12

    private func metrics(width: CGFloat, subviews: Subviews) -> (width: CGFloat, height: CGFloat, rows: Int) {
        let count = max(1, columns)
        let cellWidth = max(0, (width - CGFloat(count - 1) * spacing) / CGFloat(count))
        let height = subviews.map { $0.sizeThatFits(.init(width: cellWidth, height: nil)).height }.max() ?? 0
        return (cellWidth, height, (subviews.count + count - 1) / count)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let cells = metrics(width: width, subviews: subviews)
        return CGSize(width: width, height: CGFloat(cells.rows) * cells.height + CGFloat(max(0, cells.rows - 1)) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cells = metrics(width: bounds.width, subviews: subviews)
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + CGFloat(index % max(1, columns)) * (cells.width + spacing),
                                   y: bounds.minY + CGFloat(index / max(1, columns)) * (cells.height + spacing)),
                       anchor: .topLeading, proposal: .init(width: cells.width, height: cells.height))
        }
    }
}

struct StatisticsSummaryCard: View {
    let title: String
    let value: String
    let tint: Color
    let footnote: String
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 128
    @ScaledMetric(relativeTo: .title3) private var amountFontSize: CGFloat = 20
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // Fixed intrinsic widths let ViewThatFits reject a line that would
            // truncate. Prefer a modestly smaller complete line, then wrap.
            ViewThatFits(in: .horizontal) {
                amountLine(scale: 1)
                amountLine(scale: 0.85)
                amountLine(scale: 0.7)
                amountLine(scale: dynamicTypeSize.isAccessibilitySize ? 0.65 : 0.6)
                amountLine(scale: dynamicTypeSize.isAccessibilitySize ? 0.65 : 0.45)
                Text(value)
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(tint)
            .monospacedDigit()
            Text(footnote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func amountLine(scale: CGFloat) -> some View {
        Text(value)
            .font(.system(size: amountFontSize * scale, weight: .bold))
            .fixedSize()
    }
}

/// The centered item is selected by scrolling; tapping a neighbor also selects it.
struct StatisticsPeriodScrollRow: View {
    let values: [Int]
    @Binding var selection: Int?
    let accessibilityTitle: String
    let title: (Int) -> String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 38

    var body: some View {
        GeometryReader { geometry in
            let count = dynamicTypeSize.isAccessibilitySize ? 1 : (dynamicTypeSize >= .xxLarge ? 2 : 3)
            let itemWidth = max(1, (geometry.size.width - CGFloat(count - 1) * 8) / CGFloat(count))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(values, id: \.self) { value in
                        Button {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                selection = value
                            }
                        } label: {
                            Text(title(value))
                                .font(.subheadline.weight(selection == value ? .semibold : .regular))
                                .foregroundStyle(selection == value ? AppTheme.primaryText : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(width: itemWidth, height: rowHeight)
                                .background(Capsule().fill(selection == value ? AppTheme.accent.opacity(0.2) : .clear))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(accessibilityTitle): \(title(value))")
                        .accessibilityAddTraits(selection == value ? .isSelected : [])
                        .id(value)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, (geometry.size.width - itemWidth) / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selection, anchor: .center)
        }
        .frame(height: rowHeight)
    }
}

struct BudgetHistoryView: View {
    @ObservedObject var budgetViewModel: AppBudgetViewModel

    private var editablePeriodEntries: [BudgetHistoryPresentationEntry] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        guard
            let yesterdayStart = calendar.date(byAdding: .day, value: -1, to: todayStart),
            let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart)
        else {
            return []
        }

        return BudgetHistoryPresentation.entries(from: budgetViewModel.historyEvents)
            .filter { entry in
                entry.event.createdAt >= yesterdayStart && entry.event.createdAt < tomorrowStart
            }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(AppLocalization.text("You can undo the latest transaction from today or yesterday in the current month. Transactions from a closed month cannot be undone."))
                    .font(.caption).foregroundStyle(.secondary)
                if editablePeriodEntries.isEmpty {
                    emptyBlock(text: AppLocalization.text("No transactions today or yesterday."))
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(editablePeriodEntries.enumerated()), id: \.element.id) { index, entry in
                            historyRow(
                                for: entry,
                                canRevert: index == 0
                                    && budgetViewModel.canUndoHistoryEntry(id: entry.event.id)
                            )

                            if index < editablePeriodEntries.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .background(AppTheme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding()
        }
        .background(AppTheme.appBackground.ignoresSafeArea())
        .budgetOperationStatus(budgetViewModel)
        .navigationTitle(AppLocalization.text("History"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func historyRow(
        for entry: BudgetHistoryPresentationEntry,
        canRevert: Bool
    ) -> some View {
        let event = entry.event

        return HStack(spacing: 12) {
            VStack(spacing: 3) {
                Image(systemName: event.displayIconName)
                    .font(.title3)
                    .foregroundStyle(eventColor(for: event))
                    .frame(width: 34, height: 34)
                    .background(eventColor(for: event).opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                if entry.hasInternalMovements {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(AppTheme.info)
                        .accessibilityLabel(AppLocalization.text("This transaction included internal transfers"))
                }
            }
            .frame(width: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.displayTitle)
                    .font(.subheadline.weight(.semibold))

                if let subtitle = event.displaySubtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(AppDateFormatter.string(event.createdAt, style: .dateAndTime))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(eventAmountText(for: event))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(eventColor(for: event))

            Button(role: .destructive) {
                Task {
                    do {
                        try await budgetViewModel.performSavedAction {
                            try budgetViewModel.undoHistoryEntry(id: event.id)
                        }
                    } catch { budgetViewModel.showOperationError(error) }
                }
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(canRevert ? AppTheme.negative : Color.secondary)
            .disabled(!canRevert)
            .accessibilityLabel(AppLocalization.text("Delete transaction"))
            .accessibilityHint(
                canRevert
                    ? AppLocalization.text("Undoes the latest transaction")
                    : AppLocalization.text("Only the latest transaction in the current month can be undone")
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func emptyBlock(text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(AppTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(
            value,
            currencyCode: budgetViewModel.state?.currencyCode ?? "UAH"
        )
    }

    private func eventAmountText(for event: BudgetHistoryEvent) -> String {
        let prefix: String
        switch event.type {
        case .income, .manualCardDeposit:
            prefix = "+"
        case .expense, .currencyWithdrawal:
            prefix = "-"
        case .categoryReallocation, .currencyConversion:
            prefix = ""
        }
        return "\(prefix)\(AppCurrencyFormatter.string(event.amount, currencyCode: event.currencyCode))"
    }

    private func eventColor(for event: BudgetHistoryEvent) -> Color {
        switch event.type {
        case .income, .manualCardDeposit:
            return AppTheme.positive
        case .expense, .currencyWithdrawal:
            return AppTheme.negative
        case .categoryReallocation, .currencyConversion:
            return AppTheme.info
        }
    }
}
