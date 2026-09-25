import SwiftUI

struct CategoryHeaderView: View {
    let category: CategoryAllocation
    let currencyCode: String
    let isExpanded: Bool
    let isInteractive: Bool
    let onTap: () -> Void

    var body: some View {
        Group {
            if isInteractive {
                Button(action: onTap) {
                    headerContent
                }
                .buttonStyle(NoFlashButtonStyle())
            } else {
                headerContent
            }
        }
    }

    private var headerContent: some View {
        VStack(spacing: categoryUsesSharedPool ? 8 : 0) {
            titleRow

            if categoryUsesSharedPool {
                budgetSummary

                CategoryBudgetIndicatorView(
                    category: category,
                    currencyCode: currencyCode,
                    showsLegend: false,
                    barHeight: 6
                )
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var titleRow: some View {
        if categoryUsesSharedPool {
            HStack(spacing: 8) {
                Text(category.type.title)
                    .font(.headline)
                    .foregroundStyle(
                        categoryHasDeficit ? AppTheme.negative : AppTheme.primaryText
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 8)

                if isInteractive {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            ZStack {
                Text(category.type.title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .frame(maxWidth: .infinity, alignment: .center)

                if isInteractive {
                    HStack {
                        Spacer(minLength: 0)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var budgetSummary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            summaryAmount(
                "Остаток", value: currency(category.remainingAmount),
                color: categoryHasDeficit ? AppTheme.negative : AppTheme.primaryText.opacity(0.8),
                alignment: .leading, fontSize: 12
            )
            summaryAmount(
                "Потрачено", value: "−\(currency(category.monthlyExpenseAmount))",
                color: AppTheme.warning, alignment: .center
            )
            summaryAmount(
                "Бюджет", value: currency(category.allocatedAmount),
                color: AppTheme.primaryText.opacity(0.8), alignment: .trailing, fontSize: 12
            )
        }
        .padding(.top, 2)
    }

    private func summaryAmount(
        _ title: String, value: String, color: Color,
        alignment: HorizontalAlignment, fontSize: CGFloat = 14
    ) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .allowsTightening(true)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }

    private var categoryHasDeficit: Bool {
        categoryUsesSharedPool && category.remainingAmount < -0.005
    }

    private var categoryUsesSharedPool: Bool {
        category.budgetBehavior == .sharedPool
    }
}

struct NoFlashButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
