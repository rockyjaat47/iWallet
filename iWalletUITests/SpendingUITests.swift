import XCTest

final class SpendingUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testManualExpenseUpdatesDailyTotalAndCanExportReceipt() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let spending = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR identifier == %@", "wallet.spending", "wallet.sidebar.spending"
        )).firstMatch
        XCTAssertTrue(spending.waitForExistence(timeout: 5))
        spending.tap()

        let add = app.buttons["spending.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()

        let amount = app.textFields["spending.editor.amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("42.50")

        let title = app.textFields["spending.editor.title"].firstMatch
        if !title.isHittable { app.swipeUp() }
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Coffee Shop")
        app.buttons["spending.editor.save"].firstMatch.tap()

        let total = app.staticTexts["spending.total"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertTrue(total.label.contains("42.50"))
        let receipt = app.buttons["spending.receipt.open"].firstMatch
        if !receipt.isHittable { app.swipeUp() }
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        receipt.tap()

        XCTAssertTrue(app.staticTexts["Coffee Shop"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["spending.receipt.share"].firstMatch.waitForExistence(timeout: 10))
    }
}
