import Foundation

/// Режим, выбранный по умолчанию на экране подтверждения новой установки.
/// После завершения онбординга выбранное значение хранится в `BudgetSettings`.
enum DeveloperBudgetConfiguration {
    static let onboardingMode: AppBudgetMode = .categoryPool
}

struct RecommendedCardTemplate: Codable, Hashable, Identifiable {
    let systemKey: SystemSubcategoryKey
    let categoryType: ExpenseCategoryType
    let name: String
    let iconName: String
    let description: String
    let percentage: Double
    let minLimit: Double?
    let maxLimit: Double?
    let priority: Int
    let fundingMode: SubcategoryFundingMode
    let moneyBehavior: CardMoneyBehavior
    let balanceCurrencyCode: String?

    var id: SystemSubcategoryKey { systemKey }

    init(
        systemKey: SystemSubcategoryKey,
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        description: String,
        percentage: Double,
        minLimit: Double?,
        maxLimit: Double?,
        priority: Int,
        fundingMode: SubcategoryFundingMode,
        moneyBehavior: CardMoneyBehavior = .allocatedExpense,
        balanceCurrencyCode: String?
    ) {
        self.systemKey = systemKey
        self.categoryType = categoryType
        self.name = name
        self.iconName = iconName
        self.description = description
        self.percentage = moneyBehavior == .expenseTracker ? 0 : percentage
        self.minLimit = moneyBehavior == .expenseTracker ? nil : minLimit
        self.maxLimit = moneyBehavior == .expenseTracker ? nil : maxLimit
        self.priority = priority
        self.fundingMode = fundingMode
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
            percentage: percentage,
            minLimit: minLimit,
            maxLimit: maxLimit,
            priority: priority,
            fundingMode: fundingMode,
            moneyBehavior: moneyBehavior,
            balanceCurrencyCode: balanceCurrencyCode
        )
    }

    static let standard: [RecommendedCardTemplate] = standard(for: .classic)

    static func standard(for budgetMode: AppBudgetMode) -> [RecommendedCardTemplate] {
        SystemCardCatalog.standard.recommendedDefinitions(for: budgetMode).map {
            RecommendedCardTemplate(
                systemKey: $0.systemKey,
                categoryType: $0.categoryType,
                name: $0.name,
                iconName: $0.iconName,
                description: $0.description,
                percentage: $0.defaultPercentage,
                minLimit: $0.defaultMinLimit > 0 ? $0.defaultMinLimit : nil,
                maxLimit: nil,
                priority: $0.defaultPriority.rawValue,
                fundingMode: $0.fundingMode,
                moneyBehavior: $0.categoryType.defaultCardMoneyBehavior(
                    for: budgetMode,
                    systemKey: $0.systemKey
                ),
                balanceCurrencyCode: $0.systemKey == .currency ? ForeignCurrencyType.usd.rawValue : nil
            )
        }
    }
}

struct BudgetSettings: Codable, Hashable {
    let budgetMode: AppBudgetMode
    var categories: [ExpenseCategory]
    var currencyCode: String
    var recommendationTemplates: [RecommendedCardTemplate]

    init(
        budgetMode: AppBudgetMode = .classic,
        categories: [ExpenseCategory]? = nil,
        currencyCode: String = "UAH",
        recommendationTemplates: [RecommendedCardTemplate]? = nil
    ) {
        self.budgetMode = budgetMode
        self.categories = categories ?? Self.defaultCategories(for: budgetMode)
        self.currencyCode = currencyCode
        self.recommendationTemplates = recommendationTemplates
            ?? RecommendedCardTemplate.standard(for: budgetMode)
    }

    enum CodingKeys: String, CodingKey {
        case budgetMode
        case categories
        case currencyCode
        case recommendationTemplates
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        budgetMode = try container.decodeIfPresent(AppBudgetMode.self, forKey: .budgetMode)
            ?? .classic
        categories = try container.decodeIfPresent([ExpenseCategory].self, forKey: .categories)
            ?? Self.defaultCategories(for: budgetMode)
        currencyCode = try container.decodeIfPresent(String.self, forKey: .currencyCode) ?? "UAH"
        let decodedTemplates = try container.decodeIfPresent(
            [RecommendedCardTemplate].self,
            forKey: .recommendationTemplates
        )
        recommendationTemplates = decodedTemplates
            ?? Self.migratedRecommendationTemplates(from: categories, budgetMode: budgetMode)
    }

    private static func migratedRecommendationTemplates(
        from categories: [ExpenseCategory],
        budgetMode: AppBudgetMode
    ) -> [RecommendedCardTemplate] {
        let activeRecommendations = categories
            .flatMap(\.subcategories)
            .reduce(into: [SystemSubcategoryKey: Subcategory]()) { result, subcategory in
                guard let key = subcategory.systemKey,
                      SystemCardCatalog.standard.definition(for: key).availability == .recommended else {
                    return
                }
                result[key] = subcategory
            }

        return RecommendedCardTemplate.standard(for: budgetMode).map { template in
            guard let active = activeRecommendations[template.systemKey] else {
                return template
            }
            return RecommendedCardTemplate(
                systemKey: template.systemKey,
                categoryType: template.categoryType,
                name: template.name,
                iconName: template.iconName,
                description: template.description,
                percentage: active.percentage,
                minLimit: active.minLimit,
                maxLimit: active.maxLimit,
                priority: active.priority,
                fundingMode: active.fundingMode,
                moneyBehavior: active.moneyBehavior,
                balanceCurrencyCode: active.balanceCurrencyCode
            )
        }
    }

    var categoriesTotalPercentage: Double {
        categories.reduce(0) { $0 + $1.percentage }
    }

    func isValidCategoryDistribution() -> Bool {
        abs(categoriesTotalPercentage - 100) < 0.0001
    }

    static let defaultCategories: [ExpenseCategory] = defaultCategories(for: .classic)

    static func defaultCategories(for budgetMode: AppBudgetMode) -> [ExpenseCategory] {
        [
            ExpenseCategory(
                type: .essentials,
                percentage: 60,
                budgetBehavior: ExpenseCategoryType.essentials.budgetBehavior(for: budgetMode),
                subcategories: [
                    defaultSystemCard(.housing, budgetMode: budgetMode),
                    defaultSystemCard(.food, budgetMode: budgetMode),
                    defaultSystemCard(.health, budgetMode: budgetMode),
                    defaultSystemCard(.hygiene, budgetMode: budgetMode),
                    defaultSystemCard(.transport, budgetMode: budgetMode, iconName: "tram.fill")
                ]
            ),

            ExpenseCategory(
                type: .wants,
                percentage: 15,
                budgetBehavior: ExpenseCategoryType.wants.budgetBehavior(for: budgetMode),
                subcategories: [
                    defaultSystemCard(.shopping, budgetMode: budgetMode),
                    defaultSystemCard(.entertainment, budgetMode: budgetMode)
                ]
            ),

            ExpenseCategory(
                type: .savings,
                percentage: 25,
                budgetBehavior: ExpenseCategoryType.savings.budgetBehavior(for: budgetMode),
                subcategories: [
                    defaultSystemCard(.emergencyFund, budgetMode: budgetMode)
                ]
            )
        ]
    }

    private static func defaultSystemCard(
        _ systemKey: SystemSubcategoryKey,
        budgetMode: AppBudgetMode,
        iconName: String? = nil
    ) -> Subcategory {
        let definition = SystemCardCatalog.standard.definition(for: systemKey)
        return Subcategory(
            name: definition.name,
            isSystem: true,
            systemKey: systemKey,
            iconName: iconName ?? definition.iconName,
            percentage: definition.defaultPercentage,
            minLimit: definition.defaultMinLimit > 0 ? definition.defaultMinLimit : nil,
            priority: definition.defaultPriority.rawValue,
            moneyBehavior: definition.categoryType.defaultCardMoneyBehavior(
                for: budgetMode,
                systemKey: systemKey
            )
        )
    }
}
