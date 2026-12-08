import XCTest
@testable import BodyNoteCore

final class DraftAutosaveTests: XCTestCase {
    @MainActor
    func testOnlyLatestInputSavesAfterThreeIdleSeconds() async throws {
        let autosave = DraftAutosave()
        autosave.schedule { XCTFail("Replaced input must not be saved") }
        try await Task.sleep(for: .milliseconds(250))
        let start = ContinuousClock.now
        let saved = expectation(description: "Latest draft saved")
        autosave.schedule {
            XCTAssertGreaterThanOrEqual(start.duration(to: .now), .seconds(3))
            saved.fulfill()
        }
        await fulfillment(of: [saved], timeout: 10)
    }
}
