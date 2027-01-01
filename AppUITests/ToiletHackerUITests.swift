import XCTest

final class ToiletHackerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testScrollStoryTapLargeFaviconsAndShortPullSwipes() {
        let app = XCUIApplication()
        app.launch()

        let feedTab = app.tabBars.buttons["Feed"]
        XCTAssertTrue(feedTab.waitForExistence(timeout: 15))

        let firstStory = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'story-primary-'")
        ).firstMatch
        XCTAssertTrue(firstStory.waitForExistence(timeout: 15))

        // 1. Verify Feed scrolling works smoothly with nativeApolloSwipe attached
        let feedBefore = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'story-primary-'")
        ).allElementsBoundByIndex.prefix(4).map(\.identifier)
        app.swipeUp()
        sleep(1)
        let feedAfter = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'story-primary-'")
        ).allElementsBoundByIndex.prefix(4).map(\.identifier)
        XCTAssertNotEqual(feedBefore, feedAfter, "Feed list must scroll smoothly")
        app.swipeDown()
        sleep(1)

        // 2. Verify dedicated Profile and Settings tabs exist cleanly
        XCTAssertTrue(app.tabBars.buttons["Profile"].exists, "Dedicated Profile tab must exist")
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists, "Dedicated Settings tab must exist")

        // Switch Story Tap Action -> Open Discussion inside Settings tab
        app.tabBars.buttons["Settings"].tap()
        let readingRow = app.staticTexts["Reading & Navigation"]
        XCTAssertTrue(readingRow.waitForExistence(timeout: 5))
        readingRow.tap()

        let openDiscussionBtn = app.buttons["Open Discussion"]
        XCTAssertTrue(openDiscussionBtn.waitForExistence(timeout: 5))
        openDiscussionBtn.tap()
        sleep(1)

        // 3. Return to Feed and tap story headline -> MUST open ThreadView
        feedTab.tap()
        sleep(1)
        let storyTitleBtn = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'story-primary-'")
        ).firstMatch
        XCTAssertTrue(storyTitleBtn.waitForExistence(timeout: 5))
        storyTitleBtn.tap()
        sleep(3)

        XCTAssertTrue(app.buttons["Search in thread"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.tabBars.buttons["Feed"].exists, "Bottom tab bar must remain visible")

        // 4. Verify comment scrolling works smoothly
        let beforeCells = app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label)
        app.swipeUp()
        app.swipeUp()
        sleep(1)
        let afterCells = app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label)
        XCTAssertNotEqual(beforeCells, afterCells, "Comments must scroll smoothly")

        // 5. Collapse the first comment and capture symmetric padding screenshot, then test short-pull swipe
        let firstCommentAuthor = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.34))
        firstCommentAuthor.tap()
        sleep(1)
        captureScreenshot(app: app, named: "v109-symmetric-comment-padding")

        // Verify short-pull (~20% width, ~80 pt) right swipe on a comment immediately triggers Upvote
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.50))
        let shortEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.44, dy: 0.50))
        start.press(forDuration: 0.02, thenDragTo: shortEnd)
        sleep(1)
        let authSheetAppeared = app.buttons["Cancel"].waitForExistence(timeout: 4)
        XCTAssertTrue(
            authSheetAppeared,
            "Short ~20% right swipe on a comment must immediately trigger Upvote without dragging 50%"
        )
        if authSheetAppeared {
            app.buttons["Cancel"].tap()
            sleep(1)
        }

        // 6. Verify Apollo-style anchored comment pull-down menu opens on tapping `•••`
        let optionsBtn = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'comment-options-'")
        ).firstMatch
        XCTAssertTrue(optionsBtn.waitForExistence(timeout: 5), "Comment ••• options button must exist")
        optionsBtn.tap()
        sleep(1)
        let selectTextItem = app.buttons["Select Text"]
        XCTAssertTrue(
            selectTextItem.waitForExistence(timeout: 5),
            "Anchored Apollo-style pull-down menu must show Select Text action"
        )
        XCTAssertTrue(app.buttons["Collapse to Top"].exists, "Menu must show Collapse to Top")
        captureScreenshot(app: app, named: "v109-apollo-comment-menu")
    }

    @MainActor
    func testLiveWidgetGalleryAndHomeScreen() {
        XCUIDevice.shared.press(.home)
        sleep(1)
        XCUIDevice.shared.press(.home)
        sleep(1)

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.activate()
        sleep(1)

        // Dismiss any leftover gallery sheet or edit mode
        let closeBtn = springboard.buttons["Close"]
        if closeBtn.exists {
            closeBtn.tap()
            sleep(1)
        }
        let existingDone = springboard.buttons["Done"]
        if existingDone.exists {
            existingDone.tap()
            sleep(1)
        }

        // Enter Home Screen edit mode by long-pressing empty wallpaper area
        let wallpaperPoint = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        wallpaperPoint.press(forDuration: 1.5)
        sleep(1)

        // Tap "Edit" button (iOS 18+/26+) or "+" button
        let editBtn = springboard.buttons["Edit"]
        if editBtn.waitForExistence(timeout: 3) {
            editBtn.tap()
            sleep(1)
            let addWidgetMenu = springboard.buttons["Add Widget"]
            if addWidgetMenu.waitForExistence(timeout: 3) {
                addWidgetMenu.tap()
            }
        } else {
            let plusBtn = springboard.buttons["Add Widget"]
            if plusBtn.waitForExistence(timeout: 3) {
                plusBtn.tap()
            }
        }
        sleep(1)

        // Search for Toilet Hacker in Widget Gallery
        let searchField = springboard.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5), "Widget Gallery search field must appear")
        searchField.tap()
        searchField.typeText("Toilet Hacker")
        sleep(1)

        let thRow = springboard.cells.containing(
            NSPredicate(format: "label CONTAINS[c] 'Toilet Hacker'")
        ).firstMatch
        XCTAssertTrue(thRow.waitForExistence(timeout: 5), "Toilet Hacker must appear in Widget Gallery")
        thRow.tap()
        sleep(2)
        captureScreenshot(app: springboard, named: "v109-widget-gallery-medium")

        // Swipe left inside Widget Gallery to verify Large size
        springboard.swipeLeft()
        sleep(1)
        captureScreenshot(app: springboard, named: "v109-widget-gallery-large")

        // Swipe back to Medium and add it to the Home Screen
        springboard.swipeRight()
        sleep(1)
        let addBtn = springboard.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'Add Widget'")
        ).firstMatch
        XCTAssertTrue(addBtn.waitForExistence(timeout: 5), "Add Widget button must exist")
        addBtn.tap()
        sleep(2)

        let doneBtn = springboard.buttons["Done"]
        if doneBtn.waitForExistence(timeout: 3) {
            doneBtn.tap()
        }
        // Wait for WidgetKit timeline to fetch real live Hacker News stories
        sleep(5)
        captureScreenshot(app: springboard, named: "v109-widget-homescreen-live")
    }

    @MainActor
    func testCaptureMarketingScreenshots() {
        let app = XCUIApplication()
        app.launchArguments = ["--screenshot-demo-stats"]
        app.launch()

        let feedTab = app.tabBars.buttons["Feed"]
        XCTAssertTrue(feedTab.waitForExistence(timeout: 15))
        let firstStory = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'story-primary-'")
        ).firstMatch
        XCTAssertTrue(firstStory.waitForExistence(timeout: 15))
        sleep(2)

        // 1. Editorial Feed
        captureScreenshot(app: app, named: "feed")

        // 2. Open a rich discussion (tap the comments pill on the 2nd story for featured image + deep thread)
        let commentPills = app.buttons.matching(
            NSPredicate(format: "label ENDSWITH 'comments'")
        )
        let targetPill = commentPills.count > 1 ? commentPills.element(boundBy: 1) : commentPills.firstMatch
        XCTAssertTrue(targetPill.waitForExistence(timeout: 8))
        targetPill.tap()
        sleep(4)
        captureScreenshot(app: app, named: "comments")

        // 3. Scroll slightly down for sticky toolbar + open anchored ••• comment menu
        app.swipeUp()
        sleep(1)
        let optionsBtn = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'comment-options-'")
        ).firstMatch
        if optionsBtn.waitForExistence(timeout: 5) {
            optionsBtn.tap()
            sleep(1)
        }
        captureScreenshot(app: app, named: "comment-menu")

        // Dismiss menu if open
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.25)).tap()
        sleep(1)

        // 4. Search with ergonomic 44pt filter bar & quick filters
        app.tabBars.buttons["Search"].tap()
        sleep(1)
        captureScreenshot(app: app, named: "search")

        // 5. Profile tab showing Account card + Reading Stats summary & quick teaser
        app.tabBars.buttons["Profile"].tap()
        let karmaFarmer = app.staticTexts["Karma Farmer"]
        XCTAssertTrue(karmaFarmer.waitForExistence(timeout: 5))
        sleep(1)
        captureScreenshot(app: app, named: "profile")

        // 6. Full Gamified Reading Stats dashboard
        karmaFarmer.tap()
        let distanceEquivalents = app.staticTexts["Distance Equivalents"]
        XCTAssertTrue(distanceEquivalents.waitForExistence(timeout: 5))
        sleep(1)
        captureScreenshot(app: app, named: "stats")

        // 7. Settings overview (5 preference groups including App Icon & iCloud Sync)
        app.tabBars.buttons["Settings"].tap()
        let appIconRow = app.staticTexts["App Icon"]
        XCTAssertTrue(appIconRow.waitForExistence(timeout: 5))
        sleep(1)
        captureScreenshot(app: app, named: "settings-overview")

        // 8. Redesigned full-width App Icon picker (9 Light/Dark/Tinted icons)
        appIconRow.tap()
        let codeRoll = app.buttons["app-icon-codeRoll"]
        XCTAssertTrue(codeRoll.waitForExistence(timeout: 5))
        sleep(1)
        captureScreenshot(app: app, named: "app-icons")

        // 9. Appearance (Live Preview, Story Style, Surface, Accents)
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        if backButton.waitForExistence(timeout: 3) {
            backButton.tap()
            sleep(1)
        }
        let appearanceRow = app.staticTexts["Appearance"]
        XCTAssertTrue(appearanceRow.waitForExistence(timeout: 5))
        appearanceRow.tap()
        sleep(1)
        captureScreenshot(app: app, named: "appearance-preview")
    }

    @MainActor
    func testAppIconSelectionAndResetToDefault() {
        let app = XCUIApplication()
        app.launch()

        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 15))
        settingsTab.tap()

        let appIconRow = app.staticTexts["App Icon"]
        XCTAssertTrue(appIconRow.waitForExistence(timeout: 5))
        appIconRow.tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func dismissIconAlertIfPresent() {
            let okButton = springboard.alerts.buttons["OK"]
            if okButton.waitForExistence(timeout: 3) {
                okButton.tap()
            }
        }

        let codeRoll = app.buttons["app-icon-codeRoll"]
        let darkRoll = app.buttons["app-icon-darkRoll"]
        let stallHacker = app.buttons["app-icon-stallHacker"]
        XCTAssertTrue(darkRoll.waitForExistence(timeout: 5))

        func waitSelected(_ button: XCUIElement, message: String) {
            let predicate = NSPredicate(format: "isSelected == true")
            let exp = XCTNSPredicateExpectation(predicate: predicate, object: button)
            let result = XCTWaiter.wait(for: [exp], timeout: 5.0)
            if result != .completed {
                captureScreenshot(app: app, named: "icon-fail-\(button.identifier)")
                XCTFail("\(message) (value: \(String(describing: button.value)))")
            }
        }

        darkRoll.tap()
        dismissIconAlertIfPresent()
        waitSelected(darkRoll, message: "Dark Roll must be selected after tapping it")
        XCTAssertFalse(codeRoll.isSelected, "Code Roll must no longer be selected")
        captureScreenshot(app: app, named: "icon-selected-darkRoll")

        stallHacker.tap()
        dismissIconAlertIfPresent()
        waitSelected(stallHacker, message: "Stall Hacker must be selected after tapping it")
        XCTAssertFalse(darkRoll.isSelected, "Dark Roll must no longer be selected")
        captureScreenshot(app: app, named: "icon-selected-stallHacker")

        codeRoll.tap()
        dismissIconAlertIfPresent()
        waitSelected(codeRoll, message: "Code Roll must be selected after resetting to default")
        XCTAssertFalse(stallHacker.isSelected, "Stall Hacker must no longer be selected")
        captureScreenshot(app: app, named: "icon-selected-codeRoll")
    }

    @MainActor
    func testThemeGallerySelectionAndPreview() {
        let app = XCUIApplication()
        app.launch()

        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 15))
        settingsTab.tap()

        let appearanceRow = app.staticTexts["Appearance"]
        XCTAssertTrue(appearanceRow.waitForExistence(timeout: 5))
        appearanceRow.tap()

        let darkThemeRow = app.staticTexts["Dark Theme"]
        XCTAssertTrue(darkThemeRow.waitForExistence(timeout: 5))
        darkThemeRow.tap()

        let dracula = app.buttons["theme-card-dracula"]
        XCTAssertTrue(dracula.waitForExistence(timeout: 5))
        dracula.tap()
        sleep(1)
        captureScreenshot(app: app, named: "theme-gallery-dracula")
        XCTAssertTrue(dracula.isSelected, "Dracula theme must be selected")
    }

    @MainActor
    private func captureScreenshot(app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
