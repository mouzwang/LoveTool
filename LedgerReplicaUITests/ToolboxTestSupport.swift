import XCTest

extension XCUIApplication {
    func openBookkeepingFromToolbox() {
        // Deep links may already have opened the bookkeeping tool and its sheet.
        if staticTexts["toolbox_title"].waitForExistence(timeout: 3), buttons["记账"].exists { buttons["记账"].tap() }
    }
}

extension XCUIApplication {
    func openToolFromToolbox(_ name: String) {
        let back = buttons["toolbox_back"]
        if back.exists { returnToToolbox() }
        XCTAssertTrue(buttons[name].waitForExistence(timeout: 15))
        buttons[name].tap()
    }
}

extension XCUIApplication {
    func returnToToolbox() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssertTrue(staticTexts["toolbox_title"].waitForExistence(timeout: 5))
    }
}
