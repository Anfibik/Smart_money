import XCTest
@testable import Smart_money

@MainActor
final class CurrentBudgetModelContractTests: XCTestCase {
    func testEveryStrategyDistributesMoneyAtCategoryLevelWithoutCardBudgets() throws {
        for strategy in Smart_money.StartStrategyType.allCases {
            let preview = Smart_money.StartOnboardingBuilder().buildPreview(
                input: makeInput(
                    capital: 100_000,
                    monthlyIncome: 100_000,
                    strategy: strategy,
                    selectedRecommendations: [.shopping, .entertainment]
                )
            )

            for categoryType in Smart_money.ExpenseCategoryType.allCases {
                let allocation = try XCTUnwrap(
                    preview.distribution.categoryAllocations.first {
                        $0.type == categoryType
                    },
                    "Нет категории \(categoryType.rawValue) для стратегии \(strategy.rawValue)"
                )
                let expectedPercentage = try XCTUnwrap(
                    strategy.categoryPercentages[categoryType]
                )

                XCTAssertEqual(
                    allocation.allocatedAmount,
                    expectedPercentage * 1_000,
                    accuracy: 0.0001,
                    "Неверный бюджет категории \(categoryType.rawValue) для стратегии \(strategy.rawValue)"
                )

                guard categoryType != .savings else { continue }

                XCTAssertEqual(
                    allocation.budgetBehavior,
                    Smart_money.CategoryBudgetBehavior.sharedPool
                )
                XCTAssertEqual(
                    allocation.availableAmount + allocation.reservedAmount,
                    allocation.remainingAmount,
                    accuracy: 0.0001
                )
                XCTAssertTrue(allocation.subcategoryAllocations.allSatisfy {
                    $0.moneyBehavior == Smart_money.CardMoneyBehavior.expenseTracker
                        && $0.basePercentage == 0
                        && $0.minLimit == nil
                        && $0.maxLimit == nil
                        && $0.allocatedAmount == 0
                })
            }

            let totalRemaining = preview.distribution.categoryAllocations.reduce(0) {
                $0 + $1.remainingAmount
            }
            XCTAssertEqual(totalRemaining, 100_000, accuracy: 0.0001)
        }
    }

    func testMoneyIsConservedAcrossIncomeAndSharedPoolExpenses() throws {
        let input = makeInput(
            capital: 180_000,
            monthlyIncome: 100_000,
            strategy: .balance,
            selectedRecommendations: [.shopping]
        )
        let preview = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: input)
        let viewModel = makeViewModel()
        try viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))

        let foodID = try subcategoryID(.food, in: viewModel)
        let housingID = try subcategoryID(.housing, in: viewModel)
        let shoppingID = try subcategoryID(.shopping, in: viewModel)

        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials,
            cardID: foodID,
            amount: 7_000, for: BudgetPeriod(date: Date())))
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials,
            cardID: housingID,
            amount: 22_000, for: BudgetPeriod(date: Date())))
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .wants,
            cardID: shoppingID,
            amount: 3_000, for: BudgetPeriod(date: Date())))

        try viewModel.addIncome(40_000, for: BudgetPeriod(date: Date()))

        let incomeEvent = try XCTUnwrap(viewModel.historyEvents.first { $0.type == .income })
        XCTAssertEqual(
            incomeEvent.incomeCategoryAllocations.reduce(0) { $0 + $1.amount },
            40_000,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            Set(incomeEvent.incomeCategoryAllocations.map(\.categoryType)),
            Set([.essentials, .wants, .savings])
        )

        let essentials = try category(.essentials, in: viewModel)
        XCTAssertEqual(essentials.reservedAmount, 0, accuracy: 0.0001)

        let totalRemaining = viewModel.distribution.categoryAllocations.reduce(0) {
            $0 + $1.remainingAmount
        }
        let totalSpent = viewModel.distribution.categoryAllocations.reduce(0) {
            $0 + $1.spentAmount
        }

        XCTAssertEqual(totalSpent, 32_000, accuracy: 0.0001)
        XCTAssertEqual(totalRemaining + totalSpent, 220_000, accuracy: 0.0001)
    }

    private func makeInput(
        capital: Double,
        monthlyIncome: Double,
        strategy: Smart_money.StartStrategyType,
        selectedRecommendations: [Smart_money.SystemSubcategoryKey]
    ) -> Smart_money.StartOnboardingInput {
        Smart_money.StartOnboardingInput(
            monthlyIncome: monthlyIncome,
            capital: capital,
            housingType: .rented,
            housingCost: 20_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: strategy,
            selectedRecommendationKeys: selectedRecommendations
        )
    }

    private func makeViewModel() -> AppBudgetViewModel {
        AppBudgetViewModel(store: BudgetTestStore())
    }

    private func category(
        _ type: Smart_money.ExpenseCategoryType,
        in viewModel: Smart_money.AppBudgetViewModel
    ) throws -> Smart_money.CategoryAllocation {
        try XCTUnwrap(
            viewModel.distribution.categoryAllocations.first { $0.type == type }
        )
    }

    private func subcategoryID(
        _ key: Smart_money.SystemSubcategoryKey,
        in viewModel: Smart_money.AppBudgetViewModel
    ) throws -> UUID {
        try XCTUnwrap(
            viewModel.distribution.categoryAllocations
                .flatMap(\.subcategoryAllocations)
                .first { $0.systemKey == key }?
                .id
        )
    }
}

@MainActor
final class BudgetTestStore: AppBudgetStateStoring {
    var state: AppBudgetState?
    init(state: AppBudgetState? = nil) { self.state = state }
    func loadWithRecovery() -> AppBudgetStateLoadResult {
        AppBudgetStateLoadResult(state: state, status: state == nil ? .missing : .loaded)
    }
    func save(_ state: AppBudgetState) -> Bool {
        self.state = state
        return true
    }
}
@MainActor
func makeTestBudgetState() -> AppBudgetState {
    AppBudgetState(
        currencyCode: "UAH", period: BudgetPeriod(date: Date()),
        essentials: SharedCategoryBudgetState(kind: .essentials, allocationPercentage: 55,
            cards: ExpenseCardKind.essentialsCatalog.map {
                ExpenseCardState(kind: $0, name: $0.rawValue, iconName: "circle")
            }),
        wants: SharedCategoryBudgetState(kind: .wants, allocationPercentage: 20, cards: []),
        finance: FinanceBudgetState(allocationPercentage: 25)
    )
}
