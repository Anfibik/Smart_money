import Foundation

enum AppBudgetStateLoadStatus: Equatable {
    case missing
    case loaded
    case recoveredFromBackup
    case unsupportedSchema(found: Int)
    case unrecoverable
}

struct AppBudgetStateLoadResult {
    let state: AppBudgetState?
    let status: AppBudgetStateLoadStatus
}

/// Минимальный контракт для оркестрации нового ядра и проверки ошибок записи.
protocol AppBudgetStateStoring {
    @MainActor
    func loadWithRecovery() -> AppBudgetStateLoadResult
    @MainActor
    func save(_ state: AppBudgetState) -> Bool
    @MainActor
    func saveAsync(_ state: AppBudgetState) async -> Bool
}

extension AppBudgetStateStoring {
    @MainActor
    func saveAsync(_ state: AppBudgetState) async -> Bool { save(state) }
}

protocol AppBudgetStateClearing {
    func clear()
}

protocol AppBudgetStateFlushing {
    @discardableResult
    @MainActor
    func flushPendingSave() -> Bool
}

/// Файловое хранилище состояния нового ядра.
///
/// Оно намеренно не читает `BudgetPersistedState`: переход на новую модель
/// начинается с чистого состояния и повторного прохождения онбординга.
final class AppBudgetStateStore: AppBudgetStateStoring, AppBudgetStateClearing, AppBudgetStateFlushing {
    /// Immutable handles used only by the serial writer during an async save.
    private struct WriteDestination: @unchecked Sendable {
        let fileManager: FileManager
        let fileURL: URL
        let backupURL: URL
    }
    private enum DecodedFile {
        case current(AppBudgetState)
        case unsupportedSchema(Int)
        case invalid
    }

    private struct SchemaHeader: Decodable {
        let schemaVersion: Int
    }

    private let fileManager: FileManager
    private let fileURL: URL
    private let backupFileURL: URL
    private let writeQueue: DispatchQueue
    private var pendingSave: DispatchWorkItem?
    private var pendingState: AppBudgetState?
    private var isWriteProtected = false

    init(
        fileManager: FileManager = .default,
        directoryURL: URL? = nil,
        fileName: String = "app_budget_state.json",
        backupFileName: String? = nil,
        writeQueue: DispatchQueue = DispatchQueue(
            label: "smart-money.core-state-write",
            qos: .utility
        )
    ) {
        self.fileManager = fileManager
        self.writeQueue = writeQueue

        let directory = directoryURL ?? Self.defaultDirectory(
            fileManager: fileManager
        )
        self.fileURL = directory.appendingPathComponent(fileName)
        self.backupFileURL = directory.appendingPathComponent(
            backupFileName ?? "\(fileName).backup"
        )
    }

    @MainActor func load() -> AppBudgetState? {
        loadWithRecovery().state
    }

    func loadWithRecovery() -> AppBudgetStateLoadResult {
        let primaryData = try? Data(contentsOf: fileURL)
        let backupData = try? Data(contentsOf: backupFileURL)
        let primary: DecodedFile
        if let primaryData {
            primary = Self.decode(primaryData)
        } else {
            primary = .invalid
        }
        let backup: DecodedFile
        if let backupData {
            backup = Self.decode(backupData)
        } else {
            backup = .invalid
        }

        // An unknown schema is not corruption. Neither file may be repaired or
        // replaced until a compatible app (or an explicit reset) handles it.
        for file in [primary, backup] {
            if case let .unsupportedSchema(version) = file {
                isWriteProtected = true
                return AppBudgetStateLoadResult(state: nil, status: .unsupportedSchema(found: version))
            }
        }

        if case let .current(state) = primary, let primaryData {
            if case .current = backup {
                // Актуальная резервная копия уже существует.
            } else {
                try? ensureDirectoryExists()
                try? primaryData.write(to: backupFileURL, options: .atomic)
            }
            isWriteProtected = false
            return AppBudgetStateLoadResult(state: state, status: .loaded)
        }

        if case let .current(state) = backup, let backupData {
            do {
                try ensureDirectoryExists()
                try backupData.write(to: fileURL, options: .atomic)
                isWriteProtected = false
                return AppBudgetStateLoadResult(
                    state: state,
                    status: .recoveredFromBackup
                )
            } catch {
                isWriteProtected = true
                return AppBudgetStateLoadResult(state: nil, status: .unrecoverable)
            }
        }

        let primaryExists = fileManager.fileExists(atPath: fileURL.path)
        let backupExists = fileManager.fileExists(atPath: backupFileURL.path)
        guard primaryExists || backupExists else {
            isWriteProtected = false
            return AppBudgetStateLoadResult(state: nil, status: .missing)
        }

        isWriteProtected = true
        return AppBudgetStateLoadResult(state: nil, status: .unrecoverable)
    }

    @discardableResult
    func save(_ state: AppBudgetState) -> Bool {
        pendingSave?.cancel()
        pendingSave = nil
        pendingState = nil

        guard !isWriteProtected,
              state.hasValidInvariants,
              state.hasValidAllocationPlan,
              state.finance.unallocatedAmount == 0,
              let data = try? Self.makeEncoder().encode(state) else {
            return false
        }

        return writeQueue.sync {
            Self.write(
                data,
                fileManager: fileManager,
                fileURL: fileURL,
                backupFileURL: backupFileURL
            )
        }
    }

    /// Validation, encoding, backup and atomic write all run on the serial writer.
    /// The caller awaits completion without blocking the main actor.
    func saveAsync(_ state: AppBudgetState) async -> Bool {
        pendingSave?.cancel()
        pendingSave = nil
        pendingState = nil
        guard !isWriteProtected else { return false }
        let destination = WriteDestination(fileManager: fileManager, fileURL: fileURL, backupURL: backupFileURL)
        return await withCheckedContinuation { continuation in
            writeQueue.async {
                guard state.hasValidInvariants, state.hasValidAllocationPlan,
                      state.finance.unallocatedAmount == 0,
                      let data = try? Self.makeEncoder().encode(state) else {
                    continuation.resume(returning: false)
                    return
                }
                continuation.resume(returning: Self.write(data, fileManager: destination.fileManager,
                    fileURL: destination.fileURL, backupFileURL: destination.backupURL))
            }
        }
    }

    @discardableResult
    func scheduleSave(_ state: AppBudgetState, delay: TimeInterval = 0.35) -> Bool {
        pendingSave?.cancel()

        guard !isWriteProtected,
              state.hasValidInvariants,
              state.hasValidAllocationPlan,
              state.finance.unallocatedAmount == 0,
              let data = try? Self.makeEncoder().encode(state) else {
            pendingSave = nil
            pendingState = nil
            return false
        }

        pendingState = state
        let fileManager = fileManager
        let fileURL = fileURL
        let backupFileURL = backupFileURL
        let workItem = DispatchWorkItem {
            _ = Self.write(
                data,
                fileManager: fileManager,
                fileURL: fileURL,
                backupFileURL: backupFileURL
            )
        }
        pendingSave = workItem
        writeQueue.asyncAfter(deadline: .now() + delay, execute: workItem)
        return true
    }

    @discardableResult
    @MainActor func flushPendingSave() -> Bool {
        guard let pendingState else { return true }
        return save(pendingState)
    }

    func clear() {
        pendingSave?.cancel()
        pendingSave = nil
        pendingState = nil
        writeQueue.sync {
            try? fileManager.removeItem(at: fileURL)
            try? fileManager.removeItem(at: backupFileURL)
        }
        isWriteProtected = false
    }

    private func ensureDirectoryExists() throws {
        let directory = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
    }

    private static func defaultDirectory(fileManager: FileManager) -> URL {
        let baseDirectory = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.temporaryDirectory
        let folderName = Bundle.main.bundleIdentifier ?? "Smart_money"
        return baseDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static func decode(_ data: Data) -> DecodedFile {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(SchemaHeader.self, from: data) else {
            return .invalid
        }
        guard header.schemaVersion == AppBudgetState.currentSchemaVersion else {
            return .unsupportedSchema(header.schemaVersion)
        }
        guard let state = try? decoder.decode(AppBudgetState.self, from: data),
              state.hasValidInvariants,
              state.hasValidAllocationPlan,
              state.finance.unallocatedAmount == 0 else {
            return .invalid
        }
        return .current(state)
    }

    private static func write(
        _ newData: Data,
        fileManager: FileManager,
        fileURL: URL,
        backupFileURL: URL
    ) -> Bool {
        do {
            // Recheck on the serial writer too: callers may save before loading,
            // or a file may have changed since the last load.
            for url in [fileURL, backupFileURL] where fileManager.fileExists(atPath: url.path) {
                let existing = try Data(contentsOf: url)
                if case .unsupportedSchema = decode(existing) { return false }
            }
            let directory = fileURL.deletingLastPathComponent()
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true
                )
            }

            if fileManager.fileExists(atPath: fileURL.path) {
                let primaryData = try Data(contentsOf: fileURL)
                switch decode(primaryData) {
                case .current:
                    try primaryData.write(to: backupFileURL, options: .atomic)
                case .unsupportedSchema:
                    return false
                case .invalid:
                    guard let backupData = try? Data(contentsOf: backupFileURL),
                          case .current = decode(backupData) else {
                        return false
                    }
                }
            }

            try newData.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
