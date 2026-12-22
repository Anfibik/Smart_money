import SwiftUI

struct ContentView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var budgetViewModel: AppBudgetViewModel
    @AppStorage(CategoryDisplayMode.storageKey) private var categoryDisplayMode: CategoryDisplayMode = .standard
    private let installMetadataService = AppInstallMetadataService()
    @State private var incomeDraft = IncomeEntryDraft()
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

    init() {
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
                            Group {
                                if let archive = selectedArchive {
                                    ArchivedMonthView(snapshot: archive, history: budgetViewModel.state?.history ?? [],
                                                      expandedCategoryIDs: $expandedCategoryIDs)
                                        .id(archive.period)
                                } else {
                                    CategoryAccordionView(financeViewModel: budgetViewModel,
                                        distribution: budgetViewModel.distribution,
                                        currencyCode: budgetViewModel.settings.currencyCode,
                                        expandedCategoryIDs: $expandedCategoryIDs)
                                }
                            }
                            .environment(\.categoryDisplayMode, categoryDisplayMode)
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
                        displayMode: $categoryDisplayMode,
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
                            isResetPending: budgetViewModel.loadStatus == .resetIncomplete,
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
            if incomeDraft.isVisible && selectedArchive == nil {
                IncomeEntryPanelView(
                    draft: $incomeDraft,
                    currencyCode: budgetViewModel.settings.currencyCode,
                    onSubmit: submitIncome,
                    onCancel: collapseIncomeInput
                )
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .background(AppTheme.appBackground)
                .disabled(isSideMenuOpen)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.24), value: incomeDraft.isVisible)
        .sheet(item: Binding(get: { budgetViewModel.accountRequiringRate }, set: { _ in })) { account in
            let base = budgetViewModel.state?.currencyCode ?? "UAH"
            let available = ForeignCurrencyType.available(excluding: base)
            let currency = available.first { $0.rawValue == account.currencyCode } ?? available[0]
            ExchangeRateEditor(model: budgetViewModel, account: account, currency: currency, required: true)
        }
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
        .alert(AppLocalization.text("Reset initial setup"), isPresented: $isShowingResetSetupAlert) {
            Button(AppLocalization.text("Cancel"), role: .cancel) {}
            Button(AppLocalization.text("Reset setup"), role: .destructive) {
                resetInitialSetup()
            }
        } message: {
            Text(AppLocalization.text("You will need to set up the default cards again."))
        }
    }

    private var selectedArchive: BudgetMonthlySnapshot? {
        budgetViewModel.state?.dashboardArchive(for: selectedDashboardPeriod, isExpanded: isDashboardSummaryExpanded)
    }

    private var incomeTopBar: some View {
        let isArchived = selectedArchive != nil
        let color = isArchived ? AppTheme.accent : AppTheme.positive
        return HStack(alignment: .top, spacing: 8) {
            Button {
                if isArchived {
                    withAnimation(.easeInOut(duration: 0.26)) { selectedDashboardPeriod = nil }
                } else {
                    showIncomeInput()
                }
            } label: {
                Image(systemName: isArchived ? "arrow.uturn.forward" : "plus")
                    .font(.system(size: isArchived ? 22 : 30, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 44, height: 44)
                    .background(AppTheme.appBackground)
                    .clipShape(Circle())
                    .overlay {
                        Circle()
                            .stroke(color, lineWidth: 2)
                    }
                    .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isArchived ? AppLocalization.text("Return to current month") : AppLocalization.text("Show income entry"))
            .accessibilityIdentifier(isArchived ? "dashboard.currentMonth" : "income.show")
            if let state = budgetViewModel.state {
                DashboardMonthSummaryView(
                    timeline: DashboardMonthTimeline(state: state),
                    currencyCode: state.currencyCode,
                    isExpanded: $isDashboardSummaryExpanded,
                    selectedPeriod: $selectedDashboardPeriod
                )
            } else {
                Spacer(minLength: 8)
            }

            Button {
                toggleSideMenu()
            } label: {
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
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.text("Open menu"))
        }
        .animation(.easeInOut(duration: 0.28), value: isDashboardSummaryExpanded)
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
                title: AppLocalization.text("History"),
                systemImage: "clock.arrow.circlepath"
            ),
            SideMenuItemDescriptor(
                id: "statistics",
                title: AppLocalization.text("Statistics"),
                systemImage: "chart.bar.xaxis"
            ),
            SideMenuItemDescriptor(
                id: "language",
                title: AppLocalization.text("App language"),
                systemImage: "globe"
            ),
            SideMenuItemDescriptor(
                id: "privacy",
                title: AppLocalization.text("Privacy policy"),
                systemImage: "hand.raised"
            )
        ]
    }

    private func showIncomeInput() {
        guard !incomeDraft.isVisible else { return }
        closeSideMenu()
        withAnimation(.easeInOut(duration: 0.22)) {
            incomeDraft.show()
        }
    }

    private func initializeCategoryExpansionIfNeeded() {
        guard !didInitializeCategoryExpansion else { return }
        didInitializeCategoryExpansion = true

        let initialIDs = defaultExpandedCategoryIDs
        expandedCategoryIDs = initialIDs
    }

    private func submitIncome() {
        Task {
            guard selectedArchive == nil, !budgetViewModel.isSaving, let value = incomeDraft.submissionAmount else { return }
            let now = Date()
            do {
                try await budgetViewModel.performSavedAction(now: now) {
                    try budgetViewModel.addIncome(value, for: BudgetPeriod(date: now), createdAt: now)
                }
                collapseIncomeInput()
            } catch {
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
            incomeDraft.cancel()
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
            collapseIncomeInput()
            isShowingHistory = true
        } else if item.id == "statistics" {
            collapseIncomeInput()
            isShowingHistoryAndStatistics = true
        } else if item.id == "language", let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        } else if item.id == "privacy" {
            openURL(AppPrivacyPolicy.url())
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
        guard budgetViewModel.resetToInitialSystemState() else { return }
        selectedDashboardPeriod = nil
        isDashboardSummaryExpanded = false
        collapseIncomeInput()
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

private extension StorageRecoveryReport {
    var recoveryNoticeMessage: String {
        switch (budgetState, history) {
        case (.recoveredFromBackup, .recoveredFromBackup):
            return AppLocalization.text("The budget and history were restored from backups.")
        case (.recoveredFromBackup, _):
            return AppLocalization.text("The budget was restored from a backup.")
        case (_, .recoveredFromBackup):
            return AppLocalization.text("Transaction history was restored from a backup.")
        default:
            return AppLocalization.text("Data was restored from a backup.")
        }
    }

    var failureTitle: String {
        switch (budgetState, history) {
        case (.unrecoverable, .unrecoverable):
            return AppLocalization.text("Could not restore data")
        case (.unrecoverable, _):
            return AppLocalization.text("Could not read budget")
        default:
            return AppLocalization.text("Could not read history")
        }
    }

    var failureMessage: String {
        if budgetState == .unrecoverable {
            return AppLocalization.text("The budget and its backup are corrupted. The app has not overwritten them with empty data. To continue, delete the saved budget and history, then complete setup again.")
        }

        return AppLocalization.text("The history and its backup are corrupted. Your budget is safe and will not be reset. You can delete just the corrupted history.")
    }

    var discardButtonTitle: String {
        budgetState == .unrecoverable
            ? AppLocalization.text("Reset and set up again")
            : AppLocalization.text("Delete corrupted history")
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
            .accessibilityLabel(AppLocalization.text("Dismiss message"))
        }
        .padding(12)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
    }
}

private struct StorageRecoveryFailureView: View {
    let report: StorageRecoveryReport
    var isResetPending = false
    let onDiscardDamagedData: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.fill.badge.exclamationmark")
                .font(.system(size: 42))
                .foregroundStyle(AppTheme.negative)

            Text(isResetPending ? AppLocalization.text("Reset incomplete") : report.failureTitle)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)

            Text(isResetPending
                 ? AppLocalization.text("Could not finish resetting data. Some files may have been deleted. Retry the reset before creating a new budget.")
                 : report.failureMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button(role: .destructive, action: onDiscardDamagedData) {
                Text(isResetPending ? AppLocalization.text("Retry reset") : report.discardButtonTitle)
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
