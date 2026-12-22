import SwiftUI

private extension ExpenseRepeat {
    var title: String {
        switch self {
        case .once: AppLocalization.text("No repeat")
        case .daily: AppLocalization.text("Daily")
        case .weekly: AppLocalization.text("Weekly")
        case .monthly: AppLocalization.text("Monthly")
        }
    }
}

struct ScheduledExpensesView: View {
    @ObservedObject var model: AppBudgetViewModel
    let cardID: UUID
    let currencyCode: String
    let onChangeAmount: (ScheduledExpense) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: ScheduledExpense?

    var body: some View {
        NavigationStack {
            let schedules = model.schedules(for: cardID)
            List(schedules) { item in
                HStack {
                    Button { selected = item } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(AppCurrencyFormatter.string(item.amount, currencyCode: currencyCode))
                                    .font(.headline.monospacedDigit())
                                Text(item.frequency.title)
                                    .foregroundStyle(AppTheme.accent)
                                if let date = item.nextDate() {
                                    Text(date, format: .dateTime.day().month(.wide).year().hour().minute())
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                    Button {
                        onChangeAmount(item)
                        dismiss()
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(AppLocalization.text("Change scheduled amount"))
                }
                .listRowBackground(AppTheme.panelBackground)
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.appBackground)
            .navigationTitle(AppLocalization.text("Scheduled expenses"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { backButton }
            .navigationDestination(item: $selected) { item in
                ScheduleEditor(model: model, cardID: cardID, currencyCode: currencyCode,
                               amount: item.amount, original: item)
            }
            .onChange(of: schedules.isEmpty) { _, empty in if empty { dismiss() } }
        }
    }

    private var backButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(AppLocalization.text("Back"), systemImage: "chevron.left") { dismiss() }
                .labelStyle(.iconOnly)
        }
    }

}

struct ScheduleEditor: View {
    let model: AppBudgetViewModel
    let cardID: UUID
    let currencyCode: String
    let amount: Double
    let original: ScheduledExpense?
    let onCreated: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var hour: Int
    @State private var frequency: ExpenseRepeat
    @State private var confirmsDelete = false
    @State private var isSubmitting = false

    init(model: AppBudgetViewModel, cardID: UUID, currencyCode: String, amount: Double,
         original: ScheduledExpense? = nil, onCreated: @escaping () -> Void = {}) {
        self.model = model
        self.cardID = cardID
        self.currencyCode = currencyCode
        self.amount = amount
        self.original = original
        self.onCreated = onCreated
        let calendar = Calendar.current
        let now = Date()
        let nextHour = ScheduledExpense.hours.first { $0 > calendar.component(.hour, from: now) }
        let initialDay = nextHour == nil ? calendar.date(byAdding: .day, value: 1, to: now) ?? now : now
        _day = State(initialValue: original?.nextDate() ?? initialDay)
        _hour = State(initialValue: original?.hour ?? nextHour ?? 0)
        _frequency = State(initialValue: original?.frequency ?? .once)
    }

    private var draft: ScheduledExpense {
        ScheduledExpense(cardID: cardID, amount: amount,
                         date: day, hour: hour, frequency: frequency, replacing: original)
    }

    var body: some View {
        let item = draft
        let isFuture = (item.nextDate() ?? .distantPast) > Date()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(AppCurrencyFormatter.string(amount, currencyCode: currencyCode))
                    .font(.title.monospacedDigit().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .accessibilityLabel(AppLocalization.text("Expense amount"))
                    .accessibilityValue(AppCurrencyFormatter.string(amount, currencyCode: currencyCode))
                DatePicker(AppLocalization.text("Expense date"), selection: $day,
                           in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 16))
                VStack(spacing: 8) {
                    LabeledContent(AppLocalization.text("Local time")) {
                        Picker(AppLocalization.text("Local time"), selection: $hour) {
                            ForEach(ScheduledExpense.selectableHours(for: original), id: \.self) { value in
                                Text(String(format: "%02d:00", value)).tag(value)
                            }
                        }.labelsHidden()
                    }
                    Divider()
                    LabeledContent(AppLocalization.text("Repeat")) {
                        Picker(AppLocalization.text("Repeat"), selection: $frequency) {
                            ForEach(ExpenseRepeat.allCases, id: \.self) { value in
                                Text(value.title).tag(value)
                            }
                        }.labelsHidden()
                    }
                }
                .padding(12)
                .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 16))
                if !isFuture {
                    Text(AppLocalization.text("Choose a future date and time."))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.negative)
                }
                if original != nil {
                    Button(role: .destructive) { confirmsDelete = true } label: {
                        Label(AppLocalization.text("Delete schedule"), systemImage: "trash")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .padding(16)
        }
        .background(AppTheme.appBackground)
        .navigationTitle(AppLocalization.text("Schedule"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if original == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.text("Back"), systemImage: "chevron.left") { dismiss() }
                        .labelStyle(.iconOnly)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppLocalization.text("Save"), systemImage: "checkmark") {
                    submit { try model.saveSchedule(item, replacing: original) }
                }
                .labelStyle(.iconOnly)
                .disabled(!isFuture || !item.isValid || isSubmitting)
            }
        }
        .confirmationDialog(AppLocalization.text("Delete schedule?"), isPresented: $confirmsDelete,
                            titleVisibility: .visible) {
            if let original {
                Button(AppLocalization.text("Delete"), role: .destructive) {
                    submit { try model.deleteSchedule(original) }
                }
            }
            Button(AppLocalization.text("Cancel"), role: .cancel) {}
        }
    }

    private func submit(_ action: @escaping () throws -> Void) {
        guard !isSubmitting else { return }
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await model.performSavedAction(action)
                if original == nil { onCreated() }
                dismiss()
            } catch { model.showOperationError(error) }
        }
    }
}
