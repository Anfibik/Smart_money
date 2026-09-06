import Foundation

/// Свободный капитал в онбординге можно направить только в Подушку.
enum FreeCapitalCoveragePolicy: String, Codable, Hashable, CaseIterable {
    case none
    case emergencyFundOnly

    var coversEmergencyFund: Bool { self == .emergencyFundOnly }
    var isEnabled: Bool { coversEmergencyFund }
}
