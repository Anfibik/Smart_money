import SwiftUI

struct ExpenseSheetView: View {
    @ObservedObject var model: AppBudgetViewModel
    let target: ExpenseTarget
    let currencyCode: String
    @Binding var expenseInput: String
    let onCancel: () -> Void

    @State private var isSubmitting = false
    @State private var showsSchedules = false
    @State private var showsNewSchedule = false
    @State private var editingSchedule: ScheduledExpense?
    @State private var editedInput = ""
    @State private var showsIcons = false
    @State private var showsRename = false
    @State private var confirmsHide = false
    @State private var confirmsDelete = false
    @State private var name = ""

    private var category: SharedCategoryBudgetState? {
        target.category == .essentials ? model.state?.essentials : model.state?.wants
    }

    private var card: ExpenseCardState? {
        category?.cards.first { $0.id == target.id }
    }

    private var currentCardAmount: Double { category?.remainingAmount ?? 0 }

    private var scheduleCount: Int {
        model.schedules(for: target.id).filter { !$0.isPaused }.count
    }

    private var keypadInput: Binding<String> {
        editingSchedule == nil ? $expenseInput : $editedInput
    }

    private var enteredAmount: Double {
        CurrencyInputFormatter.value(from: keypadInput.wrappedValue, allowsNegative: false)
    }

    var canPay: Bool {
        !isSubmitting && BudgetInputLimit.isValid(enteredAmount) && enteredAmount > 0
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(currency(currentCardAmount))
                    .font(.title.monospacedDigit().weight(.semibold))
                    .foregroundStyle(
                        currentCardAmount < -0.005
                            ? AppTheme.negative
                            : AppTheme.primaryText
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .accessibilityLabel(AppLocalization.text("Category budget"))
                    .accessibilityValue(currency(currentCardAmount))

                if let editingSchedule {
                    Label(AppLocalization.text("Change scheduled amount"), systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.accent)
                    if let date = editingSchedule.nextDate() {
                        Text(date, format: .dateTime.day().month(.wide).year().hour().minute())
                            .font(.caption)
                    }
                } else if scheduleCount > 0 {
                    Button { showsSchedules = true } label: {
                        Label(AppLocalization.format("Scheduled expenses: %@", String(scheduleCount)), systemImage: "calendar")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AppTheme.accent.opacity(0.12), in: Capsule())
                    }
                }

                CardMonthlyHistoryView(rows: historyRows)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .frame(maxHeight: .infinity)

                amountCard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                customKeyboard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .background(AppTheme.appBackground)
            }
            .background(AppTheme.appBackground.ignoresSafeArea())
            .disabled(isSubmitting)
            .interactiveDismissDisabled(isSubmitting)
            .navigationTitle(card?.localizedName() ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "chevron.left")
                            .frame(width: 44, height: 44)
                            .accessibilityLabel(AppLocalization.text("Back"))
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let card, editingSchedule == nil, !ExpenseCardAction.options(for: card).isEmpty {
                        CardManagementActionsView(card: card, select: select)
                            .disabled(isSubmitting)
                    }
                }
            }
            .sheet(isPresented: $showsSchedules) {
                ScheduledExpensesView(model: model, cardID: target.id, currencyCode: currencyCode) { item in
                    editedInput = CurrencyInputFormatter.string(item.amount)
                    editingSchedule = item
                }
                .budgetOperationStatus(model)
            }
            .sheet(isPresented: $showsNewSchedule) {
                NavigationStack {
                    ScheduleEditor(model: model, cardID: target.id, currencyCode: currencyCode, amount: enteredAmount) {
                        expenseInput = ""
                    }
                }
                .budgetOperationStatus(model)
            }
            .sheet(isPresented: $showsIcons) {
                SubcategoryIconPickerSheetView(selectedIconName: Binding(
                    get: { card?.iconName ?? SubcategoryIconCatalog.fallbackSymbol },
                    set: { icon in
                        if let card { updateCard(name: card.name, icon: icon) }
                    }
                ), isPresented: $showsIcons)
                .presentationDetents([.medium, .large])
            }
            .alert(AppLocalization.text("Rename"), isPresented: $showsRename) {
                TextField(AppLocalization.text("Name"), text: $name)
                Button(AppLocalization.text("Cancel"), role: .cancel) {}
                Button(AppLocalization.text("Save")) {
                    if let card { updateCard(name: name, icon: card.iconName) }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog(AppLocalization.text("Pause scheduled expenses?"),
                                isPresented: $confirmsHide, titleVisibility: .visible) {
                Button(AppLocalization.text("Pause until restored")) { hideCard(pause: true) }
                Button(AppLocalization.text("Keep charging")) { hideCard(pause: false) }
                Button(AppLocalization.text("Cancel"), role: .cancel) {}
            } message: {
                Text(AppLocalization.text("Payments missed while paused will be skipped."))
            }
            .confirmationDialog(AppLocalization.text("Delete card?"),
                                isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button(AppLocalization.text("Delete"), role: .destructive) {
                    save(closesCard: true) {
                        try model.removeExpenseCard(category: target.category, id: target.id)
                    }
                }
                Button(AppLocalization.text("Cancel"), role: .cancel) {}
            } message: {
                if scheduleCount > 0 { Text(AppLocalization.text("Scheduled expenses for this card will be cancelled.")) }
            }
        }
    }

    private func select(_ action: ExpenseCardAction) {
        switch action {
        case .hide:
            if scheduleCount > 0 { confirmsHide = true } else { hideCard(pause: false) }
        case .icon: showsIcons = true
        case .rename:
            name = card?.name ?? ""
            showsRename = true
        case .delete: confirmsDelete = true
        }
    }

    private var amountCard: some View {
        AmountEntryCardView(amountInput: keypadInput, currencyCode: currencyCode)
    }

    var customKeyboard: AmountKeypadView {
        if let editingSchedule {
            return AmountKeypadView(
                amountInput: keypadInput, canSubmit: canPay,
                submitTitle: AppLocalization.text("Save"), disabledSubmitTitle: AppLocalization.text("Save"),
                onSubmit: { saveAmount(for: editingSchedule) },
                secondaryTitle: AppLocalization.text("Cancel"), canPerformSecondary: true,
                onSecondary: { self.editingSchedule = nil }, secondaryColor: AppTheme.cardBackground
            )
        }
        return AmountKeypadView(
            amountInput: keypadInput,
            canSubmit: canPay,
            submitTitle: AppLocalization.text("Pay"),
            disabledSubmitTitle: AppLocalization.text("Payment unavailable"),
            onSubmit: submitPayment,
            secondaryTitle: AppLocalization.text("Schedule expense"),
            canPerformSecondary: canPay,
            onSecondary: { if canPay { showsNewSchedule = true } },
            secondaryColor: AppTheme.accent.opacity(0.18),
            secondaryForegroundColor: AppTheme.accent
        )
    }

    private func saveAmount(for schedule: ScheduledExpense) {
        guard canPay, let date = schedule.nextDate() else { return }
        let updated = ScheduledExpense(cardID: target.id, amount: enteredAmount, date: date,
                                       hour: schedule.hour, frequency: schedule.frequency, replacing: schedule)
        save(closesCard: false, onSuccess: { editingSchedule = nil }) {
            try model.saveSchedule(updated, replacing: schedule)
        }
    }

    private var historyRows: [CardHistoryRow] {
        CardHistoryService().rows(from: model.historyEntries, cardID: target.id,
                                  financeAccounts: model.state?.finance.accounts ?? [])
    }

    private func hideCard(pause: Bool) {
        save(closesCard: true) {
            try model.setExpenseCardVisibility(false, cardID: target.id, in: target.category, pauseSchedules: pause)
        }
    }

    private func updateCard(name: String, icon: String) {
        save(closesCard: false) {
            try model.updateExpenseCard(category: target.category, id: target.id, name: name, icon: icon)
        }
    }

    private func submitPayment() {
        guard canPay else { return }
        let amount = enteredAmount
        save(closesCard: true) {
            let now = Date()
            try model.registerExpense(category: target.category, cardID: target.id, amount: amount,
                                      for: BudgetPeriod(date: now), createdAt: now)
        }
    }

    private func save(closesCard: Bool, onSuccess: @escaping () -> Void = {}, action: @escaping () throws -> Void) {
        guard !isSubmitting else { return }
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await model.performSavedAction(action)
                onSuccess()
                if closesCard { onCancel() }
            } catch { model.showOperationError(error) }
        }
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }

}
