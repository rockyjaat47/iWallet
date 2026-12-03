import CoreGraphics
import XCTest

final class AddCardUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSavedCardOpensFullscreenWhenTappedAndSwipesToBack() {
        let app = launchWallet()
        openAddCard(in: app)
        app.buttons["add.source.manual"].tap()
        enterTitle("Fitness Club", in: app)

        let save = app.buttons["add.customizer.save"].firstMatch
        XCTAssertTrue(save.isEnabled)
        save.tap()

        let close = app.buttons["wallet.detail.close"].firstMatch
        if close.waitForExistence(timeout: 3) { close.tap() }
        let savedCard = card(titled: "Fitness Club", in: app)
        XCTAssertTrue(savedCard.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["wallet.start.add"].exists)
        savedCard.tap()

        let detailTitle = app.staticTexts["wallet.detail.title"].firstMatch
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(detailTitle.label, "Fitness Club")
        XCTAssertFalse(app.buttons["wallet.add"].isHittable)

        let side = app.staticTexts["wallet.detail.side"].firstMatch
        let face = app.descendants(matching: .any)["wallet.detail.face"].firstMatch
        XCTAssertTrue(side.waitForExistence(timeout: 5))
        XCTAssertEqual(side.label, "Front")
        XCTAssertTrue(face.waitForExistence(timeout: 5))
        let leftEdge = face.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        let rightEdge = face.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        rightEdge.press(forDuration: 0.05, thenDragTo: leftEdge)
        waitForLabel("Back", on: side)
        leftEdge.press(forDuration: 0.05, thenDragTo: rightEdge)
        waitForLabel("Front", on: side)
    }

    @MainActor
    func testManualCardCanCreateAndSaveACategory() {
        let app = launchWallet()
        openAddCard(in: app)
        app.buttons["add.source.manual"].tap()
        enterTitle("Rail Pass", in: app)

        let category = app.descendants(matching: .any)["add.customizer.category"].firstMatch
        if !category.isHittable { app.swipeUp() }
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        category.tap()

        let create = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label BEGINSWITH %@", "add.category.create", "New Category"
        )).firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        let alert = app.alerts["New Category"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let name = alert.textFields.firstMatch
        name.tap()
        name.typeText("Travel")
        let use = alert.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "add.category.use", "Use Category"
        )).firstMatch
        XCTAssertTrue(use.isEnabled)
        use.tap()

        let assigned = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Travel", "Travel")
        let categoryAssignment = XCTNSPredicateExpectation(predicate: assigned, object: category)
        XCTAssertEqual(XCTWaiter.wait(for: [categoryAssignment], timeout: 5), .completed)

        app.buttons["add.customizer.save"].firstMatch.tap()
        let close = app.buttons["wallet.detail.close"].firstMatch
        if close.waitForExistence(timeout: 3) { close.tap() }
        let savedCategory = app.buttons["wallet.filter.category.Travel"].firstMatch
        XCTAssertTrue(savedCategory.waitForExistence(timeout: 5))
        savedCategory.tap()
        XCTAssertTrue(card(titled: "Rail Pass", in: app).waitForExistence(timeout: 5))
    }

    @MainActor
    func testManualCardRequiresTitleAndCanBeCancelled() {
        let app = launchWallet()
        openAddCard(in: app)
        app.buttons["add.source.manual"].tap()

        let save = app.buttons["add.customizer.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        app.buttons["add.customizer.cancel"].firstMatch.tap()

        let sourceCancel = app.buttons["add.source.cancel"].firstMatch
        if sourceCancel.waitForExistence(timeout: 2) { sourceCancel.tap() }
        XCTAssertTrue(app.buttons["wallet.add"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["wallet.start.add"].exists)
    }

    @MainActor
    func testPureImageSourceCanBeOpenedAndCancelled() {
        let app = launchWallet()
        openAddCard(in: app)
        let imageSource = app.buttons["add.source.image"].firstMatch
        if !imageSource.isHittable { app.swipeUp() }
        XCTAssertTrue(imageSource.waitForExistence(timeout: 5))
        imageSource.tap()

        let cancel = app.buttons.matching(NSPredicate(
            format: "label == %@ AND identifier != %@", "Cancel", "add.source.cancel"
        )).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()

        let cancelSource = app.buttons["add.source.cancel"].firstMatch
        if cancelSource.waitForExistence(timeout: 2) { cancelSource.tap() }
        XCTAssertTrue(app.buttons["wallet.add"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["wallet.start.add"].exists)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testNFCScanOffersFallbackOnSimulator() {
        let app = launchWallet()
        openAddCard(in: app)
        let nfcSource = app.buttons["add.source.nfc"].firstMatch
        if !nfcSource.isHittable { app.swipeUp() }
        XCTAssertTrue(nfcSource.waitForExistence(timeout: 5))
        nfcSource.tap()

        let alert = app.alerts["iWallet"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(
            format: "label CONTAINS[c] %@", "compatible iPhones"
        )).firstMatch.exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["add.source.manual"].exists)
    }

    @MainActor
    func testDocumentScanOffersFallbackOnSimulator() {
        let app = launchWallet()
        openAddCard(in: app)
        app.buttons["add.source.document"].tap()

        let alert = app.alerts["iWallet"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(
            format: "label CONTAINS[c] %@", "unavailable"
        )).firstMatch.exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["add.source.manual"].exists)
    }
    #endif

    @MainActor
    private func launchWallet() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-testing", "-AppleLanguages", "(en)"]
        app.launch()
        return app
    }

    @MainActor
    private func openAddCard(in app: XCUIApplication) {
        let add = app.buttons["wallet.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.buttons["add.source.manual"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func enterTitle(_ value: String, in app: XCUIApplication) {
        let title = app.textFields["add.customizer.title"].firstMatch
        if !title.isHittable { app.swipeUp() }
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(value)
    }

    @MainActor
    private func waitForLabel(_ label: String, on element: XCUIElement) {
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 5), .completed)
    }

    @MainActor
    private func card(titled title: String, in app: XCUIApplication) -> XCUIElement {
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "wallet.card.", title))
            .firstMatch
    }
}
