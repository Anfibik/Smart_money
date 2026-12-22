import SwiftUI

struct CardMonthlyHistoryView: View {
    let rows: [CardHistoryRow]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if rows.isEmpty {
                    Text(AppLocalization.text("No transactions yet"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 {
                                Rectangle()
                                    .fill(AppTheme.primaryText.opacity(0.4))
                                    .frame(height: 1)
                                    .accessibilityHidden(true)
                            }
                            historyEntry(row)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func historyEntry(_ row: CardHistoryRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(row.title)
                    .font(.caption.weight(.medium))
                Text(AppDateFormatter.string(row.createdAt, style: .cardTimestamp))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let categoryName = row.categoryName {
                labeledAmount(categoryName, amount: row.displayedAmount,
                              currencyCode: row.currencyCode, color: amountColor(row.displayedAmount))
            } else if row.transfers.isEmpty {
                amountLabel(row.displayedAmount, currencyCode: row.currencyCode,
                            color: amountColor(row.displayedAmount))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            ForEach(row.transfers) { transfer in
                labeledAmount(transfer.sourceName, amount: -transfer.amount,
                              currencyCode: row.currencyCode, color: AppTheme.accent)
            }
            if row.previousOverrunCoverage > 0 {
                Text(AppLocalization.format("Including previous overrun: %@",
                    AppCurrencyFormatter.string(row.previousOverrunCoverage, currencyCode: row.currencyCode)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func labeledAmount(_ title: String, amount: Double, currencyCode: String,
                               color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            amountLabel(amount, currencyCode: currencyCode, color: color)
        }
        .accessibilityElement(children: .combine)
    }

    private func amountLabel(_ amount: Double, currencyCode: String, color: Color) -> some View {
        Text(amountText(amount, currencyCode: currencyCode))
            .font(.caption.monospacedDigit().weight(.semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func amountColor(_ amount: Double) -> Color {
        if abs(amount) < 0.005 { return AppTheme.primaryText.opacity(0.6) }
        return amount > 0 ? AppTheme.positive : AppTheme.negative
    }

    private func amountText(_ amount: Double, currencyCode: String) -> String {
        let sign = abs(amount) < 0.005 ? "" : (amount > 0 ? "+" : "−")
        return sign + AppCurrencyFormatter.string(
            abs(amount),
            currencyCode: currencyCode
        )
    }
}
