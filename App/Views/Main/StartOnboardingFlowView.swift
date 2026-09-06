import SwiftUI

struct StartOnboardingFlowView: View {
    let onComplete: (StartOnboardingConfiguration) -> Void

    @State private var currentStep = 1
    @State private var monthlyIncomeInput = ""
    @State private var capitalInput = ""
    @State private var housingType: SetupHousingType = .rented
    @State private var housingCostInput = ""
    @State private var hasCar = false
    @State private var hasPartner = false
    @State private var childrenCount = 0
    @State private var petsCount = 0
    @State private var hasCredit = false
    @State private var creditPaymentInput = ""
    @State private var strategy: StartStrategyType = .stability
    @State private var selectedRecommendationKeys: Set<SystemSubcategoryKey> = Set(
        SystemCardCatalog.standard
            .recommendedDefinitions(for: .wants)
            .map(\.systemKey)
    )
    @State private var capitalCoveragePolicy: FreeCapitalCoveragePolicy = .none
    @State private var goalTargetAmountInput = ""
    @State private var isGoalTargetPromptPresented = false
    @State private var hasForeignCurrency = false
    @State private var foreignCurrency: ForeignCurrencyType = .usd
    @State private var foreignCurrencyAmountInput = "0"
    @State private var isForeignCurrencyAmountFocused = false
    @State private var isForeignCurrencyPickerPresented = false

    private let builder = StartOnboardingBuilder()
    private let capitalCoveragePlanner = StartCapitalCoveragePlanner()

    private var steps: [StartOnboardingStep] { StartOnboardingStep.steps }
    private var stepCount: Int { steps.count }
    private var contentStep: StartOnboardingStep {
        steps[currentStep - 1]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        stepHeader

                        switch contentStep {
                        case .finances:
                            financesStep
                        case .strategy:
                            strategyStep
                        case .cards:
                            cardsStep
                        }
                    }
                    .padding()
                }
                .id(contentStep)

                footer
                    .padding()
                    .background(.thinMaterial)
            }
            .background(AppTheme.appBackground.ignoresSafeArea())
            .navigationTitle("Стартовая настройка")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Сумма цели", isPresented: $isGoalTargetPromptPresented) {
                TextField("Например, 500 000", text: $goalTargetAmountInput)
                    .keyboardType(.decimalPad)

                Button("Отмена", role: .cancel) {
                    goalTargetAmountInput = ""
                }

                Button("Добавить") {
                    guard parsedDouble(goalTargetAmountInput) > 0 else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        _ = selectedRecommendationKeys.insert(.goal)
                    }
                }
                .disabled(parsedDouble(goalTargetAmountInput) <= 0)
            } message: {
                Text("Укажите полную стоимость цели. Эта сумма станет максимумом карточки.")
            }
            .onChange(of: goalTargetAmountInput) { _, newValue in
                let sanitized = CurrencyInputFormatter.sanitized(newValue)
                if goalTargetAmountInput != sanitized {
                    goalTargetAmountInput = sanitized
                }
            }
            .onChange(of: hasForeignCurrency) { _, isEnabled in
                if !isEnabled {
                    foreignCurrencyAmountInput = "0"
                    isForeignCurrencyAmountFocused = false
                }
            }
            .confirmationDialog(
                "Выберите валюту",
                isPresented: $isForeignCurrencyPickerPresented,
                titleVisibility: .visible
            ) {
                ForEach(ForeignCurrencyType.allCases) { currency in
                    Button(currency.displayName) {
                        foreignCurrency = currency
                    }
                }
            }
        }
    }

    private var stepHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Шаг \(currentStep) из \(stepCount)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryText)

                ProgressView(value: Double(currentStep), total: Double(stepCount))
                    .progressViewStyle(.linear)
                    .tint(AppTheme.accent)
                    .scaleEffect(x: 1, y: 1.5, anchor: .center)
            }

            Text(stepTitle)
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: isStrategyStep ? .center : .leading)

            if !isStrategyStep && contentStep != .finances {
                Text(stepDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var isStrategyStep: Bool {
        contentStep == .strategy
    }

    private var financesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldCard {
                inputField(
                    title: "Средний доход за месяц*",
                    text: $monthlyIncomeInput,
                    prompt: "Например, 120 000",
                    autoFocus: true
                )

                inputField(
                    title: "Текущий капитал / долг*",
                    text: $capitalInput,
                    prompt: "Например, 50 000 или -20 000",
                    allowsNegative: true,
                    caption: "Отрицательное значение будет учтено как долг."
                )

                VStack(alignment: .leading, spacing: 8) {
                    Text("Тип жилья*")
                        .font(.subheadline.weight(.medium))

                    Picker("Тип жилья", selection: $housingType) {
                        ForEach(SetupHousingType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                inputField(
                    title: "\(housingType.costTitle)*",
                    text: $housingCostInput,
                    prompt: "Ежемесячная сумма"
                )

                onboardingFieldsDivider
                familyFields
                onboardingFieldsDivider

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Кредит", isOn: $hasCredit)
                        .font(.subheadline.weight(.medium))

                    if hasCredit {
                        inputField(
                            title: "Ежемесячный платеж по кредиту*",
                            text: $creditPaymentInput,
                            prompt: "Например, 15 000"
                        )
                    }

                    Toggle("Наличие валюты", isOn: $hasForeignCurrency)
                        .font(.subheadline.weight(.medium))

                    if hasForeignCurrency {
                        Button {
                            isForeignCurrencyAmountFocused = false
                            isForeignCurrencyPickerPresented = true
                        } label: {
                            HStack(spacing: 8) {
                                Text(foreignCurrency.displayName)
                                    .font(.body.weight(.medium))
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 50)
                            .background(AppTheme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Валюта")

                        inputField(
                            title: "Сумма в \(foreignCurrency.rawValue)",
                            text: $foreignCurrencyAmountInput,
                            prompt: "0",
                            currencyCode: foreignCurrency.rawValue,
                            externalFocus: $isForeignCurrencyAmountFocused
                        )
                    }
                }

                if housingCostExceedsIncome {
                    validationText("Затраты на жильё не могут превышать средний доход за месяц.")
                }

                if !isStepTwoValid {
                    validationText(stepTwoValidationMessage)
                }
            }

        }
        .onChange(of: hasCredit) { _, newValue in
            if !newValue {
                creditPaymentInput = ""
            }
        }
    }

    private var onboardingFieldsDivider: some View {
        Rectangle()
            .fill(AppTheme.secondaryText.opacity(0.2))
            .frame(height: 1)
            .padding(.vertical, 4)
            .accessibilityHidden(true)
    }

    private var familyFields: some View {
        VStack(alignment: .leading, spacing: 14) {

            Toggle("Муж / Жена", isOn: $hasPartner)

            Toggle("Дети", isOn: Binding(
                get: { childrenCount > 0 },
                set: { childrenCount = $0 ? 1 : 0 }
            ))

            Toggle("Домашние животные", isOn: Binding(
                get: { petsCount > 0 },
                set: { petsCount = $0 ? 1 : 0 }
            ))

            Toggle("Авто", isOn: $hasCar)

        }
    }

    private var cardsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let preview {
                let descriptors = builder.onboardingCardDescriptors(for: resolvedInput)
                ForEach(preview.configuration.categoryBudgets) { budget in
                    if let allocation = preview.distribution.categoryAllocations.first(where: { $0.type == budget.type }) {
                        onboardingCategorySection(
                            budget: budget,
                            allocation: allocation,
                            descriptors: descriptors.filter {
                                $0.categoryType == budget.type && $0.isVisible
                            }
                        )
                    }
                }
            } else {
                validationText("Не удалось рассчитать карты потребностей. Проверьте введенные значения.")
            }

        }
    }

    private var strategyStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let preview {
                sharedCategoryBudgetsResultCard(preview: preview)
            } else {
                summarySectionCard(
                    title: "Распределение бюджета",
                    systemImage: "rectangle.3.group.fill"
                ) {
                    strategySelectionControls
                    validationText("Не удалось рассчитать распределение бюджета.")
                }
            }

            if let preview, let capitalCoveragePlan {
                freeCapitalResultCard(plan: capitalCoveragePlan, configuration: preview.configuration)
                emergencyFundCard(preview: preview)
            }
        }
    }

    private var strategySelectionControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(StartStrategyType.allCases) { item in
                    Button {
                        strategy = item
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: strategy == item ? "largecircle.fill.circle" : "circle")
                                .font(.subheadline)
                                .foregroundStyle(strategy == item ? AppTheme.accent : .secondary)

                            Text(item.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .background(AppTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(
                                    strategy == item ? AppTheme.accent : Color.clear,
                                    lineWidth: 1.5
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(strategy == item ? .isSelected : [])
                }
            }

            Text(strategy.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(12)
                .background(AppTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func sharedCategoryBudgetsResultCard(
        preview: StartOnboardingPreview
    ) -> some View {
        let sharedAllocations = preview.distribution.categoryAllocations

        return summarySectionCard(
            title: "Распределение бюджета",
            systemImage: "rectangle.3.group.fill"
        ) {
            strategySelectionControls
            summaryDivider

            ForEach(sharedAllocations) { allocation in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(allocation.type.title)
                            .font(.subheadline.weight(.semibold))
                        Text(percentText(allocation.percentage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        Text(currency(allocation.remainingAmount))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }

                    CategoryBudgetIndicatorView(
                        category: allocation,
                        currencyCode: "UAH",
                        showsSpentAmount: false,
                        showsLegend: false,
                        reserveLabel: "Жилье"
                    )

                    Text(onboardingCategoryDescription(allocation.type))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if allocation.id != sharedAllocations.last?.id {
                    summaryDivider
                }
            }

        }
    }

    private func onboardingCategoryDescription(_ type: ExpenseCategoryType) -> String {
        switch type {
        case .essentials:
            return "Затраты на базовые потребности, здоровье и обеспечение семьи."
        case .wants:
            return "Затраты на комфорт, эмоции и развитие."
        case .savings:
            return "Операции по накоплению, инвестициям, проектам и целям."
        }
    }

    private func emergencyFundCard(preview: StartOnboardingPreview) -> some View {
        let target = max(0, preview.configuration.emergencyTarget)
        let currentAmount = emergencyFundAmount(in: preview)
        let remaining = max(0, target - currentAmount)
        let progress = target > 0 ? min(1, currentAmount / target) : 1

        return summarySectionCard(
            title: "Финансовая Подушка",
            systemImage: "shield.fill"
        ) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(currency(currentAmount))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(currentAmount > 0.01 ? AppTheme.primaryText : .secondary)
                    Spacer()
                    Text(currency(target))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: progress)
                    .tint(remaining > 0.01 ? AppTheme.warning : AppTheme.positive)
            }

            summaryDivider
            summaryValueRow(
                "Осталось накопить",
                currency(remaining),
                valueColor: remaining > 0.01 ? AppTheme.warning : AppTheme.positive,
                isEmphasized: true
            )

        }
    }

    private func freeCapitalResultCard(
        plan: StartCapitalCoveragePlan,
        configuration: StartOnboardingConfiguration
    ) -> some View {
        summarySectionCard(
            title: "Свободный капитал",
            systemImage: "banknote.fill"
        ) {
            Text(currency(plan.projectedRemainingFreeCapital))
                .font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(
                    plan.projectedRemainingFreeCapital > 0.01
                        ? AppTheme.positive
                        : AppTheme.secondaryText
                )

            if configuration.initialDistributionShortfall > 0.01 {
                Text(
                    "Стартовое распределение ограничено текущим капиталом: "
                    + "распределится \(currency(configuration.initialDistributionAmount)) "
                    + "из \(currency(configuration.input.monthlyIncome)). "
                    + "Не хватает \(currency(configuration.initialDistributionShortfall))."
                )
                .font(.caption)
                .foregroundStyle(AppTheme.warning)
                .fixedSize(horizontal: false, vertical: true)
            }

            Text("Ваш остаток денег после распределения по категориям. Пополните финансовую подушку или оставьте для свободного пользования.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Пополнить", isOn: Binding(
                get: { capitalCoveragePolicy.coversEmergencyFund },
                set: { capitalCoveragePolicy = $0 ? .emergencyFundOnly : .none }
            ))
            .tint(AppTheme.accent)
            .disabled(!plan.hasEmergencyFundDeficit || plan.availableFreeCapital <= 0.01)
            .accessibilityLabel("Пополнить финансовую подушку")

        }
    }

    private func emergencyFundAmount(
        in preview: StartOnboardingPreview
    ) -> Double {
        preview.distribution.categoryAllocations
            .first(where: { $0.type == .savings })?
            .subcategoryAllocations
            .first(where: { $0.systemKey == .emergencyFund })?
            .remainingAmount ?? 0
    }

    private func summarySectionCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)

            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func summaryValueRow(
        _ title: String,
        _ value: String,
        valueColor: Color = .primary,
        isEmphasized: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer(minLength: 12)

            Text(value)
                .font(isEmphasized ? .headline : .subheadline.weight(.semibold))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
    }

    private var summaryDivider: some View {
        Divider()
            .overlay(Color.secondary.opacity(0.12))
    }

    private func onboardingCategorySection(
        budget: StartCategoryBudget,
        allocation: CategoryAllocation,
        descriptors: [StartSystemCardDescriptor]
    ) -> some View {
        let displayedCards = descriptors.map { descriptor in
            OnboardingDisplayedCard(
                descriptor: descriptor,
                allocation: allocation.subcategoryAllocations.first(where: { $0.systemKey == descriptor.systemKey })
            )
        }
        let activeCards = displayedCards.filter { !$0.descriptor.isRecommended || $0.descriptor.isActive }
        let recommendedCards = displayedCards.filter { $0.descriptor.isRecommended && !$0.descriptor.isActive }
        let orderedCards = budget.type == .wants
            ? displayedCards
            : activeCards + recommendedCards

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(budget.type.title)
                    .font(.headline)

                Spacer()

                Text(currency(budget.monthlyAmount))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
            }

            if budget.type == .wants {
                Text("Нажатием удалите ненужные категории")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !orderedCards.isEmpty {
                VStack(alignment: .leading, spacing: 10) {

                    ForEach(orderedCards) { card in
                        onboardingSubcategoryCard(card)
                    }
                }
            }
        }
        .padding()
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func onboardingSubcategoryCard(_ card: OnboardingDisplayedCard) -> some View {
        let descriptor = card.descriptor
        let allocation = card.allocation
        let isInactiveRecommendation = descriptor.isRecommended && !descriptor.isActive

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: descriptor.iconName)
                    .frame(width: 24)
                    .foregroundStyle(isInactiveRecommendation ? .secondary : .primary)

                Text(descriptor.name)
                    .font(.subheadline.weight(.medium))

                Spacer()

            }

            VStack(alignment: .leading, spacing: 6) {
                if descriptor.moneyBehavior != .expenseTracker {
                    Text(cardCurrency(allocation?.allocatedAmount ?? 0, descriptor: descriptor))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isInactiveRecommendation ? .secondary : .primary)
                }

                Text(descriptor.systemKey == .currency
                    ? "Валютные накопления"
                    : (descriptor.note ?? " "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            }
        }
        .padding()
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            if descriptor.systemKey == .housing {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(AppTheme.warning.opacity(0.6), lineWidth: 1)
            }
        }
        .opacity(isInactiveRecommendation ? 0.6 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            guard descriptor.isRecommended else { return }

            if descriptor.systemKey == .goal, !descriptor.isActive {
                goalTargetAmountInput = ""
                isGoalTargetPromptPresented = true
                return
            }

            withAnimation(.easeInOut(duration: 0.2)) {
                if descriptor.isActive {
                    selectedRecommendationKeys.remove(descriptor.systemKey)
                    if descriptor.systemKey == .goal {
                        goalTargetAmountInput = ""
                    }
                } else {
                    selectedRecommendationKeys.insert(descriptor.systemKey)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if currentStep > 1 {
                Button {
                    currentStep -= 1
                } label: {
                    Text("Назад")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.primaryText)
                .background(AppTheme.cardBackground)
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(AppTheme.mutedIcon.opacity(0.35), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            if currentStep < stepCount {
                Button {
                    currentStep += 1
                } label: {
                    primaryFooterLabel("Далее")
                }
                .buttonStyle(.plain)
                .disabled(!canAdvance)
                .foregroundStyle(primaryFooterTextColor(isEnabled: canAdvance))
                .background(primaryFooterBackground(isEnabled: canAdvance))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                let canStart = preview != nil
                Button {
                    if let configuration = preview?.configuration {
                        onComplete(configuration)
                    }
                } label: {
                    primaryFooterLabel("Начать")
                }
                .buttonStyle(.plain)
                .disabled(!canStart)
                .foregroundStyle(primaryFooterTextColor(isEnabled: canStart))
                .background(primaryFooterBackground(isEnabled: canStart))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func primaryFooterLabel(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 50)
    }

    private func primaryFooterBackground(isEnabled: Bool) -> Color {
        isEnabled ? AppTheme.accent : AppTheme.cardBackground
    }

    private func primaryFooterTextColor(isEnabled: Bool) -> Color {
        isEnabled ? AppTheme.primaryText : AppTheme.primaryText.opacity(0.58)
    }

    private func fieldCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding()
            .background(AppTheme.panelBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func inputField(
        title: String,
        text: Binding<String>,
        prompt: String,
        currencyCode: String = "UAH",
        allowsNegative: Bool = false,
        autoFocus: Bool = false,
        caption: String? = nil,
        externalFocus: Binding<Bool>? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.primaryText)

            CurrencyInput(
                text: text,
                placeholder: prompt,
                currencyCode: currencyCode,
                allowsNegative: allowsNegative,
                style: .card,
                autoFocus: autoFocus,
                externalFocus: externalFocus
            )

            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func validationText(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(AppTheme.negative)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var stepTitle: String {
        switch contentStep {
        case .finances: return "Ваши данные"
        case .strategy: return "Выбор стратегии"
        case .cards: return "Карточки расходов"
        }
    }

    private var stepDescription: String {
        "Выберите карточки, по которым хотите видеть расходы. Деньги останутся в категориях до момента траты."
    }

    private var isStepOneValid: Bool {
        parsedDouble(monthlyIncomeInput) > 0
            && parsedDouble(housingCostInput) > 0
            && !housingCostExceedsIncome
    }

    private var housingCostExceedsIncome: Bool {
        let monthlyIncome = parsedDouble(monthlyIncomeInput)
        let housingCost = parsedDouble(housingCostInput)
        return monthlyIncome > 0 && housingCost > monthlyIncome
    }

    private var isStepTwoValid: Bool {
        if hasCredit && parsedDouble(creditPaymentInput) <= 0 {
            return false
        }

        return true
    }

    private var stepTwoValidationMessage: String {
        if hasCredit && parsedDouble(creditPaymentInput) <= 0 {
            return "Введите ежемесячный платеж по кредиту."
        }
        return ""
    }

    private var canAdvance: Bool {
        switch contentStep {
        case .finances: return isStepOneValid && isStepTwoValid
        case .strategy, .cards: return preview != nil
        }
    }

    private var preview: StartOnboardingPreview? {
        guard isStepOneValid, isStepTwoValid else { return nil }
        return builder.buildPreview(
            input: resolvedInput,
            capitalCoveragePolicy: capitalCoveragePolicy
        )
    }

    private var uncoveredPreview: StartOnboardingPreview? {
        guard isStepOneValid, isStepTwoValid else { return nil }
        return builder.buildPreview(
            input: resolvedInput,
            capitalCoveragePolicy: .none
        )
    }

    private var capitalCoveragePlan: StartCapitalCoveragePlan? {
        guard let uncoveredPreview, let preview else { return nil }
        return capitalCoveragePlanner.makePlan(
            uncoveredPreview: uncoveredPreview,
            projectedPreview: preview
        )
    }

    private var resolvedInput: StartOnboardingInput {
        StartOnboardingInput(
            monthlyIncome: parsedDouble(monthlyIncomeInput),
            capital: parsedDouble(capitalInput),
            housingType: housingType,
            housingCost: parsedDouble(housingCostInput),
            hasCar: hasCar,
            hasPartner: hasPartner,
            childrenCount: childrenCount,
            petsCount: petsCount,
            hasCredit: hasCredit,
            creditMonthlyPayment: parsedDouble(creditPaymentInput),
            strategy: strategy,
            selectedRecommendationKeys: Array(selectedRecommendationKeys).sorted { $0.rawValue < $1.rawValue },
            goalTargetAmount: parsedDouble(goalTargetAmountInput),
            foreignCurrency: foreignCurrency,
            foreignCurrencyAmount: hasForeignCurrency
                ? parsedDouble(foreignCurrencyAmountInput)
                : 0
        )
    }

    private func parsedDouble(_ input: String) -> Double {
        CurrencyInputFormatter.value(from: input)
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: "UAH")
    }

    private func cardCurrency(
        _ value: Double,
        descriptor: StartSystemCardDescriptor
    ) -> String {
        AppCurrencyFormatter.string(
            value,
            currencyCode: descriptor.balanceCurrencyCode ?? "UAH"
        )
    }

    private func percentText(_ value: Double) -> String {
        "\(String(format: "%.2f", value))%"
    }


}

private struct OnboardingDisplayedCard: Identifiable {
    let descriptor: StartSystemCardDescriptor
    let allocation: SubcategoryAllocation?

    var id: String { descriptor.id }
}
