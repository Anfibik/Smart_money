import SwiftUI

struct SubcategoryCardView: View {
    let subcategory: SubcategoryAllocation
    let currencyCode: String
    let amountStatus: CardAmountIndicator.Status
    let onTap: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.categoryDisplayMode) private var displayMode
    @ScaledMetric(relativeTo: .caption) private var minimumHeight = CategoryCardLayout.minimumHeight
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 24
    @ScaledMetric(relativeTo: .caption) private var titleSize: CGFloat = 12

    private var layout: CategoryCardLayout { CategoryCardLayout(for: dynamicTypeSize, mode: displayMode) }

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
                .font(.system(size: titleSize * layout.scale, weight: .semibold))
                .foregroundStyle(titleColor)
                .multilineTextAlignment(.center)
                .allowsTightening(true)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6 * layout.scale)

            Spacer(minLength: 4 * layout.scale)

            Image(systemName: subcategory.iconName)
                .font(.system(size: iconSize * layout.scale, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)

            Spacer(minLength: 4 * layout.scale)

            compactAmount
                .padding(.bottom, 5 * layout.scale)
        }
        .padding(.horizontal, 6 * layout.scale)
        .frame(maxWidth: .infinity, minHeight: minimumHeight * layout.scale, alignment: .topLeading)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: layout.cornerRadius))
        .overlay {
            if isCompletedGoal {
                RoundedRectangle(cornerRadius: layout.cornerRadius)
                    .stroke(Color.green, lineWidth: 2 * layout.scale)
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { onTap() }
    }

    private var compactAmount: some View {
        Text(currencyString(compactAmountValue))
            .font(.system(size: 12 * layout.scale, weight: .medium))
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

struct CategoryCardLayout {
    static let minimumHeight: CGFloat = 110

    let columnCount: Int
    var scale: CGFloat { columnCount == 4 ? 0.75 : 1 }
    var spacing: CGFloat { 8 * scale }
    var cornerRadius: CGFloat { 10 * scale }

    init(for size: DynamicTypeSize, mode: CategoryDisplayMode = .standard) {
        columnCount = size.isAccessibilitySize ? 1 : (size >= .xxLarge ? 2 : (mode == .standard ? 3 : 4))
    }
}
