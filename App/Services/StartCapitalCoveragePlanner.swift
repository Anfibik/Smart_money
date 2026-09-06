import Foundation

struct StartCapitalCoveragePlan: Hashable {
    let availableFreeCapital: Double
    let emergencyFundDeficit: Double
    let projectedRemainingFreeCapital: Double

    var hasEmergencyFundDeficit: Bool { emergencyFundDeficit > 0.01 }
}

struct StartCapitalCoveragePlanner {
    func makePlan(
        uncoveredPreview: StartOnboardingPreview,
        projectedPreview: StartOnboardingPreview
    ) -> StartCapitalCoveragePlan {
        let deficit = uncoveredPreview.distribution.categoryAllocations
            .first(where: { $0.type == .savings })?
            .subcategoryAllocations
            .first(where: { $0.systemKey == .emergencyFund })?
            .deficitAmount ?? 0

        return StartCapitalCoveragePlan(
            availableFreeCapital: uncoveredPreview.configuration.remainingFreeCapital,
            emergencyFundDeficit: deficit,
            projectedRemainingFreeCapital: projectedPreview.configuration.remainingFreeCapital
        )
    }
}
