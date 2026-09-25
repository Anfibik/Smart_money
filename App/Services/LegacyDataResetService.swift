import Foundation

/// Удаляет только данные прежнего ядра перед первым запуском новой модели.
/// Новое состояние и метаданные установки приложение не затрагиваются.
final class LegacyDataResetService {
    private enum Keys {
        static let resetCompleted = "core_budget.legacy_reset_completed_v1"
        static let budgetState = "budget_state_family_profile_v3"
        static let budgetStateBackup = "budget_state_family_profile_v3_backup"
        static let onboardingCompleted = "has_completed_start_onboarding_family_profile_v3"
    }

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let historyFileURL: URL
    private let historyBackupFileURL: URL

    init(
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default,
        directoryURL: URL? = nil,
        historyFileName: String = "budget_history_family_profile_v3.json"
    ) {
        self.defaults = defaults
        self.fileManager = fileManager

        let directory: URL
        if let directoryURL {
            directory = directoryURL
        } else {
            let baseDirectory = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? fileManager.temporaryDirectory
            let folderName = Bundle.main.bundleIdentifier ?? "Smart_money"
            directory = baseDirectory.appendingPathComponent(
                folderName,
                isDirectory: true
            )
        }

        historyFileURL = directory.appendingPathComponent(historyFileName)
        historyBackupFileURL = directory.appendingPathComponent(
            "\(historyFileName).backup"
        )
    }

    /// Возвращает `true`, только если очистка была выполнена в этом вызове.
    @discardableResult
    func resetIfNeeded() throws -> Bool {
        guard !defaults.bool(forKey: Keys.resetCompleted) else { return false }

        try removeIfPresent(historyFileURL)
        try removeIfPresent(historyBackupFileURL)
        defaults.removeObject(forKey: Keys.budgetState)
        defaults.removeObject(forKey: Keys.budgetStateBackup)
        defaults.removeObject(forKey: Keys.onboardingCompleted)
        defaults.set(true, forKey: Keys.resetCompleted)
        return true
    }

    private func removeIfPresent(_ url: URL) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }
}
