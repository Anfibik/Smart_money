import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var budgetViewModel: AppBudgetViewModel
    private let installMetadataService = AppInstallMetadataService()
    @State private var incomeInput: String = ""
    @State private var isIncomeInputVisible = false
    @State private var isIncomeDestinationPickerPresented = false
    @State private var pendingIncomeAmount: Double?
    @State private var isShowingInitialSetup = false
    @State private var didBootstrapInitialSetup = false
    @State private var isShowingResetSetupAlert = false
    @State private var isSideMenuOpen = false
    @State private var isShowingHistory = false
    @State private var isShowingHistoryAndStatistics = false
    @State private var expandedCategoryIDs: Set<UUID> = []
    @State private var didInitializeCategoryExpansion = false
    @State private var isDashboardSummaryExpanded = false
    @State private var selectedDashboardPeriod: BudgetPeriod?
    @State private var dashboardMonthTransitionDirection = 1

    init() {
        // Новая версия начинает работу с новым форматом состояния. Старые
        // файлы удаляются один раз до первой загрузки нового хранилища.
        _ = try? LegacyDataResetService().resetIfNeeded()
        _budgetViewModel = StateObject(wrappedValue: AppBudgetViewModel())
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ZStack(alignment: .trailing) {
                    AppTheme.appBackground
                        .ignoresSafeArea()

                    VStack(spacing: 0) {
                        incomeTopBar
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)
                            .background(AppTheme.appBackground)

                        ScrollView {
                            CategoryAccordionView(financeViewModel: budgetViewModel,
                                distribution: budgetViewModel.distribution,
                                currencyCode: budgetViewModel.settings.currencyCode,
                                expandedCategoryIDs: $expandedCategoryIDs)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 16)
                        }
                    }
                    .disabled(isSideMenuOpen)

                    if isSideMenuOpen {
                        sideMenuOverlayColor
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture {
                                closeSideMenu()
                            }
                            .transition(.opacity)
                    }

                    SideMenuDrawerView(
                        items: sideMenuItems,
                        onSelectItem: handleSideMenuSelection,
                        onReset: {
                            closeSideMenu()
                            isShowingResetSetupAlert = true
                        }
                    )
                    .frame(width: geometry.size.width * 0.50)
                    .frame(maxHeight: .infinity)
                    .offset(x: isSideMenuOpen ? 0 : (geometry.size.width * 0.50) + 24)
                    .shadow(radius: isSideMenuOpen ? 8 : 0)

                    if budgetViewModel.storageRecoveryReport.hasUnrecoverableData {
                        Color.black.opacity(0.72)
                            .ignoresSafeArea()

                        StorageRecoveryFailureView(
                            report: budgetViewModel.storageRecoveryReport,
                            onDiscardDamagedData: resolveUnrecoverableStorage
                        )
                        .padding(24)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity,
                            alignment: .center
                        )
                    } else if budgetViewModel.storageRecoveryReport.hasRecoveredData {
                        StorageRecoveryNoticeView(
                            message: budgetViewModel.storageRecoveryReport.recoveryNoticeMessage,
                            onDismiss: budgetViewModel.acknowledgeStorageRecovery
                        )
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity,
                            alignment: .top
                        )
                    }
                }
                .animation(.easeInOut(duration: 0.22), value: isSideMenuOpen)
            }
            .navigationDestination(isPresented: $isShowingHistoryAndStatistics) {
                HistoryAndStatisticsView(budgetViewModel: budgetViewModel)
            }
            .navigationDestination(isPresented: $isShowingHistory) {
                BudgetHistoryView(budgetViewModel: budgetViewModel)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isIncomeInputVisible {
                AmountKeypadView(
                    amountInput: $incomeInput,
                    canSubmit: hasIncomeDigits,
                    submitTitle: "Внести",
                    disabledSubmitTitle: "Введите сумму",
                    onSubmit: presentIncomeDestinationPicker
                )
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .background(AppTheme.appBackground)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.24), value: isIncomeInputVisible)
        .fullScreenCover(isPresented: $isShowingInitialSetup) {
            StartOnboardingFlowView { preview in
                Task { do {
                    try await budgetViewModel.performSavedAction {
                    try budgetViewModel.completeOnboarding(
                        preview,
                        for: BudgetPeriod(date: Date())
                    )
                    }
                    didInitializeCategoryExpansion = false
                    initializeCategoryExpansionIfNeeded()
                    isShowingInitialSetup = false
                } catch {
                    budgetViewModel.showOperationError(error)
                } }
            }
            .budgetOperationStatus(budgetViewModel)
            .interactiveDismissDisabled(true)
        }
        .budgetOperationStatus(budgetViewModel)
        .onAppear {
            installMetadataService.registerFirstLaunchIfNeeded()
            bootstrapInitialSetupIfNeeded()
            initializeCategoryExpansionIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                advanceReportingMonth()
            } else {
                budgetViewModel.flushPendingPersistence()
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await budgetViewModel.monitorReportingMonth()
        }
        .alert("Сброс первичной настройки", isPresented: $isShowingResetSetupAlert) {
            Button("Отмена", role: .cancel) {}
            Button("Сбросить", role: .destructive) {
                resetInitialSetup()
            }
        } message: {
            Text("Системные карточки нужно будет настроить заново.")
        }
        .confirmationDialog(
            "Куда внести деньги?",
            isPresented: $isIncomeDestinationPickerPresented,
            titleVisibility: .visible
        ) {
            Button("Общий бюджет") {
                submitIncome(to: .overallBudget)
            }

            if let cushion = financeAccount(kind: .emergencyFund) {
                Button("Подушка") {
                    submitIncome(to: .financeAccount(
                        id: cushion.id,
                        kind: cushion.kind
                    ))
                }
            }

            if let savings = financeAccount(kind: .savings) {
                Button("Накопления") {
                    submitIncome(to: .financeAccount(
                        id: savings.id,
                        kind: savings.kind
                    ))
                }
            }

            ForEach(goalAccounts) { goal in
                Button(goal.name) {
                    submitIncome(to: .financeAccount(
                        id: goal.id,
                        kind: goal.kind
                    ))
                }
                .disabled((goal.remainingToTargetAmount ?? 0) <= 0)
            }

            Button("Отмена", role: .cancel) {
                pendingIncomeAmount = nil
            }
        } message: {
            Text("Выберите назначение для всей введённой суммы.")
        }
    }

    private var incomeTopBar: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                handleLeftIncomeButtonTap()
            } label: {
                if isIncomeInputVisible {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 56, height: 56)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(AppTheme.positive)
                        .frame(width: 44, height: 44)
                        .background(AppTheme.appBackground)
                        .clipShape(Circle())
                        .overlay {
                            Circle()
                                .stroke(AppTheme.positive, lineWidth: 2)
                        }
                        .frame(width: 56, height: 56)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isIncomeInputVisible ? "Скрыть ввод дохода" : "Показать ввод дохода")
            if isIncomeInputVisible {
                incomeAmountDisplay
                    .frame(maxWidth: .infinity)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else if let state = budgetViewModel.state {
                let summary = dashboardSummary(for: state)
                VStack(spacing: 0) {
                    Text("Баланс")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)

                    Button {
                        withAnimation(.easeInOut(duration: 0.28)) {
                            if isDashboardSummaryExpanded {
                                isDashboardSummaryExpanded = false
                                selectedDashboardPeriod = nil
                            } else {
                                selectedDashboardPeriod = nil
                                isDashboardSummaryExpanded = true
                            }
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Text(
                                AppCurrencyFormatter.string(
                                    summary.balanceAmount,
                                    currencyCode: state.currencyCode
                                )
                            )
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(
                                summary.balanceAmount < -0.005
                                    ? AppTheme.negative
                                    : AppTheme.primaryText
                            )
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)

                            HStack(spacing: 7) {
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .rotationEffect(
                                        .degrees(isDashboardSummaryExpanded ? 180 : 0)
                                    )

                                Capsule()
                                    .fill(AppTheme.mutedIcon.opacity(0.65))
                                    .frame(height: 1)

                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .rotationEffect(
                                        .degrees(isDashboardSummaryExpanded ? 180 : 0)
                                    )
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Общий баланс")
                    .accessibilityValue(
                        AppCurrencyFormatter.string(
                            summary.balanceAmount,
                            currencyCode: state.currencyCode
                        )
                    )
                    .accessibilityHint(
                        isDashboardSummaryExpanded
                            ? "Скрыть сводные показатели"
                            : "Показать сводные показатели"
                    )

                    VStack(spacing: 1) {
                        Text(monthTitle(for: summary.period))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.primaryText)

                        dashboardMonthlyAmount(
                            "Остаток: \(AppCurrencyFormatter.string(summary.openingAmount, currencyCode: state.currencyCode))",
                            color: summary.openingAmount < -0.005
                                ? AppTheme.negative
                                : AppTheme.secondaryText
                        )

                        dashboardMonthlyAmount(
                            "Доход: + \(AppCurrencyFormatter.string(summary.incomeAmount, currencyCode: state.currencyCode))",
                            color: AppTheme.positive
                        )

                        dashboardMonthlyAmount(
                            "Расход: - \(AppCurrencyFormatter.string(summary.expenseAmount, currencyCode: state.currencyCode))",
                            color: AppTheme.warning
                        )
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: isDashboardSummaryExpanded ? 0 : -14)
                    .opacity(isDashboardSummaryExpanded ? 1 : 0)
                    .frame(
                        height: isDashboardSummaryExpanded ? 67 : 0,
                        alignment: .top
                    )
                    .clipped()
                }
                .id(summary.period.key)
                .frame(maxWidth: .infinity, alignment: .center)
                .clipped()
                .transition(dashboardMonthTransition)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .onEnded { value in
                            handleDashboardMonthSwipe(
                                translation: value.translation,
                                state: state,
                                displayedPeriod: summary.period
                            )
                        }
                )
            } else {
                Spacer(minLength: 8)
            }

            Button {
                handleRightTopButtonTap()
            } label: {
                if shouldShowSubmitIncomeAction {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(AppTheme.positive)
                        .frame(width: 56, height: 56)
                } else {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 44, height: 44)
                        .background(AppTheme.appBackground)
                        .clipShape(Circle())
                        .overlay {
                            Circle()
                                .stroke(AppTheme.accent, lineWidth: 2)
                        }
                        .frame(width: 56, height: 56)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shouldShowSubmitIncomeAction ? "Подтвердить доход" : "Открыть меню")
        }
        .animation(.easeInOut(duration: 0.22), value: isIncomeInputVisible)
        .animation(.easeInOut(duration: 0.18), value: shouldShowSubmitIncomeAction)
        .animation(.easeInOut(duration: 0.28), value: isDashboardSummaryExpanded)
    }

    private var shouldShowSubmitIncomeAction: Bool {
        isIncomeInputVisible && hasIncomeDigits
    }

    private var incomeAmountDisplay: some View {
        HStack(spacing: 8) {
            Text(incomeInput.isEmpty ? "Введите доход" : incomeInput)
                .font(.body.weight(.medium))
                .foregroundStyle(
                    incomeInput.isEmpty ? AppTheme.secondaryText : AppTheme.primaryText
                )
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            Spacer(minLength: 4)

            Text(AppCurrencyFormatter.symbol(for: budgetViewModel.settings.currencyCode))
                .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .background(AppTheme.cardBackground)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(AppTheme.accent, lineWidth: 1.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Сумма дохода")
        .accessibilityValue(incomeInput.isEmpty ? "Не введена" : incomeInput)
    }

    private var hasIncomeDigits: Bool {
        let value = CurrencyInputFormatter.value(from: incomeInput, allowsNegative: false)
        return BudgetInputLimit.isValid(value) && value > 0
    }

    private var defaultExpandedCategoryIDs: Set<UUID> {
        Set(
            budgetViewModel.distribution.categoryAllocations
                .filter { $0.type == .essentials }
                .map(\.id)
        )
    }

    private var sideMenuOverlayColor: Color {
        AppTheme.sideMenuOverlay
    }

    private var sideMenuItems: [SideMenuItemDescriptor] {
        [
            SideMenuItemDescriptor(
                id: "history",
                title: "История",
                systemImage: "clock.arrow.circlepath"
            ),
            SideMenuItemDescriptor(
                id: "statistics",
                title: "Статистика",
                systemImage: "chart.bar.xaxis"
            )
        ]
    }

    private func handleLeftIncomeButtonTap() {
        if isIncomeInputVisible {
            collapseIncomeInput()
            return
        }

        closeSideMenu()
        withAnimation(.easeInOut(duration: 0.22)) {
            isDashboardSummaryExpanded = false
            selectedDashboardPeriod = nil
            isIncomeInputVisible = true
        }

    }

    private func initializeCategoryExpansionIfNeeded() {
        guard !didInitializeCategoryExpansion else { return }
        didInitializeCategoryExpansion = true

        let initialIDs = defaultExpandedCategoryIDs
        expandedCategoryIDs = initialIDs
    }

    private func handleRightTopButtonTap() {
        if shouldShowSubmitIncomeAction {
            presentIncomeDestinationPicker()
        } else {
            toggleSideMenu()
        }
    }

    private func dashboardMonthlyAmount(_ value: String, color: Color) -> some View {
        Text(value)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private struct DashboardPeriodSummary {
        let period: BudgetPeriod
        let openingAmount: Double
        let incomeAmount: Double
        let expenseAmount: Double
        let balanceAmount: Double
    }

    private var dashboardMonthTransition: AnyTransition {
        let insertionEdge: Edge = dashboardMonthTransitionDirection > 0
            ? .trailing
            : .leading
        let removalEdge: Edge = dashboardMonthTransitionDirection > 0
            ? .leading
            : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    private func dashboardSummary(for state: AppBudgetState) -> DashboardPeriodSummary {
        if let selectedDashboardPeriod,
           selectedDashboardPeriod != state.period,
           let snapshot = state.monthlySnapshots.first(where: {
               $0.period == selectedDashboardPeriod
           }) {
            return DashboardPeriodSummary(
                period: snapshot.period,
                openingAmount: snapshot.openingAmount,
                incomeAmount: snapshot.incomeAmount,
                expenseAmount: snapshot.expenseAmount,
                balanceAmount: snapshot.closingAmount
            )
        }

        return DashboardPeriodSummary(
            period: state.period,
            openingAmount: state.periodOpeningAmount,
            incomeAmount: state.periodIncomeAmount,
            expenseAmount: state.periodSpentAmount,
            balanceAmount: state.domesticRemainingAmount
        )
    }

    private func handleDashboardMonthSwipe(
        translation: CGSize,
        state: AppBudgetState,
        displayedPeriod: BudgetPeriod
    ) {
        guard isDashboardSummaryExpanded,
              abs(translation.width) >= 36,
              abs(translation.width) > abs(translation.height) * 1.15 else {
            return
        }

        let periods = ([state.period] + state.monthlySnapshots.map(\.period))
            .sorted { periodIndex($0) > periodIndex($1) }
        guard let currentIndex = periods.firstIndex(of: displayedPeriod) else {
            return
        }

        let targetIndex: Int
        if translation.width < 0 {
            targetIndex = currentIndex + 1
        } else {
            targetIndex = currentIndex - 1
        }
        guard periods.indices.contains(targetIndex) else { return }

        dashboardMonthTransitionDirection = targetIndex > currentIndex ? 1 : -1
        let targetPeriod = periods[targetIndex]
        withAnimation(.easeInOut(duration: 0.26)) {
            selectedDashboardPeriod = targetPeriod == state.period
                ? nil
                : targetPeriod
        }
    }

    private func periodIndex(_ period: BudgetPeriod) -> Int {
        period.year * 12 + period.month - 1
    }

    private func monthTitle(for period: BudgetPeriod) -> String {
        let monthNames = [
            "Январь", "Февраль", "Март", "Апрель", "Май", "Июнь",
            "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"
        ]
        guard monthNames.indices.contains(period.month - 1) else { return "" }
        return monthNames[period.month - 1]
    }

    private var goalAccounts: [FinanceAccountState] {
        budgetViewModel.state?.finance.accounts.filter { $0.kind == .goal } ?? []
    }

    private func financeAccount(kind: FinanceAccountKind) -> FinanceAccountState? {
        budgetViewModel.state?.finance.accounts.first { $0.kind == kind }
    }

    private func presentIncomeDestinationPicker() {
        let value = CurrencyInputFormatter.value(from: incomeInput, allowsNegative: false)
        guard BudgetInputLimit.isValid(value), value > 0 else { return }
        pendingIncomeAmount = value
        isIncomeDestinationPickerPresented = true
    }

    private func submitIncome(to destination: IncomeDestination) {
        guard let value = pendingIncomeAmount else { return }
        Task {
            do {
                try await budgetViewModel.performSavedAction {
                    switch destination {
                    case .overallBudget:
                        try budgetViewModel.addIncome(
                            value,
                            for: BudgetPeriod(date: Date())
                        )
                    case let .financeAccount(id, kind):
                        let operation: FinanceOperation
                        switch kind {
                        case .emergencyFund:
                            operation = .depositEmergencyFund(accountID: id, amount: value)
                        case .savings:
                            operation = .depositSavings(accountID: id, amount: value)
                        case .goal:
                            operation = .depositGoal(accountID: id, amount: value)
                        case .currencySavings:
                            return
                        }
                        try budgetViewModel.performFinanceOperation(
                            operation,
                            for: BudgetPeriod(date: Date())
                        )
                    }
                }
                pendingIncomeAmount = nil
                collapseIncomeInput()
            } catch {
                pendingIncomeAmount = nil
                budgetViewModel.showOperationError(error)
            }
        }
    }

    private func advanceReportingMonth() {
        guard budgetViewModel.state != nil, !budgetViewModel.isSaving else { return }
        Task {
            do {
                try await budgetViewModel.refreshReportingMonth()
            } catch { budgetViewModel.showOperationError(error) }
        }
    }

    private func collapseIncomeInput() {
        withAnimation(.easeInOut(duration: 0.22)) {
            isIncomeDestinationPickerPresented = false
            pendingIncomeAmount = nil
            isIncomeInputVisible = false
            incomeInput = ""
        }
    }

    private func toggleSideMenu() {
        withAnimation(.easeInOut(duration: 0.22)) {
            isSideMenuOpen.toggle()
        }
    }

    private func closeSideMenu() {
        withAnimation(.easeInOut(duration: 0.22)) {
            isSideMenuOpen = false
        }
    }

    private func handleSideMenuSelection(_ item: SideMenuItemDescriptor) {
        closeSideMenu()
        if item.id == "history" {
            isShowingHistory = true
        } else if item.id == "statistics" {
            isShowingHistoryAndStatistics = true
        }
    }

    private func bootstrapInitialSetupIfNeeded() {
        guard !didBootstrapInitialSetup else { return }
        didBootstrapInitialSetup = true

        guard !budgetViewModel.storageRecoveryReport.hasUnrecoverableData else {
            return
        }

        if budgetViewModel.needsOnboarding {
            isShowingInitialSetup = true
            return
        }

        advanceReportingMonth()
    }

    private func resetInitialSetup() {
        budgetViewModel.resetToInitialSystemState()
        expandedCategoryIDs = []
        didInitializeCategoryExpansion = false
        isShowingInitialSetup = true
    }

    private func resolveUnrecoverableStorage() {
        closeSideMenu()
        let requiresOnboarding = budgetViewModel.discardUnrecoverableStoredData()
        guard requiresOnboarding else { return }

        expandedCategoryIDs = []
        didInitializeCategoryExpansion = false
        isShowingInitialSetup = true
    }
}

private enum IncomeDestination {
    case overallBudget
    case financeAccount(id: UUID, kind: FinanceAccountKind)
}

private extension StorageRecoveryReport {
    var recoveryNoticeMessage: String {
        switch (budgetState, history) {
        case (.recoveredFromBackup, .recoveredFromBackup):
            return "Бюджет и история восстановлены из резервных копий."
        case (.recoveredFromBackup, _):
            return "Бюджет восстановлен из резервной копии."
        case (_, .recoveredFromBackup):
            return "История операций восстановлена из резервной копии."
        default:
            return "Данные восстановлены из резервной копии."
        }
    }

    var failureTitle: String {
        switch (budgetState, history) {
        case (.unrecoverable, .unrecoverable):
            return "Не удалось восстановить данные"
        case (.unrecoverable, _):
            return "Не удалось прочитать бюджет"
        default:
            return "Не удалось прочитать историю"
        }
    }

    var failureMessage: String {
        if budgetState == .unrecoverable {
            return "Основная и резервная копии бюджета повреждены. Приложение не перезаписывало их пустыми данными. Для продолжения потребуется удалить сохранённый бюджет и историю, затем пройти настройку заново."
        }

        return "Основная и резервная копии истории повреждены. Сам бюджет сохранён и не будет сброшен. Можно удалить только повреждённую историю."
    }

    var discardButtonTitle: String {
        budgetState == .unrecoverable
            ? "Сбросить и настроить заново"
            : "Удалить повреждённую историю"
    }
}

private struct StorageRecoveryNoticeView: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.counterclockwise.circle.fill")
                .foregroundStyle(AppTheme.info)

            Text(message)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть сообщение")
        }
        .padding(12)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
    }
}

private struct StorageRecoveryFailureView: View {
    let report: StorageRecoveryReport
    let onDiscardDamagedData: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.fill.badge.exclamationmark")
                .font(.system(size: 42))
                .foregroundStyle(AppTheme.negative)

            Text(report.failureTitle)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)

            Text(report.failureMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button(role: .destructive, action: onDiscardDamagedData) {
                Text(report.discardButtonTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(22)
        .frame(maxWidth: 420)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
    }
}
