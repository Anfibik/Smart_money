import SwiftUI

struct SubcategoryCardView: View {
    let subcategory: SubcategoryAllocation
    let isDetailSideVisible: Bool
    let currencyCode: String
    let onTap: () -> Void
    let onToggleDetailMode: () -> Void
    let onLongPress: () -> Void

    @State private var suppressSingleTapAfterDoubleTap = false

    private enum CardState {
        case normal
        case negative
    }

    var body: some View {
        ZStack {
            compactSide
                .opacity(isDetailSideVisible ? 0 : 1)

            detailSide
                .opacity(isDetailSideVisible ? 1 : 0)
                .rotation3DEffect(
                    .degrees(180),
                    axis: (x: 0, y: 1, z: 0)
                )
        }
        .rotation3DEffect(
            .degrees(isDetailSideVisible ? 180 : 0),
            axis: (x: 0, y: 1, z: 0)
        )
        .animation(.easeInOut(duration: 0.28), value: isDetailSideVisible)
        .frame(
            maxWidth: .infinity,
            minHeight: 96,
            maxHeight: 96,
            alignment: .topLeading
        )
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay {
            if let roleColor {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(roleColor.opacity(0.5), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .highPriorityGesture(
            TapGesture(count: 2).onEnded {
                suppressSingleTapAfterDoubleTap = true
                onToggleDetailMode()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    suppressSingleTapAfterDoubleTap = false
                }
            }
        )
        .onTapGesture {
            guard !suppressSingleTapAfterDoubleTap else { return }
            onTap()
        }
        .onLongPressGesture(minimumDuration: 0.5, perform: onLongPress)
    }

    private var compactSide: some View {
        VStack(spacing: 0) {
            titleRow(alignment: .center)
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
        .overlay(alignment: .topTrailing) {
            systemLockBadge
        }
    }

    private var detailSide: some View {
        Group {
            switch subcategory.moneyBehavior {
            case .expenseTracker:
                trackerDetailSide
            case .reservedExpense:
                reserveDetailSide
            case .allocatedExpense, .financeAccount:
                allocatedDetailSide
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var compactAmount: some View {
        VStack(spacing: 1) {
            Text(compactAmountTitle)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(roleColor ?? .secondary)
                .lineLimit(1)

            Text(currencyString(compactAmountValue))
                .font(.caption2.weight(.medium))
                .foregroundStyle(roleColor ?? .secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .allowsTightening(true)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
    }

    private var allocatedDetailSide: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Текущий месяц")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            detailMetricRow(
                title: "+",
                value: currencyString(subcategory.monthlyIncomeDistributionAmount),
                symbolColor: AppTheme.positive,
                valueColor: AppTheme.positive
            )
            detailMetricRow(
                title: "-",
                value: currencyString(subcategory.monthlyExpenseAmount),
                symbolColor: AppTheme.negative,
                valueColor: AppTheme.negative
            )
            detailMetricRow(
                title: "→←",
                value: currencyString(subcategory.monthlyOtherIncomingAmount),
                symbolColor: paleGreen,
                valueColor: paleGreen
            )
            detailMetricRow(
                title: "←→",
                value: currencyString(subcategory.monthlyOtherOutgoingAmount),
                symbolColor: paleRed,
                valueColor: paleRed
            )
            dividerLine
            minimumRow
        }
    }

    private var trackerDetailSide: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Потрачено за месяц")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(currencyString(subcategory.monthlyExpenseAmount))
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.negative)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            Spacer(minLength: 0)
            dividerLine
            Label("Из бюджета категории", systemImage: "arrow.down.right")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(AppTheme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var reserveDetailSide: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Резерв")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.warning)

            Text(currencyString(subcategory.remainingAmount))
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.warning)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            detailMetricRow(
                title: "-",
                value: currencyString(subcategory.monthlyExpenseAmount),
                symbolColor: AppTheme.negative,
                valueColor: AppTheme.negative
            )
            dividerLine
            minimumRow
        }
    }

    @ViewBuilder
    private var systemLockBadge: some View {
        if subcategory.isRequired {
            Image(systemName: "lock.fill")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(5)
                .background(
                    Circle()
                        .fill(AppTheme.cardBackground.opacity(0.92))
                )
                .padding(5)
                .accessibilityLabel("Обязательная карточка")
        }
    }

    private func titleRow(alignment: HorizontalAlignment) -> some View {
        HStack(spacing: 6) {
            Text(subcategory.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .allowsTightening(true)
        }
        .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
    }

    private var state: CardState {
        if rawBalance < -0.01 {
            return .negative
        }

        return .normal
    }

    private var rawBalance: Double {
        subcategory.allocatedAmount - subcategory.spentAmount
    }

    private var paleGreen: Color {
        AppTheme.positive.opacity(0.62)
    }

    private var paleRed: Color {
        AppTheme.negative.opacity(0.62)
    }

    private var statusColor: Color {
        switch state {
        case .normal:
            return .primary
        case .negative:
            return AppTheme.negative
        }
    }

    private var compactAmountTitle: String {
        switch subcategory.moneyBehavior {
        case .expenseTracker:
            return "ПОТРАЧЕНО"
        case .reservedExpense:
            return "РЕЗЕРВ"
        case .allocatedExpense, .financeAccount:
            return "ОСТАТОК"
        }
    }

    private var compactAmountValue: Double {
        switch subcategory.moneyBehavior {
        case .expenseTracker:
            return subcategory.monthlyExpenseAmount
        case .reservedExpense, .allocatedExpense, .financeAccount:
            return subcategory.remainingAmount
        }
    }

    private var roleColor: Color? {
        switch subcategory.moneyBehavior {
        case .expenseTracker:
            return AppTheme.accent
        case .reservedExpense:
            return AppTheme.warning
        case .allocatedExpense, .financeAccount:
            return nil
        }
    }

    private var cardBackground: Color {
        guard let roleColor else { return AppTheme.cardBackground }
        return AppTheme.cardBackground.opacity(0.96).mix(with: roleColor, by: 0.04)
    }

    private var minimumRow: some View {
        Text("\(subcategory.moneyBehavior == .reservedExpense ? "резерв:" : "мин.:") \(formattedAmount(subcategory.minLimit ?? 0))")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func detailMetricRow(
        title: String,
        value: String,
        symbolColor: Color = .primary,
        valueColor: Color = .primary
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .foregroundStyle(symbolColor)
                .frame(width: 20, alignment: .center)
            Spacer(minLength: 4)
            Text(value)
                .foregroundStyle(valueColor)
        }
        .font(.caption2)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func formattedAmount(_ value: Double) -> String {
        String(format: "%.2f", max(0, value)).replacingOccurrences(of: ".00", with: "")
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.35))
            .frame(height: 1)
            .frame(maxWidth: .infinity)
    }

    private func currencyString(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }
}
