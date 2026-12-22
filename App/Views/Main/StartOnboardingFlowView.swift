import SwiftUI

struct StartOnboardingFlowView: View {
    let onComplete: (StartOnboardingPreview) -> Void

    @State private var currentStep = 1
    @State private var baseCurrency: BaseCurrencyType = .uah
    @State private var isBaseCurrencyPickerPresented = false
    @State private var monthlyIncomeInput = ""
    @State private var capitalInput = ""
    @State private var housingType: SetupHousingType = .rented
    @State private var housingCostInput = ""
    @State private var hasCar = false
    @State private var hasPartner = false
    @State private var childrenCount = 0
    @State private var petsCount = 0
    @State private var strategy: StartStrategyType = .stability
    @State private var goals: [StartGoalInput] = []
    @State private var isGoalEditorPresented = false
    @State private var hasForeignCurrency = false
    @State private var foreignCurrency: ForeignCurrencyType = .usd
    @State private var foreignCurrencyAmountInput = "0"
    @State private var rateInput = ""
    @State private var isForeignCurrencyAmountFocused = false
    @State private var isForeignCurrencyPickerPresented = false

    private let builder = StartOnboardingBuilder()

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
                        case .goals:
                            goalsStep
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
            .navigationTitle(AppLocalization.text("Initial setup"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isGoalEditorPresented) {
                GoalCreationSheetView(currencyCode: baseCurrency.rawValue) { name, target in
                    goals.append(StartGoalInput(name: name, targetAmount: target))
                }
            }
            .onChange(of: baseCurrency) { _, code in
                rateInput = ""
                if foreignCurrency.rawValue == code.rawValue {
                    foreignCurrency = ForeignCurrencyType.available(excluding: code.rawValue)[0]
                    foreignCurrencyAmountInput = "0"
                }
            }
            .onChange(of: foreignCurrency) { rateInput = "" }
            .onChange(of: hasForeignCurrency) { _, isEnabled in
                if !isEnabled {
                    rateInput = ""
                    foreignCurrencyAmountInput = "0"
                    isForeignCurrencyAmountFocused = false
                }
            }
            .confirmationDialog(
                AppLocalization.text("Choose the app currency"),
                isPresented: $isBaseCurrencyPickerPresented,
                titleVisibility: .visible
            ) {
                ForEach(BaseCurrencyType.allCases) { currency in
                    Button(currency.displayName) {
                        baseCurrency = currency
                    }
                }
            }
            .confirmationDialog(
                AppLocalization.text("Choose a currency"),
                isPresented: $isForeignCurrencyPickerPresented,
                titleVisibility: .visible
            ) {
                ForEach(ForeignCurrencyType.available(excluding: baseCurrency.rawValue)) { currency in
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
                Text(AppLocalization.format("Step %@ of %@", String(currentStep), String(stepCount)))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryText)

                ProgressView(value: Double(currentStep), total: Double(stepCount))
                    .progressViewStyle(.linear)
                    .tint(AppTheme.accent)
                    .scaleEffect(x: 1, y: 1.5, anchor: .center)
            }

            Text(stepTitle)
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: contentStep == .finances ? .leading : .center)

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
                VStack(alignment: .leading, spacing: 8) {
                    Text(AppLocalization.text("App currency"))
                        .font(.subheadline.weight(.medium))

                    Button {
                        isBaseCurrencyPickerPresented = true
                    } label: {
                        HStack(spacing: 8) {
                            Text(baseCurrency.displayName)
                            Spacer(minLength: 8)
                            Text(AppCurrencyFormatter.symbol(for: baseCurrency.rawValue))
                                .foregroundStyle(AppTheme.secondaryText)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption.weight(.semibold))
                        }
                        .font(.body.weight(.medium))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(AppTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLocalization.text("App currency"))
                    .accessibilityValue(baseCurrency.displayName)
                }

                inputField(
                    title: AppLocalization.text("Your monthly income"),
                    text: $monthlyIncomeInput,
                    prompt: AppLocalization.text("For example, 120 000"),
                    autoFocus: true
                )

                inputField(
                    title: AppLocalization.text("Current capital"),
                    text: $capitalInput,
                    prompt: AppLocalization.text("For example, 50 000 or -20 000"),
                    allowsNegative: true,
                    caption: AppLocalization.text("If your capital is negative, the starting budget will be zero.")
                )

                onboardingFieldsDivider

                VStack(alignment: .leading, spacing: 8) {
                    Toggle(AppLocalization.text("Foreign currency holdings"), isOn: $hasForeignCurrency)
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
                        .accessibilityLabel(AppLocalization.text("Currency"))

                        inputField(
                            title: AppLocalization.format("Amount in %@", foreignCurrency.rawValue),
                            text: $foreignCurrencyAmountInput,
                            prompt: "0",
                            currencyCode: foreignCurrency.rawValue,
                            externalFocus: $isForeignCurrencyAmountFocused
                        )
                        ExchangeRateField(input: $rateInput, foreignCode: foreignCurrency.rawValue,
                                          baseCode: baseCurrency.rawValue)
                    }
                }

                onboardingFieldsDivider

                VStack(alignment: .leading, spacing: 8) {
                    Text(AppLocalization.text("Housing type"))
                        .font(.subheadline.weight(.medium))

                    Picker(AppLocalization.text("Housing type"), selection: $housingType) {
                        ForEach(SetupHousingType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                inputField(
                    title: housingType.costTitle,
                    text: $housingCostInput,
                    prompt: AppLocalization.text("Monthly amount")
                )

                onboardingFieldsDivider
                familyFields

                if housingCostExceedsIncome {
                    validationText(AppLocalization.text("Housing costs cannot exceed your average monthly income."))
                }

                if !isStepTwoValid && (!hasForeignCurrency || ForeignHolding.parseRate(rateInput) != nil) {
                    validationText(stepTwoValidationMessage)
                }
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

            Toggle(AppLocalization.text("Spouse"), isOn: $hasPartner)

            Toggle(AppLocalization.text("Children"), isOn: Binding(
                get: { childrenCount > 0 },
                set: { childrenCount = $0 ? 1 : 0 }
            ))

            Toggle(AppLocalization.text("Pets"), isOn: Binding(
                get: { petsCount > 0 },
                set: { petsCount = $0 ? 1 : 0 }
            ))

            Toggle(AppLocalization.text("Car"), isOn: $hasCar)

        }
    }

    private var goalsStep: some View {
        OnboardingFinancialGoalsView(
            goals: goals,
            currencyCode: baseCurrency.rawValue,
            onAddGoal: { isGoalEditorPresented = true }
        )
    }

    private var strategyStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let preview {
                sharedCategoryBudgetsResultCard(preview: preview)
            } else {
                summarySectionCard {
                    strategySelectionControls
                    validationText(AppLocalization.text("Could not calculate the budget allocation."))
                }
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

        return summarySectionCard {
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
                        currencyCode: baseCurrency.rawValue,
                        showsSpentAmount: false,
                        showsLegend: false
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
            return AppLocalization.text("Spending on basic needs, health, and supporting your family.")
        case .wants:
            return AppLocalization.text("Spending on comfort, experiences, and personal growth.")
        case .savings:
            return AppLocalization.text("Savings, investments, projects, and goals.")
        }
    }

    private func summarySectionCard<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var summaryDivider: some View {
        Divider()
            .overlay(Color.secondary.opacity(0.12))
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if currentStep > 1 {
                Button {
                    currentStep -= 1
                } label: {
                    Text(AppLocalization.text("Back"))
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
                    primaryFooterLabel(AppLocalization.text("Next"))
                }
                .buttonStyle(.plain)
                .disabled(!canAdvance)
                .foregroundStyle(primaryFooterTextColor(isEnabled: canAdvance))
                .background(primaryFooterBackground(isEnabled: canAdvance))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                let canStart = preview != nil
                Button {
                    if let preview {
                        onComplete(builder.buildPreview(input: preview.configuration.input, finalizesBudget: true))
                    }
                } label: {
                    primaryFooterLabel(AppLocalization.text("Start"))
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
        currencyCode: String? = nil,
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
                currencyCode: currencyCode ?? baseCurrency.rawValue,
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
        case .finances: return AppLocalization.text("Your details")
        case .strategy: return AppLocalization.text("Choose your financial strategy")
        case .goals: return AppLocalization.text("Financial goals")
        }
    }

    private var stepDescription: String {
        AppLocalization.text("Tap the plus button if you want to set major financial goals for yourself. For example, save to buy an apartment or a car. If you have no financial goals, tap Start.")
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
        BudgetInputLimit.isValid(parsedDouble(monthlyIncomeInput))
            && BudgetInputLimit.isValid(parsedDouble(housingCostInput))
            && BudgetInputLimit.isValid(parsedDouble(capitalInput), allowsNegative: true)
            && (!hasForeignCurrency || (BudgetInputLimit.isValid(parsedDouble(foreignCurrencyAmountInput))
                && ForeignHolding.parseRate(rateInput) != nil))
            && resolvedInput.hasValidAmounts
    }

    private var stepTwoValidationMessage: String {
        AppLocalization.format("Check the amounts: the maximum is %@. The savings currency must differ from the main currency.",
                               AppCurrencyFormatter.numberString(BudgetInputLimit.maximumAmount))
    }

    private var canAdvance: Bool {
        switch contentStep {
        case .finances: return isStepOneValid && isStepTwoValid
        case .strategy, .goals: return preview != nil
        }
    }

    private var preview: StartOnboardingPreview? {
        guard isStepOneValid, isStepTwoValid else { return nil }
        let result = builder.buildPreview(input: resolvedInput, finalizesBudget: false)
        return result.validationMessage == nil ? result : nil
    }

    private var resolvedInput: StartOnboardingInput {
        StartOnboardingInput(
            baseCurrency: baseCurrency,
            monthlyIncome: parsedDouble(monthlyIncomeInput),
            capital: parsedDouble(capitalInput),
            housingType: housingType,
            housingCost: parsedDouble(housingCostInput),
            hasCar: hasCar,
            hasPartner: hasPartner,
            childrenCount: childrenCount,
            petsCount: petsCount,
            strategy: strategy,
            goals: goals,
            foreignCurrency: foreignCurrency,
            foreignCurrencyAmount: hasForeignCurrency
                ? parsedDouble(foreignCurrencyAmountInput)
                : 0,
            foreignExchangeRate: hasForeignCurrency ? ForeignHolding.parseRate(rateInput) : nil
        )
    }

    private func parsedDouble(_ input: String) -> Double {
        CurrencyInputFormatter.value(from: input)
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: baseCurrency.rawValue)
    }

    private func percentText(_ value: Double) -> String {
        AppCurrencyFormatter.percentString(value)
    }
}
