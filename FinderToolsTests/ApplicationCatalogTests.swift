import XCTest
@testable import FinderTools

final class ApplicationCatalogTests: XCTestCase {
    @MainActor
    func testActivationDuringRecentScanIgnoresMissingOrExpiredCache() async {
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        for lastRefresh in [nil, now.addingTimeInterval(-600)] {
            XCTAssertFalse(ApplicationCatalog.needsRefreshOnActivation(
                lastRefreshDate: lastRefresh, refreshStartedAt: now, now: now
            ))
        }
    }

    @MainActor
    func testActivationUsesFiveMinuteBoundaryForIdleAndInFlightScans() async {
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        XCTAssertTrue(ApplicationCatalog.needsRefreshOnActivation(
            lastRefreshDate: nil, refreshStartedAt: nil, now: now
        ))
        for (age, expected) in [(299.0, false), (300.0, true)] {
            let date = now.addingTimeInterval(-age)
            XCTAssertEqual(ApplicationCatalog.needsRefreshOnActivation(
                lastRefreshDate: date, refreshStartedAt: nil, now: now
            ), expected)
            XCTAssertEqual(ApplicationCatalog.needsRefreshOnActivation(
                lastRefreshDate: nil, refreshStartedAt: date, now: now
            ), expected)
        }
    }
}
