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
                ? "Аренда, коммунальные, ремонт, клининг..."
                : "Коммунальные, ремонт, клининг..."
        case .transport:
            return context.hasCar
                ? "Бензин, ТО, ремонт, обслуживание, тюнинг"
                : "Общественный транспорт, такси"
        default:
            return definition(for: systemKey).description
        }
    }

    private static let standardDefinitions: [SystemCardDefinition] = [
        definition(.housing, .essentials, "Коммунальные, ремонт, клининг...", .active),
        definition(.food, .essentials, "Продукты, кафе, столовые, фастфуд...", .active),
        definition(.health, .essentials, "Лекарства, витамины, БАДы, больницы, стоматология и процедуры", .active),
        definition(.hygiene, .essentials, "Парикмахерские, уход за телом и зубами...", .active),
        definition(.household, .essentials, "Бытовая химия, хозяйственные товары и повседневные расходы на дом", .conditional),
        definition(.children, .essentials, "Все детские расходы, кроме питания и здоровья", .conditional),
        definition(.animals, .essentials, "Корм, уход, ветеринар", .conditional),
        definition(.transport, .essentials, "Общественный транспорт, такси", .active),
        definition(.communications, .essentials, "Мобильная связь, домашний интернет и необходимые цифровые сервисы", .active),
        definition(.shopping, .wants, "Торговые центры, одежда и другие покупки", .recommended),
        definition(.entertainment, .wants, "Театры, прогулки, концерты, клубы...", .recommended),
        definition(.hobby, .wants, "Затраты на любимое дело", .recommended),
        definition(.travel, .wants, "Поездки, билеты, отпуск", .recommended),
        definition(.restaurants, .wants, "Кафе, рестораны, доставки и встречи вне дома", .recommended),
        definition(.gifts, .wants, "Праздники, сюрпризы, внимание близким", .recommended),
        definition(.sport, .wants, "Зал, секции, инвентарь", .recommended),
        definition(.beauty, .wants, "Косметика, уход, салоны и процедуры", .recommended),
        definition(.subscriptions, .wants, "Сервисы, приложения и регулярные подписки", .recommended),
        definition(.emergencyFund, .savings, "Финансовая подушка на 6 месяцев проживания", .active),
        definition(.currency, .savings, "Валютные накопления", .active),
        definition(.goal, .savings, "Крупная цель: квартира, дом, автомобиль или обучение ребёнка", .recommended),
        definition(.savings, .savings, "Остаток финансов после достижения остальных целей", .active)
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
