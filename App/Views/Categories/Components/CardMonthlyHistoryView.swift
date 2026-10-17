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
                        ForEach(rows) { row in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.title)
                                        .font(.caption.weight(.medium))
                                    Text(AppDateFormatter.string(row.createdAt, style: .cardTimestamp))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 8)

                                Text(amountText(row))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(row.amount >= 0 ? AppTheme.positive : AppTheme.negative)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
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

    private func amountText(_ row: CardHistoryRow) -> String {
        let sign = row.amount >= 0 ? "+" : "−"
        return sign + AppCurrencyFormatter.string(
            abs(row.amount),
            currencyCode: row.currencyCode
        )
    }
}
