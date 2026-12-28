import XCTest

final class RecipeFlowTests: XCTestCase {

    /// Budget for waits that are normally sub-second; CI simulators are slow.
    let slowSimulatorTimeout: TimeInterval = 30

    /// The seeded backend CI starts for these tests.
    let serverURL = "http://localhost:55000"

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Keychain state survives reinstalls on the simulator; make the app
        // clear stored credentials at launch. Each test launches the app
        // itself: at the login screen, or with a session (launchSignedIn).
        app.launchArguments = ["--uitest-reset-auth"]
    }

    override func tearDownWithError() throws {
        app = nil
    }

    /// Isolate the long list from previous runs and keep its rows in a fixed
    /// aisle so background categorization can't move the scroll anchor.
    private func launchSignedIn(shoppingItems: [String] = [], file: StaticString = #filePath, line: UInt = #line) throws {
        let newAccount = !shoppingItems.isEmpty
        let username = newAccount ? "shopping_" + String(UUID().uuidString.prefix(12)) : "t"
        let login = try post(
            newAccount ? "auth/signup" : "auth/login",
            body: ["username": username, "password": newAccount ? "testpass123" : "t"]
        )
        let token = try XCTUnwrap(login["token"] as? String)
        if newAccount {
            let ops: [[String: Any]] = shoppingItems.enumerated().map { index, name in
                ["op": "create", "id": UUID().uuidString,
                 "fields": ["item": name, "category_override": "Produce", "sort_order": index] as [String: Any]]
            }
            _ = try post("sync/shopping-list", body: ["ops": ops], token: token)
        }
        app.launchEnvironment["RAMEKIN_UITEST_SERVER_URL"] = serverURL
        app.launchEnvironment["RAMEKIN_UITEST_TOKEN"] = token
        app.launchEnvironment["RAMEKIN_UITEST_USERNAME"] = username
        app.launch()
        // A previous test may have stopped on another tab or a detail screen.
        // Only reset the starting screen here, never during a relaunch check.
        let recipes = app.tabBars.buttons["Recipes"]
        XCTAssertTrue(recipes.waitForExistence(timeout: slowSimulatorTimeout), file: file, line: line)
        if !recipes.isSelected { recipes.tap() }
        let back = app.navigationBars.buttons["Recipes"]
        if back.exists { back.tap() }
        XCTAssertTrue(
            app.navigationBars["Recipes"].waitForExistence(timeout: slowSimulatorTimeout),
            "Launching with a session should open the recipe list",
            file: file,
            line: line
        )
    }

    private func post(_ path: String, body: [String: Any], token: String? = nil) throws -> [String: Any] {
        let url = try XCTUnwrap(URL(string: "\(serverURL)/api/\(path)"))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let response = HTTPResponseBox()
        let finished = expectation(description: path)
        URLSession.shared.dataTask(with: request) { data, urlResponse, error in
            response.data = data
            response.status = (urlResponse as? HTTPURLResponse)?.statusCode
            response.error = error
            finished.fulfill()
        }.resume()
        wait(for: [finished], timeout: slowSimulatorTimeout)
        if let error = response.error {
            throw error
        }
        XCTAssertTrue((200..<300).contains(response.status ?? 0), "Request failed for \(path)")
        let json = try JSONSerialization.jsonObject(with: try XCTUnwrap(response.data))
        return try XCTUnwrap(json as? [String: Any])
    }

    /// Input can finish before a slow simulator's accessibility snapshot
    /// reflects it. Synchronize on the resulting value before continuing.
    private func assertAccessibleValue(
        _ element: XCUIElement,
        equals expected: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let updated = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", expected),
            object: element
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [updated], timeout: slowSimulatorTimeout),
            .completed,
            "Expected accessibility value: \(expected), got: \(String(describing: element.value))",
            file: file,
            line: line
        )
    }

    /// Attach a screenshot of the current app state to the test results.
    private func attachScreenshot(named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testMealPlanTitleStaysInlineAfterPullingDown() throws {
        try launchSignedIn()
        app.tabBars.buttons["Meal Plan"].tap()
        let bar = app.navigationBars["Meal Plan"]
        let today = bar.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: slowSimulatorTimeout))
        swipe(.towardStart)

        let title = bar.staticTexts["Meal Plan"]
        XCTAssertTrue(title.isHittable)
        let buttonFrame = today.frame
        XCTAssertTrue(
            (buttonFrame.minY...buttonFrame.maxY).contains(title.frame.midY),
            "Meal Plan should share the Today row after pulling down"
        )
    }

    func testMealPlanReturnsToTodayWhenReopeningTab() throws {
        try launchSignedIn()
        app.tabBars.buttons["Meal Plan"].tap()
        let nextWeek = app.buttons["Next Week"]
        XCTAssertTrue(nextWeek.waitForExistence(timeout: slowSimulatorTimeout))
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        let today = app.staticTexts[formatter.string(from: Date())]
        XCTAssertTrue(today.waitForExistence(timeout: slowSimulatorTimeout))
        nextWeek.tap()
        XCTAssertTrue(waitUntilNotHittable(today), "Next Week should leave today")
        app.tabBars.buttons["Recipes"].tap()
        app.tabBars.buttons["Meal Plan"].tap()
        XCTAssertTrue(today.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(today.isHittable, "Reopening the meal plan should scroll to today")
        app.tabBars.buttons["Recipes"].tap()
    }

    /// Test the recipe flow: recipe list -> recipe detail -> sheets
    func testRecipeFlow() throws {
        try launchSignedIn()

        // MARK: - Recipe List

        // Wait for recipe rows to load (requires seeded data from make seed).
        // A fresh install must first sync the full seed corpus (~475 recipes)
        // into the local cache before any rows render, and that takes well
        // over 15 seconds on CI hardware.
        let recipeCell = app.cells.firstMatch
        guard recipeCell.waitForExistence(timeout: 60) else {
            attachScreenshot(named: "02-EmptyRecipeList")
            XCTFail("Recipe list has no rows. Seed data from make seed is required for UI tests.")
            return
        }
        let filters = app.buttons["Filters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 5))
        XCTAssertTrue(filters.isHittable)
        attachScreenshot(named: "02-RecipeList")
        filters.tap()
        XCTAssertTrue(app.navigationBars["Advanced Filters"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Recipes"].waitForExistence(timeout: 5))

        let newRecipeButton = app.navigationBars.buttons["New Recipe"]
        XCTAssertTrue(newRecipeButton.isHittable, "New Recipe needs an accessible toolbar action")
        newRecipeButton.tap()
        XCTAssertTrue(app.navigationBars["New Recipe"].waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(app.buttons["Choose Photos"].isHittable)
        attachScreenshot(named: "02-NewRecipe")
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Recipes"].waitForExistence(timeout: slowSimulatorTimeout))

        // MARK: - Recipe Detail

        // Tap first recipe
        recipeCell.tap()

        // Wait for detail view to load: the back button labeled with the
        // previous screen's title only exists on the detail screen
        let backButton = app.navigationBars.buttons["Recipes"]
        XCTAssertTrue(
            backButton.waitForExistence(timeout: slowSimulatorTimeout),
            "Recipe detail view did not appear after tapping a recipe."
        )
        attachScreenshot(named: "03-RecipeDetail")

        let moreActions = app.navigationBars.buttons["More recipe actions"]
        XCTAssertTrue(moreActions.waitForExistence(timeout: slowSimulatorTimeout))
        let cook = app.buttons["Cook"]
        XCTAssertTrue(cook.waitForExistence(timeout: slowSimulatorTimeout))
        cook.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: slowSimulatorTimeout))
        app.buttons["Steps"].tap()
        app.buttons["Ingredients"].tap()
        app.buttons["Close"].tap()
        moreActions.tap()
        let editButton = app.buttons["Edit Recipe"]
        XCTAssertTrue(editButton.waitForExistence(timeout: slowSimulatorTimeout))
        editButton.tap()
        XCTAssertTrue(app.navigationBars["Edit Recipe"].waitForExistence(timeout: slowSimulatorTimeout))
        attachScreenshot(named: "04-EditRecipe")

        let ingredientField = app.textFields["Ingredient"].firstMatch
        let removeIngredient = app.buttons["Remove ingredient"].firstMatch
        for _ in 0..<8 where !removeIngredient.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.01, thenDragTo: end)
        }
        XCTAssertTrue(ingredientField.isHittable)
        XCTAssertTrue(app.textFields["Amount"].firstMatch.isHittable)
        XCTAssertTrue(app.textFields["Unit"].firstMatch.isHittable)
        XCTAssertTrue(removeIngredient.isHittable)
        XCTAssertGreaterThanOrEqual(removeIngredient.frame.height, 44)
        attachScreenshot(named: "05-IngredientEditor")
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(moreActions.waitForExistence(timeout: slowSimulatorTimeout))

        // Native sheets must expose their title and controls while keeping
        // the underlying recipe actions out of reach until dismissal.
        app.buttons["Add to Shopping List"].tap()
        let shoppingBar = app.navigationBars["Add to Shopping List"]
        XCTAssertTrue(shoppingBar.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertFalse(moreActions.isHittable)
        // Rows are grouped by shopping category, so ingredient 0 can sit in
        // a later section below the fold; use whichever row comes first.
        let ingredient = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "shopping-ingredient-"))
            .firstMatch
        XCTAssertTrue(ingredient.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertFalse(ingredient.label.isEmpty)
        assertAccessibleValue(ingredient, equals: "Selected")
        ingredient.tap()
        assertAccessibleValue(ingredient, equals: "Not selected")
        attachScreenshot(named: "06-ShoppingSheet")
        shoppingBar.buttons["Cancel"].tap()
        XCTAssertTrue(moreActions.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(moreActions.isHittable)

        app.buttons["Add to Shopping List"].tap()
        XCTAssertTrue(shoppingBar.waitForExistence(timeout: slowSimulatorTimeout))
        assertAccessibleValue(ingredient, equals: "Selected")
        shoppingBar.buttons["Cancel"].tap()
        XCTAssertTrue(moreActions.waitForExistence(timeout: slowSimulatorTimeout))

        app.buttons["Add to Meal Plan"].tap()
        let mealPlanBar = app.navigationBars["Add to Meal Plan"]
        XCTAssertTrue(mealPlanBar.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertFalse(moreActions.isHittable)
        XCTAssertTrue(mealPlanBar.buttons["Add"].isHittable)
        attachScreenshot(named: "07-MealPlanSheet")
        mealPlanBar.buttons["Cancel"].tap()
        XCTAssertTrue(moreActions.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(moreActions.isHittable)
    }

    /// iOS terminating the app in the background must not lose the user's
    /// place: relaunching restores the tab, the open recipe, its scale, and
    /// how far down it was scrolled.
    func testRelaunchAfterTerminationRestoresPlace() throws {
        try launchSignedIn()
        let recipeCell = app.cells.firstMatch
        XCTAssertTrue(recipeCell.waitForExistence(timeout: 60), "Seed data from make seed is required")
        recipeCell.tap()
        XCTAssertTrue(app.navigationBars.buttons["More recipe actions"].waitForExistence(timeout: slowSimulatorTimeout))
        let recipeTitle = app.navigationBars.firstMatch.identifier

        let doubleScale = app.buttons["2x"]
        selectScaleThenScrollPastIt(doubleScale)

        app.tabBars.buttons["Meal Plan"].tap()
        XCTAssertTrue(app.navigationBars["Meal Plan"].waitForExistence(timeout: slowSimulatorTimeout))

        terminateInBackgroundAndRelaunch()

        XCTAssertTrue(
            app.navigationBars["Meal Plan"].waitForExistence(timeout: slowSimulatorTimeout),
            "Relaunch should restore the selected tab"
        )
        attachScreenshot(named: "08-RestoredTab")
        app.tabBars.buttons["Recipes"].tap()
        XCTAssertTrue(
            app.navigationBars[recipeTitle].waitForExistence(timeout: slowSimulatorTimeout),
            "Relaunch should restore the open recipe"
        )
        XCTAssertTrue(app.navigationBars.buttons["More recipe actions"].waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(doubleScale.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(
            waitUntilNotHittable(doubleScale),
            "Relaunch should restore how far down the recipe was scrolled"
        )
        attachScreenshot(named: "09-RestoredScroll")
        scrollUntilHittable(doubleScale, toward: .towardStart)
        XCTAssertTrue(waitUntilSelected(doubleScale), "Relaunch should restore the recipe's scale")
        attachScreenshot(named: "09-RestoredRecipe")

        leaveRecipeListAsRestoredPlace()
    }

    func testRelaunchAfterTerminationRestoresShoppingListScroll() throws {
        let names = (1...25).map { String(format: "scroll item %02d", $0) }
        try launchSignedIn(shoppingItems: names)
        app.tabBars.buttons["Shopping"].tap()
        XCTAssertTrue(app.navigationBars["Shopping List"].waitForExistence(timeout: slowSimulatorTimeout))
        let field = app.textFields["Item name"]
        XCTAssertTrue(field.waitForExistence(timeout: slowSimulatorTimeout))
        let first = app.buttons[names[0]]
        XCTAssertTrue(first.waitForExistence(timeout: slowSimulatorTimeout))
        for _ in 0..<8 {
            guard first.exists && first.isHittable else { break }
            swipe(.towardEnd)
        }
        // A row under the pinned header isn't hittable, but can still be
        // partly visible and therefore the correct row to restore. Move
        // it fully offscreen before exercising the entry bar and relaunch.
        swipe(.towardEnd)
        XCTAssertFalse(first.isHittable, "25 items should be enough to scroll past the first")
        XCTAssertTrue(field.isHittable, "Adding should still be available when scrolled down")
        field.tap()
        field.typeText("Extra item")
        app.textFields["Amount (optional)"].tap()
        app.textFields["Amount (optional)"].typeText("2")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Added Extra item"].waitForExistence(timeout: 5))
        app.buttons["Hide keyboard"].tap()
        XCTAssertFalse(first.isHittable, "Adding an item should not jump to the top")
        let top = try XCTUnwrap(
            names.first { app.buttons[$0].exists && app.buttons[$0].isHittable },
            "Some of the added items should be on screen"
        )

        terminateInBackgroundAndRelaunch()

        XCTAssertTrue(
            app.navigationBars["Shopping List"].waitForExistence(timeout: slowSimulatorTimeout),
            "Relaunch should restore the shopping tab"
        )
        let restoredTop = app.buttons[top]
        XCTAssertTrue(restoredTop.waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(restoredTop.isHittable, "Relaunch should restore the topmost item in view")
        XCTAssertTrue(
            waitUntilNotHittable(first),
            "Relaunch should restore how far down the shopping list was scrolled"
        )
        attachScreenshot(named: "12-RestoredShoppingScroll")
        restoredTop.tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        let edit = app.buttons["Edit " + top]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let note = app.textFields["Note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("unsalted")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'unsalted'")).firstMatch
            .waitForExistence(timeout: 5))

        leaveRecipeListAsRestoredPlace()
    }

    /// Edits the app was terminated on are offered for resuming on the
    /// recipe's screen and come back as typed.
    func testRelaunchAfterTerminationRestoresUnsavedEdit() throws {
        try launchSignedIn()
        let recipeCell = app.cells.firstMatch
        XCTAssertTrue(recipeCell.waitForExistence(timeout: 60), "Seed data from make seed is required")
        recipeCell.tap()
        app.navigationBars.buttons["More recipe actions"].tap()
        let editButton = app.buttons["Edit Recipe"]
        XCTAssertTrue(editButton.waitForExistence(timeout: slowSimulatorTimeout))
        editButton.tap()
        XCTAssertTrue(app.navigationBars["Edit Recipe"].waitForExistence(timeout: slowSimulatorTimeout))

        let marker = " unsaved-\(Int.random(in: 1000...9999))"
        let titleField = app.textFields["Recipe title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: slowSimulatorTimeout))
        // The loaded title replaces anything typed before the recipe loads;
        // until then the field's value is its placeholder.
        XCTAssertTrue(waitUntilValue(of: titleField, isNot: "Recipe title"))
        titleField.tap()
        titleField.typeText(marker)
        XCTAssertTrue(waitUntilValue(of: titleField, contains: marker))

        terminateInBackgroundAndRelaunch()

        let resume = app.buttons["Resume Editing"]
        XCTAssertTrue(
            resume.waitForExistence(timeout: slowSimulatorTimeout),
            "Relaunch should offer to resume the unsaved edit"
        )
        attachScreenshot(named: "10-ResumeEditOffer")
        resume.tap()
        XCTAssertTrue(app.navigationBars["Edit Recipe"].waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertTrue(
            waitUntilValue(of: app.textFields["Recipe title"], contains: marker),
            "Resuming should bring back the typed title"
        )
        attachScreenshot(named: "11-ResumedEdit")

        app.navigationBars.buttons["Cancel"].tap()
        let discard = app.buttons["Discard Changes"]
        XCTAssertTrue(discard.waitForExistence(timeout: slowSimulatorTimeout))
        discard.tap()
        XCTAssertTrue(app.navigationBars.buttons["More recipe actions"].waitForExistence(timeout: slowSimulatorTimeout))
        XCTAssertFalse(resume.exists, "Discarding the resumed edit should not offer it again")

        leaveRecipeListAsRestoredPlace()
    }

    private func selectScaleThenScrollPastIt(_ scale: XCUIElement) {
        scrollUntilHittable(scale)
        scale.tap()
        XCTAssertTrue(waitUntilSelected(scale), "Tapping 2x should select it")
        for _ in 0..<8 where scale.isHittable {
            swipe(.towardEnd)
        }
        XCTAssertFalse(scale.isHittable, "The seeded recipe should be long enough to scroll past its scale")
    }

    private func waitUntilNotHittable(_ element: XCUIElement) -> Bool {
        let offScreen = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == false"),
            object: element
        )
        return XCTWaiter.wait(for: [offScreen], timeout: slowSimulatorTimeout) == .completed
    }

    /// Background first so iOS saves scene state, then kill the process the
    /// way the OS does; swiping the app away would discard the state.
    private func terminateInBackgroundAndRelaunch() {
        backgroundForSceneSave()
        app.terminate()
        // Keep the stored session: resetting auth would sign out.
        app.launchArguments = []
        app.launch()
    }

    /// Background work (sync) can keep the app from suspending, and scene
    /// state is saved on entering the background, so wait only for that.
    private func backgroundForSceneSave() {
        XCUIDevice.shared.press(.home)
        let backgrounded = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "state != %d", XCUIApplication.State.runningForeground.rawValue),
            object: app
        )
        XCTAssertEqual(XCTWaiter.wait(for: [backgrounded], timeout: slowSimulatorTimeout), .completed)
        // Give the system a moment to write the scene's state.
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "Scene state saved")], timeout: 2)
    }

    /// Scene state outlives the test, so leave the next launch on the recipe
    /// list that other tests start from.
    private func leaveRecipeListAsRestoredPlace() {
        app.tabBars.buttons["Recipes"].tap()
        let back = app.navigationBars.buttons["Recipes"]
        if back.exists { back.tap() }
        XCTAssertTrue(app.navigationBars["Recipes"].waitForExistence(timeout: slowSimulatorTimeout))
        backgroundForSceneSave()
        app.terminate()
    }

    private enum SwipeDirection {
        /// Reveal content further down.
        case towardEnd
        /// Reveal content further up.
        case towardStart
    }

    private func swipe(_ direction: SwipeDirection) {
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        switch direction {
        case .towardEnd: lower.press(forDuration: 0.01, thenDragTo: upper)
        case .towardStart: upper.press(forDuration: 0.01, thenDragTo: lower)
        }
    }

    private func scrollUntilHittable(_ element: XCUIElement, toward direction: SwipeDirection = .towardEnd) {
        XCTAssertTrue(element.waitForExistence(timeout: slowSimulatorTimeout))
        for _ in 0..<8 where !element.isHittable {
            swipe(direction)
        }
    }

    private func waitUntilSelected(_ element: XCUIElement) -> Bool {
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: element
        )
        return XCTWaiter.wait(for: [selected], timeout: slowSimulatorTimeout) == .completed
    }

    private func waitUntilValue(of element: XCUIElement, contains text: String) -> Bool {
        let matches = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", text),
            object: element
        )
        return XCTWaiter.wait(for: [matches], timeout: slowSimulatorTimeout) == .completed
    }

    private func waitUntilValue(of element: XCUIElement, isNot text: String) -> Bool {
        let matches = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", text),
            object: element
        )
        return XCTWaiter.wait(for: [matches], timeout: slowSimulatorTimeout) == .completed
    }
}

/// Carries a URLSession response out of its completion handler.
private final class HTTPResponseBox {
    var data: Data?
    var status: Int?
    var error: Error?
}
