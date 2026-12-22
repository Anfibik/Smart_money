import Foundation

enum FinanceFundingPriority: Int, Codable, CaseIterable, Hashable {
    case low = 1
    case medium = 2
    case high = 3
}

/// Правила собственных балансов «Финансов». У расходных карточек их нет.
struct FinanceFundingRule: Codable, Hashable {
    var weight: Double
    var minimumBalance: Double
    var priority: FinanceFundingPriority
    var isAutomatic: Bool

    init(weight: Double = 0, minimumBalance: Double = 0,
         priority: FinanceFundingPriority = .medium, isAutomatic: Bool = true) {
        self.weight = CoreBudgetValue.percentage(weight)
        self.minimumBalance = CoreBudgetValue.amount(minimumBalance)
        self.priority = priority
        self.isAutomatic = isAutomatic
    }
}

/// Финансовые инструменты отделены от расходных карточек, потому что работают
/// по собственным правилам и могут иметь цель или отдельную валюту.
enum FinanceAccountKind: String, Codable, CaseIterable, Hashable {
    case emergencyFund
    case currencySavings
    case goal
    case savings

    var usesForeignCurrency: Bool {
        self == .currencySavings
    }
}

struct FinanceAccountState: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: FinanceAccountKind
    var name: String
    var iconName: String
    var isVisible: Bool
    var balanceAmount: Double
    var targetAmount: Double?
    var currencyCode: String?
    var exchangeRate: Double?
    var fundingRule: FinanceFundingRule

    init(
        id: UUID = UUID(),
        kind: FinanceAccountKind,
        name: String,
        iconName: String,
        isVisible: Bool = true,
        balanceAmount: Double = 0,
        targetAmount: Double? = nil,
        currencyCode: String? = nil,
        exchangeRate: Double? = nil,
        fundingRule: FinanceFundingRule? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = CoreBudgetValue.nonEmpty(name, fallback: AppLocalization.text("Untitled"))
        self.iconName = CoreBudgetValue.nonEmpty(iconName, fallback: "banknote.fill")
        self.isVisible = [.emergencyFund, .currencySavings, .savings].contains(kind)
            ? true
            : isVisible
        self.balanceAmount = CoreBudgetValue.amount(balanceAmount)
        if let targetAmount {
            self.targetAmount = CoreBudgetValue.amount(targetAmount)
        } else {
            self.targetAmount = nil
        }
        self.currencyCode = kind.usesForeignCurrency
            ? CoreBudgetValue.currencyCode(currencyCode ?? "USD", fallback: "USD")
            : nil
        self.exchangeRate = kind.usesForeignCurrency ? exchangeRate : nil
        self.fundingRule = fundingRule ?? FinanceFundingRule()
    }

    var remainingToTargetAmount: Double? {
        targetAmount.map { max(0, $0 - balanceAmount) }
    }

    var participatesInIncomeDistribution: Bool {
        !kind.usesForeignCurrency && kind != .savings && fundingRule.isAutomatic
    }
}

struct FinanceBudgetState: Codable, Hashable {
    var allocationPercentage: Double
    var unallocatedAmount: Double
    var accounts: [FinanceAccountState]

    init(
        allocationPercentage: Double,
        unallocatedAmount: Double = 0,
        accounts: [FinanceAccountState] = []
    ) {
        self.allocationPercentage = CoreBudgetValue.percentage(allocationPercentage)
        self.unallocatedAmount = CoreBudgetValue.amount(unallocatedAmount)
        self.accounts = accounts
    }

    var emergencyFund: FinanceAccountState? {
        accounts.first { $0.kind == .emergencyFund }
    }

    var foreignCurrencyAccounts: [FinanceAccountState] {
        accounts.filter { $0.kind.usesForeignCurrency }
    }

    var foreignHoldings: [ForeignHolding] {
        accounts.compactMap(ForeignHolding.init)
    }

    func domesticBalanceAmount(baseCurrencyCode: String) -> Double {
        let accountBalance = accounts.reduce(0) { result, account in
            guard !account.kind.usesForeignCurrency else {
                return result
            }
            return result + account.balanceAmount
        }
        return unallocatedAmount + accountBalance
    }
}
