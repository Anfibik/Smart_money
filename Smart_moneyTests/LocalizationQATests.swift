import SwiftUI
import UIKit
import XCTest
@testable import Smart_money

/// Render actual app views with disposable in-memory data. These are layout
/// smoke tests + review attachments, not a claim of interactive UI coverage.
@MainActor
final class LocalizationQATests: XCTestCase {
    func testExpenseCardGridAdaptsToAllTextSizes() {
        for mode in CategoryDisplayMode.allCases {
            for size in DynamicTypeSize.allCases {
                let expected = size.isAccessibilitySize ? 1 : (size >= .xxLarge ? 2 : (mode == .standard ? 3 : 4))
                let layout = CategoryCardLayout(for: size, mode: mode)
                XCTAssertEqual(layout.columnCount, expected)
                XCTAssertEqual(layout.scale, expected == 4 ? 0.75 : 1)
            }
        }
        XCTAssertEqual(CategoryCardLayout(for: .large).columnCount, 3)
    }

    func testDisplayModePersistsIndependentlyOfBudgetAndDefaultsToStandard() throws {
        let suite = "CategoryDisplayModeTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preference = AppStorage(wrappedValue: CategoryDisplayMode.standard,
                                    CategoryDisplayMode.storageKey, store: defaults)
        XCTAssertEqual(preference.wrappedValue, .standard)
        for mode in CategoryDisplayMode.allCases {
            preference.wrappedValue = mode
            let reloaded = AppStorage(wrappedValue: CategoryDisplayMode.standard,
                                     CategoryDisplayMode.storageKey, store: defaults)
            XCTAssertEqual(reloaded.wrappedValue, mode)
            XCTAssertEqual(defaults.string(forKey: CategoryDisplayMode.storageKey), mode.rawValue)
        }
        defaults.set("unknown", forKey: CategoryDisplayMode.storageKey)
        let invalid = AppStorage(wrappedValue: CategoryDisplayMode.standard,
                                CategoryDisplayMode.storageKey, store: defaults)
        XCTAssertEqual(invalid.wrappedValue, .standard)
    }

    func testBothDisplayModesFitEqualCardsOnPhoneWidths() throws {
        let model = try fixture()
        let before = model.state
        for mode in CategoryDisplayMode.allCases {
            let layout = CategoryCardLayout(for: .large, mode: mode)
            for category in model.distribution.categoryAllocations {
                let order = model.orderedCardIDs(in: category.type)
                let visibleIDs = Set(category.subcategoryAllocations.filter(\.isVisible).map(\.id))
                let visibleOrder = order.filter { visibleIDs.contains($0) }
                XCTAssertGreaterThanOrEqual(visibleOrder.count, 4)
                for width: CGFloat in [320, 390] {
                    let root = CategoryExpandedContentView(category: category, currencyCode: "UAH",
                        showsAddSubcategoryButton: true, canAddSubcategory: true,
                        onSubcategoryTap: { _ in }, orderedCardIDs: order,
                        onMoveCard: { _, _ in false }, onAddTap: {})
                        .padding(.horizontal, 16)
                        .environment(\.dynamicTypeSize, .large)
                        .environment(\.categoryDisplayMode, mode)
                    try inspect(root, size: CGSize(width: width, height: 460)) { view in
                        let surfaces = descendants(of: view)
                        let frames = try visibleOrder.prefix(5).map { id in
                            let surface = try XCTUnwrap(surfaces.first {
                                $0.accessibilityIdentifier == "category.card.\(id.uuidString)"
                            })
                            return surface.convert(surface.bounds, to: view)
                        }
                        let first = try XCTUnwrap(frames.first)
                        for (column, frame) in frames.prefix(layout.columnCount).enumerated() {
                            XCTAssertEqual(frame.width, (width - 52 - CGFloat(layout.columnCount - 1) * layout.spacing) / CGFloat(layout.columnCount), accuracy: 1)
                            XCTAssertEqual(frame.height, 110 * layout.scale, accuracy: 1)
                            XCTAssertEqual(frame.minY, first.minY, accuracy: 1)
                            XCTAssertEqual(frame.minX, first.minX + CGFloat(column) * (first.width + layout.spacing), accuracy: 1)
                        }
                        if frames.count > layout.columnCount {
                            XCTAssertEqual(frames[layout.columnCount].minX, first.minX, accuracy: 1)
                            XCTAssertEqual(frames[layout.columnCount].minY, first.maxY + layout.spacing, accuracy: 1)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(model.state, before)
    }

    func testCurrencyAndPeriodControlsGrowWithoutChangingInputOrSelection() throws {
        var originalHeights: [Int: CGFloat] = [:]
        for size: DynamicTypeSize in [.large, .accessibility2, .accessibility5] {
            let frames = SummaryFrames()
            let values = LabelControlValues()
            let root = VStack {
                AmountEntryCardView(amountInput: Binding(get: { values.amount }, set: { values.amount = $0 }), currencyCode: "UAH")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .local) } action: { frames.values[0] = $0 }
                StatisticsPeriodScrollRow(values: Array(1...12),
                    selection: Binding(get: { values.month }, set: { values.month = $0 }),
                    accessibilityTitle: AppLocalization.text("Month"), title: { AppDateFormatter.monthName($0) })
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .local) } action: { frames.values[1] = $0 }
                Spacer()
            }.padding(16).environment(\.dynamicTypeSize, size)
            try inspect(root, size: CGSize(width: 320, height: 760)) { _ in
                for index in 0...1 {
                    let frame = try XCTUnwrap(frames.values[index])
                    XCTAssertEqual(frame.width, 288, accuracy: 1)
                    if size == .large { originalHeights[index] = frame.height }
                    else if index == 1 { XCTAssertGreaterThan(frame.height, try XCTUnwrap(originalHeights[index])) }
                    else { XCTAssertGreaterThanOrEqual(frame.height, try XCTUnwrap(originalHeights[index])) }
                }
                XCTAssertEqual(values.amount, "12345")
                XCTAssertEqual(values.month, 9)
            }
        }
    }

    func testMenuViewOptionsRenderAboveResetAtNarrowWidth() throws {
        for mode in CategoryDisplayMode.allCases {
            let root = SideMenuDrawerView(items: [
                SideMenuItemDescriptor(id: "history", title: AppLocalization.text("History"), systemImage: "clock"),
                SideMenuItemDescriptor(id: "statistics", title: AppLocalization.text("Statistics"), systemImage: "chart.bar"),
                SideMenuItemDescriptor(id: "language", title: AppLocalization.text("App language"), systemImage: "globe"),
                SideMenuItemDescriptor(id: "privacy", title: AppLocalization.text("Privacy policy"), systemImage: "hand.raised")
            ], displayMode: .constant(mode), onSelectItem: { _ in }, onReset: {})
            try render(root, name: "menu-view-" + mode.rawValue, size: CGSize(width: 160, height: 600))
            try render(root, name: "menu-view-large-text-" + mode.rawValue,
                       size: CGSize(width: 160, height: 600), dynamicType: .accessibility2)
        }
    }

    func testLongCardNamesCurrencyAndMonthsRenderAtLargeTextSizes() throws {
        let model = try fixture()
        let category = try XCTUnwrap(model.distribution.categoryAllocations.first { $0.type == .essentials })
        let cards = category.subcategoryAllocations.sorted { $0.name.count > $1.name.count }.prefix(2)
        let before = model.state
        for size: DynamicTypeSize in [.large, .xxxLarge, .accessibility2, .accessibility5] {
            let root = ScrollView {
                VStack(spacing: 16) {
                    // Focus this static snapshot on the full month label; swiping
                    // a lazily rendered multi-month row is an interactive check.
                    StatisticsPeriodScrollRow(values: [9], selection: .constant(9),
                        accessibilityTitle: AppLocalization.text("Month"), title: { AppDateFormatter.monthName($0) })
                        .padding(.horizontal, 16)
                    AmountEntryCardView(amountInput: .constant("12345"), currencyCode: "UAH")
                        .padding(.horizontal, 16)
                    let layout = CategoryCardLayout(for: size, mode: .compact)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: layout.spacing),
                                             count: layout.columnCount), spacing: layout.spacing) {
                        ForEach(Array(cards)) { card in
                            SubcategoryCardView(subcategory: card, currencyCode: "UAH",
                                                amountStatus: CardAmountIndicator.status(for: card, in: category), onTap: {})
                        }
                    }.padding(.horizontal, 26)
                }
            }.environment(\.categoryDisplayMode, .compact)
            try render(root, name: "long-labels-\(size)", size: CGSize(width: 320, height: 760), dynamicType: size)
        }
        XCTAssertEqual(model.state, before, "Layout changes must not alter balances, visibility or card order")
    }

    func testStatisticsSummaryKeepsEqualCardsAndAdaptsColumns() throws {
        for type: DynamicTypeSize in [.large, .xxxLarge, .accessibility1, .accessibility2, .accessibility5] {
            let frames = SummaryFrames()
            let root = summaryFixture(frames: frames).environment(\.dynamicTypeSize, type)
            try inspect(root, size: CGSize(width: 320, height: 760)) { _ in
                XCTAssertEqual(frames.values.count, 4)
                let first = try XCTUnwrap(frames.values[0])
                let second = try XCTUnwrap(frames.values[1])
                for index in 0..<4 {
                    let frame = try XCTUnwrap(frames.values[index])
                    XCTAssertEqual(frame.width, first.width, accuracy: 1)
                    XCTAssertEqual(frame.height, first.height, accuracy: 1)
                    XCTAssertGreaterThan(frame.height, 0)
                    XCTAssertLessThanOrEqual(frame.maxX, 288.5)
                }
                if type.isAccessibilitySize {
                    XCTAssertEqual(first.minX, second.minX, accuracy: 1)
                    XCTAssertGreaterThanOrEqual(second.minY, first.maxY + 11)
                } else {
                    XCTAssertEqual(first.minY, second.minY, accuracy: 1)
                    XCTAssertGreaterThanOrEqual(second.minX, first.maxX + 11)
                }
            }
        }
    }

    func testStatisticsSummaryLargeAmountsRenderWithoutFixedHeight() throws {
        for type: DynamicTypeSize in [.large, .accessibility2, .accessibility5] {
            try render(summaryFixture(frames: SummaryFrames()), name: "summary-long-values-\(type)",
                       size: CGSize(width: 320, height: 760), dynamicType: type)
        }
    }

    private func summaryFixture(frames: SummaryFrames) -> some View {
        ScrollView {
            StatisticsSummaryGrid {
                ForEach(0..<4) { index in
                    StatisticsSummaryCard(title: AppLocalization.text(index == 1 ? "Expenses" : "Income transactions"),
                        value: AppCurrencyFormatter.string(index == 1 ? -9_876_543_210.98 : 121_234.56, currencyCode: "UAH"),
                        tint: AppTheme.positive,
                        footnote: AppLocalization.format("Transactions: %@", "12345"))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("summary-test")) } action: {
                        frames.values[index] = $0
                    }
                }
            }
            .coordinateSpace(name: "summary-test")
            .padding(16)
        }
    }

    func testScreenRenderMatrix() throws {
        let model = try fixture()
        let distribution = model.distribution
        let essentials = try XCTUnwrap(distribution.categoryAllocations.first { $0.type == .essentials })
        let finance = try XCTUnwrap(distribution.categoryAllocations.first { $0.type == .savings })
        let goal = try XCTUnwrap(model.state?.finance.accounts.first { $0.kind == .goal })
        let fund = try XCTUnwrap(model.state?.finance.accounts.first { $0.kind == .emergencyFund })
        let currency = try XCTUnwrap(model.state?.finance.accounts.first { $0.kind == .currencySavings })
        let configurations: [(String, CGSize, DynamicTypeSize)] = [
            ("compact", CGSize(width: 320, height: 760), .large),
            ("regular", CGSize(width: 390, height: 844), .large),
            ("accessibility", CGSize(width: 320, height: 760), .accessibility2)
        ]
        for (name, size, dynamicType) in configurations {
            try render(StartOnboardingFlowView(onComplete: { _ in }), name: "onboarding-" + name, size: size, dynamicType: dynamicType)
            try render(ScrollView {
                CategoryAccordionView(financeViewModel: model, distribution: distribution, currencyCode: "UAH",
                                      expandedCategoryIDs: .constant([])).padding(16)
            }, name: "categories-" + name, size: size, dynamicType: dynamicType)
            try render(ScrollView {
                CategoryAccordionView(financeViewModel: model, distribution: distribution, currencyCode: "UAH",
                                      expandedCategoryIDs: .constant([essentials.id, finance.id])).padding(16)
            }, name: "expense-cards-" + name, size: size, dynamicType: dynamicType)
            if !dynamicType.isAccessibilitySize {
                try render(ScrollView {
                    CategoryAccordionView(financeViewModel: model, distribution: distribution, currencyCode: "UAH",
                                          expandedCategoryIDs: .constant([essentials.id, finance.id])).padding(16)
                }.environment(\.categoryDisplayMode, .compact),
                    name: "expense-cards-compact-mode-" + name, size: size, dynamicType: dynamicType)
            }
            try render(FinanceAccountSheetView(viewModel: model, accountID: goal.id),
                       name: "goal-" + name, size: size, dynamicType: dynamicType)
            try render(NavigationStack { HistoryAndStatisticsView(budgetViewModel: model) },
                       name: "statistics-" + name, size: size, dynamicType: dynamicType)
        }
        let phone = CGSize(width: 390, height: 844)
        try render(FinanceAccountSheetView(viewModel: model, accountID: fund.id), name: "fund", size: phone)
        try render(FinanceAccountSheetView(viewModel: model, accountID: currency.id), name: "currency", size: phone)
        try render(GoalCreationSheetView(currencyCode: "UAH", onApply: { _, _ in }), name: "new-goal", size: phone)
        try render(QAInputForm(), name: "input-validation", size: CGSize(width: 320, height: 760))
        try render(SideMenuDrawerView(items: [
            SideMenuItemDescriptor(id: "history", title: AppLocalization.text("History"), systemImage: "clock"),
            SideMenuItemDescriptor(id: "statistics", title: AppLocalization.text("Statistics"), systemImage: "chart.bar"),
            SideMenuItemDescriptor(id: "language", title: AppLocalization.text("App language"), systemImage: "globe"),
            SideMenuItemDescriptor(id: "privacy", title: AppLocalization.text("Privacy policy"), systemImage: "hand.raised")
        ], displayMode: .constant(.standard), onSelectItem: { _ in }, onReset: {}), name: "menu", size: CGSize(width: 160, height: 760))
    }

    func testDashboardArchiveScreens() throws {
        let model = try fixture()
        let next = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 1, to: Date()))
        try model.rolloverIfNeeded(to: BudgetPeriod(date: next))
        let state = try XCTUnwrap(model.state)
        let snapshot = try XCTUnwrap(state.monthlySnapshots.last)
        let details = try XCTUnwrap(snapshot.details)
        let allocations = AppBudgetPresentationAdapter.distribution(details: details, income: snapshot.incomeAmount)
        let ids = Set(allocations.categoryAllocations.filter { $0.type != .wants }.map(\.id))
        let size = CGSize(width: 390, height: 844)
        let archive = ArchivedMonthView(snapshot: snapshot, history: state.history, expandedCategoryIDs: .constant(ids))
        try render(ScrollView { archive.padding(16) }.environment(\.categoryDisplayMode, .compact),
                   name: "archived-cards", size: size)
        let food = try XCTUnwrap(allocations.categoryAllocations.first?.subcategoryAllocations.first { $0.systemKey == .food })
        let rows = CardHistoryService().archivedRows(from: state.history, cardID: food.id, snapshot: snapshot)
        XCTAssertFalse(rows.isEmpty)
        let card = ArchivedCardHistoryView(card: food, period: snapshot.period, currencyCode: details.currencyCode,
                                           exchangeRate: nil, rows: rows)
        try render(card, name: "archived-card-history", size: size)
        try inspect(card, size: size) { view in
            XCTAssertFalse(descendants(of: view).contains { $0 is UITextField })
        }
        let legacy = BudgetMonthlySnapshot(period: snapshot.period, openingAmount: 10, incomeAmount: 0,
                                           expenseAmount: 0, closingAmount: 10)
        try render(ArchivedMonthView(snapshot: legacy, history: state.history, expandedCategoryIDs: .constant(ids)),
                   name: "archive-summary-only", size: CGSize(width: 320, height: 150))
        XCTAssertEqual(state, model.state)
    }

    func testSavingsExpensePickerLayouts() throws {
        let model = try fixture()
        let savings = try XCTUnwrap(model.state?.finance.accounts.first { $0.kind == .savings })
        try model.performFinanceOperation(.depositSavings(accountID: savings.id, amount: 20_000),
                                          for: BudgetPeriod(date: Date()))
        let state = try XCTUnwrap(model.state)
        for mode in CategoryDisplayMode.allCases {
            let picker = SavingsExpenseSheetView(model: model, savingsID: savings.id, amount: 20_000) { XCTFail() }
            try render(picker.environment(\.categoryDisplayMode, mode),
                       name: "savings-expense-" + mode.rawValue, size: CGSize(width: 320, height: 680))
        }
        XCTAssertEqual(model.state, state)
    }

    func testCurrencyBalanceAndRateScreens() throws {
        let model = try fixture()
        let state = try XCTUnwrap(model.state)
        var account = try XCTUnwrap(state.finance.foreignCurrencyAccounts.first)
        try render(DashboardMonthSummaryView(timeline: DashboardMonthTimeline(state: state),
                       currencyCode: state.currencyCode, isExpanded: .constant(true), selectedPeriod: .constant(nil)),
                   name: "currency-dashboard", size: CGSize(width: 180, height: 270))
        try render(ExchangeRateEditor(model: model, account: account, currency: .usd),
                   name: "exchange-rate", size: CGSize(width: 320, height: 640))
        account.exchangeRate = nil
        try render(ExchangeRateEditor(model: model, account: account, currency: .usd, required: true),
                   name: "exchange-rate-required", size: CGSize(width: 320, height: 640))
        XCTAssertEqual(model.state, state)
    }

    func testOnboardingUsesNativeKeyboardTypes() throws {
        try inspect(StartOnboardingFlowView(onComplete: { _ in }), size: CGSize(width: 390, height: 1500)) { view in
            let fields = descendants(of: view).compactMap { $0 as? UITextField }
            XCTAssertGreaterThanOrEqual(fields.count, 3)
            XCTAssertTrue(fields.contains { $0.keyboardType == .numbersAndPunctuation })
            XCTAssertTrue(fields.contains { $0.keyboardType == .decimalPad })
            XCTAssertTrue(fields.allSatisfy { $0.inputView == nil }, "Onboarding must use system keyboards")
        }
    }

    func testReadingSameSavedStateInEveryLanguageDoesNotRewriteIt() throws {
        let model = try fixture()
        let before = try XCTUnwrap(model.state)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LocalizationReadOnly-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AppBudgetStateStore(directoryURL: folder)
        XCTAssertTrue(store.save(before))
        XCTAssertTrue(store.flushPendingSave())
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let originalBytes = try files.map { try Data(contentsOf: $0) }
        for language in AppLanguage.allCases {
            let loaded = try XCTUnwrap(AppBudgetStateStore(directoryURL: folder).load())
            XCTAssertEqual(loaded, before)
            let events = AppBudgetPresentationAdapter.historyEvents(from: loaded, language: language)
            XCTAssertEqual(events.count, before.history.count + (before.initialIncome == nil ? 0 : 1))
            XCTAssertEqual(loaded.currencyCode, "UAH")
            XCTAssertEqual(loaded.finance.accounts.first { $0.kind == .goal }?.name, "Family trip — Сімейна подорож — Семейное путешествие")
            XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, originalBytes)
        }
    }

    private func fixture() throws -> AppBudgetViewModel {
        let input = StartOnboardingInput(monthlyIncome: 120_000, capital: 600_000, housingType: .rented,
            housingCost: 35_000, hasCar: true, hasPartner: true, childrenCount: 1, petsCount: 1,
            strategy: .balance, selectedRecommendationKeys: SystemCardCatalog.standard.recommendedDefinitions(for: .wants).map(\.systemKey),
            goals: [StartGoalInput(name: "Family trip — Сімейна подорож — Семейное путешествие", targetAmount: 1_234_567.89)],
            foreignCurrency: .usd, foreignCurrencyAmount: 1_234.56, foreignExchangeRate: 42.5)
        let model = AppBudgetViewModel(store: BudgetTestStore(state: nil))
        let period = BudgetPeriod(date: Date())
        try model.completeOnboarding(StartOnboardingBuilder().buildPreview(input: input), for: period)
        let food = try XCTUnwrap(model.state?.essentials.cards.first { $0.kind == .food })
        try model.registerExpense(category: .essentials, cardID: food.id, amount: 98_765.43, for: period)
        let fund = try XCTUnwrap(model.state?.finance.accounts.first { $0.kind == .emergencyFund })
        try model.performFinanceOperation(.depositEmergencyFund(accountID: fund.id, amount: 1_234.56), for: period)
        return model
    }

    private func render<V: View>(_ root: V, name: String, size: CGSize, dynamicType: DynamicTypeSize = .large) throws {
        try inspect(root.environment(\.dynamicTypeSize, dynamicType), size: size) { view in
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
            }
            XCTAssertEqual(image.size, size)
            let attachment = XCTAttachment(image: image)
            attachment.name = AppLanguage.current.rawValue + "-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private func inspect<V: View>(_ root: V, size: CGSize, assertions: (UIView) throws -> Void) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKey = scene.windows.first { $0.isKeyWindow }
        let controller = UIHostingController(rootView: root
            .environment(\.locale, AppLocale.dates)
            .environment(\.colorScheme, .dark)
            .tint(AppTheme.accent)
            .background(AppTheme.appBackground))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousKey?.makeKey()
        }
        controller.view.frame = CGRect(origin: .zero, size: size)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        controller.view.layoutIfNeeded()
        try assertions(controller.view)
    }

    private func descendants(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}

private final class SummaryFrames {
    var values: [Int: CGRect] = [:]
}

private final class LabelControlValues {
    var amount = "12345"
    var month: Int? = 9
}

private struct QAInputForm: View {
    @State private var invalid = "12a345"
    @State private var negative = "-500"
    @State private var positive = CurrencyInputFormatter.string(1_234.56)
    var body: some View {
        VStack(spacing: 16) {
            CurrencyInput(text: $positive, placeholder: AppLocalization.text("Income amount"), currencyCode: "UAH")
            CurrencyInput(text: $negative, placeholder: AppLocalization.text("Current capital"), currencyCode: "UAH", allowsNegative: true)
            CurrencyInput(text: $invalid, placeholder: AppLocalization.text("Enter an amount"), currencyCode: "UAH")
            Spacer()
        }.padding(16)
    }
}
