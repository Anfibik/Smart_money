import SwiftUI

struct SubcategoryCardView: View {
    let subcategory: SubcategoryAllocation
    let currencyCode: String
    let amountStatus: CardAmountIndicator.Status
    let onTap: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var minimumHeight = CategoryCardLayout.minimumHeight
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 24

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    Text(subcategory.name).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(subcategory.name)
                        .lineLimit(2, reservesSpace: true)
                        .minimumScaleFactor(0.7)
                }
            }
                .font(.caption.weight(.semibold))
                .foregroundStyle(titleColor)
                .multilineTextAlignment(.center)
                .allowsTightening(true)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6)

            Spacer(minLength: 4)

            Image(systemName: subcategory.iconName)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)

            Spacer(minLength: 4)

            compactAmount
                .padding(.bottom, 5)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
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
            .accessibilityLabel("\(subcategory.moneyBehavior == .expenseTracker ? AppLocalization.text("Spent") : AppLocalization.text("Balance")) \(currencyString(compactAmountValue))")
    }

    private var amountColor: Color {
        AppTheme.cardAmountColor(status: amountStatus, behavior: subcategory.moneyBehavior)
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
              let target = subcategory.targetAmount,
              target > 0 else { return false }
        return subcategory.remainingAmount + 0.001 >= target
    }

    private func currencyString(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }
}

enum CategoryCardLayout {
    static let minimumHeight: CGFloat = 110

    static func columnCount(for size: DynamicTypeSize) -> Int {
        if size.isAccessibilitySize { return 1 }
        return size >= .xxLarge ? 2 : 3
    }
}
