import Foundation

enum SystemCardAvailability: String, Codable, Hashable {
    case active
    case conditional
    case recommended
}

struct SystemCardDefinition: Identifiable, Hashable {
    let systemKey: SystemSubcategoryKey
    let categoryType: ExpenseCategoryType
    let description: String
    let availability: SystemCardAvailability

    /// Только финансовые инструменты имеют параметры пополнения.
    var financeConfiguration: FinanceCardConfiguration? {
        switch systemKey {
        case .emergencyFund:
            return FinanceCardConfiguration(fundingRule: FinanceFundingRule(weight: 50, priority: .high))
        case .goal:
            return FinanceCardConfiguration()
        case .currency:
            return FinanceCardConfiguration(fundingRule: FinanceFundingRule(isAutomatic: false))
        case .savings:
            return FinanceCardConfiguration(fundingRule: FinanceFundingRule(priority: .low, isAutomatic: false))
        default:
            return nil
        }
    }

    var id: SystemSubcategoryKey { systemKey }
    var name: String { systemKey.defaultName }
    var iconName: String { systemKey.defaultIconName }
}

struct SystemCardPresentationContext: Hashable {
    var housingIsRented = false
    var hasCar = false
}

struct SystemCardCatalog {
    static let standard = SystemCardCatalog()

    let definitions: [SystemCardDefinition]

    init(definitions: [SystemCardDefinition] = Self.standardDefinitions) {
        self.definitions = definitions
    }

    var recommendedDefinitions: [SystemCardDefinition] {
        definitions.filter { $0.availability == .recommended }
    }

    func recommendedDefinitions(
        for categoryType: ExpenseCategoryType
    ) -> [SystemCardDefinition] {
        recommendedDefinitions.filter { $0.categoryType == categoryType }
    }

    func definition(for systemKey: SystemSubcategoryKey) -> SystemCardDefinition {
        guard let definition = definitions.first(where: { $0.systemKey == systemKey }) else {
            preconditionFailure("Missing system card definition for \(systemKey.rawValue)")
        }
        return definition
    }

    func description(
        for systemKey: SystemSubcategoryKey,
        context: SystemCardPresentationContext = SystemCardPresentationContext()
    ) -> String {
        switch systemKey {
        case .housing:
            return context.housingIsRented
                ? AppLocalization.text("Rent, utilities, repairs, cleaning...")
                : AppLocalization.text("Utilities, repairs, cleaning...")
        case .transport:
            return context.hasCar
                ? AppLocalization.text("Fuel, inspections, repairs, maintenance, and upgrades")
                : AppLocalization.text("Public transport and taxis")
        default:
            return definition(for: systemKey).description
        }
    }

    private static let standardDefinitions: [SystemCardDefinition] = [
        definition(.housing, .essentials, AppLocalization.text("Utilities, repairs, cleaning..."), .active),
        definition(.food, .essentials, AppLocalization.text("Groceries, cafés, canteens, fast food..."), .active),
        definition(.health, .essentials, AppLocalization.text("Medicines, vitamins, supplements, hospitals, dental care, and treatments"), .active),
        definition(.hygiene, .essentials, AppLocalization.text("Haircuts, body and dental care..."), .active),
        definition(.household, .essentials, AppLocalization.text("Cleaning products, household supplies, and everyday home expenses"), .conditional),
        definition(.children, .essentials, AppLocalization.text("Children’s expenses, excluding food and health"), .conditional),
        definition(.animals, .essentials, AppLocalization.text("Food, grooming, and vet care"), .conditional),
        definition(.transport, .essentials, AppLocalization.text("Public transport and taxis"), .active),
        definition(.communications, .essentials, AppLocalization.text("Mobile service, home internet, and essential digital services"), .active),
        definition(.shopping, .wants, AppLocalization.text("Shopping malls, clothing, and other purchases"), .recommended),
        definition(.entertainment, .wants, AppLocalization.text("Theaters, outings, concerts, clubs..."), .recommended),
        definition(.hobby, .wants, AppLocalization.text("Spending on your hobbies"), .recommended),
        definition(.travel, .wants, AppLocalization.text("Trips, tickets, and vacations"), .recommended),
        definition(.restaurants, .wants, AppLocalization.text("Cafés, restaurants, takeout, and going out"), .recommended),
        definition(.gifts, .wants, AppLocalization.text("Celebrations, surprises, and gifts for loved ones"), .recommended),
        definition(.sport, .wants, AppLocalization.text("Gym, classes, and equipment"), .recommended),
        definition(.beauty, .wants, AppLocalization.text("Cosmetics, beauty care, salons, and treatments"), .recommended),
        definition(.subscriptions, .wants, AppLocalization.text("Services, apps, and recurring subscriptions"), .recommended),
        definition(.emergencyFund, .savings, AppLocalization.text("Emergency fund for 6 months of living expenses"), .active),
        definition(.currency, .savings, AppLocalization.text("Foreign currency savings"), .active),
        definition(.goal, .savings, AppLocalization.text("A major goal: an apartment, house, car, or your child’s education"), .recommended),
        definition(.savings, .savings, AppLocalization.text("Money left after all other goals are reached"), .active)
    ]

    private static func definition(
        _ systemKey: SystemSubcategoryKey,
        _ categoryType: ExpenseCategoryType,
        _ description: String,
        _ availability: SystemCardAvailability
    ) -> SystemCardDefinition {
        SystemCardDefinition(
            systemKey: systemKey,
            categoryType: categoryType,
            description: description,
            availability: availability
        )
    }
}
