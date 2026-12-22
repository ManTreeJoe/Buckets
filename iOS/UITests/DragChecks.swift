import XCTest

final class DragChecks: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    func testBucketReorderAndUndo() {
        let app = XCUIApplication(); app.launch()
        let outdoors = app.buttons["Outdoors"], later = app.buttons["Read later"]
        XCTAssertTrue(outdoors.waitForExistence(timeout: 10))
        XCTAssertLessThan(outdoors.frame.minX, later.frame.minX)
        outdoors.press(forDuration: 1.1, thenDragTo: later)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(outdoors.frame.minX, later.frame.minX)
        XCTAssertFalse(app.staticTexts["Quick drop"].exists)
        app.buttons["Undo"].tap()
        XCTAssertLessThan(outdoors.frame.minX, later.frame.minX)
    }
    func testCancelledDragClosesTray() {
        let app = XCUIApplication(); app.launch()
        let source = app.buttons["Outdoors"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        source.press(forDuration: 1.1, thenDragTo: app.staticTexts["BUCKETS"])
        XCTAssertFalse(app.staticTexts["Quick drop"].exists)
    }
    func testLinkDropAndUndo() {
        let app = XCUIApplication(); app.launch()
        let source = app.buttons["Open Find your next campsite"], target = app.buttons["Read later"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertEqual(target.value as? String, "0 links")
        source.press(forDuration: 1.1, thenDragTo: target)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        XCTAssertEqual(target.value as? String, "1 links")
        XCTAssertFalse(app.staticTexts["Quick drop"].exists)
        app.buttons["Undo"].tap()
        XCTAssertEqual(target.value as? String, "0 links")
    }
    func testBucketNestingViaQuickDrop() {
        let app = XCUIApplication(); app.launch()
        let source = app.buttons["Outdoors"], target = app.buttons["Read later"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        let drop = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: 80, dy: app.buttons["Library"].frame.minY - 60))
        source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.1, thenDragTo: drop)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        XCTAssertFalse(source.exists)
        XCTAssertEqual(target.value as? String, "2 links")
        XCTAssertFalse(app.staticTexts["Quick drop"].exists)
        app.buttons["Undo"].tap()
        XCTAssertTrue(source.exists)
        XCTAssertEqual(target.value as? String, "0 links")
    }
    func testFreshLaunchHint() {
        let app = XCUIApplication(); app.launch()
        let hint = app.staticTexts["Tap + to save a link or create a bucket."]
        XCTAssertTrue(hint.waitForExistence(timeout: 10))
        app.buttons["Add link or bucket"].tap()
        XCTAssertTrue(app.buttons["Add a bucket"].waitForExistence(timeout: 5))
        app.buttons["Add a bucket"].tap()
        let name = app.textFields["Bucket name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("First bucket")
        app.swipeUp()
        app.buttons["Create bucket"].tap()
        XCTAssertTrue(app.buttons["First bucket"].waitForExistence(timeout: 5))
        XCTAssertFalse(hint.exists)
    }
    func testSettingsControls() {
        let app = XCUIApplication(); app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        app.swipeUp()
        XCTAssertTrue(app.buttons["Export library"].exists)
        XCTAssertTrue(app.buttons["Import backup"].exists)
        XCTAssertTrue(app.switches["Automatic link previews"].exists)
    }
    func testCreateDeleteAndRestoreBucket() {
        let app = XCUIApplication(); app.launch()
        let bucketName = "Release check " + UUID().uuidString.prefix(5)
        XCTAssertTrue(app.buttons["Add link or bucket"].waitForExistence(timeout: 15))
        app.buttons["Add link or bucket"].tap()
        app.buttons["Add a bucket"].tap()
        let name = app.textFields["Bucket name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap(); name.typeText(bucketName)
        app.swipeUp(); app.buttons["Create bucket"].tap()
        app.buttons["View and bucket options"].tap(); app.buttons["All buckets"].tap()
        let options = app.buttons["Options for " + bucketName]
        XCTAssertTrue(options.waitForExistence(timeout: 5)); options.tap()
        app.buttons["Delete bucket"].tap(); app.buttons["Delete bucket"].tap()
        XCTAssertFalse(options.exists)
        app.buttons["Settings"].tap(); app.swipeUp()
        let trash = app.buttons["openTrash"]
        XCTAssertTrue(trash.waitForExistence(timeout: 5)); trash.tap()
        XCTAssertTrue(app.staticTexts[bucketName].waitForExistence(timeout: 5))
        app.buttons["Restore"].tap()
        XCTAssertTrue(app.staticTexts["Nothing in Trash."].waitForExistence(timeout: 5))
        app.buttons["Done"].tap(); app.buttons["Library"].tap()
        XCTAssertTrue(options.waitForExistence(timeout: 5))
    }


    func testShareCreatesNestedBucketsAndNote() {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        if !safari.cells["Buckets"].exists {
            if safari.buttons["MoreMenuButton"].exists { safari.buttons["MoreMenuButton"].tap() }
            XCTAssertTrue(safari.buttons["Share"].waitForExistence(timeout: 10))
            safari.buttons["Share"].tap()
        }
        XCTAssertTrue(safari.cells["Buckets"].waitForExistence(timeout: 10)); safari.cells["Buckets"].tap()
        let extensionApp = XCUIApplication(bundleIdentifier: "com.buckets.demo.share")
        let capture: XCUIApplication
        if safari.buttons["New bucket"].waitForExistence(timeout: 5) { capture = safari } else { capture = extensionApp }
        XCTAssertTrue(capture.buttons["New bucket"].waitForExistence(timeout: 10))
        let suffix = String(UUID().uuidString.prefix(5)), parent = "Shared parent " + suffix, child = "Shared child " + suffix
        for name in [parent, child] {
            capture.buttons["New bucket"].tap()
            let field = capture.textFields["shareBucketName"]
            XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(name)
            capture.buttons["Create bucket"].tap()
            XCTAssertTrue(capture.buttons["Destination: " + name].waitForExistence(timeout: 5))
        }
        let note = capture.textViews["Why keep it?"].exists ? capture.textViews["Why keep it?"] : capture.textFields["Why keep it?"]
        XCTAssertTrue(note.waitForExistence(timeout: 5)); note.tap(); note.typeText("Share sheet release check")
        capture.buttons["Save link"].tap()
        XCTAssertTrue(capture.staticTexts["Dropped into Buckets"].waitForExistence(timeout: 10)); capture.buttons["Done"].tap()
        let app = XCUIApplication(); app.activate()
        XCTAssertTrue(app.buttons["View and bucket options"].waitForExistence(timeout: 10))
        app.buttons["View and bucket options"].tap(); app.buttons["All buckets"].tap()
        XCTAssertTrue(app.buttons["Open " + parent].waitForExistence(timeout: 10)); app.buttons["Open " + parent].tap()
        XCTAssertTrue(app.buttons["Open " + child].waitForExistence(timeout: 5)); app.buttons["Open " + child].tap()
        XCTAssertTrue(app.staticTexts["Share sheet release check"].waitForExistence(timeout: 10))
    }
}
