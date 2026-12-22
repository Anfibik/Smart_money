import SwiftUI

struct DashboardMonthSummaryView: View {
    let timeline: DashboardMonthTimeline
    let currencyCode: String
    @Binding var isExpanded: Bool
    @Binding var selectedPeriod: BudgetPeriod?
    @ScaledMetric(relativeTo: .caption) private var pageHeight = 147.0
    @ScaledMetric(relativeTo: .caption) private var holdingHeight = 21.0

    private var selection: Binding<BudgetPeriod> {
        Binding(
            get: {
                if let selectedPeriod, timeline.summary(for: selectedPeriod) != nil {
                    return selectedPeriod
                }
                return timeline.currentSummary.period
            },
            set: { selectedPeriod = $0 == timeline.currentSummary.period ? nil : $0 }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(AppLocalization.text("Balance"))
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)

            if isExpanded {
                // Native paging tracks the finger and settles or cancels on release.
                TabView(selection: selection) {
                    ForEach(timeline.summaries) { summary in
                        page(summary)
                            .tag(summary.period)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: pageHeight + holdingHeight * CGFloat(timeline.summaries.map { $0.foreignHoldings.count }.max() ?? 0))
                .accessibilityIdentifier("dashboard.monthPager")
            } else {
                balanceButton(timeline.currentSummary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func page(_ summary: DashboardMonthSummary) -> some View {
        VStack(spacing: 4) {
            balanceButton(summary)

            monthHeader(for: summary.period)

            Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 4) {
                monthlyAmount(AppLocalization.text("Opening balance"), amount(summary.openingAmount),
                              color: summary.openingAmount < -0.005 ? AppTheme.negative : AppTheme.secondaryText)
                monthlyAmount(AppLocalization.text("Income"), amount(summary.incomeAmount), color: AppTheme.positive)
                monthlyAmount(AppLocalization.text("Dashboard expenses"), amount(summary.expenseAmount), color: AppTheme.warning)
                ForEach(summary.foreignHoldings) { holding in
                    monthlyAmount(AppLocalization.text("Currency"),
                                  AppCurrencyFormatter.string(holding.amount, currencyCode: holding.currencyCode),
                                  color: AppTheme.accent)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 2)
        .contentShape(Rectangle())
    }

    private func balanceButton(_ summary: DashboardMonthSummary) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.28)) {
                selectedPeriod = nil
                isExpanded.toggle()
            }
        } label: {
            VStack(spacing: 4) {
                Text(amount(summary.balanceAmount))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(
                        summary.balanceAmount < -0.005
                            ? AppTheme.negative : AppTheme.primaryText
                    )
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                HStack(spacing: 7) {
                    disclosureChevron
                    Capsule()
                        .fill(AppTheme.mutedIcon.opacity(0.65))
                        .frame(height: 1)
                    disclosureChevron
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppLocalization.text("Total balance"))
        .accessibilityValue(amount(summary.balanceAmount))
        .accessibilityHint(AppLocalization.text(isExpanded ? "Hide summary" : "Show summary"))
    }

    private var disclosureChevron: some View {
        Image(systemName: "chevron.down")
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.secondaryText)
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
    }

    private func monthHeader(for period: BudgetPeriod) -> some View {
        GeometryReader { geometry in
            let sideWidth = max(0, geometry.size.width * 0.28 - 4)
            ZStack {
                Text(monthTitle(period))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(width: geometry.size.width * 0.44)

                HStack(spacing: 0) {
                    neighborButton(of: period, offset: -1)
                        .frame(width: sideWidth, alignment: .leading)
                    Spacer(minLength: 0)
                    neighborButton(of: period, offset: 1)
                        .frame(width: sideWidth, alignment: .trailing)
                }
            }
            .frame(width: geometry.size.width, height: 36)
        }
        .frame(height: 36)
    }

    @ViewBuilder
    private func neighborButton(of period: BudgetPeriod, offset: Int) -> some View {
        if let neighbor = timeline.neighbor(of: period, offset: offset) {
            Button {
                withAnimation(.easeInOut(duration: 0.26)) {
                    selection.wrappedValue = neighbor
                }
            } label: {
                HStack(spacing: 3) {
                    if offset < 0 { Image(systemName: "chevron.left") }
                    Text(AppDateFormatter.monthName(neighbor.month))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    if offset > 0 { Image(systemName: "chevron.right") }
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(AppTheme.accent)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(monthTitle(neighbor))
            .accessibilityIdentifier(offset < 0 ? "dashboard.previousMonth" : "dashboard.nextMonth")
        }
    }

    private func monthlyAmount(_ label: String, _ value: String, color: Color) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label + ":")
                .gridColumnAlignment(.trailing)
            Text(value)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }

    private func amount(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }

    private func monthTitle(_ period: BudgetPeriod) -> String {
        "\(AppDateFormatter.monthName(period.month)) \(period.year)"
    }
}
