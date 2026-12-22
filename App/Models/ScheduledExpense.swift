import Foundation

enum ExpenseRepeat: String, Codable, CaseIterable {
    case once, daily, weekly, monthly
}

struct ScheduledExpense: Identifiable, Hashable, Codable {
    let id: UUID
    let cardID: UUID
    let amount: Double
    let frequency: ExpenseRepeat
    // Store wall time rather than an instant so travelling does not change the hour.
    private(set) var day: DateComponents
    let hour: Int
    let monthlyDay: Int
    var isPaused = false

    static let hours = Array(stride(from: 0, to: 24, by: 4))

    static func selectableHours(for original: ScheduledExpense?) -> [Int] {
        guard let hour = original?.hour, !hours.contains(hour) else { return hours }
        return (hours + [hour]).sorted()
    }

    init(cardID: UUID, amount: Double, date: Date, hour: Int, frequency: ExpenseRepeat,
         replacing original: ScheduledExpense? = nil, calendar: Calendar = .current) {
        id = original?.id ?? UUID()
        self.cardID = cardID
        self.amount = amount
        self.hour = hour
        self.frequency = frequency
        day = calendar.dateComponents([.year, .month, .day], from: date)
        // Editing the amount in February must not turn a 31st into a permanent 28th.
        if let original, original.frequency == .monthly, original.day == day, frequency == .monthly {
            monthlyDay = original.monthlyDay
        } else {
            monthlyDay = day.day ?? 1
        }
    }

    func nextDate(calendar: Calendar = .current) -> Date? {
        guard let date = calendar.date(from: day) else { return nil }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date,
                             matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }

    var isValid: Bool {
        BudgetInputLimit.isValid(amount) && amount >= 0.01 && CoreBudgetValue.amount(amount) == amount
            // Older schedules used two-hour slots; keep those budgets readable.
            && (0..<24).contains(hour) && hour.isMultiple(of: 2) && (1...31).contains(monthlyDay)
            && day.year != nil && day.month != nil && day.day != nil
            && day.isValidDate(in: .current) && nextDate() != nil
    }

    func following(calendar: Calendar = .current) -> Self? {
        guard let date = calendar.date(from: day) else { return nil }
        let next: Date?
        switch frequency {
        case .once: return nil
        case .daily, .weekly:
            next = calendar.date(byAdding: .day, value: frequency == .daily ? 1 : 7, to: date)
        case .monthly:
            guard let first = calendar.dateInterval(of: .month, for: date)?.end,
                  let days = calendar.range(of: .day, in: .month, for: first) else { return nil }
            next = calendar.date(byAdding: .day, value: min(days.count, monthlyDay) - 1, to: first)
        }
        guard let next, next > date else { return nil }
        var result = self
        result.day = calendar.dateComponents([.year, .month, .day], from: next)
        return result
    }

    func resumed(after now: Date) -> Self? {
        var result = self
        result.isPaused = false
        while let due = result.nextDate(), due <= now {
            guard let next = result.following() else { return nil }
            result = next
        }
        return result
    }
}
