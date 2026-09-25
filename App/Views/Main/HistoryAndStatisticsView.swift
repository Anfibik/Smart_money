import SwiftUI

struct HistoryAndStatisticsView: View {
    @StateObject private var viewModel: HistoryAndStatisticsViewModel
    @State private var expandedHistoryDays: Set<Date> = []
    @ScaledMetric(relativeTo: .body) private var summaryCardHeight: CGFloat = 128

    private let summaryColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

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
                historyCard
            }
            .padding()
        }
        .background(AppTheme.appBackground.ignoresSafeArea())
        .navigationTitle("Статистика")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: viewModel.selectedMonth) { _, _ in
            expandedHistoryDays.removeAll()
        }
    }

    private var periodControlsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            StatisticsPeriodScrollRow(
                values: viewModel.availableYears.sorted(),
                selection: Binding(
                    get: { viewModel.selectedMonth?.year },
                    set: { if let year = $0 { viewModel.selectCalendarYear(year) } }
                ),
                accessibilityTitle: "Год",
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
                accessibilityTitle: "Месяц",
                title: { month in
                    let formatter = DateFormatter()
                    formatter.locale = Locale(identifier: "ru_RU")
                    return formatter.standaloneMonthSymbols[month - 1].capitalized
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
            Text("Результаты месяца")
                .font(.headline)

            LazyVGrid(columns: summaryColumns, spacing: 12) {
                summaryCard(
                    title: "Доходы",
                    value: currency(viewModel.summary.totalIncome),
                    tint: AppTheme.positive,
                    footnote: "\(viewModel.summary.incomeOperationsCount) операций"
                )
                summaryCard(
                    title: "Расходы",
                    value: currency(viewModel.summary.totalExpense),
                    tint: AppTheme.negative,
                    footnote: "\(viewModel.summary.expenseOperationsCount) операций"
                )
                summaryCard(
                    title: "Результат",
                    value: currency(viewModel.summary.netResult),
                    tint: viewModel.summary.netResult >= 0 ? AppTheme.info : AppTheme.warning,
                    footnote: "Доходы минус расходы"
                )
                summaryCard(
                    title: "Операции",
                    value: "\(viewModel.summary.operationCount)",
                    tint: .secondary,
                    footnote: "Переводов: \(viewModel.summary.transferOperationsCount)"
                )
            }

        }
        .padding()
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }


    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("История")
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
                emptyBlock(text: "За выбранный период операций нет.")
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
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.45)
            Text(footnote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: summaryCardHeight, alignment: .topLeading)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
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

                Text(event.createdAt.formatted(date: .omitted, time: .shortened))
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

/// The centered item is selected by scrolling; tapping a neighbor also selects it.
private struct StatisticsPeriodScrollRow: View {
    let values: [Int]
    @Binding var selection: Int?
    let accessibilityTitle: String
    let title: (Int) -> String

    var body: some View {
        GeometryReader { geometry in
            let itemWidth = max(1, (geometry.size.width - 16) / 3)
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
                                .frame(width: itemWidth, height: 38)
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
        .frame(height: 38)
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
                Text("Отмена доступна для последней операции за сегодня или вчера в текущем месяце. Операции закрытого месяца нельзя отменять.")
                    .font(.caption).foregroundStyle(.secondary)
                if editablePeriodEntries.isEmpty {
                    emptyBlock(text: "За сегодня и вчера операций нет.")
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
        .navigationTitle("История")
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
                        .accessibilityLabel("В операции были внутренние перемещения")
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

                Text(event.createdAt.formatted(date: .numeric, time: .shortened))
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
            .accessibilityLabel("Удалить операцию")
            .accessibilityHint(
                canRevert
                    ? "Отменяет последнюю операцию"
                    : "Отмена доступна только последней операции текущего месяца"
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
