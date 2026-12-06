import XCTest
import UIKit

final class WorksheetTests: XCTestCase {
    @MainActor
    func testMathematicsBatchAndPerCardCache() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-questionIndex", "0"]
        app.launch()
        expectValue(app.buttons["questionSync"], "已更新", timeout: 90)
        app.buttons["openLibrary"].tap()
        XCTAssertTrue(app.buttons["startLibraryPractice"].waitForExistence(timeout: 10))
        let search = app.textFields["librarySearch"]
        search.tap(); search.typeText("有理数加减运算")
        app.buttons["libraryGroup-有理数加减运算"].tap()
        app.buttons["startLibraryPractice"].tap()
        expectValue(app.buttons["questionPicker"], "第 182 题")
        let sheet = app.descendants(matching: .any).matching(identifier: "questionWorksheet").firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        if app.buttons["隐藏方格"].exists { app.buttons["隐藏方格"].tap() }
        let ready = NSPredicate { _, _ in self.visibleQuestionPixels(sheet) > 100 && app.buttons["toggleAnswer"].isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 60), .completed)
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.65), to: CGVector(dx: 0.42, dy: 0.69))
        expectValue(sheet, "笔迹 1 笔")
        let hidden = visibleInk(sheet, y: 0.04)
        app.buttons["toggleAnswer"].tap(); unlock(app)
        expectValue(sheet, "答案已显示")
        let answerReady = NSPredicate { _, _ in self.visibleInk(sheet, y: 0.04) > hidden + 100 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: answerReady, object: nil)], timeout: 30), .completed)
        stroke(sheet, from: CGVector(dx: 0.72, dy: 0.65), to: CGVector(dx: 0.92, dy: 0.69))
        expectValue(sheet, "笔迹 2 笔")
        capture("mathematics-arithmetic-question-answer")
        app.buttons["下一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 183 题")
        XCTAssertTrue(app.buttons["toggleAnswer"].waitForExistence(timeout: 10))
        let loaded = NSPredicate { _, _ in app.buttons["toggleAnswer"].isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: loaded, object: nil)], timeout: 60), .completed)
        app.buttons["上一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 182 题")
        expectValue(sheet, "笔迹 2 笔")
        expectValue(sheet, "答案已隐藏")
        app.terminate()
        app.launchArguments = []
        app.launchEnvironment["EQUATION_TEST_OFFLINE"] = "1"
        app.launch()
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        expectValue(app.buttons["questionPicker"], "第 182 题")
        expectValue(sheet, "笔迹 2 笔")
        expectValue(app.buttons["questionSync"], "离线题库", timeout: 15)
        capture("mathematics-cached-question-restored")
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "EQUATION_TEST_OFFLINE")
    }

    @MainActor
    func testLibraryFilteredPracticeAndRestore() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-questionIndex", "0"]
        app.launch()
        let sync = app.buttons.matching(identifier: "questionSync").firstMatch
        XCTAssertTrue(sync.waitForExistence(timeout: 20))
        expectValue(sync, "已更新", timeout: 90)
        app.buttons["openLibrary"].tap()
        XCTAssertTrue(app.buttons["startLibraryPractice"].waitForExistence(timeout: 10))
        capture("library-knowledge-landscape")
        app.segmentedControls["libraryAxis"].buttons["按类型"].tap()
        let search = app.textFields["librarySearch"]
        search.tap(); search.typeText("工程问题")
        app.buttons["libraryGroup-工程问题"].tap()
        capture("library-engineering-results")
        app.buttons["startLibraryPractice"].tap()
        let sheet = app.descendants(matching: .any).matching(identifier: "questionWorksheet").firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        expectValue(app.buttons["questionPicker"], "第 24 题")
        let questionRendered = NSPredicate { _, _ in self.visibleQuestionPixels(sheet) > 100 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: questionRendered, object: nil)], timeout: 30), .completed,
                       "Question text must render after dismissing the library")
        XCTAssertFalse(app.buttons["上一题"].isEnabled)
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.65), to: CGVector(dx: 0.42, dy: 0.69))
        expectValue(sheet, "笔迹 1 笔")
        app.buttons["下一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 25 题")
        app.buttons["上一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 24 题")
        expectValue(sheet, "笔迹 1 笔")
        capture("library-engineering-practice")
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        expectValue(app.buttons["questionPicker"], "第 24 题")
        expectValue(sheet, "笔迹 1 笔")
        app.buttons["下一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 25 题")

        app.buttons["openLibrary"].tap()
        app.segmentedControls["libraryAxis"].buttons["按类型"].tap()
        search.tap(); search.typeText("工程问题")
        app.buttons["libraryGroup-工程问题"].tap()
        app.buttons["libraryTopicFilter"].tap()
        app.buttons["分式方程"].tap()
        app.buttons["startLibraryPractice"].tap()
        expectValue(app.buttons["questionPicker"], "第 83 题")
        app.buttons["下一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 85 题")
        app.buttons["上一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 83 题")

        app.buttons["增加批注纸"].tap()
        XCTAssertTrue(app.staticTexts["纸 2/2"].waitForExistence(timeout: 5))
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.65), to: CGVector(dx: 0.42, dy: 0.69))
        expectValue(sheet, "笔迹 1 笔")
        app.buttons["openLibrary"].tap()
        app.buttons["closeLibrary"].tap()
        XCTAssertTrue(app.staticTexts["纸 2/2"].waitForExistence(timeout: 5))
        expectValue(sheet, "笔迹 1 笔")

        app.buttons["questionPicker"].tap()
        app.segmentedControls["libraryAxis"].buttons["按原卷"].tap()
        app.buttons["libraryGroup-分式方程应用题100题"].tap()
        app.buttons["startLibraryPractice"].tap()
        expectValue(app.buttons["questionPicker"], "第 82 题")
        app.buttons["下一题"].tap()
        expectValue(app.buttons["questionPicker"], "第 83 题")
        app.buttons["openLibrary"].tap()
        app.segmentedControls["libraryAxis"].buttons["按知识点"].tap()
        app.buttons["libraryGroup-不等式与方案约束"].tap()
        XCUIDevice.shared.orientation = .portrait
        let portrait = NSPredicate { _, _ in app.frame.height > app.frame.width }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: nil)], timeout: 10), .completed)
        capture("library-knowledge-portrait")
        app.buttons["resetLibraryFilters"].tap()
        search.tap(); search.typeText("不存在的题目内容XYZ")
        XCTAssertFalse(app.buttons["startLibraryPractice"].isEnabled)
        app.buttons["resetLibraryFilters"].tap()
        app.buttons["startLibraryPractice"].tap()
        expectValue(app.buttons["questionPicker"], "第 1 题")
        app.terminate()
    }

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
        expectValue(sheet, "缩放 100%")
        expectValue(sheet, "纸张位于顶部")
        for name in ["清空本页笔迹", "细笔", "中笔", "粗笔", "隐藏方格", "改用仅 Apple Pencil", "增加批注纸", "本题完成"] {
            XCTAssertTrue(app.buttons[name].isHittable, "Left-side tool should be directly visible: \(name)")
        }
        XCTAssertFalse(app.buttons["纸张选项"].exists)
        for name in ["上一题", "下一题"] {
            XCTAssertGreaterThanOrEqual(app.buttons[name].frame.width, 96)
            XCTAssertGreaterThanOrEqual(app.buttons[name].frame.height, 44)
        }
        let originalFrame = sheet.frame
        XCTAssertEqual(sheet.frame.maxY, app.frame.maxY, accuracy: 1, "Paper must reach the bottom screen edge")
        for name in ["下一题", "toggleAnswer"] {
            XCTAssertTrue(sheet.frame.contains(app.buttons[name].frame), "Navigation should float inside the paper")
        }
        expectValue(sheet, "答案已隐藏")

        // All regions share one native canvas; the right margin is reserved.
        stroke(sheet, from: CGVector(dx: 0.15, dy: 0.07), to: CGVector(dx: 0.40, dy: 0.12))
        capture("initial-first-stroke")
        expectValue(sheet, "笔迹 1 笔")
        stroke(sheet, from: CGVector(dx: 0.51, dy: 0.10), to: CGVector(dx: 0.61, dy: 0.25))
        capture("initial-second-stroke")
        expectValue(sheet, "笔迹 2 笔")
        // The empty gap beside the floating buttons remains writable.
        stroke(sheet, from: CGVector(dx: 0.48, dy: 0.965), to: CGVector(dx: 0.62, dy: 0.97))
        capture("initial-third-stroke")
        expectValue(sheet, "笔迹 3 笔")
        // The right margin remains writable before entering any password.
        stroke(sheet, from: CGVector(dx: 0.72, dy: 0.75), to: CGVector(dx: 0.94, dy: 0.78))
        expectValue(sheet, "笔迹 4 笔")
        XCTAssertGreaterThan(visibleInk(sheet, y: 0.72), 50)
        capture("same-paper-hidden-landscape")

        let sync = app.buttons.matching(identifier: "questionSync").firstMatch
        XCTAssertTrue(sync.waitForExistence(timeout: 10))
        expectValue(sync, "已更新", timeout: 30)
        sync.tap()
        expectValue(sync, "已更新", timeout: 30)
        expectValue(sheet, "笔迹 4 笔")
        expectValue(sheet, "答案已隐藏")
        capture("online-question-sync-preserves-ink")

        app.buttons["toggleAnswer"].tap()
        XCTAssertTrue(app.staticTexts["查看本题答案"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.alerts.count, 0)
        capture("password-popover")
        app.buttons["cancelPassword"].tap()
        expectValue(sheet, "答案已隐藏")
        expectValue(sheet, "笔迹 4 笔")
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
        app.buttons["红色"].tap()
        stroke(sheet, from: CGVector(dx: 0.70, dy: 0.07), to: CGVector(dx: 0.94, dy: 0.12))
        stroke(sheet, from: CGVector(dx: 0.72, dy: 0.55), to: CGVector(dx: 0.92, dy: 0.58))
        expectValue(sheet, "笔迹 6 笔")
        capture("same-paper-answer-landscape")

        // Locking hides only solution text/images, leaving right-side ink visible.
        app.buttons["toggleAnswer"].tap()
        expectValue(sheet, "答案已隐藏")
        XCTAssertEqual(sheet.frame, originalFrame)
        expectValue(sheet, "笔迹 6 笔")
        XCTAssertGreaterThan(visibleInk(sheet, y: 0.52), 50, "Right-side ink must remain visible when answers are hidden")
        capture("same-paper-relocked")
        app.buttons["toggleAnswer"].tap()
        unlock(app)
        expectValue(sheet, "答案已显示")
        expectValue(sheet, "笔迹 6 笔")

        // A pinch moves and magnifies the viewport. New ink must still work.
        // A wider, slower spread clears the native recognizer's touch slop;
        // Xcode's 1.8x synthetic pinch moved each finger only about 10 points.
        sheet.pinch(withScale: 4, velocity: 0.5)
        let zoomed = NSPredicate { _, _ in
            !(sheet.value as? String ?? "").contains("缩放 100%")
        }
        let zoomResult = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: zoomed, object: nil)], timeout: 30)
        capture("pinch-result")
        XCTAssertEqual(zoomResult, .completed, "Pinch result: \(sheet.value ?? "nil")")
        stroke(sheet, from: CGVector(dx: 0.10, dy: 0.60), to: CGVector(dx: 0.26, dy: 0.66))
        expectValue(sheet, "笔迹 7 笔")
        capture("writing-after-pinch")
        app.buttons["resetView"].tap()
        expectValue(sheet, "缩放 100%")
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.65), to: CGVector(dx: 0.45, dy: 0.69))
        expectValue(sheet, "笔迹 8 笔")
        capture("reset-view")

        XCUIDevice.shared.orientation = .portrait
        let portraitLayout = NSPredicate { _, _ in app.frame.height > app.frame.width && sheet.frame.height > sheet.frame.width }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portraitLayout, object: nil)], timeout: 10), .completed)
        expectValue(sheet, "缩放 100%")
        expectValue(sheet, "纸张位于顶部")
        stroke(sheet, from: CGVector(dx: 0.20, dy: 0.90), to: CGVector(dx: 0.60, dy: 0.93))
        stroke(sheet, from: CGVector(dx: 0.72, dy: 0.90), to: CGVector(dx: 0.95, dy: 0.93))
        expectValue(sheet, "笔迹 10 笔")
        capture("same-paper-portrait-bottom-ink")
        sheet.pinch(withScale: 4, velocity: 0.5)
        let magnifiedPortrait = NSPredicate { _, _ in !(sheet.value as? String ?? "").contains("缩放 100%") }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: magnifiedPortrait, object: nil)], timeout: 5), .completed)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscapeLayout, object: nil)], timeout: 10), .completed)
        expectValue(sheet, "缩放 100%")
        expectValue(sheet, "纸张位于顶部")
        expectValue(sheet, "笔迹 10 笔")
        capture("automatic-reset-after-portrait-to-landscape")
        app.buttons["clearPage"].tap()
        XCTAssertTrue(app.staticTexts["清空本页笔迹？"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.alerts.count, 0)
        XCTAssertEqual(sheet.frame, originalFrame, "A popover must not resize the paper")
        capture("clear-confirmation-popover")
        app.buttons["cancelClear"].tap()
        expectValue(sheet, "笔迹 10 笔")
        app.buttons["下一题"].tap()
        expectValue(sheet, "答案已隐藏")
        expectValue(sheet, "笔迹 0 笔")
        XCTAssertEqual(sheet.frame.maxX, app.frame.maxX, accuracy: 1, "Paper must extend to the right screen edge")
        // Exercise the next question, including both far-right corners. These
        // strokes previously were missing from the question-switch checks.
        for (index, points) in [
            // Stay below the iPad's system top-edge gesture strip; dragging
            // down from y=19 opens Control Center and intercepts later strokes.
            (CGVector(dx: 0.02, dy: 0.08), CGVector(dx: 0.10, dy: 0.13)),
            (CGVector(dx: 0.90, dy: 0.08), CGVector(dx: 0.98, dy: 0.13)),
            (CGVector(dx: 0.84, dy: 0.43), CGVector(dx: 0.98, dy: 0.50)),
            (CGVector(dx: 0.90, dy: 0.92), CGVector(dx: 0.98, dy: 0.97)),
            (CGVector(dx: 0.02, dy: 0.92), CGVector(dx: 0.16, dy: 0.97)),
            (CGVector(dx: 0.20, dy: 0.50), CGVector(dx: 0.40, dy: 0.55))
        ].enumerated() {
            stroke(sheet, from: points.0, to: points.1)
            capture("question-two-stroke-\(index + 1)")
            expectValue(sheet, "笔迹 \(index + 1) 笔")
        }
        expectValue(sheet, "笔迹 6 笔")
        XCTAssertGreaterThan(visibleInk(sheet, y: 0.89), 50)
        capture("question-two-full-paper-corners")
        app.buttons["toggleAnswer"].tap()
        unlock(app)
        expectValue(sheet, "答案已显示")
        stroke(sheet, from: CGVector(dx: 0.73, dy: 0.62), to: CGVector(dx: 0.98, dy: 0.68))
        expectValue(sheet, "笔迹 7 笔")
        app.buttons["toggleAnswer"].tap()
        expectValue(sheet, "答案已隐藏")
        XCTAssertGreaterThan(visibleInk(sheet, y: 0.60), 50)
        app.buttons["增加批注纸"].tap()
        expectValue(sheet, "笔迹 0 笔")
        stroke(sheet, from: CGVector(dx: 0.82, dy: 0.86), to: CGVector(dx: 0.98, dy: 0.94))
        expectValue(sheet, "笔迹 1 笔")
        app.buttons["clearPage"].tap()
        XCTAssertTrue(app.buttons["confirmClear"].waitForExistence(timeout: 5))
        app.buttons["confirmClear"].tap()
        expectValue(sheet, "笔迹 0 笔")
        stroke(sheet, from: CGVector(dx: 0.82, dy: 0.86), to: CGVector(dx: 0.98, dy: 0.94))
        expectValue(sheet, "笔迹 1 笔")
        capture("question-two-extra-paper-right-edge")
        app.buttons["上一张纸"].tap()
        expectValue(sheet, "笔迹 7 笔")
        app.buttons["下一题"].tap()
        expectValue(sheet, "笔迹 0 笔")
        stroke(sheet, from: CGVector(dx: 0.85, dy: 0.10), to: CGVector(dx: 0.98, dy: 0.15))
        stroke(sheet, from: CGVector(dx: 0.76, dy: 0.50), to: CGVector(dx: 0.98, dy: 0.54))
        stroke(sheet, from: CGVector(dx: 0.84, dy: 0.90), to: CGVector(dx: 0.98, dy: 0.96))
        expectValue(sheet, "笔迹 3 笔")
        capture("question-three-full-right-edge")
        sheet.pinch(withScale: 0.25, velocity: -0.5)
        expectValue(sheet, "缩放 50%")
        stroke(sheet, from: CGVector(dx: 0.80, dy: 0.64), to: CGVector(dx: 0.98, dy: 0.70))
        expectValue(sheet, "笔迹 4 笔")
        XCTAssertGreaterThan(visibleInk(sheet, y: 0.62), 50, "New paper exposed by zooming out must display ink")
        capture("zoomed-out-extended-paper-right-edge")
        app.buttons["resetView"].tap()
        expectValue(sheet, "缩放 100%")
        expectValue(sheet, "纸张位于顶部")
        expectValue(sheet, "笔迹 4 笔")
        app.buttons["上一题"].tap()
        expectValue(sheet, "笔迹 7 笔")
        app.buttons["上一题"].tap()
        expectValue(sheet, "笔迹 10 笔")
        app.buttons["下一题"].tap()
        expectValue(sheet, "笔迹 7 笔")
        app.buttons["上一题"].tap()
        expectValue(sheet, "笔迹 10 笔")
        app.terminate()
        app.launch()
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        expectValue(sheet, "答案已隐藏")
        expectValue(sheet, "笔迹 10 笔")
        capture("restored-paper")
        app.terminate()

        // Built-in UserDefaults launch arguments select the illustrated answer
        // without changing persisted navigation or adding app-only test hooks.
        app.launchArguments = ["-questionIndex", "80"]
        app.launch()
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        app.buttons["resetView"].tap()
        app.buttons["toggleAnswer"].tap()
        unlock(app)
        expectValue(sheet, "答案已显示")
        let diagrams = app.images.matching(identifier: "answerDiagram")
        XCTAssertTrue(diagrams.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(diagrams.count, 3)
        let picture = diagrams.firstMatch.frame.intersection(sheet.frame)
        XCTAssertFalse(picture.isNull, "An answer diagram should be visible on the paper")
        let frame = sheet.frame
        stroke(sheet,
               from: CGVector(dx: (picture.minX + picture.width * 0.2 - frame.minX) / frame.width,
                              dy: (picture.midY - frame.minY) / frame.height),
               to: CGVector(dx: (picture.minX + picture.width * 0.8 - frame.minX) / frame.width,
                            dy: (picture.midY + 8 - frame.minY) / frame.height))
        expectValue(sheet, "笔迹 1 笔")
        capture("answer-diagram-annotation")
        app.buttons["toggleAnswer"].tap()
        expectValue(sheet, "答案已隐藏")
        XCTAssertFalse(diagrams.firstMatch.exists)
        expectValue(sheet, "笔迹 1 笔")
        capture("answer-diagram-hidden-ink-preserved")
        app.terminate()

    }

    @MainActor
    func testDownloadedPDFQuestionAndAnswer() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launch()
        let sync = app.buttons.matching(identifier: "questionSync").firstMatch
        XCTAssertTrue(sync.waitForExistence(timeout: 20))
        expectValue(sync, "已更新", timeout: 60)
        app.terminate()
        let sheet = app.descendants(matching: .any).matching(identifier: "questionWorksheet").firstMatch

        // The downloaded PDF collection must render in the installed app's
        // existing HTML renderer, including SVG solution glyphs above ink.
        app.launchArguments = ["-questionIndex", "81"]
        app.launch()
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        app.buttons["resetView"].tap()
        expectValue(sheet, "答案已隐藏")
        // Disabling the grid makes the image-presence checks independent of
        // paper decoration. A fresh simulator has no saved strokes for q82.
        if app.buttons["隐藏方格"].exists { app.buttons["隐藏方格"].tap() }
        let questionRendered = NSPredicate { _, _ in self.visibleQuestionPixels(sheet) > 100 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: questionRendered, object: nil)], timeout: 30), .completed)
        let hiddenPixels = visibleInk(sheet, y: 0.04)
        stroke(sheet, from: CGVector(dx: 0.15, dy: 0.08), to: CGVector(dx: 0.45, dy: 0.13))
        expectValue(sheet, "笔迹 1 笔")
        capture("pdf-question-annotation")
        app.buttons["toggleAnswer"].tap()
        unlock(app)
        expectValue(sheet, "答案已显示")
        let rendered = NSPredicate { _, _ in self.visibleInk(sheet, y: 0.04) > hiddenPixels + 100 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: rendered, object: nil)], timeout: 30), .completed,
                       "PDF solution must visibly render through the existing foreground CSS")
        stroke(sheet, from: CGVector(dx: 0.72, dy: 0.08), to: CGVector(dx: 0.94, dy: 0.13))
        expectValue(sheet, "笔迹 2 笔")
        capture("pdf-answer-annotation")
        app.buttons["toggleAnswer"].tap()
        expectValue(sheet, "答案已隐藏")
        expectValue(sheet, "笔迹 2 笔")
        capture("pdf-answer-hidden-ink-preserved")
        app.terminate()
    }

    @MainActor
    private func visibleQuestionPixels(_ sheet: XCUIElement) -> Int {
        visiblePixels(sheet, x: 0.04, y: 0.04, width: 0.50)
    }

    @MainActor
    private func visibleInk(_ sheet: XCUIElement, y: CGFloat) -> Int {
        visiblePixels(sheet, x: 0.69, y: y, width: 0.28)
    }

    @MainActor
    private func visiblePixels(_ sheet: XCUIElement, x: CGFloat, y: CGFloat, width: CGFloat) -> Int {
        let size = XCUIApplication().frame.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let normalized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            XCUIScreen.main.screenshot().image.draw(in: CGRect(origin: .zero, size: size))
        }
        let frame = sheet.frame
        let region = CGRect(x: frame.minX + frame.width * x, y: frame.minY + frame.height * y,
                            width: frame.width * width, height: frame.height * 0.10).integral
        guard let crop = normalized.cgImage?.cropping(to: region) else { return 0 }
        var pixels = [UInt8](repeating: 255, count: crop.width * crop.height)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(crop.width), height: CGFloat(crop.height)))
            return buffer.bindMemory(to: UInt8.self).filter { $0 < 180 }.count
        }
    }

    @MainActor
    private func unlock(_ app: XCUIApplication) {
        let password = app.secureTextFields["answerPassword"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        password.tap()
        let testPassword = ProcessInfo.processInfo.environment["EQUATION_TEST_ANSWER_PASSWORD"] ?? ""
        XCTAssertFalse(testPassword.isEmpty, "Provide the answer password through the test environment")
        password.typeText(testPassword)
        app.buttons["unlockAnswer"].tap()
    }

    @MainActor
    private func expectValue(_ element: XCUIElement, _ text: String, timeout: TimeInterval = 10) {
        if (element.value as? String ?? "").contains(text) { return }
        let predicate = NSPredicate { _, _ in (element.value as? String ?? "").contains(text) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout), .completed, "Expected \(text); got \(element.value ?? "nil")")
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
