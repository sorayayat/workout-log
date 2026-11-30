import Foundation
import XCTest
@testable import BodyNoteCore

final class GoalReportTests: XCTestCase {
    func testPositiveAndNegativeJournalPhrases() throws {
        struct Examples: Decodable {
            let scored, other: [String]
        }
        let url = try XCTUnwrap(Bundle.module.url(forResource: "goal-reports", withExtension: "json"))
        let examples = try JSONDecoder().decode(Examples.self, from: Data(contentsOf: url))
        var entry = JournalEntry()
        for phrase in examples.scored {
            entry.note = phrase
            XCTAssertTrue(entry.reportsPersonalGoal, phrase)
        }
        for phrase in examples.other {
            entry.note = phrase
            XCTAssertFalse(entry.reportsPersonalGoal, phrase)
        }
    }

    func testOnlySessionTextCanTriggerTheCelebration() {
        var entry = JournalEntry(exercises: [Exercise(name: "골 넣었다")])
        entry.followUp = "골 넣었다"
        XCTAssertFalse(entry.reportsPersonalGoal)
        for field in [\JournalEntry.before, \.after, \.note] {
            entry[keyPath: field] = "득점했다!"
            XCTAssertTrue(entry.reportsPersonalGoal)
            entry[keyPath: field] = ""
        }
        entry.exercises[0].note = "골넣었다"
        XCTAssertTrue(entry.reportsPersonalGoal)
        XCTAssertFalse(entry.draftForToday().reportsPersonalGoal)
        entry.exercises[0].note = "골을"
        entry.after = "넣었다"
        XCTAssertFalse(entry.reportsPersonalGoal, "Separate fields do not form a sentence")
    }
}
