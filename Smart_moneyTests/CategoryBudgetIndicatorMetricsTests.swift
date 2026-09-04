import XCTest
@testable import Smart_money

final class CategoryBudgetIndicatorMetricsTests: XCTestCase {
    func testSegmentsUseAvailableReserveAndSpentAmounts() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: 30_000,
            reservedAmount: 20_000,
            spentAmount: 5_000
        )

        XCTAssertEqual(metrics.totalAmount, 55_000, accuracy: 0.0001)
        XCTAssertEqual(metrics.availableFraction, 30.0 / 55.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.reservedFraction, 20.0 / 55.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.remainingFraction, 50.0 / 55.0, accuracy: 0.0001)
    }

    func testSegmentsNormalizeNegativeAmounts() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: -10,
            reservedAmount: -20,
            spentAmount: -30
        )

        XCTAssertEqual(metrics.totalAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(metrics.availableFraction, 0, accuracy: 0.0001)
        XCTAssertEqual(metrics.reservedFraction, 0, accuracy: 0.0001)
        XCTAssertEqual(metrics.remainingFraction, 0, accuracy: 0.0001)
    }
}
