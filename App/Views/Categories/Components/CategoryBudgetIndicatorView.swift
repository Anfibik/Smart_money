import SwiftUI

struct CategoryBudgetIndicatorMetrics: Equatable {
    let availableAmount: Double
    let housingHintAmount: Double
    let spentAmount: Double
    let totalAmount: Double

    init(
        availableAmount: Double,
        housingPlannedAmount: Double,
        spentAmount: Double,
        housingSpentAmount: Double = 0
    ) {
        let available = max(0, availableAmount)
        let spent = max(0, spentAmount)
        let housingSpent = min(spent, max(0, housingSpentAmount))
        let otherSpent = max(0, spent - housingSpent)
        let initialTotal = available + spent
        let initialHousingHint = min(max(0, housingPlannedAmount), initialTotal)
        let initialOrdinaryAmount = max(0, initialTotal - initialHousingHint)

        // Проживание визуально расходует жёлтую часть первым.
        let housingFromHint = min(initialHousingHint, housingSpent)
        let housingFromOrdinary = max(0, housingSpent - housingFromHint)
        let ordinaryAfterHousing = max(0, initialOrdinaryAmount - housingFromOrdinary)

        // Любая другая карточка расходует жёлтую часть последней.
        let otherFromOrdinary = min(ordinaryAfterHousing, otherSpent)
        let otherFromHint = max(0, otherSpent - otherFromOrdinary)

        self.availableAmount = available
        self.housingHintAmount = max(
            0,
            initialHousingHint - housingFromHint - otherFromHint
        )
        self.spentAmount = spent
        totalAmount = self.availableAmount + self.spentAmount
    }

    init(category: CategoryAllocation) {
        self.init(
            availableAmount: category.remainingAmount,
            housingPlannedAmount: category.housingPlannedAmount,
            spentAmount: category.monthlyExpenseAmount,
            housingSpentAmount: category.subcategoryAllocations
                .first(where: { $0.systemKey == .housing })?
                .monthlyExpenseAmount ?? 0
        )
    }

    var remainingFraction: Double {
        guard totalAmount > 0 else { return 0 }
        return min(1, availableAmount / totalAmount)
    }

    var availableFraction: Double {
        guard totalAmount > 0 else { return 0 }
        return min(1, max(0, availableAmount - housingHintAmount) / totalAmount)
    }

    var housingHintFraction: Double {
        guard totalAmount > 0 else { return 0 }
        return min(1, housingHintAmount / totalAmount)
    }
}

struct CategoryBudgetIndicatorView: View {
    let category: CategoryAllocation
    let currencyCode: String
    var showsSpentAmount: Bool = true
    var showsLegend: Bool = true
    var barHeight: CGFloat = 18

    private var metrics: CategoryBudgetIndicatorMetrics {
        CategoryBudgetIndicatorMetrics(category: category)
    }

    var body: some View {
        VStack(spacing: 6) {
            budgetBar

            if showsLegend {
                HStack {
                    Spacer(minLength: 0)
                    if showsSpentAmount {
                        legendItem(
                            title: "Потрачено",
                            amount: metrics.spentAmount,
                            color: metrics.spentAmount > 0.005 ? AppTheme.negative : AppTheme.secondaryText
                        )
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

                Capsule()
                    .fill(AppTheme.accent)
                    .frame(width: width * metrics.remainingFraction, alignment: .leading)
                    .animation(.easeInOut(duration: 0.3), value: metrics.remainingFraction)
            }
            .overlay {
                Capsule()
                    .stroke(AppTheme.mutedIcon.opacity(0.32), lineWidth: 1)
            }
        }
        .frame(height: barHeight)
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
        var parts = ["баланс \(currency(category.remainingAmount))"]
        if showsSpentAmount {
            parts.append("потрачено \(currency(metrics.spentAmount))")
        }
        return parts.joined(separator: ", ")
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }
}
