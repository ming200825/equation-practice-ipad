import XCTest

final class WorksheetTests: XCTestCase {
    @MainActor
    func testAnnotatingQuestionAndAnswer() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.orientation = .landscapeLeft
        let sheet = app.descendants(matching: .any).matching(identifier: "questionWorksheet").firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        let landscapeLayout = NSPredicate { _, _ in app.frame.width > app.frame.height && sheet.frame.width > sheet.frame.height }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscapeLayout, object: nil)], timeout: 10), .completed)
        XCTAssertTrue(app.buttons["退出全屏"].exists)
        let originalFrame = sheet.frame
        expectValue(sheet, "答案已隐藏")

        // All regions share one native canvas; the right margin is reserved.
        stroke(sheet, from: CGVector(dx: 0.15, dy: 0.07), to: CGVector(dx: 0.40, dy: 0.12))
        stroke(sheet, from: CGVector(dx: 0.51, dy: 0.05), to: CGVector(dx: 0.61, dy: 0.20))
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.45), to: CGVector(dx: 0.50, dy: 0.52))
        expectValue(sheet, "笔迹 3 笔")
        capture("same-paper-hidden-landscape")

        app.buttons["toggleAnswer"].tap()
        let password = app.secureTextFields["answerPassword"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        password.tap()
        password.typeText("000000")
        app.buttons["unlockAnswer"].tap()
        XCTAssertTrue(app.staticTexts["密码不正确，请重新输入。"].waitForExistence(timeout: 10))
        unlock(app)
        expectValue(sheet, "答案已显示")
        XCTAssertEqual(sheet.frame, originalFrame, "Unlock must not resize the paper")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "answerWorksheet").firstMatch.exists)
        stroke(sheet, from: CGVector(dx: 0.70, dy: 0.07), to: CGVector(dx: 0.94, dy: 0.12))
        stroke(sheet, from: CGVector(dx: 0.72, dy: 0.55), to: CGVector(dx: 0.92, dy: 0.58))
        expectValue(sheet, "笔迹 5 笔")
        capture("same-paper-answer-landscape")

        // Locking hides the answer and its annotations, keeping all coordinates.
        app.buttons["toggleAnswer"].tap()
        expectValue(sheet, "答案已隐藏")
        XCTAssertEqual(sheet.frame, originalFrame)
        expectValue(sheet, "笔迹 5 笔")
        capture("same-paper-relocked")
        app.buttons["toggleAnswer"].tap()
        unlock(app)
        expectValue(sheet, "答案已显示")
        expectValue(sheet, "笔迹 5 笔")

        // A pinch moves and magnifies the viewport. New ink must still work.
        // A wider, slower spread clears the native recognizer's touch slop;
        // Xcode's 1.8x synthetic pinch moved each finger only about 10 points.
        sheet.pinch(withScale: 4, velocity: 0.5)
        let zoomed = NSPredicate { _, _ in
            !(sheet.value as? String ?? "").contains("缩放 100%")
        }
        let zoomResult = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: zoomed, object: nil)], timeout: 5)
        capture("pinch-result")
        XCTAssertEqual(zoomResult, .completed, "Pinch result: \(sheet.value ?? "nil")")
        stroke(sheet, from: CGVector(dx: 0.10, dy: 0.60), to: CGVector(dx: 0.26, dy: 0.66))
        expectValue(sheet, "笔迹 6 笔")
        capture("writing-after-pinch")
        app.buttons["resetView"].tap()
        expectValue(sheet, "缩放 100%")
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.65), to: CGVector(dx: 0.45, dy: 0.69))
        expectValue(sheet, "笔迹 7 笔")
        capture("reset-view")

        XCUIDevice.shared.orientation = .portrait
        let portraitLayout = NSPredicate { _, _ in app.frame.height > app.frame.width && sheet.frame.height > sheet.frame.width }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portraitLayout, object: nil)], timeout: 10), .completed)
        app.buttons["resetView"].tap()
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.90), to: CGVector(dx: 0.60, dy: 0.93))
        stroke(sheet, from: CGVector(dx: 0.72, dy: 0.90), to: CGVector(dx: 0.95, dy: 0.93))
        expectValue(sheet, "笔迹 9 笔")
        capture("same-paper-portrait-bottom-ink")
        app.buttons["下一题"].tap()
        expectValue(sheet, "答案已隐藏")
        app.buttons["上一题"].tap()
        expectValue(sheet, "笔迹 9 笔")
        app.terminate()
        app.launch()
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        expectValue(sheet, "答案已隐藏")
        expectValue(sheet, "笔迹 9 笔")
        capture("restored-paper")
        app.terminate()
    }

    @MainActor
    private func unlock(_ app: XCUIApplication) {
        let password = app.secureTextFields["answerPassword"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        password.tap()
        password.typeText("777777")
        app.buttons["unlockAnswer"].tap()
    }

    @MainActor
    private func expectValue(_ element: XCUIElement, _ text: String) {
        let predicate = NSPredicate { _, _ in (element.value as? String ?? "").contains(text) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 10), .completed, "Expected \(text); got \(element.value ?? "nil")")
    }

    @MainActor
    private func stroke(_ sheet: XCUIElement, from: CGVector, to: CGVector) {
        let frame = sheet.frame
        let origin = XCUIApplication().coordinate(withNormalizedOffset: .zero)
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
