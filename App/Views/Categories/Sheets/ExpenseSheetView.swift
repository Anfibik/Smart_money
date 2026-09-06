import SwiftUI

struct ExpenseSheetView<ManagementDestination: View>: View {
    let target: ExpenseTarget
    let currencyCode: String
    let currentCardAmount: Double
    let bankAvailableAmount: Double
    let isManualOnly: Bool
    let coverageRequirement: CategoryCoverageRequirement?
    let fundingPreview: ExpenseFundingPreview?
    let managementDestination: ManagementDestination
    @Binding var expenseInput: String
    @Binding var fundingStrategy: ExpenseFundingStrategy
    let onPay: (Double, ExpenseFundingStrategy) -> Void
    let onAutoForcedPay: (Double, ExpenseFundingStrategy) -> Void
    let onManualForcedPay: (Double, [UUID: Double], ExpenseFundingStrategy) -> Void
    let onConvertToFreeCapital: (Double, Double) -> Void
    let onCancel: () -> Void

    @State private var isCoverageChoicePresented = false
    @State private var isManualCoveragePresented = false
    @State private var isManualWriteOffChoicePresented = false
    @State private var isCurrencyConversionPresented = false

    private var enteredAmount: Double {
        CurrencyInputFormatter.value(from: expenseInput, allowsNegative: false)
    }

    private var availableFromSubcategory: Double {
        currentCardAmount
    }

    private var canPay: Bool {
        guard enteredAmount > 0 else { return false }

        return fundingPreview?.canPay ?? false
    }

    private var amountDisplay: String {
        expenseInput.isEmpty ? "0" : expenseInput
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    availabilityCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 0)

                fundingBreakdownArea
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .frame(maxHeight: .infinity)

                amountCard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                customKeyboard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .background(AppTheme.appBackground)
            }
            .background(AppTheme.appBackground.ignoresSafeArea())
            .navigationTitle(target.subcategoryName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Text("Назад")
                            .lineLimit(1)
                            .frame(width: 94)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    NavigationLink {
                        managementDestination
                    } label: {
                        Text("Изменить")
                            .lineLimit(1)
                            .frame(width: 94)
                    }
                }
            }
            .confirmationDialog("Покрытие внутри категории", isPresented: $isCoverageChoicePresented, titleVisibility: .visible) {
                Button("Авто") {
                    onAutoForcedPay(enteredAmount, fundingStrategy)
                }

                Button("Ручной выбор") {
                    isManualCoveragePresented = true
                }

                Button("Отмена", role: .cancel) {}
            } message: {
                if let coverageRequirement {
                    Text("Нужно дополнительно покрыть \(currency(coverageRequirement.shortageAmount)) за счет других карточек категории.")
                }
            }
            .confirmationDialog(
                "Как списать валюту?",
                isPresented: $isManualWriteOffChoicePresented,
                titleVisibility: .visible
            ) {
                Button("Списать в затраты") {
                    onPay(enteredAmount, fundingStrategy)
                }

                Button("Перевести в свободный капитал") {
                    isCurrencyConversionPresented = true
                }

                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Выберите назначение для \(currency(enteredAmount)).")
            }
            .sheet(isPresented: $isManualCoveragePresented) {
                if let coverageRequirement {
                    ForcedCoverageSheetView(
                        title: "Ручное покрытие",
                        subtitle: "Выберите, с каких карточек категории снять деньги для оплаты \(target.subcategoryName).",
                        currencyCode: currencyCode,
                        requirement: coverageRequirement,
                        onConfirm: { allocations in
                            onManualForcedPay(enteredAmount, allocations, fundingStrategy)
                            isManualCoveragePresented = false
                        },
                        onCancel: {
                            isManualCoveragePresented = false
                        }
                    )
                }
            }
            .sheet(isPresented: $isCurrencyConversionPresented) {
                CurrencyConversionSheetView(
                    foreignAmount: enteredAmount,
                    foreignCurrencyCode: currencyCode,
                    onConfirm: { exchangeRate in
                        onConvertToFreeCapital(enteredAmount, exchangeRate)
                        isCurrencyConversionPresented = false
                    },
                    onCancel: {
                        isCurrencyConversionPresented = false
                    }
                )
            }
        }
    }

    private var availabilityCard: some View {
        HStack(spacing: 10) {
            availabilityPill(
                title: target.usesSharedCategoryBudget ? "Доступно в категории" : "Карточка",
                value: currency(availableFromSubcategory)
            )
            if !isManualOnly && !target.usesSharedCategoryBudget {
                availabilityPill(title: "Свободный капитал", value: currency(bankAvailableAmount))
            }
        }
    }

    private func availabilityPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var amountCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "banknote")
                    .font(.title2.weight(.semibold))

                Text(currencyCode)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white.opacity(0.95))

            Rectangle()
                .fill(.white.opacity(0.55))
                .frame(width: 1)
                .padding(.vertical, 8)

            Spacer(minLength: 8)

            Text(amountDisplay)
                .font(.system(size: 48, weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .foregroundStyle(.white)
                .contentTransition(.numericText())

            Button {
                removeLastAmountCharacter()
            } label: {
                Image(systemName: "delete.left.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white.opacity(expenseInput.isEmpty ? 0.35 : 0.95))
            }
            .disabled(expenseInput.isEmpty)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 82)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.40, green: 0.78, blue: 0.55),
                    Color(red: 0.27, green: 0.66, blue: 0.46)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var customKeyboard: some View {
        AmountKeypadView(
            amountInput: $expenseInput,
            canSubmit: canPay,
            submitTitle: isManualOnly ? "Продолжить" : "Оплатить",
            disabledSubmitTitle: "Оплата недоступна",
            onSubmit: submitPayment
        )
    }

    private var fundingBreakdownArea: some View {
        VStack(spacing: 12) {
            Text(fundingBreakdownTitle)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .center)

            if !isManualOnly && !target.usesSharedCategoryBudget {
                Picker("Порядок списания", selection: $fundingStrategy) {
                    ForEach(ExpenseFundingStrategy.allCases) { strategy in
                        Text(shortFundingStrategyTitle(strategy)).tag(strategy)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if enteredAmount > 0, let fundingPreview {
                        fundingBreakdownContent(fundingPreview)
                    } else {
                        emptyFundingBreakdownState
                    }
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var fundingBreakdownTitle: String {
        if isManualOnly {
            return "Списание с валютного баланса"
        }
        if target.usesSharedCategoryBudget {
            return "Списание из бюджета категории"
        }
        return "Порядок списания"
    }

    private var emptyFundingBreakdownState: some View {
        Text("Введите сумму, чтобы увидеть порядок списания")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.vertical, 28)
    }

    @ViewBuilder
    private func fundingBreakdownContent(_ preview: ExpenseFundingPreview) -> some View {
        ForEach(preview.immediateLines) { line in
            fundingLine(line)
        }

        if !preview.confirmationLines.isEmpty {
            Divider()

            Text(preview.canPay
                 ? "Потребуется подтверждение: часть суммы будет взята из защищенных остатков других карточек. При выборе «Авто»:"
                 : "Будут использованы все доступные остатки других карточек:")
                .font(.caption)
                .foregroundStyle(preview.canPay ? AppTheme.warning : AppTheme.negative)

            ForEach(preview.confirmationLines) { line in
                fundingLine(line)
            }
        }

        if preview.uncoveredAmount > 0.0001 {
            Text("Не хватает \(currency(preview.uncoveredAmount)). Операция недоступна.")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.negative)
        }
    }

    private func submitPayment() {
        guard canPay else { return }
        if isManualOnly {
            isManualWriteOffChoicePresented = true
        } else if let coverageRequirement, coverageRequirement.canCover {
            isCoverageChoicePresented = true
        } else {
            onPay(enteredAmount, fundingStrategy)
        }
    }

    private func fundingLine(_ line: ExpenseFundingLine) -> some View {
        HStack(spacing: 10) {
            Image(systemName: line.iconName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(fundingColor(for: line.kind))
                .frame(width: 24, height: 24)
                .background(fundingColor(for: line.kind).opacity(0.12))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 1) {
                Text(line.title)
                    .font(.caption.weight(.medium))

                Text(fundingDescription(for: line.kind))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Text(currency(line.amount))
                .font(.caption.monospacedDigit().weight(.semibold))
        }
    }

    private func fundingDescription(for kind: ExpenseFundingKind) -> String {
        switch kind {
        case .selectedCard:
            return "Выбранная карточка"
        case .categoryPool:
            return "Из общего бюджета категории"
        case .automaticCategoryCard:
            return "Автоматически из свободного остатка"
        case .freeCapital:
            return "Автоматически"
        case .confirmedCategoryCard:
            return "После подтверждения"
        }
    }

    private func fundingColor(for kind: ExpenseFundingKind) -> Color {
        switch kind {
        case .selectedCard:
            return .accentColor
        case .categoryPool:
            return AppTheme.info
        case .automaticCategoryCard:
            return AppTheme.info
        case .freeCapital:
            return AppTheme.positive
        case .confirmedCategoryCard:
            return AppTheme.warning
        }
    }

    private func shortFundingStrategyTitle(_ strategy: ExpenseFundingStrategy) -> String {
        switch strategy {
        case .categoryFirst:
            return "Карточка"
        case .freeCapitalFirst:
            return "Капитал"
        }
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }

    private func removeLastAmountCharacter() {
        guard !expenseInput.isEmpty else { return }
        expenseInput.removeLast()
        expenseInput = CurrencyInputFormatter.sanitized(expenseInput)
    }
}

private struct CurrencyConversionSheetView: View {
    let foreignAmount: Double
    let foreignCurrencyCode: String
    let onConfirm: (Double) -> Void
    let onCancel: () -> Void

    @State private var exchangeRateInput = ""

    private var exchangeRate: Double {
        CurrencyInputFormatter.value(from: exchangeRateInput, allowsNegative: false)
    }

    private var creditedAmount: Double {
        ((foreignAmount * exchangeRate) * 100).rounded() / 100
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Сумма конвертации")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(AppCurrencyFormatter.string(foreignAmount, currencyCode: foreignCurrencyCode))
                        .font(.title2.monospacedDigit().weight(.semibold))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Курс к гривне")
                        .font(.subheadline.weight(.semibold))

                    HStack {
                        Text("1 \(foreignCurrencyCode) =")
                            .foregroundStyle(.secondary)
                        CurrencyInput(
                            text: $exchangeRateInput,
                            placeholder: "Например, 41,50",
                            currencyCode: "UAH",
                            autoFocus: true
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("В свободный капитал поступит")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(AppCurrencyFormatter.string(creditedAmount, currencyCode: "UAH"))
                        .font(.title.monospacedDigit().weight(.bold))
                        .foregroundStyle(exchangeRate > 0 ? AppTheme.positive : .secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.panelBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14))

                Spacer()

                Button {
                    onConfirm(exchangeRate)
                } label: {
                    Text("Конвертировать и зачислить")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(exchangeRate <= 0 || creditedAmount <= 0)
            }
            .padding()
            .background(AppTheme.appBackground.ignoresSafeArea())
            .navigationTitle("Перевод в капитал")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена", action: onCancel)
                }
            }
        }
    }
}
