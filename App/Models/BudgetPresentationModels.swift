import Foundation



enum AddSubcategoryError: String, Error, Identifiable {
    case invalidParameters
    case categoryIsFixed

    var id: String { rawValue }

    var userMessage: String {
        switch self {
        case .invalidParameters:
            return "Проверьте название карточки."
        case .categoryIsFixed:
            return "Пользовательские карточки можно добавлять только в «Желаемые»."
        }
    }
}

enum StorageStartupState: Equatable {
    case missing
    case loaded
    case recoveredFromBackup
    case unrecoverable
}

struct StorageRecoveryReport: Equatable {
    var budgetState: StorageStartupState
    var history: StorageStartupState

    var hasRecoveredData: Bool {
        budgetState == .recoveredFromBackup || history == .recoveredFromBackup
    }

    var hasUnrecoverableData: Bool {
        budgetState == .unrecoverable || history == .unrecoverable
    }

    var requiresBudgetReset: Bool {
        budgetState == .unrecoverable
    }
}
