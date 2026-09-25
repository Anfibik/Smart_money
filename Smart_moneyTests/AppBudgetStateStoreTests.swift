import XCTest
@testable import Smart_money

@MainActor
final class AppBudgetStateStoreTests: XCTestCase {
    func testStateRoundTripsThroughDedicatedFileStore() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = Smart_money.AppBudgetStateStore(directoryURL: directory)
        var state = makeState(essentialsBalance: 15_000)
        state.monthlySnapshots = [
            BudgetMonthlySnapshot(
                period: BudgetPeriod(year: 2026, month: 8),
                openingAmount: 90_000,
                incomeAmount: 120_000,
                expenseAmount: 105_000,
                closingAmount: 105_000
            )
        ]

        XCTAssertTrue(store.save(state))

        let result = Smart_money.AppBudgetStateStore(directoryURL: directory)
            .loadWithRecovery()
        XCTAssertEqual(result.status, .loaded)
        XCTAssertEqual(result.state, state)
    }

    func testStoreRecoversValidBackupWithoutOverwritingIt() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("app_budget_state.json")
        let store = Smart_money.AppBudgetStateStore(directoryURL: directory)
        let first = makeState(essentialsBalance: 10_000)
        let second = makeState(essentialsBalance: 20_000)

        XCTAssertTrue(store.save(first))
        XCTAssertTrue(store.save(second))
        try Data("corrupted-primary".utf8).write(to: fileURL, options: .atomic)

        let recoveredStore = Smart_money.AppBudgetStateStore(directoryURL: directory)
        let result = recoveredStore.loadWithRecovery()
        XCTAssertEqual(result.status, .recoveredFromBackup)
        XCTAssertEqual(result.state, first)
        XCTAssertEqual(recoveredStore.loadWithRecovery().status, .loaded)
    }

    func testUnsupportedSchemaIsProtectedUntilExplicitClear() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = Smart_money.AppBudgetStateStore(directoryURL: directory)
        let futureState = makeState(schemaVersion: 99, essentialsBalance: 50_000)

        let encoder = JSONEncoder()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try encoder.encode(futureState).write(
            to: directory.appendingPathComponent("app_budget_state.json"),
            options: .atomic
        )

        XCTAssertEqual(
            store.loadWithRecovery().status,
            .unsupportedSchema(found: 99)
        )
        XCTAssertFalse(store.save(makeState(essentialsBalance: 1_000)))

        store.clear()
        XCTAssertTrue(store.save(makeState(essentialsBalance: 1_000)))
        XCTAssertEqual(store.load()?.essentials.availableAmount, 1_000)
    }

    func testUnsupportedPrimaryIsNotReplacedByCompatibleBackup() async throws {
        for version in [1, 99] {
            let directory = makeTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let primaryURL = directory.appendingPathComponent("app_budget_state.json")
            let backupURL = directory.appendingPathComponent("app_budget_state.json.backup")
            let primary = try JSONEncoder().encode(makeState(schemaVersion: version, essentialsBalance: 50_000))
            let backup = try JSONEncoder().encode(makeState(essentialsBalance: 10_000))
            try primary.write(to: primaryURL)
            try backup.write(to: backupURL)
            let store = AppBudgetStateStore(directoryURL: directory)

            for _ in 0..<2 {
                let result = store.loadWithRecovery()
                XCTAssertEqual(result.status, .unsupportedSchema(found: version))
                XCTAssertNil(result.state)
            }
            XCTAssertFalse(store.save(makeState(essentialsBalance: 1_000)))
            let saved = await store.saveAsync(makeState(essentialsBalance: 1_000))
            XCTAssertFalse(saved)
            XCTAssertFalse(store.scheduleSave(makeState(essentialsBalance: 1_000)))
            XCTAssertEqual(try Data(contentsOf: primaryURL), primary)
            XCTAssertEqual(try Data(contentsOf: backupURL), backup)
        }
    }

    func testDirectWritesCannotOverwriteUnsupportedFilesWithoutLoadingFirst() async throws {
        for unsupportedIsPrimary in [true, false] {
            let directory = makeTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let primaryURL = directory.appendingPathComponent("app_budget_state.json")
            let backupURL = directory.appendingPathComponent("app_budget_state.json.backup")
            let future = try JSONEncoder().encode(makeState(schemaVersion: 99, essentialsBalance: 50_000))
            let current = try JSONEncoder().encode(makeState(essentialsBalance: 10_000))
            let primary = unsupportedIsPrimary ? future : current
            let backup = unsupportedIsPrimary ? current : future
            try primary.write(to: primaryURL)
            try backup.write(to: backupURL)
            let store = AppBudgetStateStore(directoryURL: directory)
            XCTAssertFalse(store.save(makeState(essentialsBalance: 1_000)))
            let saved = await store.saveAsync(makeState(essentialsBalance: 1_000))
            XCTAssertFalse(saved)
            XCTAssertEqual(try Data(contentsOf: primaryURL), primary)
            XCTAssertEqual(try Data(contentsOf: backupURL), backup)
        }
    }

    func testUnsupportedBackupIsPreservedEvenWhenPrimaryIsCompatible() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let primaryURL = directory.appendingPathComponent("app_budget_state.json")
        let backupURL = directory.appendingPathComponent("app_budget_state.json.backup")
        let primary = try JSONEncoder().encode(makeState(essentialsBalance: 10_000))
        let backup = try JSONEncoder().encode(makeState(schemaVersion: 99, essentialsBalance: 50_000))
        try primary.write(to: primaryURL)
        try backup.write(to: backupURL)
        let store = AppBudgetStateStore(directoryURL: directory)
        XCTAssertEqual(store.loadWithRecovery().status, .unsupportedSchema(found: 99))
        XCTAssertFalse(store.save(makeState(essentialsBalance: 1_000)))
        XCTAssertEqual(try Data(contentsOf: primaryURL), primary)
        XCTAssertEqual(try Data(contentsOf: backupURL), backup)
    }

    func testPreviousExperimentalSchemaCannotLoseFinancialRulesSilently() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(makeState(schemaVersion: 1, essentialsBalance: 100)).write(
            to: directory.appendingPathComponent("app_budget_state.json"), options: .atomic
        )
        let store = Smart_money.AppBudgetStateStore(directoryURL: directory)
        XCTAssertEqual(store.loadWithRecovery().status, .unsupportedSchema(found: 1))
        XCTAssertFalse(store.save(makeState(essentialsBalance: 100)))
    }

    func testNegativeExpenseCategoryBalanceCanBePersisted() {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = Smart_money.AppBudgetStateStore(directoryURL: directory)
        var overdrawn = makeState(essentialsBalance: 1_000)
        overdrawn.essentials.availableAmount = -1

        XCTAssertTrue(store.save(overdrawn))
        XCTAssertEqual(store.loadWithRecovery().state?.essentials.availableAmount, -1)
    }

    func testInvalidStateCannotBePersisted() {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = Smart_money.AppBudgetStateStore(directoryURL: directory)
        var invalid = makeState(essentialsBalance: 1_000)
        invalid.essentials.availableAmount = .nan

        XCTAssertFalse(store.save(invalid))
        XCTAssertEqual(store.loadWithRecovery().status, .missing)

        var incompleteCatalog = makeState(essentialsBalance: 1_000)
        incompleteCatalog.essentials.cards.removeLast()
        XCTAssertFalse(store.save(incompleteCatalog))
        XCTAssertEqual(store.loadWithRecovery().status, .missing)
    }

    func testLegacyResetIsOneTimeAndDoesNotRemoveNewState() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let suiteName = "LegacyDataReset-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(Data("legacy".utf8), forKey: "budget_state_family_profile_v3")
        defaults.set(Data("legacy-backup".utf8), forKey: "budget_state_family_profile_v3_backup")
        defaults.set(true, forKey: "has_completed_start_onboarding_family_profile_v3")
        let legacyHistory = directory.appendingPathComponent(
            "budget_history_family_profile_v3.json"
        )
        let legacyHistoryBackup = directory.appendingPathComponent(
            "budget_history_family_profile_v3.json.backup"
        )
        try Data("history".utf8).write(to: legacyHistory)
        try Data("history-backup".utf8).write(to: legacyHistoryBackup)

        let newStore = Smart_money.AppBudgetStateStore(directoryURL: directory)
        XCTAssertTrue(newStore.save(makeState(essentialsBalance: 42_000)))
        let reset = Smart_money.LegacyDataResetService(
            defaults: defaults,
            directoryURL: directory
        )

        XCTAssertTrue(try reset.resetIfNeeded())
        XCTAssertFalse(try reset.resetIfNeeded())
        XCTAssertNil(defaults.object(forKey: "budget_state_family_profile_v3"))
        XCTAssertNil(defaults.object(forKey: "budget_state_family_profile_v3_backup"))
        XCTAssertFalse(defaults.bool(
            forKey: "has_completed_start_onboarding_family_profile_v3"
        ))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyHistory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyHistoryBackup.path))
        XCTAssertEqual(newStore.load()?.essentials.availableAmount, 42_000)
    }

    func testUnfinishedDistributionCannotBePersistedAndSchemaHasNoFreeBalance() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppBudgetStateStore(directoryURL: directory)
        var state = makeTestBudgetState()
        state.finance.unallocatedAmount = 100
        XCTAssertFalse(store.save(state))
        XCTAssertFalse(store.scheduleSave(state))
        try FinanceEngine().distributeRemainder(in: &state)
        XCTAssertTrue(store.save(state))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        XCTAssertNil(json["freeCapital"])
        XCTAssertEqual(store.load(), state)
    }

    private func makeTemporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
    }

    private func makeState(
        schemaVersion: Int? = nil,
        essentialsBalance: Double
    ) -> Smart_money.AppBudgetState {
        let housing = Smart_money.ExpenseCardState(
            kind: .housing,
            name: "Проживание",
            iconName: "house.fill"
        )
        let remainingEssentials = Smart_money.ExpenseCardKind.essentialsCatalog
            .dropFirst()
            .map {
                Smart_money.ExpenseCardState(
                    kind: $0,
                    name: $0.rawValue,
                    iconName: "circle.fill"
                )
            }
        return Smart_money.AppBudgetState(
            schemaVersion: schemaVersion ?? Smart_money.AppBudgetState.currentSchemaVersion,
            currencyCode: "UAH",
            period: Smart_money.BudgetPeriod(year: 2026, month: 9),
            periodIncomeAmount: 120_000,
            essentials: Smart_money.SharedCategoryBudgetState(
                kind: .essentials,
                allocationPercentage: 60,
                availableAmount: essentialsBalance,
                cards: [housing] + remainingEssentials,
                housingPlannedAmount: 35_000
            ),
            wants: Smart_money.SharedCategoryBudgetState(
                kind: .wants,
                allocationPercentage: 15,
                availableAmount: 18_000,
                cards: []
            ),
            finance: Smart_money.FinanceBudgetState(
                allocationPercentage: 25,
                accounts: [FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote", balanceAmount: 30_000)]
            )
        )
    }
}
