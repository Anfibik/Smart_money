import SwiftUI

enum CategoryDisplayMode: String, CaseIterable, Identifiable {
    case standard
    case compact

    static let storageKey = "categoryDisplayMode"
    var id: String { rawValue }

    var title: String {
        AppLocalization.text(self == .standard ? "Standard" : "Compact")
    }
}

private struct CategoryDisplayModeKey: EnvironmentKey {
    static let defaultValue: CategoryDisplayMode = .standard
}

extension EnvironmentValues {
    var categoryDisplayMode: CategoryDisplayMode {
        get { self[CategoryDisplayModeKey.self] }
        set { self[CategoryDisplayModeKey.self] = newValue }
    }
}
