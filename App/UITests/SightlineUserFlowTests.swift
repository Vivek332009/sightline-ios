import XCTest

/// Simulates a real first-time user tapping through Sightline's core camera flows.
@MainActor
final class SightlineUserFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest-reset-defaults"]
        addUIInterruptionMonitor(withDescription: "System Permissions") { alert in
            for title in ["Allow", "Allow Full Access", "OK"] {
                let button = alert.buttons[title]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }
        app.launch()
    }

    func testUserWalkthroughCoreControlsAndSheets() throws {
        // Wait for cold-launch splash animation to reveal main camera chrome
        let aspectButton = app.buttons["aspect_ratio_button"]
        XCTAssertTrue(aspectButton.waitForExistence(timeout: 6), "Main camera bar should appear after launch splash")

        // 1. Open Aspect Ratio popover and select 4:5 -> 1:1 -> 9:16 -> 3:4
        XCTAssertEqual(aspectButton.value as? String, "3:4")
        for label in ["4:5", "1:1", "9:16", "3:4"] {
            aspectButton.tap()
            let option = app.buttons["Aspect \(label)"]
            XCTAssertTrue(option.waitForExistence(timeout: 2))
            option.tap()
            XCTAssertEqual(aspectButton.value as? String, label)
        }

        // 2. Toggle Timer and Photo Count independently
        let timerButton = app.buttons["timer_session_button"]
        XCTAssertTrue(timerButton.waitForExistence(timeout: 2))
        XCTAssertEqual(timerButton.value as? String, "Off")
        timerButton.tap()
        XCTAssertEqual(timerButton.value as? String, "3 seconds")
        timerButton.tap()
        XCTAssertEqual(timerButton.value as? String, "5 seconds")
        timerButton.tap()
        XCTAssertEqual(timerButton.value as? String, "10 seconds")
        timerButton.tap()
        XCTAssertEqual(timerButton.value as? String, "Off")

        let burstButton = app.buttons["burst_count_button"]
        XCTAssertTrue(burstButton.waitForExistence(timeout: 2))
        XCTAssertEqual(burstButton.value as? String, "Single shot")
        burstButton.tap()
        XCTAssertEqual(burstButton.value as? String, "3 shots")
        burstButton.tap()
        XCTAssertEqual(burstButton.value as? String, "5 shots")
        burstButton.tap()
        XCTAssertEqual(burstButton.value as? String, "Single shot")

        // 3. Toggle Glow fill light on and verify dismiss removes GLOW bar
        let glowButton = app.buttons["glow_fill_button"]
        XCTAssertTrue(glowButton.waitForExistence(timeout: 2))
        glowButton.tap()
        let glowTitle = app.staticTexts["GLOW"]
        XCTAssertTrue(glowTitle.waitForExistence(timeout: 2))
        let glowClose = app.buttons["glow_fill_close"]
        XCTAssertTrue(glowClose.waitForExistence(timeout: 2))
        glowClose.tap()
        waitUntilNonExistent(glowTitle, timeout: 2)
        XCTAssertTrue(glowButton.waitForExistence(timeout: 2))
        XCTAssertEqual(glowButton.value as? String, "Off")

        // 4. Open Film Looks popover, select Warm Gold and Tokyo Night, verify value update, and dismiss
        let filmButton = app.buttons["film_looks_button"]
        XCTAssertTrue(filmButton.waitForExistence(timeout: 2))
        filmButton.tap()
        let filmTitle = app.staticTexts["Film Look"]
        XCTAssertTrue(filmTitle.waitForExistence(timeout: 2))
        let warmGoldButton = app.buttons["Warm Gold"]
        XCTAssertTrue(warmGoldButton.waitForExistence(timeout: 2))
        warmGoldButton.tap()
        XCTAssertEqual(filmButton.value as? String, "Warm Gold")
        let tokyoNightButton = app.buttons["Tokyo Night"]
        XCTAssertTrue(tokyoNightButton.waitForExistence(timeout: 2))
        tokyoNightButton.tap()
        XCTAssertEqual(filmButton.value as? String, "Tokyo Night")
        let dismissFilm = app.buttons["dismiss_film_popover"]
        XCTAssertTrue(dismissFilm.waitForExistence(timeout: 2))
        dismissFilm.tap()
        waitUntilNonExistent(filmTitle, timeout: 2)

        // 5. Open Gallery viewer from bottom-left thumbnail & close cleanly
        let galleryThumb = app.buttons["gallery_thumb_button"]
        XCTAssertTrue(galleryThumb.waitForExistence(timeout: 2))
        galleryThumb.tap()
        let doneButton = app.buttons["Done"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 4))
        doneButton.tap()
        waitUntilNonExistent(doneButton, timeout: 3)

        // 6. Open Sightline Settings sheet, toggle Pro HUD, dismiss, and verify AUTO telemetry pill
        let optionsMenu = app.buttons["camera_options_menu"]
        waitUntilHittable(optionsMenu, timeout: 4)
        optionsMenu.tap()
        let settingsTitle = app.navigationBars["Settings"]
        XCTAssertTrue(settingsTitle.waitForExistence(timeout: 3))
        let proHudSwitch = app.switches["Pro HUD & Histogram"]
        XCTAssertTrue(proHudSwitch.waitForExistence(timeout: 2))
        proHudSwitch.tap()
        let dismissOptions = app.buttons["Dismiss Studio Options"]
        XCTAssertTrue(dismissOptions.waitForExistence(timeout: 2))
        dismissOptions.tap()
        waitUntilNonExistent(settingsTitle, timeout: 3)
        let proAutoButton = app.buttons["AUTO"]
        XCTAssertTrue(proAutoButton.waitForExistence(timeout: 2))
        XCTAssertTrue(aspectButton.waitForExistence(timeout: 3))
    }

    private func waitUntilNonExistent(_ element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, "Expected \(element) to disappear")
    }

    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "exists == true AND hittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, "Expected \(element) to become hittable")
    }
}
