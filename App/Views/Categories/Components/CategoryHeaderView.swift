import SwiftUI

struct CategoryHeaderView: View {
    let category: CategoryAllocation
    let currencyCode: String
    let isExpanded: Bool
    let isInteractive: Bool
    let onTap: () -> Void

    var showsBudgetSummary: Bool {
        categoryUsesSharedPool && !isExpanded
    }

    var remainingTitle: String {
        categoryHasDeficit ? AppLocalization.text("Over limit") : AppLocalization.text("Remaining")
    }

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
                VStack(spacing: 0) {
                    CategorySummaryRevealLayout(progress: showsBudgetSummary ? 1 : 0) {
                        budgetSummary
                            .padding(.bottom, 8)
                    }
                    .clipped()
                    .accessibilityHidden(!showsBudgetSummary)

                    CategoryBudgetIndicatorView(
                        category: category,
                        currencyCode: currencyCode,
                        showsLegend: false,
                        barHeight: 6
                    )
                    .accessibilityHidden(true)
                }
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
                remainingTitle, value: currency(category.remainingAmount),
                color: categoryHasDeficit ? AppTheme.negative : AppTheme.primaryText.opacity(0.8),
                alignment: .leading, fontSize: 12
            )
            summaryAmount(
                AppLocalization.text("Spent"), value: currency(category.monthlyExpenseAmount),
                color: AppTheme.warning, alignment: .center
            )
            summaryAmount(
                AppLocalization.text("Budget"), value: currency(category.allocatedAmount),
                color: category.allocatedAmount < -0.005 ? AppTheme.negative : AppTheme.primaryText.opacity(0.8),
                alignment: .trailing, fontSize: 12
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

/// Цифры сохраняют полную высоту, а нижняя граница их видимой области
/// движется вместе с полосой. Нет независимого затухания или сжатия текста.
struct CategorySummaryRevealLayout: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func revealedHeight(for contentHeight: CGFloat) -> CGFloat {
        max(0, contentHeight) * min(1, max(0, progress))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let size = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: revealedHeight(for: size.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let content = subviews.first else { return }
        let fullSize = content.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        content.place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: fullSize.height)
        )
    }
}

struct NoFlashButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
