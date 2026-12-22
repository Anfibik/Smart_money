import Foundation

enum AppBudgetHistoryError: Error, Equatable {
    case invalidEntry
    case operationNotFound
    case onlyLatestOperationCanBeUndone
    case undoPeriodExpired
    case stateChanged
    case closedMonth
}

struct AppBudgetHistoryService {
    @discardableResult
    func append(
        operation: AppBudgetHistoryOperation,
        createdAt: Date,
        before: AppBudgetState,
        after: inout AppBudgetState
    ) throws -> AppBudgetHistoryEntry {
        guard operation.isValid,
              before.history == after.history,
              let delta = AppBudgetOperationDelta(before: before, after: after) else {
            throw AppBudgetHistoryError.invalidEntry
        }
        let entry = AppBudgetHistoryEntry(
            createdAt: createdAt,
            operation: operation,
            undoDelta: delta
        )
        guard entry.isValid else {
            throw AppBudgetHistoryError.invalidEntry
        }
        after.history.append(entry)
        return entry
    }

    func canUndo(
        entryID: UUID,
        in state: AppBudgetState,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard let entry = state.history.last, entry.id == entryID else { return false }
        guard BudgetPeriod(date: entry.createdAt, calendar: calendar) == BudgetPeriod(date: now, calendar: calendar),
              !BudgetPeriod(date: now, calendar: calendar).isBefore(state.period) else { return false }
        guard isInsideUndoPeriod(entry.createdAt, now: now, calendar: calendar) else {
            return false
        }
        var validationState = state
        return (try? entry.undoDelta.undo(in: &validationState)) != nil
    }

    @discardableResult
    func undo(
        entryID: UUID,
        in state: inout AppBudgetState,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> AppBudgetHistoryEntry {
        guard state.history.contains(where: { $0.id == entryID }) else {
            throw AppBudgetHistoryError.operationNotFound
        }
        guard let entry = state.history.last, entry.id == entryID else {
            throw AppBudgetHistoryError.onlyLatestOperationCanBeUndone
        }
        guard BudgetPeriod(date: entry.createdAt, calendar: calendar) == BudgetPeriod(date: now, calendar: calendar),
              !BudgetPeriod(date: now, calendar: calendar).isBefore(state.period) else {
            throw AppBudgetHistoryError.closedMonth
        }
        guard isInsideUndoPeriod(entry.createdAt, now: now, calendar: calendar) else {
            throw AppBudgetHistoryError.undoPeriodExpired
        }

        var updated = state
        updated.history.removeLast()
        try entry.undoDelta.undo(in: &updated)
        guard updated.hasValidInvariants, updated.hasValidAllocationPlan else {
            throw AppBudgetHistoryError.stateChanged
        }
        state = updated
        return entry
    }

    private func isInsideUndoPeriod(
        _ createdAt: Date,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfYesterday = calendar.date(
            byAdding: .day,
            value: -1,
            to: startOfToday
        ) else { return false }
        return createdAt >= startOfYesterday && createdAt <= now
    }
}
