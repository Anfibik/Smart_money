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

    func testCleanInstallStartsEmptyAndReloadsSavedStateWithoutReset() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppBudgetStateStore(directoryURL: directory)
        let initial = store.loadWithRecovery()
        XCTAssertEqual(initial.status, .missing)
        XCTAssertNil(initial.state)

        let state = makeState(essentialsBalance: 42_000)
        XCTAssertTrue(store.save(state))
        let fileURL = directory.appendingPathComponent("app_budget_state.json")
        let savedData = try Data(contentsOf: fileURL)

        for _ in 0..<2 {
            let reloaded = AppBudgetStateStore(directoryURL: directory).loadWithRecovery()
            XCTAssertEqual(reloaded.status, .loaded)
            XCTAssertEqual(reloaded.state, state)
            XCTAssertEqual(try Data(contentsOf: fileURL), savedData)
        }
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

    func testResetDeletesBothFilesAndAllowsFreshBudget() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppBudgetStateStore(directoryURL: directory)
        let state = makeState(essentialsBalance: 1_000)
        XCTAssertTrue(store.save(state))
        XCTAssertTrue(store.save(state))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("app_budget_state.json.backup").path))
        XCTAssertTrue(store.clear())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        XCTAssertEqual(AppBudgetStateStore(directoryURL: directory).loadWithRecovery().status, .missing)
        XCTAssertTrue(store.clear(), "Reset is idempotent, including an empty directory")
        XCTAssertTrue(store.save(state))
        XCTAssertEqual(store.load(), state)
    }

    func testFailureAtEveryDeletionStepPersistsIntentAndCanRetry() async throws {
        for failedName in ["app_budget_state.json", "app_budget_state.json.backup", "app_budget_state.json.reset-pending"] {
            let directory = makeTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let manager = ResetFailureFileManager()
            let store = AppBudgetStateStore(fileManager: manager, directoryURL: directory)
            let state = makeState(essentialsBalance: 1_000)
            XCTAssertTrue(store.save(state))
            XCTAssertTrue(store.save(state))
            let primary = directory.appendingPathComponent("app_budget_state.json")
            let backup = directory.appendingPathComponent("app_budget_state.json.backup")
            let primaryData = try Data(contentsOf: primary)
            let backupData = try Data(contentsOf: backup)
            manager.failedRemovalName = failedName

            XCTAssertFalse(store.clear(), failedName)
            XCTAssertTrue(manager.fileExists(atPath: directory.appendingPathComponent("app_budget_state.json.reset-pending").path))
            if failedName == primary.lastPathComponent {
                XCTAssertEqual(try Data(contentsOf: primary), primaryData)
                XCTAssertEqual(try Data(contentsOf: backup), backupData)
            } else {
                XCTAssertFalse(manager.fileExists(atPath: primary.path))
                if failedName == backup.lastPathComponent {
                    XCTAssertEqual(try Data(contentsOf: backup), backupData)
                } else {
                    XCTAssertFalse(manager.fileExists(atPath: backup.path))
                }
            }
            XCTAssertFalse(store.save(state))
            XCTAssertFalse(store.scheduleSave(state))
            let asyncSaved = await store.saveAsync(state)
            XCTAssertFalse(asyncSaved)

            let restarted = AppBudgetStateStore(directoryURL: directory)
            XCTAssertEqual(restarted.loadWithRecovery().status, .resetIncomplete)
            XCTAssertNil(restarted.load())
            let directWriter = AppBudgetStateStore(directoryURL: directory)
            XCTAssertFalse(directWriter.save(state), "Saving without loading must respect reset intent")
            let directAsyncSaved = await directWriter.saveAsync(state)
            XCTAssertFalse(directAsyncSaved)
            _ = directWriter.scheduleSave(state)
            XCTAssertFalse(directWriter.flushPendingSave())

            // Retry in a new instance, as after terminating the app.
            XCTAssertTrue(restarted.clear())
            XCTAssertEqual(restarted.loadWithRecovery().status, .missing)
            XCTAssertEqual(try manager.contentsOfDirectory(atPath: directory.path), [])
            XCTAssertTrue(restarted.save(state))
        }
    }

    func testFailureToCreateResetMarkerDoesNotDeleteBudgetFiles() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = ResetFailureFileManager()
        let store = AppBudgetStateStore(fileManager: manager, directoryURL: directory)
        let state = makeState(essentialsBalance: 1_000)
        XCTAssertTrue(store.save(state))
        XCTAssertTrue(store.save(state))
        let primary = directory.appendingPathComponent("app_budget_state.json")
        let backup = directory.appendingPathComponent("app_budget_state.json.backup")
        let primaryData = try Data(contentsOf: primary)
        let backupData = try Data(contentsOf: backup)
        // A directory at the marker path cannot be replaced by an atomic file write.
        let marker = directory.appendingPathComponent("app_budget_state.json.reset-pending")
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: false)
        manager.hiddenMarker = true
        XCTAssertFalse(store.clear())
        XCTAssertEqual(try Data(contentsOf: primary), primaryData)
        XCTAssertEqual(try Data(contentsOf: backup), backupData)
        XCTAssertFalse(store.save(state))
        manager.hiddenMarker = false
        XCTAssertTrue(store.clear())
    }

    func testResetCancelsDelayedWriteWithoutResurrectingBudget() async throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let queue = DispatchQueue(label: "test.reset-delayed-save")
        let store = AppBudgetStateStore(directoryURL: directory, writeQueue: queue)
        XCTAssertTrue(store.scheduleSave(makeState(essentialsBalance: 1_000), delay: 0.05))
        XCTAssertTrue(store.clear())
        XCTAssertTrue(store.flushPendingSave())
        await withCheckedContinuation { continuation in
            queue.asyncAfter(deadline: .now() + 0.1) { continuation.resume() }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        XCTAssertEqual(store.loadWithRecovery().status, .missing)
    }

    func testFailedResetBlocksViewModelUntilSuccessfulRetry() async throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = ResetFailureFileManager()
        let store = AppBudgetStateStore(fileManager: manager, directoryURL: directory)
        let state = makeState(essentialsBalance: 1_000)
        XCTAssertTrue(store.save(state))
        let model = AppBudgetViewModel(store: store)
        manager.failedRemovalName = "app_budget_state.json.backup"
        XCTAssertFalse(model.resetToInitialSystemState())
        XCTAssertEqual(model.state, state)
        XCTAssertFalse(model.needsOnboarding)
        XCTAssertEqual(model.loadStatus, .resetIncomplete)
        XCTAssertNotNil(model.operationError)
        XCTAssertTrue(model.storageRecoveryReport.hasUnrecoverableData)
        XCTAssertThrowsError(try model.addIncome(100, for: state.period)) {
            XCTAssertEqual($0 as? AppBudgetViewModelError, .resetFailed)
        }
        do {
            try await model.performSavedAction { try model.addIncome(100, for: state.period) }
            XCTFail("Pending reset accepted a financial operation")
        } catch { XCTAssertEqual(error as? AppBudgetViewModelError, .resetFailed) }
        XCTAssertFalse(model.discardUnrecoverableStoredData())

        let restarted = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
        XCTAssertNil(restarted.state)
        XCTAssertFalse(restarted.needsOnboarding)
        XCTAssertEqual(restarted.loadStatus, .resetIncomplete)
        manager.failedRemovalName = nil
        XCTAssertTrue(model.discardUnrecoverableStoredData())
        XCTAssertNil(model.state)
        XCTAssertNil(model.operationError)
        XCTAssertTrue(model.needsOnboarding)
        XCTAssertFalse(model.storageRecoveryReport.hasUnrecoverableData)
    }

    func testDamagedOrUnsupportedDataRequiresSuccessfulResetBeforeOnboarding() throws {
        for payload in ["corrupted", "{\"schemaVersion\":99}"] {
            let directory = makeTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let primary = directory.appendingPathComponent("app_budget_state.json")
            try Data(payload.utf8).write(to: primary)
            let manager = ResetFailureFileManager()
            manager.failedRemovalName = primary.lastPathComponent
            let model = AppBudgetViewModel(store: AppBudgetStateStore(fileManager: manager, directoryURL: directory))
            XCTAssertFalse(model.discardUnrecoverableStoredData())
            XCTAssertFalse(model.needsOnboarding)
            XCTAssertEqual(try Data(contentsOf: primary), Data(payload.utf8))
            manager.failedRemovalName = nil
            XCTAssertTrue(model.discardUnrecoverableStoredData())
            XCTAssertTrue(model.needsOnboarding)
            XCTAssertEqual(try manager.contentsOfDirectory(atPath: directory.path), [])
        }
    }

    private final class ResetFailureFileManager: FileManager {
        var failedRemovalName: String?
        var hiddenMarker = false

        override func removeItem(at url: URL) throws {
            if url.lastPathComponent == failedRemovalName {
                throw CocoaError(.fileWriteNoPermission)
            }
            try super.removeItem(at: url)
        }

        override func fileExists(atPath path: String) -> Bool {
            if hiddenMarker && path.hasSuffix(".reset-pending") { return false }
            return super.fileExists(atPath: path)
        }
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
