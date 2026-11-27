import XCTest

final class WorksheetTests: XCTestCase {
    @MainActor
    func testAnnotatingQuestionAndAnswer() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launch()
        let question = app.descendants(matching: .any).matching(identifier: "questionWorksheet").firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["退出全屏"].exists)

        // Touch strokes cross the question text, embedded diagram and blank paper.
        stroke(question, from: CGVector(dx: 0.15, dy: 0.07), to: CGVector(dx: 0.40, dy: 0.12))
        stroke(question, from: CGVector(dx: 0.81, dy: 0.05), to: CGVector(dx: 0.91, dy: 0.20))
        stroke(question, from: CGVector(dx: 0.20, dy: 0.45), to: CGVector(dx: 0.50, dy: 0.52))
        capture("question-landscape")

        app.buttons["toggleAnswer"].tap()
        let password = app.secureTextFields["answerPassword"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        password.tap()
        password.typeText("000000")
        app.buttons["unlockAnswer"].tap()
        XCTAssertTrue(app.staticTexts["密码不正确，请重新输入。"].waitForExistence(timeout: 10))
        password.tap()
        password.typeText("777777")
        app.buttons["unlockAnswer"].tap()

        let answer = app.descendants(matching: .any).matching(identifier: "answerWorksheet").firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(question.frame.maxX, answer.frame.minX + 2)
        stroke(answer, from: CGVector(dx: 0.12, dy: 0.07), to: CGVector(dx: 0.68, dy: 0.12))
        stroke(answer, from: CGVector(dx: 0.20, dy: 0.55), to: CGVector(dx: 0.70, dy: 0.58))
        capture("question-and-answer-landscape")

        // Hiding/reopening must lock the solution again, without losing its ink.
        app.buttons["toggleAnswer"].tap()
        app.buttons["toggleAnswer"].tap()
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        XCTAssertFalse(answer.exists)
        password.tap()
        password.typeText("777777")
        app.buttons["unlockAnswer"].tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 10))

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        let portraitLayout = NSPredicate { _, _ in app.frame.height > app.frame.width && question.frame.height > question.frame.width }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portraitLayout, object: nil)], timeout: 10), .completed)
        let questionInk = app.descendants(matching: .any).matching(identifier: "questionInk").firstMatch
        let answerInk = app.descendants(matching: .any).matching(identifier: "answerInk").firstMatch
        print("Portrait frames: question=\(question.frame), ink=\(questionInk.frame), answer=\(answer.frame), ink=\(answerInk.frame)")
        XCTAssertGreaterThanOrEqual(questionInk.frame.maxY, question.frame.maxY - 1)
        XCTAssertGreaterThanOrEqual(answerInk.frame.maxY, answer.frame.maxY - 1)
        stroke(question, from: CGVector(dx: 0.20, dy: 0.90), to: CGVector(dx: 0.60, dy: 0.93))
        stroke(answer, from: CGVector(dx: 0.20, dy: 0.90), to: CGVector(dx: 0.65, dy: 0.93))
        capture("question-and-answer-portrait")
        app.buttons["下一题"].tap()
        XCTAssertFalse(answer.exists)
        app.buttons["上一题"].tap()
        capture("saved-question-portrait")
        app.terminate() // Both controllers already flushed on page changes.
    }

    @MainActor
    private func stroke(_ sheet: XCUIElement, from: CGVector, to: CGVector) {
        let frame = sheet.frame
        let origin = XCUIApplication().coordinate(withNormalizedOffset: .zero)
        print("Drawing within \(sheet.identifier): \(frame)")
        origin.withOffset(CGVector(dx: frame.minX + frame.width * from.dx, dy: frame.minY + frame.height * from.dy))
            .press(forDuration: 0.05, thenDragTo:
                origin.withOffset(CGVector(dx: frame.minX + frame.width * to.dx, dy: frame.minY + frame.height * to.dy)))
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
