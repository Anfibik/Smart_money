import Foundation

/// Конфигурация финансового инструмента для онбординга, не отдельный баланс.
/// targetAmount — рекомендация для подушки и обязательная цель для карточки цели.
struct FinanceCardConfiguration: Codable, Hashable {
    var targetAmount: Double?
    var fundingRule: FinanceFundingRule

    init(targetAmount: Double? = nil, fundingRule: FinanceFundingRule = FinanceFundingRule()) {
        self.targetAmount = targetAmount
        self.fundingRule = fundingRule
    }
}

struct RecommendedCardTemplate: Codable, Hashable, Identifiable {
    let systemKey: SystemSubcategoryKey
    let categoryType: ExpenseCategoryType
    let name: String
    let iconName: String
    let description: String
    let financeConfiguration: FinanceCardConfiguration?
    let moneyBehavior: CardMoneyBehavior
    let balanceCurrencyCode: String?

    var id: SystemSubcategoryKey { systemKey }

    init(
        systemKey: SystemSubcategoryKey,
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        description: String,
        financeConfiguration: FinanceCardConfiguration? = nil,
        moneyBehavior: CardMoneyBehavior = .financeAccount,
        balanceCurrencyCode: String?
    ) {
        self.systemKey = systemKey
        self.categoryType = categoryType
        self.name = name
        self.iconName = iconName
        self.description = description
        self.financeConfiguration = moneyBehavior == .expenseTracker ? nil : financeConfiguration
        self.moneyBehavior = moneyBehavior
        self.balanceCurrencyCode = balanceCurrencyCode
    }

    func makeSubcategory() -> Subcategory {
        Subcategory(
            name: name,
            isSystem: true,
            isRequired: false,
            systemKey: systemKey,
            iconName: iconName,
            financeConfiguration: financeConfiguration,
            moneyBehavior: moneyBehavior,
            balanceCurrencyCode: balanceCurrencyCode
        )
    }

    static var standard: [RecommendedCardTemplate] {
        SystemCardCatalog.standard.recommendedDefinitions.map {
            RecommendedCardTemplate(
                systemKey: $0.systemKey,
                categoryType: $0.categoryType,
                name: $0.name,
                iconName: $0.iconName,
                description: $0.description,
                financeConfiguration: $0.financeConfiguration,
                moneyBehavior: $0.categoryType.defaultCardMoneyBehavior(
                    systemKey: $0.systemKey
                ),
                balanceCurrencyCode: $0.systemKey == .currency ? ForeignCurrencyType.usd.rawValue : nil
            )
        }
    }
}

struct BudgetSettings: Codable, Hashable {
    var categories: [ExpenseCategory]
    var currencyCode: String
    var recommendationTemplates: [RecommendedCardTemplate]

    init(
        categories: [ExpenseCategory]? = nil,
        currencyCode: String = "UAH",
        recommendationTemplates: [RecommendedCardTemplate]? = nil
    ) {
        self.categories = categories ?? Self.defaultCategories
        self.currencyCode = currencyCode
        self.recommendationTemplates = recommendationTemplates
            ?? RecommendedCardTemplate.standard
    }

    var categoriesTotalPercentage: Double {
        categories.reduce(0) { $0 + $1.percentage }
    }

    func isValidCategoryDistribution() -> Bool {
        abs(categoriesTotalPercentage - 100) < 0.0001
    }

    static var defaultCategories: [ExpenseCategory] {
        [
            ExpenseCategory(
                type: .essentials,
                percentage: 60,
                budgetBehavior: ExpenseCategoryType.essentials.budgetBehavior,
                subcategories: [
                    defaultSystemCard(.housing),
                    defaultSystemCard(.food),
                    defaultSystemCard(.health),
                    defaultSystemCard(.hygiene),
                    defaultSystemCard(.transport, iconName: "tram.fill"),
                    defaultSystemCard(.household),
                    defaultSystemCard(.children, isVisible: false),
                    defaultSystemCard(.animals, isVisible: false),
                    defaultSystemCard(.communications)
                ]
            ),

            ExpenseCategory(
                type: .wants,
                percentage: 15,
                budgetBehavior: ExpenseCategoryType.wants.budgetBehavior,
                subcategories: []
            ),

            ExpenseCategory(
                type: .savings,
                percentage: 25,
                budgetBehavior: ExpenseCategoryType.savings.budgetBehavior,
                subcategories: [
                    defaultSystemCard(.emergencyFund)
                ]
            )
        ]
    }

    private static func defaultSystemCard(
        _ systemKey: SystemSubcategoryKey,
        iconName: String? = nil,
        isVisible: Bool = true
    ) -> Subcategory {
        let definition = SystemCardCatalog.standard.definition(for: systemKey)
        return Subcategory(
            name: systemKey == .children
                ? FamilyCardRole.family.localizedName()
                : definition.name,
            isSystem: true,
            isVisible: isVisible,
            systemKey: systemKey,
            iconName: iconName ?? definition.iconName,
            financeConfiguration: definition.financeConfiguration,
            moneyBehavior: definition.categoryType.defaultCardMoneyBehavior(
                systemKey: systemKey
            ),
            familyRole: systemKey == .children ? .family : nil
        )
    }
}
