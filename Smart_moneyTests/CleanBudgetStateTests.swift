import XCTest
@testable import Smart_money

@MainActor
final class CleanBudgetStateTests: XCTestCase {
    func testExpenseCardSchemaHasNoLegacyAllocationFields() throws {
        let card = Smart_money.ExpenseCardState(
            kind: .health,
            name: "Здоровье",
            iconName: "cross.case.fill",
            periodSpentAmount: 1_250
        )
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(card)) as? [String: Any]
        )

        XCTAssertEqual(card.periodSpentAmount, 1_250)
        XCTAssertNil(object["percentage"])
        XCTAssertNil(object["minLimit"])
        XCTAssertNil(object["maxLimit"])
        XCTAssertNil(object["priority"])
        XCTAssertNil(object["allocatedAmount"])
        XCTAssertNil(object["balanceAmount"])
    }

    func testHousingAndFoodCannotBeHidden() {
        let housing = Smart_money.ExpenseCardState(
            kind: .housing,
            name: "Проживание",
            iconName: "house.fill",
            isVisible: false
        )
        let food = Smart_money.ExpenseCardState(
            kind: .food,
            name: "Питание",
            iconName: "fork.knife",
            isVisible: false
        )

        XCTAssertTrue(housing.isRequired)
        XCTAssertTrue(housing.isVisible)
        XCTAssertTrue(food.isRequired)
        XCTAssertTrue(food.isVisible)
    }

    func testHousingHintDoesNotIncreaseOrRestrictBalance() {
        let housing = Smart_money.ExpenseCardState(
            kind: .housing,
            name: "Проживание",
            iconName: "house.fill"
        )
        let essentials = Smart_money.SharedCategoryBudgetState(
            kind: .essentials,
            allocationPercentage: 60,
            availableAmount: 25_000,
            cards: [housing],
            housingPlannedAmount: 35_000
        )
        let wants = Smart_money.SharedCategoryBudgetState(
            kind: .wants,
            allocationPercentage: 15,
            cards: [housing],
            housingPlannedAmount: 35_000
        )

        XCTAssertEqual(essentials.housingPlannedAmount, 35_000)
        XCTAssertEqual(essentials.remainingAmount, 25_000)
        XCTAssertEqual(wants.housingPlannedAmount, 0)
    }

    func testFinanceKeepsForeignCurrencySeparateFromDomesticBalance() {
        let emergencyFund = Smart_money.FinanceAccountState(
            kind: .emergencyFund,
            name: "Подушка",
            iconName: "shield.fill",
            balanceAmount: 20_000,
            targetAmount: 120_000
        )
        let currency = Smart_money.FinanceAccountState(
            kind: .currencySavings,
            name: "Валютные накопления",
            iconName: "dollarsign.circle.fill",
            balanceAmount: 1_000,
            currencyCode: "usd"
        )
        let finance = Smart_money.FinanceBudgetState(
            allocationPercentage: 25,
            unallocatedAmount: 5_000,
            accounts: [emergencyFund, currency]
        )

        XCTAssertEqual(finance.emergencyFund?.remainingToTargetAmount, 100_000)
        XCTAssertEqual(finance.foreignCurrencyAccounts.first?.currencyCode, "USD")
        XCTAssertEqual(finance.domesticBalanceAmount(baseCurrencyCode: "UAH"), 25_000)
    }

    func testCompleteStateNormalizesCategoryRolesAndRoundTrips() throws {
        let housing = Smart_money.ExpenseCardState(
            kind: .housing,
            name: "Проживание",
            iconName: "house.fill",
            periodSpentAmount: 5_000
        )
        let wrongEssentialsRole = Smart_money.SharedCategoryBudgetState(
            kind: .wants,
            allocationPercentage: 60,
            availableAmount: 25_000,
            cards: [housing],
            housingPlannedAmount: 35_000
        )
        let wrongWantsRole = Smart_money.SharedCategoryBudgetState(
            kind: .essentials,
            allocationPercentage: 15,
            availableAmount: 10_000,
            cards: [],
            housingPlannedAmount: 35_000
        )
        let state = Smart_money.AppBudgetState(
            currencyCode: "uah",
            period: Smart_money.BudgetPeriod(year: 2026, month: 9),
            periodIncomeAmount: 120_000,
            essentials: wrongEssentialsRole,
            wants: wrongWantsRole,
            finance: Smart_money.FinanceBudgetState(
                allocationPercentage: 25,
                unallocatedAmount: 7_000
            )
        )

        XCTAssertEqual(state.currencyCode, "UAH")
        XCTAssertEqual(state.essentials.kind, .essentials)
        XCTAssertEqual(state.wants.kind, .wants)
        XCTAssertEqual(state.essentials.housingPlannedAmount, 0)
        XCTAssertEqual(state.periodSpentAmount, 5_000)
        XCTAssertEqual(state.domesticRemainingAmount, 42_000)

        let decoded = try JSONDecoder().decode(
            Smart_money.AppBudgetState.self,
            from: JSONEncoder().encode(state)
        )
        XCTAssertEqual(decoded, state)
    }
}
