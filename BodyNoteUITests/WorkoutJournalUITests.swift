import XCTest
import UIKit

final class WorkoutJournalUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchSession() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["WORKOUT_LOG_UI_TEST_SESSION"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()
        addTeardownBlock { [self] in
            await MainActor.run {
                guard let run = self.testRun, run.failureCount > 0 || run.unexpectedExceptionCount > 0 else { return }
                let hierarchy = app.debugDescription
                print("Workout Log accessibility hierarchy at failure:\n\(hierarchy)")
                let tree = XCTAttachment(string: hierarchy)
                tree.name = "Accessibility hierarchy and frames"
                tree.lifetime = .keepAlways
                self.add(tree)
                let screen = XCTAttachment(screenshot: app.screenshot())
                screen.name = "Screen at failure"
                screen.lifetime = .keepAlways
                self.add(screen)
            }
        }
        return app
    }

    @MainActor
    func testRankingIsAccessibleWithoutSigningInToTheJournal() {
        let app = launchSession()
        let ranking = app.buttons["랭킹"]
        XCTAssertTrue(ranking.waitForExistence(timeout: 10))
        ranking.tap()
        XCTAssertTrue(app.navigationBars["랭킹"].waitForExistence(timeout: 5))
        app.buttons["오늘"].tap()
        XCTAssertTrue(app.buttons["workout.record"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDraftSurvivesExerciseGuideAndRelaunchBeforeCountingAsOneWorkout() {
        let app = launchSession()
        let record = app.buttons["workout.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        assertAboveTabBar(record, in: app)
        record.tap()
        let editor = app.navigationBars["오늘의 기록"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "첫 기록 버튼이 편집 화면을 열어야 합니다.")

        let name = app.textFields["exercise.name"]
        reveal(name, in: app, swipingUp: true)
        name.tap()
        name.typeText("Beta Row")
        assertValue("Beta Row", in: name)
        let weight = app.textFields["1세트 무게 (kg)"]
        reveal(weight, in: app, swipingUp: true)
        weight.tap()
        weight.typeText("12.5")
        assertValue("12.5", in: weight)

        let library = app.buttons["exercise.library"]
        reveal(library, in: app, swipingUp: false)
        library.tap()
        let squat = app.buttons["exercise.item.bodyweight-squat"]
        reveal(squat, in: app, swipingUp: true)
        squat.tap()
        let detailBar = app.navigationBars["스쿼트"]
        XCTAssertTrue(detailBar.waitForExistence(timeout: 5))
        detailBar.buttons.element(boundBy: 0).tap()
        let closeLibrary = app.buttons["exercise.library.close"]
        XCTAssertTrue(closeLibrary.waitForExistence(timeout: 5))
        closeLibrary.tap()
        reveal(name, in: app, swipingUp: false)
        assertValue("Beta Row", in: name)
        reveal(weight, in: app, swipingUp: true)
        assertValue("12.5", in: weight)

        app.terminate()
        app.launch()
        XCTAssertTrue(weekSummary(days: 0, sets: 0, in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        reveal(name, in: app, swipingUp: true)
        assertValue("Beta Row", in: name)
        reveal(weight, in: app, swipingUp: true)
        assertValue("12.5", in: weight)
        let confirm = app.buttons["workout.confirm"]
        reveal(confirm, in: app, swipingUp: true)
        confirm.tap()
        XCTAssertTrue(weekSummary(days: 1, sets: 1, in: app).waitForExistence(timeout: 10))

        app.buttons["일지"].tap()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Beta Row")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertTrue(app.navigationBars["Beta Row"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testScoredGoalCelebratesOnceWithTheRecordedAthlete() {
        let app = launchSession()
        let goal = app.descendants(matching: .any)["journal.goalCelebration"].firstMatch
        let record = app.buttons["workout.record"]
        let activity = "Field hockey"
        let goalNote = "I scored a goal"
        selectLockerAnimal("토끼", in: app)
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        let editor = app.navigationBars["오늘의 기록"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))

        let skin = app.descendants(matching: .any)["journal.entry.skin"].firstMatch
        reveal(skin, in: app, swipingUp: true)
        skin.tap()
        let hockey = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "필드하키")).firstMatch
        XCTAssertTrue(hockey.waitForExistence(timeout: 5))
        hockey.tap()
        let name = app.textFields["exercise.name"]
        reveal(name, in: app, swipingUp: true)
        name.tap()
        let squat = "Squat"
        name.typeText(squat)
        assertValue(squat, in: name)
        let weight = app.textFields["1세트 무게 (kg)"]
        reveal(weight, in: app, swipingUp: true)
        reveal(name, in: app, swipingUp: false)
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: squat.count))
        name.typeText(activity)
        assertValue(activity, in: name)
        let reps = app.textFields["1세트 횟수 (회)"]
        reveal(reps, in: app, swipingUp: true)
        XCTAssertFalse(weight.exists, "필드하키 동작에는 세트 무게 입력란이 나타났습니다.")

        let note = app.descendants(matching: .any)["journal.entry.note"].firstMatch
        reveal(note, in: app, swipingUp: true)
        note.tap()
        note.typeText(goalNote)
        assertValue(goalNote, in: note)
        XCTAssertFalse(goal.exists)
        editor.buttons["닫기"].tap()
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertFalse(goal.exists, "초안을 닫으면 득점 세리머니가 나타나지 않아야 합니다.")

        // The locker now holds a different animal and skin from the journal being confirmed.
        selectLockerAnimal("강아지", in: app)
        record.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let confirm = app.buttons["workout.confirm"]
        reveal(confirm, in: app, swipingUp: true)
        confirm.tap()
        XCTAssertTrue(goal.waitForExistence(timeout: 8))
        XCTAssertEqual(goal.label, "골! 필드하키 스킨의 토끼")
        let celebration = XCTAttachment(screenshot: app.screenshot())
        celebration.name = "득점 기록 확정 직후"
        celebration.lifetime = .keepAlways
        add(celebration)

        app.terminate()
        app.launch()
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        XCTAssertFalse(goal.waitForExistence(timeout: 2), "지난 득점은 앱을 다시 열 때 재생되면 안 됩니다.")
        openJournalEntry(activity, in: app)
        app.navigationBars[activity].buttons["수정"].tap()
        XCTAssertTrue(app.navigationBars["기록 수정"].waitForExistence(timeout: 5))
        reveal(note, in: app, swipingUp: true)
        assertValue(goalNote, in: note)
        let location = " from the circle"
        let editedNote = goalNote + location
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        note.typeText(location)
        assertValue(editedNote, in: note)
        reveal(confirm, in: app, swipingUp: true)
        confirm.tap()
        XCTAssertFalse(goal.waitForExistence(timeout: 2), "기존 득점에 위치를 덧붙였을 때 세리머니가 반복됐습니다.")
        reveal(app.staticTexts[editedNote], in: app, swipingUp: true)
    }

    @MainActor
    func testFirstRoutinePrefillsTodayWithoutChangingTheTemplateOrCountingADraft() {
        let app = launchSession()
        let summary = weekSummary(days: 0, sets: 0, in: app)
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        let routines = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "내 루틴")).firstMatch
        reveal(routines, in: app, swipingUp: true)
        routines.tap()
        let create = app.buttons["루틴 만들기"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        let title = app.textFields["루틴 이름"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Morning Set")
        let name = app.textFields["exercise.name"]
        reveal(name, in: app, swipingUp: true)
        name.tap()
        name.typeText("Beta Row")
        assertValue("Beta Row", in: name)
        app.navigationBars["루틴 만들기"].buttons["저장"].tap()
        let list = app.navigationBars["내 루틴"]
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["기본 루틴 해제"].exists)
        list.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))

        let record = app.buttons["workout.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        let editor = app.navigationBars["오늘의 기록"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        reveal(name, in: app, swipingUp: true)
        assertValue("Beta Row", in: name)
        let addSet = app.buttons["세트 추가"]
        reveal(addSet, in: app, swipingUp: true)
        addSet.tap()
        let secondSet = app.textFields["2세트 횟수 (회)"]
        reveal(secondSet, in: app, swipingUp: true)
        assertValue("10", in: secondSet)
        editor.buttons["닫기"].tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))

        reveal(routines, in: app, swipingUp: true)
        routines.tap()
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Morning Set"].exists)
        XCTAssertTrue(app.staticTexts["Beta Row 1세트"].exists)
    }

    @MainActor
    func testCatalogFiltersBySelectedBodyAreaAndAliasAndAppliesTheExerciseUnit() {
        let app = launchSession()
        let record = app.buttons["workout.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        XCTAssertTrue(app.navigationBars["오늘의 기록"].waitForExistence(timeout: 5))
        let name = app.textFields["exercise.name"]
        reveal(name, in: app, swipingUp: true)
        name.tap()
        name.typeText("fore")
        assertValue("fore", in: name)
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        XCTAssertTrue(app.navigationBars["오늘의 기록"].waitForExistence(timeout: 5))
        reveal(name, in: app, swipingUp: true)
        assertValue("fore", in: name)
        let library = app.buttons["exercise.library"]
        reveal(library, in: app, swipingUp: true)
        library.tap()
        let knee = app.buttons["무릎"]
        XCTAssertTrue(knee.waitForExistence(timeout: 5))
        knee.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("forearm plank\n")
        XCTAssertTrue(app.staticTexts["찾은 동작이 없어요"].waitForExistence(timeout: 5))

        let core = app.buttons["코어"]
        reveal(core, in: app, swipingUp: false)
        core.tap()
        let plank = app.buttons["exercise.item.plank"]
        reveal(plank, in: app, swipingUp: true)
        plank.tap()
        XCTAssertTrue(app.navigationBars["플랭크"].waitForExistence(timeout: 5))
        let select = app.buttons["이 동작 선택"]
        reveal(select, in: app, swipingUp: true)
        select.tap()
        XCTAssertTrue(app.navigationBars["오늘의 기록"].waitForExistence(timeout: 5))
        reveal(name, in: app, swipingUp: false)
        assertValue("플랭크", in: name)
        let seconds = app.textFields["1세트 시간 (초)"]
        reveal(seconds, in: app, swipingUp: true)
        assertValue("10", in: seconds)
    }

    @MainActor
    func testUnsentCoachMessageSurvivesRelaunchAndEmptyHistoryHasNoInventedActivity() {
        let app = launchSession()
        let coach = app.buttons["코치"]
        XCTAssertTrue(coach.waitForExistence(timeout: 10))
        coach.tap()
        let input = app.descendants(matching: .any)["coach.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        assertAboveTabBar(input, in: app)
        input.tap()
        input.typeText("Game plan")
        assertValue("Game plan", in: input)
        app.terminate()
        app.launch()
        XCTAssertTrue(coach.waitForExistence(timeout: 10))
        coach.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        assertValue("Game plan", in: input)
        app.buttons["최근 운동을 돌아볼래"].tap()
        app.buttons["coach.send"].tap()
        let reply = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "확정한 운동이 아직 없어")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 10))
    }

    @MainActor
    func testGroundAndLockerReturnToAnUnconfirmedWorkoutDraft() {
        let app = launchSession()
        let record = app.buttons["workout.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        let editor = app.navigationBars["오늘의 기록"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let name = app.textFields["exercise.name"]
        reveal(name, in: app, swipingUp: true)
        name.tap()
        name.typeText("Locker Row")
        assertValue("Locker Row", in: name)
        let weight = app.textFields["1세트 무게 (kg)"]
        reveal(weight, in: app, swipingUp: true)
        weight.tap()
        weight.typeText("18.")
        assertValue("18.", in: weight)
        editor.buttons["닫기"].tap()

        let summary = weekSummary(days: 0, sets: 0, in: app)
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let ground = app.buttons["training.ground"]
        reveal(ground, in: app, swipingUp: true)
        XCTAssertEqual(ground.label, "훈련장 보기")
        ground.tap()
        let groundBar = app.navigationBars["기초 훈련장"]
        XCTAssertTrue(groundBar.waitForExistence(timeout: 5))
        let locker = app.buttons["athlete.locker"]
        reveal(locker, in: app, swipingUp: true)
        XCTAssertEqual(locker.label, "선수·스킨 변경")
        locker.tap()
        let lockerBar = app.navigationBars["선수 라커룸"]
        XCTAssertTrue(lockerBar.waitForExistence(timeout: 5))
        let rabbit = app.buttons["토끼"]
        reveal(rabbit, in: app, swipingUp: true)
        rabbit.tap()
        XCTAssertTrue(rabbit.isSelected)
        let hockey = app.buttons["필드하키"]
        reveal(hockey, in: app, swipingUp: true)
        hockey.tap()
        XCTAssertTrue(hockey.isSelected)
        XCTAssertTrue(lockerBar.exists)
        lockerBar.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(groundBar.waitForExistence(timeout: 5))
        groundBar.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        reveal(name, in: app, swipingUp: true)
        assertValue("Locker Row", in: name)
        reveal(weight, in: app, swipingUp: true)
        assertValue("18.", in: weight)
    }

    @MainActor
    func testIPadDrawingSurvivesRelaunchAndAttachesToJournal() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "그림 작성은 iPad에서 확인합니다.")
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = launchSession()
        openNewRestDrawing(in: app)
        let record = app.buttons["workout.record"]
        let draw = app.buttons["journal.attachment.draw"]
        let paper = app.descendants(matching: .any)["journal.drawing.canvas"].firstMatch
        let attach = app.buttons["journal.drawing.attach"]
        XCTAssertTrue(paper.waitForExistence(timeout: 8))
        XCTAssertFalse(attach.isEnabled)
        let start = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.35))
        let end = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.70, dy: 0.60))
        start.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        let ink = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: attach)
        XCTAssertEqual(XCTWaiter.wait(for: [ink], timeout: 8), .completed)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(paper.isHittable)
        XCTAssertTrue(attach.isEnabled)
        try await checkBackgroundRetention(of: app) { cold in
            if cold {
                XCTAssertTrue(record.waitForExistence(timeout: 10))
                record.tap()
                self.reveal(draw, in: app, swipingUp: true)
                draw.tap()
            }
            XCTAssertTrue(paper.waitForExistence(timeout: 8))
            XCTAssertTrue(attach.isEnabled)
        }
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()

        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        reveal(draw, in: app, swipingUp: true)
        draw.tap()
        XCTAssertTrue(paper.waitForExistence(timeout: 8))
        XCTAssertTrue(attach.isEnabled, "재실행 후 새 획을 그리지 않아도 이전 그림을 첨부할 수 있어야 합니다.")
        attach.tap()
        let thumbnail = app.buttons["journal.attachment.thumbnail.drawing"].firstMatch
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 8))
        let confirm = app.buttons["workout.confirm"]
        reveal(confirm, in: app, swipingUp: true)
        confirm.tap()
        openJournalEntry("휴식 기록", in: app)
        reveal(thumbnail, in: app, swipingUp: true)
        thumbnail.tap()
        XCTAssertTrue(app.navigationBars["그림 보기"].waitForExistence(timeout: 8))
        let image = app.images["journal.attachment.image"].firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 8))
        XCTAssertTrue(hasCentralInk(image.screenshot()), "저장한 이미지 중앙에 그린 펜 자국이 보여야 합니다.")
    }

    @MainActor
    func testIPadHockeyBoardsKeepInkInTheExportedQuarterCourt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "필드하키 보드는 iPad에서 확인합니다.")
        XCUIDevice.shared.orientation = .portrait
        let app = launchSession()
        openNewRestDrawing(in: app)
        let draw = app.buttons["journal.attachment.draw"]
        let template = app.buttons["journal.drawing.template"]
        let attach = app.buttons["journal.drawing.attach"]
        let drawings = app.buttons.matching(NSPredicate(format: "identifier == %@", "journal.attachment.thumbnail.drawing"))

        assertValue("백지", in: template)
        XCTAssertFalse(attach.isEnabled)
        selectDrawingTemplate("hockeyFull", title: "전체 코트", in: app)
        app.buttons["journal.drawing.close"].tap()
        reveal(draw, in: app, swipingUp: true)
        XCTAssertEqual(draw.label, "그림 이어 그리기")
        draw.tap()
        assertValue("전체 코트", in: template)
        XCTAssertTrue(attach.isEnabled, "선택한 코트는 펜 자국이 없어도 일지에 남길 수 있어야 합니다.")
        attach.tap()
        XCTAssertTrue(drawings.firstMatch.waitForExistence(timeout: 8))
        reveal(draw, in: app, swipingUp: true)
        draw.tap()
        assertValue("백지", in: template)
        XCTAssertFalse(attach.isEnabled, "새 그림은 이전 그림이나 코트를 상속하지 않아야 합니다.")

        selectDrawingTemplate("hockeyHalf", title: "하프 코트", in: app)
        let paper = app.descendants(matching: .any)["journal.drawing.canvas"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 8))
        let start = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.50))
        let end = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.43, dy: 0.50))
        start.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        selectDrawingTemplate("hockeyQuarter", title: "25yd 쿼터 코트", in: app)
        app.terminate()
        app.launch()

        let record = app.buttons["workout.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        reveal(draw, in: app, swipingUp: true)
        draw.tap()
        assertValue("25yd 쿼터 코트", in: template)
        attach.tap()
        let quarter = drawings.element(boundBy: 1)
        XCTAssertTrue(quarter.waitForExistence(timeout: 8))
        let confirm = app.buttons["workout.confirm"]
        reveal(confirm, in: app, swipingUp: true)
        confirm.tap()
        openJournalEntry("휴식 기록", in: app)
        reveal(quarter, in: app, swipingUp: true)
        XCTAssertEqual(drawings.count, 2)
        quarter.tap()
        let image = app.images["journal.attachment.image"].firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 8))
        let screenshot = image.screenshot()
        let result = XCTAttachment(screenshot: screenshot)
        result.name = "25yd quarter court saved with a pen stroke"
        result.lifetime = .keepAlways
        add(result)
        try assertQuarterCourtAndPen(in: screenshot)
    }

    @MainActor
    private func openNewRestDrawing(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let record = app.buttons["workout.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10), file: file, line: line)
        record.tap()
        let rest = app.segmentedControls.buttons["휴식"]
        XCTAssertTrue(rest.waitForExistence(timeout: 8), file: file, line: line)
        rest.tap()
        let draw = app.buttons["journal.attachment.draw"]
        reveal(draw, in: app, swipingUp: true, file: file, line: line)
        draw.tap()
    }

    @MainActor
    private func selectDrawingTemplate(_ id: String, title: String, in app: XCUIApplication,
                                       file: StaticString = #filePath, line: UInt = #line) {
        let menu = app.buttons["journal.drawing.template"]
        menu.tap()
        let option = app.descendants(matching: .any)["journal.drawing.template.\(id)"].firstMatch
        if option.waitForExistence(timeout: 2) {
            option.tap()
        } else {
            // Some system menu presentations retain the title and drop the SwiftUI item identifier.
            let titledOption = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
            XCTAssertTrue(titledOption.waitForExistence(timeout: 5), file: file, line: line)
            titledOption.tap()
        }
        assertValue(title, in: menu, file: file, line: line)
    }

    @MainActor
    func testPhotoPickerAttachesAnImageToJournal() async throws {
        let app = launchSession()
        let record = app.buttons["workout.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        let name = app.textFields["exercise.name"]
        reveal(name, in: app, swipingUp: true)
        name.tap()
        name.typeText("Photo Row")
        assertValue("Photo Row", in: name)
        let choose = app.buttons["journal.attachment.photo"]
        reveal(choose, in: app, swipingUp: true)
        choose.tap()

        // The picker repeats the thumbnails' labels on their non-interactive group.
        // The seeded image is the most recent asset, in either system language.
        let assetLabel = NSPredicate(format:
            "identifier == %@ OR label CONTAINS[c] %@ OR label BEGINSWITH[c] %@ OR label BEGINSWITH %@",
            "PXGGridLayout-Info", "WorkoutLogAttachmentFixture", "Photo,", "사진,")
        let asset = app.images.matching(assetLabel).firstMatch
        if asset.waitForExistence(timeout: 35) {
            tapPhotoPickerItem(asset, in: app)
        } else {
            let gridAsset = app.collectionViews["PhotosGridView"].cells.firstMatch
            XCTAssertTrue(gridAsset.waitForExistence(timeout: 5), "시스템 사진 선택기에 테스트 사진이 있어야 합니다.")
            tapPhotoPickerItem(gridAsset, in: app)
        }
        let add = app.buttons.matching(NSPredicate(format:
            "label BEGINSWITH[c] %@ OR label BEGINSWITH %@ OR label IN %@",
            "Add", "추가", ["Done", "완료"])).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        let selectionReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: add)
        XCTAssertEqual(XCTWaiter.wait(for: [selectionReady], timeout: 8), .completed)
        tapPhotoPickerItem(add, in: app)
        let thumbnail = app.buttons["journal.attachment.thumbnail.photo"].firstMatch
        reveal(thumbnail, in: app, swipingUp: true)
        if UIDevice.current.userInterfaceIdiom == .phone {
            try await checkBackgroundRetention(of: app) { cold in
                if cold {
                    XCTAssertTrue(record.waitForExistence(timeout: 10))
                    record.tap()
                }
                self.reveal(thumbnail, in: app, swipingUp: true)
                self.reveal(name, in: app, swipingUp: false)
                self.assertValue("Photo Row", in: name)
            }
        }
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        reveal(thumbnail, in: app, swipingUp: true)
        let confirm = app.buttons["workout.confirm"]
        reveal(confirm, in: app, swipingUp: true)
        confirm.tap()
        openJournalEntry("Photo Row", in: app)
        reveal(thumbnail, in: app, swipingUp: true)
        thumbnail.tap()
        XCTAssertTrue(app.navigationBars["사진 보기"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.images["journal.attachment.image"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor
    private func checkBackgroundRetention(of app: XCUIApplication,
                                          verify: (Bool) -> Void) async throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        #if EXTENDED_DRAFT_IDLE
        let intervals = [("settings", 30), ("home", 300)]
        #else
        let intervals = [("settings", 2), ("home", 3)]
        #endif
        for (context, seconds) in intervals {
            XCUIDevice.shared.press(.home)
            if context == "settings" {
                settings.activate()
                XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10))
            }
            // SpringBoard may still be animating when the Home button event returns.
            for attempt in 0..<2 {
                if app.wait(for: .runningBackground, timeout: 4) ||
                    app.state == .runningBackgroundSuspended || app.state == .notRunning { break }
                if attempt == 0 && context == "home" { XCUIDevice.shared.press(.home) }
            }
            XCTAssertNotEqual(app.state, .runningForeground)
            let start = ProcessInfo.processInfo.systemUptime
            try await Task.sleep(for: .seconds(seconds))
            let state = app.state
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            XCTAssertGreaterThanOrEqual(elapsed, Double(seconds))
            XCTAssertTrue([XCUIApplication.State.notRunning, .runningBackground,
                           .runningBackgroundSuspended].contains(state))
            print("DRAFT_RETENTION context=\(context) elapsed=\(elapsed) state=\(state.rawValue)")
            if state == .notRunning { app.launch() } else { app.activate() }
            verify(state == .notRunning)
        }
    }

    @MainActor
    private func tapPhotoPickerItem(_ item: XCUIElement, in app: XCUIApplication,
                                    file: StaticString = #filePath, line: UInt = #line) {
        // The compact system picker can expose a visible thumbnail with no AX hit point.
        // Tap the center of its displayed frame using the app window's screen coordinates.
        let window = app.frame
        let visible = item.frame.intersection(window)
        guard !visible.isEmpty else {
            XCTFail("사진 선택기 항목이 화면에 보여야 합니다.", file: file, line: line)
            return
        }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: visible.midX - window.minX, dy: visible.midY - window.minY)).tap()
    }

    /// The black test stroke crosses the center of an otherwise white page.
    @MainActor
    private func hasCentralInk(_ screenshot: XCUIScreenshot) -> Bool {
        guard let image = screenshot.image.cgImage else { return false }
        let size = 384
        var pixels = [UInt8](repeating: 255, count: size * size)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size,
                bitsPerComponent: 8, bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size)))
            return true
        }
        guard rendered else { return false }
        let center = (size / 4)..<(3 * size / 4)
        return center.contains { y in center.contains { x in pixels[y * size + x] < 180 } }
    }

    @MainActor
    private func assertQuarterCourtAndPen(in screenshot: XCUIScreenshot,
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        let image = try XCTUnwrap(screenshot.image.cgImage, file: file, line: line)
        let width = CGFloat(image.width), height = CGFloat(image.height)
        // The gallery fits the exported 1024 × 768 page into an arbitrarily sized sheet.
        let scale = min(width / 1024, height / 768)
        let pageX = (width - 1024 * scale) / 2, pageY = (height - 768 * scale) / 2
        let rgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB), file: file, line: line)
        func count(in region: CGRect, matching color: (Int, Int, Int) -> Bool) throws -> Int {
            let sample = CGRect(x: pageX + region.minX * scale, y: pageY + region.minY * scale,
                                width: region.width * scale, height: region.height * scale).integral
            let crop = try XCTUnwrap(image.cropping(to: sample), file: file, line: line)
            var rgba = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
            let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
            try rgba.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: crop.width, height: crop.height,
                    bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: rgb, bitmapInfo: format), file: file, line: line)
                context.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(crop.width), height: CGFloat(crop.height)))
            }
            var matches = 0
            for offset in stride(from: 0, to: rgba.count, by: 4) {
                let red = Int(rgba[offset])
                let green = Int(rgba[offset + 1])
                let blue = Int(rgba[offset + 2])
                if color(red, green, blue) { matches += 1 }
            }
            return matches
        }
        // Sample the rear goal bar (above the baseline) and the center of the shooting circle.
        let goal = try count(in: CGRect(x: 488, y: 157, width: 48, height: 22)) { r, g, b in
            r < 52 && g < 100 && g - r > 30 && g - b > 10
        }
        let circle = try count(in: CGRect(x: 488, y: 428, width: 19, height: 22)) { r, g, b in
            r < 125 && g < 163 && g - r > 28 && g - b > 12
        }
        let turf = try count(in: CGRect(x: 220, y: 298, width: 30, height: 24)) { r, g, b in
            r > 175 && g > 200 && g - r > 7 && g - b > 9
        }
        // The black stroke was drawn on the half court, before switching and relaunching.
        let ink = try count(in: CGRect(x: 251, y: 373, width: 177, height: 22)) { r, g, b in
            max(r, g, b) < 120 && max(r, g, b) - min(r, g, b) < 14
        }
        XCTAssertGreaterThan(goal, 3, "쿼터 코트 상단 중앙 골대가 첨부 이미지에 보여야 합니다.", file: file, line: line)
        XCTAssertGreaterThan(circle, 3, "골대 앞 슈팅 서클 선이 남아야 합니다.", file: file, line: line)
        XCTAssertGreaterThan(turf, 10, "저장한 도판에 잔디 바탕이 보여야 합니다.", file: file, line: line)
        XCTAssertGreaterThan(ink, 5, "하프 코트에서 그린 검은 선이 쿼터 코트의 같은 위치에 남아야 합니다.", file: file, line: line)
    }

    @MainActor
    private func selectLockerAnimal(_ animal: String, in app: XCUIApplication,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let locker = app.buttons["athlete.locker"]
        reveal(locker, in: app, swipingUp: false, file: file, line: line)
        locker.tap()
        let bar = app.navigationBars["선수 라커룸"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), file: file, line: line)
        let choice = app.buttons[animal]
        reveal(choice, in: app, swipingUp: true, file: file, line: line)
        choice.tap()
        XCTAssertTrue(choice.isSelected, file: file, line: line)
        bar.buttons.element(boundBy: 0).tap()
    }

    @MainActor
    private func openJournalEntry(_ title: String, in app: XCUIApplication,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let journal = app.buttons["일지"]
        let canOpen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: journal)
        XCTAssertEqual(XCTWaiter.wait(for: [canOpen], timeout: 10), .completed, file: file, line: line)
        journal.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), file: file, line: line)
        row.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8), file: file, line: line)
    }

    @MainActor
    private func assertValue(_ expected: String, in field: XCUIElement,
                             file: StaticString = #filePath, line: UInt = #line) {
        let completeValue = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected),
                                                      object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [completeValue], timeout: 10), .completed,
            "입력란에 전체 값 '\(expected)'이 표시되어야 합니다. 현재 값: \(String(describing: field.value))",
            file: file, line: line)
    }

    @MainActor
    private func weekSummary(days: Int, sets: Int, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
            "운동 \(days)일", "\(sets)세트")).firstMatch
    }

    @MainActor
    private func assertAboveTabBar(_ control: XCUIElement, in app: XCUIApplication,
                                   file: StaticString = #filePath, line: UInt = #line) {
        let tabs = app.buttons["코치"]
        XCTAssertTrue(tabs.exists, file: file, line: line)
        XCTAssertLessThanOrEqual(control.frame.maxY, tabs.frame.minY + 1,
            "아래쪽 컨트롤 \(control.frame)이 탭 \(tabs.frame) 위에 있어야 합니다.", file: file, line: line)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipingUp: Bool,
                        file: StaticString = #filePath, line: UInt = #line) {
        let screen = app.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let keyboard = app.keyboards.firstMatch
        for _ in 0..<14 {
            let bars = app.navigationBars.allElementsBoundByIndex
            let navBottom = bars.map { $0.frame.maxY }.max() ?? screen.minY
            let top = max(screen.minY + 48, navBottom) + 10
            let keyboardFrame = keyboard.exists ? keyboard.frame : .zero
            let keyboardTop = keyboardFrame.isEmpty ? screen.maxY : keyboardFrame.minY
            let bottom = min(screen.maxY - 42, keyboardTop) - 10
            guard bottom - top > 60 else {
                XCTFail("스크롤할 화면이 가려져 있어요.", file: file, line: line)
                return
            }
            let center = (top + bottom) / 2
            let maximumDrag = min((bottom - top) * 0.45, 230)
            var distance = swipingUp ? maximumDrag : -maximumDrag
            if element.exists, !element.frame.isEmpty {
                let target = element.frame.midY
                if (top...bottom).contains(target) && element.isHittable { return }
                let displacement = target - center
                distance = (displacement >= 0 ? 1 : -1) * min(max(abs(displacement), 75), maximumDrag)
            }
            let x: CGFloat
            if UIDevice.current.userInterfaceIdiom == .pad {
                // A centered iPad sheet can leave the left side of the window outside the form.
                let bar = bars.last { !$0.frame.isEmpty && $0.isHittable }
                x = bar.map { $0.frame.minX - screen.minX + $0.frame.width * 0.14 } ?? screen.width * 0.55
            } else {
                x = screen.width * 0.14
            }
            let start = origin.withOffset(CGVector(dx: x, dy: center + distance / 2 - screen.minY))
            let end = origin.withOffset(CGVector(dx: x, dy: center - distance / 2 - screen.minY))
            start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTFail("스크롤한 뒤에도 \(element) 컨트롤을 누를 수 없어요.", file: file, line: line)
    }
}
