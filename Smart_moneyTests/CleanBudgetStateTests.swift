import XCTest
@testable import Smart_money

@MainActor
final class CleanBudgetStateTests: XCTestCase {
    func testSystemNameCatalogIsBundledForAllThreeLanguages() {
        let keys = SystemSubcategoryKey.allCases.map(\.localizationKey)
            + ExpenseCategoryType.allCases.map(\.localizationKey)
            + FamilyCardRole.allCases.map(\.localizationKey)
        for language in AppLanguage.allCases {
            XCTAssertTrue(Bundle.main.localizations.contains(language.rawValue))
            for key in keys {
                let value = AppLocalization.text(key, language: language)
                XCTAssertFalse(value.isEmpty)
                XCTAssertNotEqual(value, key, "Missing \(language.rawValue): \(key)")
            }
        }
        XCTAssertEqual(SystemSubcategoryKey.food.localizedName(language: .russian), "Питание")
        XCTAssertEqual(SystemSubcategoryKey.food.localizedName(language: .ukrainian), "Харчування")
        XCTAssertEqual(SystemSubcategoryKey.food.localizedName(language: .english), "Food")
        XCTAssertEqual(ExpenseCategoryType.essentials.localizedName(language: .english), "Needs")
    }

    func testCardIdentityNeverDependsOnDisplayName() {
        let card = Subcategory(name: "Цель", isSystem: true, systemKey: .food, moneyBehavior: .expenseTracker)
        XCTAssertEqual(card.systemKey, .food)
        XCTAssertTrue(card.isRequired)
        XCTAssertEqual(card.iconName, SystemSubcategoryKey.food.defaultIconName)
        let noKey = Subcategory(name: "Питание", isSystem: true, moneyBehavior: .expenseTracker)
        XCTAssertNil(noKey.systemKey)
        let expense = ExpenseCardState(kind: .food, name: "Цель", iconName: "fork.knife")
        XCTAssertEqual(expense.localizedName(language: .english), "Food")
        XCTAssertEqual(expense.kind, .food)
    }

    func testUserNamesAreNeverTranslatedEvenWhenTheyMatchSystemNames() {
        let custom = ExpenseCardState(kind: .custom, name: "Питание", iconName: "star")
        let goal = FinanceAccountState(kind: .goal, name: "Подушка", iconName: "target", targetAmount: 500)
        for language in AppLanguage.allCases {
            XCTAssertEqual(custom.localizedName(language: language), "Питание")
            XCTAssertEqual(goal.localizedName(language: language), "Подушка")
        }
        let fund = FinanceAccountState(kind: .emergencyFund, name: "Подушка", iconName: "shield")
        XCTAssertEqual(fund.localizedName(language: .english), "Emergency fund")
        XCTAssertEqual(fund.localizedName(language: .ukrainian), "Подушка")
    }

    func testFamilyRoleSurvivesOnboardingPersistenceAndPresentation() throws {
        for (partner, children, role) in [
            (false, 0, FamilyCardRole.family), (true, 0, .partner),
            (false, 1, .children), (true, 1, .family)
        ] {
            let input = StartOnboardingInput(
                monthlyIncome: 100_000, capital: 200_000, housingType: .rented,
                housingCost: 20_000, hasCar: false, hasPartner: partner,
                childrenCount: children, petsCount: 0, strategy: .balance
            )
            let preview = StartOnboardingBuilder().buildPreview(input: input)
            let state = try OnboardingBudgetStateFactory().makeState(from: preview, for: BudgetPeriod(year: 2026, month: 9))
            let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(state))
            XCTAssertEqual(decoded, state)
            XCTAssertEqual(decoded.domesticRemainingAmount, 200_000)
            let card = try XCTUnwrap(decoded.essentials.cards.first { $0.kind == .family })
            XCTAssertEqual(card.familyRole, role)
            XCTAssertEqual(card.isVisible, partner || children > 0)
            for language in AppLanguage.allCases {
                XCTAssertEqual(card.localizedName(language: language), role.localizedName(language: language))
            }
            let presentation = AppBudgetPresentationAdapter.settings(from: decoded)
                .categories.flatMap(\.subcategories).first { $0.id == card.id }
            XCTAssertEqual(presentation?.familyRole, role)
        }
    }

    func testExistingCardWithoutRoleStillDecodesAndPreservesSavedName() throws {
        let oldCard = ExpenseCardState(kind: .family, name: "Партнер", iconName: "person")
        let data = try JSONEncoder().encode(oldCard)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(json["familyRole"])
        let decoded = try JSONDecoder().decode(ExpenseCardState.self, from: data)
        XCTAssertEqual(decoded, oldCard)
        XCTAssertNil(decoded.familyRole)
        XCTAssertEqual(decoded.localizedName(language: .english), "Partner")
        XCTAssertEqual(decoded.name, "Партнер")
    }

    func testDefaultPresentationUsesNativeAppLanguage() {
        XCTAssertEqual(ExpenseCategoryType.essentials.title, ExpenseCategoryType.essentials.localizedName(language: .current))
        XCTAssertEqual(SystemSubcategoryKey.food.defaultName, SystemSubcategoryKey.food.localizedName(language: .current))
        XCTAssertEqual(FamilyCardRole.family.localizedName(language: .ukrainian), "Сім’я")
        XCTAssertEqual(FamilyCardRole.partner.localizedName(language: .english), "Partner")
    }

    func testLanguageResolutionHonorsPriorityVariantsAndEnglishFallback() {
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["uk-UA", "ru", "en"]), .ukrainian)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["ru_RU", "uk"]), .russian)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["fr-FR", "en-GB", "ru"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["de-DE", "uk-UA"]), .ukrainian)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["EN-us"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["fr", "de"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: []), .english)
    }

    func testEntireCompiledCatalogHasMatchingLanguagesAndFormatArguments() throws {
        var catalogs: [AppLanguage: [String: String]] = [:]
        for language in AppLanguage.allCases {
            let directory = try XCTUnwrap(Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"))
            let data = try Data(contentsOf: directory.appendingPathComponent("Localizable.strings"))
            catalogs[language] = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        }
        let source = try XCTUnwrap(catalogs[.english])
        XCTAssertGreaterThan(source.count, 300)
        for language in AppLanguage.allCases {
            let translations = try XCTUnwrap(catalogs[language])
            XCTAssertEqual(Set(source.keys), Set(translations.keys))
            for (key, value) in source {
                let translated = try XCTUnwrap(translations[key])
                XCTAssertFalse(translated.isEmpty, key)
                XCTAssertEqual(translated.components(separatedBy: "%@").count,
                               value.components(separatedBy: "%@").count, key)
                XCTAssertEqual(AppLocalization.text(key, language: language), translated)
            }
        }
    }

    func testInterpolatedMessagesAndCountLabelsInEachLanguage() {
        XCTAssertEqual(AppLocalization.format("Step %@ of %@", "2", "3", language: .english), "Step 2 of 3")
        XCTAssertEqual(AppLocalization.format("Step %@ of %@", "2", "3", language: .ukrainian), "Крок 2 із 3")
        XCTAssertEqual(AppLocalization.format("Step %@ of %@", "2", "3", language: .russian), "Шаг 2 из 3")
        for (language, label) in [(AppLanguage.english, "Transactions"), (.ukrainian, "Операцій"), (.russian, "Операций")] {
            for count in [0, 1, 2, 5, 21, 101] {
                XCTAssertEqual(AppLocalization.format("Transactions: %@", String(count), language: language), "\(label): \(count)")
            }
        }
        XCTAssertEqual(AppLocalization.format("Target: %@", "42 ₴", language: .ukrainian), "Ціль: 42 ₴")
    }

    func testLegacyFamilyDisplayFallbackNeverChangesUnknownOrCustomNames() {
        for (name, role) in [("Семья", FamilyCardRole.family), ("Партнер", .partner), ("Партнёр", .partner), ("Дети", .children)] {
            let system = ExpenseCardState(kind: .family, name: name, iconName: "person")
            let custom = ExpenseCardState(kind: .custom, name: name, iconName: "person")
            for language in AppLanguage.allCases {
                XCTAssertEqual(system.localizedName(language: language), role.localizedName(language: language))
                XCTAssertEqual(custom.localizedName(language: language), name)
                XCTAssertEqual(system.name, name)
                XCTAssertNil(system.familyRole)
            }
        }
        let unknown = ExpenseCardState(kind: .family, name: "Семейный счёт", iconName: "person")
        XCTAssertEqual(unknown.localizedName(language: .english), unknown.name)
    }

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
