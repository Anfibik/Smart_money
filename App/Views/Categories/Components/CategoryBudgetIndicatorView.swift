import SwiftUI

struct CategoryBudgetIndicatorMetrics: Equatable {
    let availableAmount: Double
    let reservedAmount: Double
    let spentAmount: Double
    let totalAmount: Double

    init(availableAmount: Double, reservedAmount: Double, spentAmount: Double) {
        self.availableAmount = max(0, availableAmount)
        self.reservedAmount = max(0, reservedAmount)
        self.spentAmount = max(0, spentAmount)
        totalAmount = self.availableAmount + self.reservedAmount + self.spentAmount
    }

    init(category: CategoryAllocation) {
        let normalizedReserved = min(
            max(0, category.reservedAmount),
            max(0, category.remainingAmount)
        )
        self.init(
            availableAmount: max(0, category.remainingAmount - normalizedReserved),
            reservedAmount: normalizedReserved,
            spentAmount: category.monthlyExpenseAmount
        )
    }

    var remainingFraction: Double {
        guard totalAmount > 0 else { return 0 }
        return min(1, (availableAmount + reservedAmount) / totalAmount)
    }

    var availableFraction: Double {
        guard totalAmount > 0 else { return 0 }
        return min(1, availableAmount / totalAmount)
    }

    var reservedFraction: Double {
        guard totalAmount > 0 else { return 0 }
        return min(1, reservedAmount / totalAmount)
    }
}

struct CategoryBudgetIndicatorView: View {
    let category: CategoryAllocation
    let currencyCode: String
    var showsSpentAmount: Bool = true
    var showsLegend: Bool = true
    var reserveLabel: String? = nil

    private var metrics: CategoryBudgetIndicatorMetrics {
        CategoryBudgetIndicatorMetrics(category: category)
    }

    var body: some View {
        VStack(spacing: 6) {
            budgetBar

            if showsLegend {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    legendItem(
                        title: "Доступно",
                        amount: metrics.availableAmount,
                        color: AppTheme.accent
                    )

                    if metrics.reservedAmount > 0.005 {
                        legendItem(
                            title: "Резерв",
                            amount: metrics.reservedAmount,
                            color: AppTheme.warning
                        )
                    }

                    Spacer(minLength: 0)

                    if showsSpentAmount {
                        legendItem(
                            title: "Потрачено",
                            amount: metrics.spentAmount,
                            color: metrics.spentAmount > 0.005 ? AppTheme.negative : AppTheme.secondaryText
                        )
                    }
                }

                VStack(spacing: 4) {
                    HStack(spacing: 10) {
                        legendItem(
                            title: "Доступно",
                            amount: metrics.availableAmount,
                            color: AppTheme.accent
                        )

                        if metrics.reservedAmount > 0.005 {
                            Spacer(minLength: 0)
                            legendItem(
                                title: "Резерв",
                                amount: metrics.reservedAmount,
                                color: AppTheme.warning
                            )
                        }
                    }

                    if showsSpentAmount {
                        HStack {
                            legendItem(
                                title: "Потрачено",
                                amount: metrics.spentAmount,
                                color: metrics.spentAmount > 0.005 ? AppTheme.negative : AppTheme.secondaryText
                            )
                            Spacer(minLength: 0)
                        }
                    }
                }
              }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Бюджет категории")
        .accessibilityValue(accessibilitySummary)
    }

    private var budgetBar: some View {
        GeometryReader { proxy in
            let width = max(0, proxy.size.width)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppTheme.mutedIcon.opacity(0.28))

                HStack(spacing: 0) {
                    Rectangle()
                        .fill(AppTheme.accent)
                        .frame(width: width * metrics.availableFraction)

                    Rectangle()
                        .fill(AppTheme.warning)
                        .frame(width: width * metrics.reservedFraction)
                        .overlay {
                            if let reserveLabel, metrics.reservedFraction > 0 {
                                Text(reserveLabel)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.black)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                    .padding(.horizontal, 2)
                            }
                        }
                }
                .frame(width: width * metrics.remainingFraction, alignment: .leading)
                .clipShape(Capsule())
                .animation(.easeInOut(duration: 0.3), value: metrics.remainingFraction)
                .animation(.easeInOut(duration: 0.3), value: metrics.reservedFraction)
            }
            .overlay {
                Capsule()
                    .stroke(AppTheme.mutedIcon.opacity(0.32), lineWidth: 1)
            }
        }
        .frame(height: reserveLabel == nil ? 10 : 18)
    }

    private func legendItem(title: String, amount: Double, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)

            Text("\(title) \(currency(amount))")
                .font(.caption2)
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
    }

    private var accessibilitySummary: String {
        var parts = ["доступно \(currency(metrics.availableAmount))"]
        if metrics.reservedAmount > 0.005 {
            parts.append("в резерве \(currency(metrics.reservedAmount))")
        }
        if showsSpentAmount {
            parts.append("потрачено \(currency(metrics.spentAmount))")
        }
        return parts.joined(separator: ", ")
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }
}
