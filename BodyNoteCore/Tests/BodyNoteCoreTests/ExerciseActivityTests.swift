import Foundation
import XCTest
@testable import BodyNoteCore

final class ExerciseActivityTests: XCTestCase {
    func testHockeyUsesTheMovementNameOrItsExplicitType() throws {
        for name in ["필드 하키 경기", "슈팅", "패스 연습", "드리블 훈련", "Field hockey", "PUSH-PASS DRILLS"] {
            XCTAssertTrue(Exercise(name: name).isFieldHockeyActivity, name)
        }
        for name in ["스쿼트", "Squat", "메디신볼 패스", "경기", ""] {
            XCTAssertFalse(Exercise(name: name).isFieldHockeyActivity, name)
        }
        var custom = Exercise(name: "2대1 탈압박")
        custom.activityOverride = .fieldHockey
        var shot = Exercise(name: "슈팅")
        shot.activityOverride = .general
        let decoded = try JSONDecoder().decode([Exercise].self, from: JSONEncoder().encode([custom, shot]))
        XCTAssertEqual(decoded.map(\.activity), [.fieldHockey, .general])
    }

    func testMixedSessionAndRoutineKeepOnlyTheGeneralMovementsLoad() throws {
        var athlete = Athlete()
        athlete.sport = .running
        var entry = athlete.newEntry()
        let shot = Exercise(name: "슈팅", sets: [TrainingSet(amount: 5, weightKg: 8, side: .left)])
        let squat = Exercise(name: "스쿼트", sets: [TrainingSet(amount: 6, side: .left)])
        entry.exercises = [shot, squat]
        var draft = WorkoutDraft(entry)
        draft.numbers["weight-\(shot.sets[0].id)"] = "미완성"
        draft.numbers["weight-\(squat.sets[0].id)"] = "22.5"
        XCTAssertFalse(draft.preview?.contains("kg") ?? true)
        let resolved = try draft.resolvedEntry()
        XCTAssertNil(resolved.exercises[0].sets[0].weightKg)
        XCTAssertEqual(resolved.exercises[1].sets[0].weightKg, 22.5)

        var book = Notebook()
        try book.confirm(resolved)
        XCTAssertEqual(book.sideProgress(for: shot.name).first?.id.activity, .fieldHockey)
        XCTAssertNil(book.sideProgress(for: shot.name).first?.id.weightKg)
        XCTAssertEqual(book.sideProgress(for: squat.name).first?.id.weightKg, 22.5)
        try book.saveRoutine(name: "경기 준비", kind: .training, exercises: resolved.exercises)
        book.athlete.sport = .fieldHockey
        let next = book.newTrainingDraft()
        XCTAssertEqual(next.recordedAthlete?.sport, .fieldHockey)
        XCTAssertEqual(next.exercises.map(\.activity), [.fieldHockey, .general])
        XCTAssertEqual(next.exercises.map { $0.sets[0].weightKg }, [nil, 22.5])

        draft.entry.exercises[0].activityOverride = .general
        XCTAssertThrowsError(try draft.resolvedEntry(), "An unfinished weight is restored when the user returns to general exercise.")
        draft.entry.exercises[0].activityOverride = .fieldHockey
        draft.numbers["amount-\(shot.sets[0].id)"] = "0"
        XCTAssertThrowsError(try draft.resolvedEntry()) { error in
            XCTAssertFalse(error.localizedDescription.contains("중량"))
        }
    }

    func testCustomActivitiesWithTheSameNameKeepIndependentProgressAndRoutineTypes() throws {
        var custom = Exercise(name: "A 코스", sets: [TrainingSet(amount: 6, side: .right)])
        var hockey = custom.copied()
        hockey.activityOverride = .fieldHockey
        custom.activityOverride = .general
        var book = Notebook()
        try book.confirm(JournalEntry(exercises: [hockey, custom]))
        XCTAssertEqual(book.growthBoard.count, 2)
        XCTAssertEqual(Set(book.sideProgress().map(\.id.activity)), [.general, .fieldHockey])
        try book.saveRoutine(name: "혼합", kind: .training, exercises: [hockey, custom])
        let reloaded = try JSONDecoder().decode(Notebook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(reloaded.newTrainingDraft().exercises.map(\.activityOverride), [.fieldHockey, .general])
    }

    func testPreviousHockeyLoadsStayOnTheirOriginalSetsAndOldBadgeStillMatches() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = NotebookFile(url: url)
        var old = Notebook()
        var shot = Exercise(name: "슈팅", sets: [TrainingSet(amount: 7, weightKg: 4, side: .left)])
        shot.activityOverride = .general
        try old.confirm(JournalEntry(exercises: [shot]))
        let reading = try XCTUnwrap(old.growthBoard.first?.current)
        try old.addSkillGoal(from: reading, target: 7, start: reading.day)
        // v5 has neither per-exercise overrides nor activity metadata on saved badge conditions.
        func withoutActivity(_ value: Any) -> Any {
            if let object = value as? [String: Any] {
                return object.filter { $0.key != "activityOverride" }.mapValues(withoutActivity)
            }
            if let list = value as? [Any] { return list.map(withoutActivity) }
            return value
        }
        let payload = withoutActivity(try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)))
        let bytes = try JSONSerialization.data(withJSONObject: ["version": 5, "notebook": payload])
        try bytes.write(to: url)
        var book = try file.load()
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        var entry = try XCTUnwrap(book.entries.first)
        XCTAssertTrue(entry.exercises[0].isFieldHockeyActivity)
        XCTAssertEqual(entry.exercises[0].sets[0].weightKg, 4)
        XCTAssertNil(book.sideProgress().first?.id.weightKg)
        let goal = try XCTUnwrap(book.skillGoals.first)
        XCTAssertFalse(goal.condition.label.contains("kg"))
        XCTAssertFalse(goal.condition.label.contains("맨몸"))
        XCTAssertEqual(book.entriesContributing(to: goal).map(\.id), [entry.id])
        XCTAssertNil(entry.draftForToday().exercises[0].sets[0].weightKg)
        entry.note = "오늘 한 골 넣었다."
        try book.confirm(WorkoutDraft(entry).resolvedEntry())
        try file.save(book)
        book = try file.load()
        XCTAssertEqual(book.entries.first?.exercises[0].sets[0].weightKg, 4)
        XCTAssertEqual(book.entriesContributing(to: goal).count, 1)
        entry.exercises[0].sets.append(TrainingSet(amount: 5, weightKg: 20))
        try book.confirm(entry)
        XCTAssertEqual(book.entries.first?.exercises[0].sets.map(\.weightKg), [4, nil])
        entry.exercises[0].sets.removeFirst()
        try book.confirm(entry)
        XCTAssertNil(book.entries.first?.exercises[0].sets.first?.weightKg)
    }
}
