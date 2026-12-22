import SwiftUI

/// No live model or editing actions are passed to the archive.
struct ArchivedMonthView: View {
    let snapshot: BudgetMonthlySnapshot
    let history: [AppBudgetHistoryEntry]
    @Binding var expandedCategoryIDs: Set<UUID>
    @State private var selectedCard: SubcategoryAllocation?

    var body: some View {
        if let details = snapshot.details {
            let distribution = AppBudgetPresentationAdapter.distribution(details: details, income: snapshot.incomeAmount)
            VStack(spacing: 8) {
                ForEach(distribution.categoryAllocations) { category in
                    let expanded = expandedCategoryIDs.contains(category.id)
                    VStack(spacing: 0) {
                        CategoryHeaderView(category: category, currencyCode: details.currencyCode,
                                           isExpanded: expanded, isInteractive: true) {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                if expanded {
                                    expandedCategoryIDs.remove(category.id)
                                } else {
                                    expandedCategoryIDs.insert(category.id)
                                }
                            }
                        }
                        if expanded {
                            CategoryExpandedContentView(
                                category: category, currencyCode: details.currencyCode,
                                showsAddSubcategoryButton: false, canAddSubcategory: false,
                                onSubcategoryTap: { selectedCard = $0 },
                                orderedCardIDs: details.orderedCardIDs(in: category.type),
                                onMoveCard: nil, onAddTap: {}
                            )
                        }
                    }
                    .background(AppTheme.panelBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .sheet(item: $selectedCard) { card in
                ArchivedCardHistoryView(
                    card: card, period: snapshot.period, currencyCode: details.currencyCode,
                    exchangeRate: details.finance.accounts.first { $0.id == card.id }?.exchangeRate,
                    rows: CardHistoryService().archivedRows(from: history, cardID: card.id, snapshot: snapshot)
                )
            }
        } else {
            Label(AppLocalization.text("Detailed statistics are unavailable for this month"), systemImage: "calendar")
                .font(.subheadline)
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("dashboard.archiveUnavailable")
        }
    }
}

struct ArchivedCardHistoryView: View {
    let card: SubcategoryAllocation
    let period: BudgetPeriod
    let currencyCode: String
    let exchangeRate: Double?
    let rows: [CardHistoryRow]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                let isExpense = card.moneyBehavior == .expenseTracker
                let amount = isExpense ? card.monthlyExpenseAmount : card.remainingAmount
                let label = isExpense ? AppLocalization.text("Spent") : AppLocalization.text("Balance")
                Text("\(label) · \(AppDateFormatter.monthName(period.month)) \(String(period.year))")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(AppCurrencyFormatter.string(amount, currencyCode: card.balanceCurrencyCode ?? currencyCode))
                    .font(.title.monospacedDigit().weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let code = card.balanceCurrencyCode, let exchangeRate {
                    Text("1 \(code) = \(CurrencyInputFormatter.string(exchangeRate, maximumFractionDigits: 6)) \(currencyCode)")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                } else if let target = card.targetAmount {
                    Text(AppLocalization.format("Target: %@", AppCurrencyFormatter.string(target, currencyCode: currencyCode)))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                CardMonthlyHistoryView(rows: rows)
            }
            .padding(16)
            .background(AppTheme.appBackground.ignoresSafeArea())
            .navigationTitle(card.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.text("Back")) { dismiss() }
                }
            }
        }
    }
}
