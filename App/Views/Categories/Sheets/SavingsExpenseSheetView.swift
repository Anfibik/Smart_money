import SwiftUI

struct SavingsExpenseSheetView: View {
    @ObservedObject var model: AppBudgetViewModel
    let savingsID: UUID
    let amount: Double
    let onRecorded: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.categoryDisplayMode) private var displayMode
    @ScaledMetric(relativeTo: .caption) private var titleSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 24
    @State private var selection: (category: SharedExpenseCategoryKind, id: UUID)?
    @State private var creationTarget: AddSubcategoryTarget?
    @State private var submitting = false

    private var layout: CategoryCardLayout { CategoryCardLayout(for: size, mode: displayMode) }
    private var sufficientFunds: Bool {
        guard let savings = model.state?.finance.accounts.first(where: { $0.id == savingsID && $0.kind == .savings })
        else { return false }
        return amount > 0 && amount <= savings.balanceAmount
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(SharedExpenseCategoryKind.allCases) { category in
                        cardGrid(category)
                    }
                    hiddenCards
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { confirmation }
            .background(AppTheme.appBackground.ignoresSafeArea())
            .navigationTitle(AppLocalization.text("Choose a card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.text("Back")) { dismiss() }
                }
            }
            .sheet(item: $creationTarget) { target in
                AddSubcategorySheetView(model: model, target: target) { id in
                    selection = (.wants, id)
                }
                .budgetOperationStatus(model)
            }
        }
        .budgetOperationStatus(model)
    }

    private func cardGrid(_ category: SharedExpenseCategoryKind) -> some View {
        let type: ExpenseCategoryType = category == .essentials ? .essentials : .wants
        let cards = Dictionary(uniqueKeysWithValues: model.expenseCards(in: category, visible: true).map { ($0.id, $0) })
        let ordered = model.orderedCardIDs(in: type).compactMap { cards[$0] }
        let columns = Array(repeating: GridItem(.flexible(), spacing: layout.spacing), count: layout.columnCount)
        return VStack(alignment: .leading, spacing: 10) {
            Text(type.title).font(.headline)
            LazyVGrid(columns: columns, spacing: layout.spacing) {
                ForEach(ordered) { card in
                    let selected = selection?.id == card.id
                    Button {
                        selection = (category, card.id)
                    } label: {
                        VStack(spacing: 4 * layout.scale) {
                            Group {
                                if size.isAccessibilitySize {
                                    Text(card.localizedName()).fixedSize(horizontal: false, vertical: true)
                                } else {
                                    Text(card.localizedName()).lineLimit(2, reservesSpace: true)
                                }
                            }
                                .font(.system(size: titleSize * layout.scale, weight: .semibold))
                                .minimumScaleFactor(0.7)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 5 * layout.scale)
                            Image(systemName: card.iconName)
                                .font(.system(size: iconSize * layout.scale))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6 * layout.scale)
                        .frame(maxWidth: .infinity, minHeight: 86 * layout.scale)
                        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: layout.cornerRadius))
                        .overlay(alignment: .bottomTrailing) {
                            if selected {
                                RoundedRectangle(cornerRadius: layout.cornerRadius).stroke(AppTheme.accent, lineWidth: 2)
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.accent)
                                    .font(.caption).padding(4)
                            }
                        }
                    }
                    .accessibilityLabel(card.localizedName())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                if category == .wants, let wants = model.state?.wants {
                    Button {
                        creationTarget = AddSubcategoryTarget(id: wants.id, type: type, title: type.title, budgetBehavior: .sharedPool)
                    } label: {
                        Image(systemName: "plus").font(.title2.bold()).foregroundStyle(AppTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: 86 * layout.scale)
                            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: layout.cornerRadius))
                    }
                    .accessibilityLabel(AppLocalization.text("Add a card"))
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var hiddenCards: some View {
        let categories = SharedExpenseCategoryKind.allCases.filter { !model.expenseCards(in: $0, visible: false).isEmpty }
        if !categories.isEmpty {
            DisclosureGroup(AppLocalization.text("Hidden cards")) {
                ForEach(categories) { category in
                    let type: ExpenseCategoryType = category == .essentials ? .essentials : .wants
                    ForEach(model.expenseCards(in: category, visible: false)) { card in
                        Button {
                            Task {
                                do {
                                    try await model.performSavedAction {
                                        try model.setExpenseCardVisibility(true, cardID: card.id, in: category)
                                    }
                                    selection = (category, card.id)
                                } catch { model.showOperationError(error) }
                            }
                        } label: {
                            HStack {
                                Label(card.localizedName(), systemImage: card.iconName)
                                Spacer()
                                Text(type.title).font(.caption).foregroundStyle(.secondary)
                                Image(systemName: "eye").foregroundStyle(AppTheme.accent)
                            }
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(AppLocalization.text("Restore and select"))
                    }
                }
            }
            .padding(12)
            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var confirmation: some View {
        VStack(spacing: 10) {
            HStack {
                Text(AppLocalization.text("From savings")).foregroundStyle(.secondary)
                Spacer()
                Text(AppCurrencyFormatter.string(amount, currencyCode: model.state?.currencyCode ?? "UAH"))
                    .font(.headline.monospacedDigit())
            }
            if !sufficientFunds {
                Text(AppLocalization.text("You cannot withdraw more than the card’s current balance."))
                    .font(.footnote).foregroundStyle(AppTheme.negative)
            } else if let selection, let card = model.expenseCards(in: selection.category, visible: true)
                .first(where: { $0.id == selection.id }) {
                Label(card.localizedName(), systemImage: card.iconName).font(.subheadline).lineLimit(2)
            }
            Button(action: record) {
                Text(AppLocalization.text("Record as expense")).font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.accent)
            .disabled(selection == nil || submitting || !sufficientFunds)
        }
        .padding(16)
        .background(.bar)
    }

    private func record() {
        guard let selection, !submitting, sufficientFunds else { return }
        submitting = true
        Task {
            do {
                let now = Date()
                try await model.performSavedAction(now: now) {
                    try model.performFinanceOperation(
                        .withdrawSavings(accountID: savingsID, amount: amount,
                            destination: .expense(category: selection.category, cardID: selection.id)),
                        for: BudgetPeriod(date: now), createdAt: now
                    )
                }
                onRecorded()
            } catch {
                submitting = false
                model.showOperationError(error)
            }
        }
    }
}
