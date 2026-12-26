import UIKit
import XCTest

final class AliPDFUITests: XCTestCase {

    override class func setUp() {
        super.setUp()
        XCTestObservationCenter.shared.addTestObserver(CIAnnotationObserver())
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    @MainActor private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func test01_homeAndSampleViewer() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["home.openPDF"].waitForExistence(timeout: 10))
        screenshot(app, "01_home")
        let sample = app.buttons["Sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        sample.tap()
        XCTAssertTrue(app.buttons["dock.annotate"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["dock.sign"].exists)
        XCTAssertTrue(app.buttons["dock.organize"].exists)
        XCTAssertTrue(app.buttons["dock.tools"].exists)
        screenshot(app, "02_viewer_sample")
    }

    @MainActor func test02_annotateAndSignDocks() {
        let app = launchApp()
        app.buttons["Sample"].tap()
        XCTAssertTrue(app.buttons["dock.annotate"].waitForExistence(timeout: 10))
        app.buttons["dock.annotate"].tap()
        XCTAssertTrue(app.buttons["Highlight"].waitForExistence(timeout: 5))
        screenshot(app, "03_annotate_dock")
        app.buttons["dock.sign"].tap()
        XCTAssertTrue(app.buttons["Signature"].waitForExistence(timeout: 5))
        screenshot(app, "04_sign_dock")
    }

    @MainActor func test03_toolsAndOrganizePanels() {
        let app = launchApp()
        app.buttons["Sample"].tap()
        XCTAssertTrue(app.buttons["dock.tools"].waitForExistence(timeout: 10))
        app.buttons["dock.tools"].tap()
        XCTAssertTrue(app.buttons["Compress PDF"].waitForExistence(timeout: 5))
        screenshot(app, "05_tools_panel")
        app.buttons["Done"].firstMatch.tap()
        app.buttons["dock.organize"].tap()
        XCTAssertTrue(app.staticTexts["Organize Pages"].waitForExistence(timeout: 5))
        screenshot(app, "06_organize_panel")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["dock.annotate"].waitForExistence(timeout: 5))
    }

    @MainActor func test04_searchFlow() {
        let app = launchApp()
        app.buttons["Sample"].tap()
        XCTAssertTrue(app.buttons["viewer.search"].waitForExistence(timeout: 10))
        app.buttons["viewer.search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("searchable")
        screenshot(app, "07_search_results")
    }

    @MainActor func test05_settings() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["home.settings"].waitForExistence(timeout: 10))
        app.buttons["home.settings"].tap()
        XCTAssertTrue(app.staticTexts["Appearance"].waitForExistence(timeout: 5))
        screenshot(app, "08_settings")
        app.buttons["Done"].firstMatch.tap()
    }

    @MainActor func test06_iPadLayout() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        let app = launchApp()
        XCTAssertTrue(app.buttons["home.openPDF"].waitForExistence(timeout: 10))
        screenshot(app, "09_ipad_home")
        app.buttons["Sample"].tap()
        XCTAssertTrue(app.buttons["dock.annotate"].waitForExistence(timeout: 10))
        screenshot(app, "10_ipad_viewer")
    }
}

// TEMPORARY CI diagnostics: surface failures as GitHub annotations.
final class CIAnnotationObserver: NSObject, XCTestObservation {
    func testCase(_ testCase: XCTestCase, didRecord issue: XCTIssue) {
        let msg = issue.compactDescription.replacingOccurrences(of: "\n", with: " ")
        print("::error::TESTFAIL \(testCase.name) \(msg)")
    }
    func testCaseDidFinish(_ testCase: XCTestCase) {
        let failures = testCase.testRun?.failureCount ?? -1
        if failures != 0 {
            print("::warning::TESTRESULT \(testCase.name) failures=\(failures)")
        }
    }
}
