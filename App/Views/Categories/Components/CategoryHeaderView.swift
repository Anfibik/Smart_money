import SwiftUI

struct CategoryHeaderView: View {
    let category: CategoryAllocation
    let currencyCode: String
    let isExpanded: Bool
    let isInteractive: Bool
    let onTap: () -> Void

    var showsBudgetSummary: Bool {
        categoryUsesSharedPool
    }

    var remainingTitle: String {
        categoryHasDeficit ? AppLocalization.text("Over limit") : AppLocalization.text("Available")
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
        Group {
            if showsBudgetSummary {
                expenseHeader
            } else {
                ZStack(alignment: .trailing) {
                    title.frame(maxWidth: .infinity)
                    if isInteractive {
                        disclosure
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    private var expenseHeader: some View {
        VStack(spacing: 4) {
            CategoryHeaderRowLayout(kind: .labels) {
                caption(remainingTitle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                title
                HStack(spacing: 4) {
                    caption(AppLocalization.text("Spent"))
                    if isInteractive {
                        disclosure.font(.caption.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityHidden(true)
            }

            CategoryHeaderRowLayout(kind: .amounts) {
                summaryAmount(remainingTitle, value: currency(category.remainingAmount),
                    color: categoryHasDeficit ? AppTheme.negative : AppTheme.primaryText.opacity(0.8),
                    alignment: .leading, fontSize: 12)
                CategoryBudgetIndicatorView(category: category, currencyCode: currencyCode,
                    showsLegend: false, barHeight: 6)
                    .accessibilityHidden(true)
                summaryAmount(AppLocalization.text("Spent"), value: currency(category.monthlyExpenseAmount),
                    color: AppTheme.warning, alignment: .trailing, fontSize: 14)
            }
        }
    }

    private var title: some View {
        Text(category.type.title)
            .font(.headline)
            .foregroundStyle(categoryHasDeficit ? AppTheme.negative : AppTheme.primaryText)
            .lineLimit(1)
            .minimumScaleFactor(categoryUsesSharedPool ? 0.7 : 0.82)
    }

    private var disclosure: some View {
        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private func caption(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private func summaryAmount(
        _ title: String, value: String, color: Color,
        alignment: Alignment, fontSize: CGFloat
    ) -> some View {
        Text(value)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .allowsTightening(true)
            .frame(maxWidth: .infinity, alignment: alignment)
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

struct CategoryHeaderRowLayout: Layout {
    enum Kind { case labels, amounts }

    let kind: Kind
    private let spacing: CGFloat = 6

    func columnWidths(totalWidth: CGFloat, idealWidths: [CGFloat]) -> [CGFloat] {
        let usable = max(0, totalWidth - 2 * spacing)
        switch kind {
        case .labels:
            let center = min(idealWidths[1], usable * 0.5)
            let side = (usable - center) / 2
            return [side, center, side]
        case .amounts:
            let left = idealWidths[0] + 3
            let right = idealWidths[2] + 3
            let side = max(left, right)
            let amountSpace = max(0, usable - 12)
            if 2 * side <= amountSpace {
                return [side, usable - 2 * side, side]
            }

            // Give the longer amount more space before shrinking either value.
            let scale = min(1, amountSpace / (left + right))
            return [left * scale, usable - (left + right) * scale, right * scale]
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealWidths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let width = proposal.width ?? idealWidths.reduce(0, +) + 2 * spacing
        let widths = columnWidths(totalWidth: width, idealWidths: idealWidths)
        let height = zip(subviews, widths).map { subview, width in
            subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = columnWidths(totalWidth: bounds.width,
                                  idealWidths: subviews.map { $0.sizeThatFits(.unspecified).width })
        var x = bounds.minX
        for (index, width) in widths.enumerated() {
            let contentWidth = index == 1 && kind == .amounts ? min(96, width) : width
            subviews[index].place(at: CGPoint(x: x + width / 2, y: bounds.midY), anchor: .center,
                                  proposal: ProposedViewSize(width: contentWidth, height: nil))
            x += width + spacing
        }
    }
}

struct NoFlashButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
