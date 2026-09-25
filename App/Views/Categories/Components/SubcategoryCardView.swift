import SwiftUI

struct SubcategoryCardView: View {
    let subcategory: SubcategoryAllocation
    let currencyCode: String
    let amountStatus: CardAmountIndicator.Status
    let onTap: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(subcategory.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(titleColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .allowsTightening(true)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6)

            Spacer(minLength: 4)

            Image(systemName: subcategory.iconName)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)

            Spacer(minLength: 4)

            compactAmount
                .padding(.bottom, 5)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 96, alignment: .topLeading)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay {
            if isCompletedGoal {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.green, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { onTap() }
    }

    private var compactAmount: some View {
        Text(currencyString(compactAmountValue))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(amountColor)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .allowsTightening(true)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityLabel("\(subcategory.moneyBehavior == .expenseTracker ? "Потрачено" : "Баланс") \(currencyString(compactAmountValue))")
    }

    private var amountColor: Color {
        switch amountStatus {
        case .zero: return .white
        case .positive: return AppTheme.positive
        case .warning: return AppTheme.warning
        }
    }

    private var compactAmountValue: Double {
        switch subcategory.moneyBehavior {
        case .expenseTracker:
            return subcategory.monthlyExpenseAmount
        case .financeAccount:
            return subcategory.remainingAmount
        }
    }

    private var titleColor: Color {
        subcategory.allocatedAmount - subcategory.spentAmount < -0.01
            ? AppTheme.negative
            : .primary
    }

    private var isCompletedGoal: Bool {
        guard subcategory.systemKey == .goal,
              let target = subcategory.maxLimit,
              target > 0 else { return false }
        return subcategory.remainingAmount + 0.001 >= target
    }

    private func currencyString(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }
}
