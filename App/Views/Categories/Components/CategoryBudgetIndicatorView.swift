import SwiftUI

struct CategoryBudgetIndicatorMetrics: Equatable {
    let availableAmount: Double
    let spentAmount: Double
    let totalAmount: Double

    init(availableAmount: Double, spentAmount: Double) {
        self.availableAmount = max(0, availableAmount)
        self.spentAmount = max(0, spentAmount)
        totalAmount = self.availableAmount + self.spentAmount
    }

    init(category: CategoryAllocation) {
        self.init(
            availableAmount: category.remainingAmount,
            spentAmount: CoreBudgetValue.amount(category.monthlyExpenseAmount - category.savingsFundedExpenseAmount)
        )
    }

    var remainingFraction: Double {
        guard totalAmount > 0 else { return 0 }
        return min(1, availableAmount / totalAmount)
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
                            title: AppLocalization.text("Spent"),
                            amount: category.monthlyExpenseAmount,
                            color: category.monthlyExpenseAmount > 0.005 ? AppTheme.negative : AppTheme.secondaryText
                        )
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.text("Category budget"))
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
        var parts = [AppLocalization.format("Balance %@", currency(category.remainingAmount))]
        if showsSpentAmount {
            parts.append(AppLocalization.format("Spent %@", currency(category.monthlyExpenseAmount)))
        }
        return parts.joined(separator: ", ")
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }
}
