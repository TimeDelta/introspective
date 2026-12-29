//
//  UITest.swift
//  IntrospectiveUITests
//
//  Created by Bryan Nova on 6/28/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import XCTest
import UIKit
import SwiftDate

class UITest: XCTestCase {

	// MARK: - Set up / tear down

	private var application: XCUIApplication!
	private var hasLaunched = false
	private var launchWindowFrame: CGRect?
	private var launchRecordTabFrame: CGRect?
	// The UI runner's UIScreen can be a 320-by-480 placeholder. Capture the
	// simulator display's real pixels once; these portrait scenarios never rotate.
	private static let displayPixelSize: CGSize? = {
		guard let image = XCUIScreen.main.screenshot().image.cgImage else { return nil }
		return CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
	}()
	final var app: XCUIApplication {
		if !hasLaunched { launchApp() }
		return application
	}

	override func setUp() {
		super.setUp()
		continueAfterFailure = false
		application = XCUIApplication()
		application.launchArguments.append("--ui-testing")
		hasLaunched = false
		launchWindowFrame = nil
		launchRecordTabFrame = nil
	}

	/// Each case still launches once into its own clean SQLite database. A test can
	/// supply its starting records before the first UI interaction triggers launch.
	final func launchApp(fixtures: UITestFixtures = UITestFixtures(), file: StaticString = #file, line: UInt = #line) {
		guard !hasLaunched else {
			XCTFail("Fixtures must be configured before the first UI interaction", file: file, line: line)
			return
		}
		do {
			application.launchEnvironment[UITestFixtures.environmentKey] = try fixtures.encoded()
		} catch {
			XCTFail("Could not encode UI fixtures: \(error)", file: file, line: line)
			return
		}
		let traceID = UUID().uuidString
		application.launchEnvironment[UILaunchProfile.traceEnvironmentKey] = traceID
		let launchStarted = ProcessInfo.processInfo.systemUptime
		application.launch()
		let launchEnded = ProcessInfo.processInfo.systemUptime
		hasLaunched = true
		print("CI_UI_LAUNCH_SECONDS \(launchEnded - launchStarted)")
		print("CI_UI_LAUNCH_TRACE {\"schema\":1,\"traceID\":\"\(traceID)\",\"startUptime\":\(launchStarted),\"endUptime\":\(launchEnded)}")
		guard prepareLaunchedApplication(file: file, line: line) else { return }
		openInitialScreen()
	}

	/// XCTest can report foreground state while SpringBoard is still visible and
	/// expose tab frames at one third of their real size. Correct that startup
	/// focus once, before navigation, without launching another process or reseeding.
	private func prepareLaunchedApplication(file: StaticString, line: UInt) -> Bool {
		switch application.state {
		case .runningForeground, .runningBackground, .runningBackgroundSuspended:
			break
		case .notRunning, .unknown:
			attachLaunchDiagnostics()
			XCTFail("Application is not running after launch; refusing to activate a new process", file: file, line: line)
			return false
		@unknown default:
			attachLaunchDiagnostics()
			XCTFail("Application has an unknown state after launch", file: file, line: line)
			return false
		}
		let window = application.windows.firstMatch
		let record = application.tabBars.buttons["Record"]
		guard let displayPixels = UITest.displayPixelSize else {
			attachLaunchDiagnostics()
			XCTFail("Could not determine the simulator display's pixel dimensions", file: file, line: line)
			return false
		}
		// CI uses portrait iPhones with a 2x or 3x backing scale. Match their real
		// display pixels to window points; a 32-by-16 tab is an unusable snapshot.
		let ready = NSPredicate { _, _ in
			guard self.application.state == .runningForeground, window.exists, record.exists else { return false }
			let windowFrame = window.frame, tabFrame = record.frame
			self.launchWindowFrame = windowFrame
			self.launchRecordTabFrame = tabFrame
			guard UITestLaunchGeometry.isUsable(displayPixels: displayPixels, window: windowFrame, recordTab: tabFrame) else { return false }
			return record.isHittable
		}
		if ready.evaluate(with: application) { return true }
		// A foreground-state report alone cannot establish focus. Leave the app
		// once so activation is a real foreground transition, rather than a no-op.
		// This is startup preparation; no scenario input has been sent yet.
		XCUIDevice.shared.press(.home)
		let state = application.state
		guard state == .runningForeground || state == .runningBackground || state == .runningBackgroundSuspended else {
			attachLaunchDiagnostics()
			XCTFail("Application stopped during startup focus preparation; refusing to relaunch", file: file, line: line)
			return false
		}
		application.activate()
		let deadline = ProcessInfo.processInfo.systemUptime + 5
		if ready.evaluate(with: application) { return true }
		let remaining = deadline - ProcessInfo.processInfo.systemUptime
		if remaining > 0 {
			let expectation = XCTNSPredicateExpectation(predicate: ready, object: application)
			if XCTWaiter.wait(for: [expectation], timeout: remaining) == .completed { return true }
		}
		attachLaunchDiagnostics()
		XCTFail("Application did not expose a full-screen window and reachable Record tab after activation", file: file, line: line)
		return false
	}

	private func attachLaunchDiagnostics() {
		let state = application.state
		let summary = XCTAttachment(string: "Application state: \(state.rawValue); display pixels: \(String(describing: UITest.displayPixelSize)); last window: \(String(describing: launchWindowFrame)); last Record tab: \(String(describing: launchRecordTabFrame))")
		summary.name = "Application launch state"
		summary.lifetime = .keepAlways
		add(summary)
		// Capture the actual display, including SpringBoard when the app's own
		// accessibility hierarchy incorrectly appears ready for interaction.
		let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
		screenshot.name = "Display after application launch"
		screenshot.lifetime = .keepAlways
		add(screenshot)
		if state == .runningForeground || state == .runningBackground || state == .runningBackgroundSuspended {
			let hierarchy = XCTAttachment(string: application.debugDescription)
			hierarchy.name = "Application launch accessibility hierarchy"
			hierarchy.lifetime = .keepAlways
			add(hierarchy)
		}
	}

	/// Override navigation, rather than setUp(), to allow pre-launch fixture setup.
	func openInitialScreen() {}

	final func seed(activityDefinitions: [ActivityDefinition] = [], activities: [UITestFixtures.Activity] = [],
		medications: [Medication] = [], doses: [UITestFixtures.Dose] = [], moods: [Mood] = [],
		file: StaticString = #file, line: UInt = #line) {
		launchApp(fixtures: UITestFixtures(activityDefinitions: activityDefinitions, activities: activities,
			medications: medications, doses: doses, moods: moods), file: file, line: line)
	}

	// MARK: - Instructions Helpers

	enum InstructionScreen: Hashable {
		case query, activities, medications, date
	}

	// The app persists tutorial completion across launch(), even though each case
	// gets a fresh database. Check each context once even if a previous runner
	// already dismissed it; workers use isolated app containers and runner processes.
	private static var checkedInstructionScreens = Set<InstructionScreen>()

	final func skipInstructionsIfPresent(_ screen: InstructionScreen) {
		let skipInstructionsButton = app.buttons["skip instructions"]
		var present = skipInstructionsButton.exists
		if !present && !UITest.checkedInstructionScreens.contains(screen) {
			let waitStarted = ProcessInfo.processInfo.systemUptime
			present = skipInstructionsButton.waitForExistence(timeout: 1)
			print("CI_UI_INSTRUCTION_WAIT_SECONDS \(ProcessInfo.processInfo.systemUptime - waitStarted)")
		}
		UITest.checkedInstructionScreens.insert(screen)
		if present {
			skipInstructionsButton.tap()
		}
	}

	// MARK: - Generic UI Helpers

	@discardableResult
	final func waitForElement(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
		// XCTest polls after a delay even when the control is already on screen.
		// Keep the full wait available for controls that are still loading.
		return element.exists || element.waitForExistence(timeout: timeout)
	}

	/// `isHittable` records a test failure ("Failed to determine hittability ... Activation point invalid"), rather than
	/// returning false, when an element exists but its frame is empty or off the window, as a tab is during launch
	/// or a table's reorder control is while edit mode animates in. Read the frame first, so that such an element
	/// counts as not yet hittable.
	final func isReachable(_ element: XCUIElement) -> Bool {
		guard element.exists else { return false }
		let frame = element.frame
		guard !frame.isNull, !frame.isInfinite, frame.width >= 1, frame.height >= 1 else { return false }
		let window = app.windows.firstMatch
		if window.exists {
			let windowFrame = window.frame
			guard frame.intersection(windowFrame).width >= 1, frame.intersection(windowFrame).height >= 1 else { return false }
		}
		return element.isHittable
	}

	final func waitForHittableElement(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
		let hittable = NSPredicate { _, _ in self.isReachable(element) }
		if hittable.evaluate(with: element) { return true }
		let expectation = XCTNSPredicateExpectation(predicate: hittable, object: element)
		_ = XCTWaiter.wait(for: [expectation], timeout: timeout)
		return hittable.evaluate(with: element)
	}

	final func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
		guard element.exists else { return true }
		let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
		_ = XCTWaiter.wait(for: [expectation], timeout: timeout)
		return !element.exists
	}

	final func waitForValue(_ value: String, of element: XCUIElement, timeout: TimeInterval = 5,
		file: StaticString = #file, line: UInt = #line) {
		let predicate = NSPredicate(format: "exists == true AND value == %@", value)
		if !predicate.evaluate(with: element) {
			let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
			XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed,
				"Expected value \(value), got \(element.value ?? "missing")", file: file, line: line)
		}
	}

	final func waitForCount(_ count: Int, in elements: XCUIElementQuery, timeout: TimeInterval = 5,
		file: StaticString = #file, line: UInt = #line) {
		if elements.count != count {
			let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in elements.count == count }, object: nil)
			XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed,
				"Expected \(count) elements, got \(elements.count)", file: file, line: line)
		}
	}

	final func tapCoordinate(x: Double, y: Double) {
		let normalized = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
		let coordinate = normalized.withOffset(CGVector(dx: x, dy: y))
		coordinate.tap()
	}

	final func tapIfExists(_ element: XCUIElement) {
		if element.exists {
			element.tap()
		}
	}

	// MARK: - Go To Screen Helpers

	final func openActivitiesScreen() {
		goToTabIfNotSelected("Record")
		if !app.tables["recordActivities"].exists {
			guard tapRecordRow("Activities") else { return }
		}
		skipInstructionsIfPresent(.activities)
		XCTAssertTrue(waitForElement(app.tables["recordActivities"]), "Activity list did not appear")
	}

	final func openMedicationsScreen() {
		goToTabIfNotSelected("Record")
		if !app.tables["recordMedications"].exists {
			guard tapRecordRow("Medications") else { return }
		}
		skipInstructionsIfPresent(.medications)
		XCTAssertTrue(waitForElement(app.tables["recordMedications"]), "Medication list did not appear")
	}

	private func tapRecordRow(_ title: String) -> Bool {
		let row = app.tables.cells.containing(.staticText, identifier: title).firstMatch
		guard waitForElement(row) else {
			XCTFail("Record row did not appear: \(title)")
			return false
		}
		// The Activities row can sit below the mood/pain/fatigue controls.
		// Tapping its off-screen label produced a (-1, -1) hit point in CI.
		for _ in 0..<3 {
			if isReachable(row) { break }
			app.tables.firstMatch.swipeUp()
		}
		guard isReachable(row) else {
			XCTFail("Record row could not be scrolled into view: \(title)")
			return false
		}
		row.tap()
		return true
	}

	final func goToQueryScreen() {
		guard goToTabIfNotSelected("Explore") else { return }
		// Select the collection cell, which owns the storyboard navigation,
		// rather than its noninteractive 15-point-high caption at the bottom.
		let query = app.collectionViews.cells.containing(.staticText, identifier: "Query").firstMatch
		guard waitForHittableElement(query) else {
			captureQueryNavigationFailure()
			XCTFail("Explore's Query destination did not become reachable")
			return
		}
		query.tap()
		skipInstructionsIfPresent(.query)
		let builderAppeared = waitForElement(app.tables["queryBuilder"])
		if !builderAppeared { captureQueryNavigationFailure() }
		XCTAssertTrue(builderAppeared, "Query builder did not appear")
	}

	private func captureQueryNavigationFailure() {
		let hierarchy = XCTAttachment(string: app.debugDescription)
		hierarchy.name = "Query navigation hierarchy"
		hierarchy.lifetime = .keepAlways
		add(hierarchy)
		let screenshot = XCTAttachment(screenshot: app.screenshot())
		screenshot.name = "Query navigation screen"
		screenshot.lifetime = .keepAlways
		add(screenshot)
	}

	@discardableResult
	final func goToTabIfNotSelected(_ tabName: String, file: StaticString = #file, line: UInt = #line) -> Bool {
		let tab = app.tabBars.buttons[tabName]
		// A launch can expose the tab's accessibility element before UIKit can
		// hit it. Tapping then produces (-1, -1) and leaves the previous tab open.
		guard waitForHittableElement(tab) else {
			XCTFail("Tab did not become reachable: \(tabName)", file: file, line: line)
			return false
		}
		if !tab.isSelected { tab.tap() }
		let selected = NSPredicate { _, _ in tab.exists && tab.isSelected }
		func waitForSelection() {
			guard !selected.evaluate(with: tab) else { return }
			let expectation = XCTNSPredicateExpectation(predicate: selected, object: tab)
			_ = XCTWaiter.wait(for: [expectation], timeout: 5)
		}
		waitForSelection()
		// The same launch race can drop a tap that XCTest reported as sent, leaving the tab reachable but not
		// selected. Tap that tab once more; a tab that ignores two taps still fails below.
		if !selected.evaluate(with: tab), waitForHittableElement(tab, timeout: 1) {
			tab.tap()
			waitForSelection()
		}
		guard selected.evaluate(with: tab) else {
			XCTFail("Tab was not selected after its tap: \(tabName)", file: file, line: line)
			return false
		}
		return true
	}

	// MARK: - Picker Helpers

	final func setPicker(_ pickerQueryText: String? = nil, to value: String, changeCase: Bool = true) {
		let pickers = app.pickers
		var value = value
		if changeCase {
			value = value.localizedCapitalized
		}
		if let pickerQueryText = pickerQueryText {
			let pickerWheels = pickers[pickerQueryText].pickerWheels.allElementsBoundByIndex
			if pickerWheels.count < 1 {
				XCTFail("No pickers matching given query text found")
			} else {
				pickerWheels[0].adjust(toPickerWheelValue: value)
			}
		} else {
			let pickerWheels = pickers.pickerWheels.allElementsBoundByIndex
			if pickerWheels.count < 1 {
				XCTFail("No pickers detected")
			} else {
				pickerWheels[0].adjust(toPickerWheelValue: value)
			}
		}
	}

	final func setDatePicker(_ queryString: String? = nil, to date: Date) {
		skipInstructionsIfPresent(.date)
		// UIKit exposes date-and-time wheels without a DatePicker ancestor on some
		// simulator versions. Keep named range pickers scoped by identifier regardless
		// of their accessibility element type; the single-picker editor needs no scope.
		let datePickerWheels: XCUIElementQuery
		if let identifier = queryString {
			datePickerWheels = app.descendants(matching: .any).matching(identifier: identifier).firstMatch.pickerWheels
		} else {
			let scopedWheels = app.datePickers.firstMatch.pickerWheels
			// Attribute editors also contain ordinary wheels behind the date modal.
			// Prefer the DatePicker scope whenever UIKit exposes it.
			datePickerWheels = scopedWheels.firstMatch.exists ? scopedWheels : app.pickerWheels
		}
		guard waitForElement(datePickerWheels.firstMatch) else {
			let hierarchy = XCTAttachment(string: app.debugDescription)
			hierarchy.name = "Missing date picker accessibility hierarchy"
			hierarchy.lifetime = .keepAlways
			add(hierarchy)
			XCTFail("Date picker wheels did not appear")
			return
		}
		guard [3, 4].contains(datePickerWheels.count) else {
			XCTFail("Unexpected date picker wheel count: \(datePickerWheels.count)")
			return
		}
		let dateStrings = convertDateToStringComponents(date)
		if datePickerWheels.count == 3 { // date only
			// changing the order of these can break things when the date picker has a min / max date. make sure to run all UI tests if doing so
			datePickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: dateStrings[.year]!)
			datePickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: dateStrings[.month]!)
			datePickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: dateStrings[.day]!)
		} else { // date and time
			let formatter = DateFormatter()
			formatter.dateFormat = "MMM d"
			let monthAndDayText = formatter.string(from: date)
			formatter.dateFormat = "MMM"
			let monthText = formatter.string(from: date)
			var hourText = dateStrings[.hour]!
			let hour = Int(hourText)!
			hourText = String(hour % 12 == 0 ? 12 : hour % 12)
			let dayWheel = datePickerWheels.element(boundBy: 0)
			dayWheel.adjust(toPickerWheelValue: monthAndDayText)
			// Choose AM/PM before the hour. A valid morning target can otherwise
			// be clamped as a future evening time by a maximum-date constraint.
			datePickerWheels.element(boundBy: 3).adjust(toPickerWheelValue: dateStrings[.timeZone]!)
			datePickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: hourText)
			datePickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: dateStrings[.minute]!)
			// The hour wheel carries AM/PM when scrolling across 12 (for example,
			// 1 AM -> 12 selects noon). Keep the initial period selection above
			// for constrained dates, then correct any carry after setting the time.
			let periodWheel = datePickerWheels.element(boundBy: 3)
			if !(periodWheel.value as? String ?? "").localizedCaseInsensitiveContains(dateStrings[.timeZone]!) {
				periodWheel.adjust(toPickerWheelValue: dateStrings[.timeZone]!)
			}
			// Wheel scrolling can carry the date across midnight while changing
			// the hour or AM/PM. Finish on the requested calendar day, after time
			// changes, and check every selected component before allowing Save.
			let numbers: (String) -> [Int] = { value in
				value.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
			}
			let matchesDay: (String) -> Bool = { value in
				let calendar = Calendar.autoupdatingCurrent
				switch value.lowercased() {
				case "today": return calendar.isDateInToday(date)
				case "yesterday": return calendar.isDateInYesterday(date)
				case "tomorrow": return calendar.isDateInTomorrow(date)
				default:
					return value.localizedCaseInsensitiveContains(monthText) && numbers(value).contains(Int(dateStrings[.day]!)!)
				}
			}
			if !matchesDay(dayWheel.value as? String ?? "") {
				dayWheel.adjust(toPickerWheelValue: monthAndDayText)
			}
			let selected = datePickerWheels.allElementsBoundByIndex.map { $0.value as? String ?? "" }
			print("CI_UI_DATE_SELECTION expected=\(date) wheels=\(selected)")
			guard selected.count == 4 else {
				XCTFail("Date picker changed its wheel count during editing: \(selected)")
				return
			}
			XCTAssertTrue(matchesDay(selected[0]) && numbers(selected[1]).first == Int(hourText) &&
				numbers(selected[2]).first == Int(dateStrings[.minute]!) &&
				selected[3].localizedCaseInsensitiveContains(dateStrings[.timeZone]!),
				"Date picker did not select \(date): \(selected)")
		}
	}

	// MARK: - Value Helpers

	final func convertDateToStringComponents(_ date: Date) -> [Calendar.Component: String]{
		let dateFormatter = DateFormatter()
		dateFormatter.dateFormat = "LLLL"
		let month = dateFormatter.string(from: date)
		dateFormatter.dateFormat = "yyyy"
		let year = dateFormatter.string(from: date)
		dateFormatter.dateFormat = "d"
		let day = dateFormatter.string(from: date)
		dateFormatter.dateFormat = "H"
		let hour = dateFormatter.string(from: date)
		dateFormatter.dateFormat = "mm"
		let minute = dateFormatter.string(from: date)
		dateFormatter.dateFormat = "a"
		let amPm = dateFormatter.string(from: date)

		return [.year: year, .month: month, .day: day, .hour: hour, .minute: minute, .timeZone: amPm]
	}

	final func getCommaSeparatedList(_ values: [String]) -> String {
		var list = ""
		for value in values {
			list += value + ", "
		}
		list.removeLast()
		list.removeLast()
		return list
	}

	final func isToday(_ date: Date) -> Bool {
		Calendar.autoupdatingCurrent.isDateInToday(date)
	}

	// MARK: - Text Field Helpers

	final func setTextFor(field: XCUIElement, to text: String? = nil, expectedValue: String? = nil,
		perCharacter: Bool = false, tapAtCenter: Bool = false) {
		guard !perCharacter || expectedValue == nil || expectedValue == text else {
			XCTFail("Character-by-character input requires an unchanged expected value")
			return
		}
		guard waitForElement(field) else {
			attachInputDiagnostics()
			XCTFail("Text input did not appear: \(field)")
			return
		}
		if let value = field.value as? String, !value.isEmpty, value != field.placeholderValue {
			guard deleteContentOf(textField: field) else { return }
		}
		if let text = text, !text.isEmpty {
			if tapAtCenter {
				guard waitForHittableElement(field) else {
					attachInputDiagnostics()
					XCTFail("Text input did not become reachable")
					return
				}
				let frame = field.frame
				let center = CGPoint(x: frame.midX, y: frame.midY)
				let keyboard = app.keyboards.firstMatch
				guard frame.width > 0, frame.height > 0, app.frame.contains(center),
					!keyboard.exists || !keyboard.frame.contains(center) else {
					attachInputDiagnostics()
					XCTFail("Text input's centre is not visible for its focus tap")
					return
				}
				// Use one explicit point within the visible field rather than an
				// accessibility-selected interaction point after a modal closes.
				field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
			} else { field.tap() }
			guard dismissKeyboardIntroductionIfPresent() else { return }
			// Injected text needs an existing keyboard; the per-character software
			// key path below additionally waits for each key to become hittable.
			// Both paths check the complete value before allowing a save.
			guard waitForElement(app.keyboards.firstMatch) else {
				attachInputDiagnostics()
				XCTFail("Software keyboard did not appear for text input")
				return
			}
			if perCharacter {
				// Even single-character injected batches can return without delivery.
				// Use visible keys and explicit case/layout for ASCII letters/spaces,
				// then observe each character's delivery.
				// Never repair or retry lost input.
				var prefix = ""
				for character in text {
					prefix.append(character)
					let expectedPrefix = prefix
					guard enterCharacter(character, into: field) else { return }
					var actual = field.value as? String
					if actual != expectedPrefix {
						let delivered = NSPredicate { _, _ in (field.value as? String) == expectedPrefix }
						let expectation = XCTNSPredicateExpectation(predicate: delivered, object: field)
						_ = XCTWaiter.wait(for: [expectation], timeout: 5)
						actual = field.value as? String
					}
					guard actual == expectedPrefix else {
						attachInputDiagnostics()
						XCTFail("Text input did not deliver its next character: expected \(String(reflecting: expectedPrefix)), got \(String(reflecting: actual))")
						return
					}
				}
			} else { field.typeText(text) }
			// Validation can intentionally normalize the typed text (for example,
			// clamping a mood to its allowed range). Ordinary entry still waits for
			// every character so a save cannot race partially delivered keyboard input.
			let expected = expectedValue ?? text
			let complete = NSPredicate { _, _ in (field.value as? String) == expected }
			if !complete.evaluate(with: field) {
				let expectation = XCTNSPredicateExpectation(predicate: complete, object: field)
				let result = XCTWaiter.wait(for: [expectation], timeout: 5)
				// A single accessibility snapshot can consume the wait's deadline.
				// Require the exact final value even when that last snapshot was late.
				if result != .completed {
					let actual = field.value as? String
					if actual != expected { attachInputDiagnostics() }
					XCTAssertEqual(actual, expected,
						"Text input did not finish before saving: expected \(String(reflecting: expected)), got \(String(reflecting: actual))")
				}
			}
		}
	}

	/// Alphabetic keys and periods exercise visible keyboard layout transitions.
	/// Other punctuation and non-ASCII characters retain one injected event;
	/// their exact prefix is checked by the caller, with no replacement or retry.
	private func enterCharacter(_ character: Character, into field: XCUIElement) -> Bool {
		let keyboard = app.keyboards.firstMatch
		let text = String(character)
		let isASCIILetter = character.asciiValue.map { (65...90).contains($0) || (97...122).contains($0) } ?? false
		guard isASCIILetter || character == " " || character == "." else {
			field.typeText(text)
			return true
		}
		let key = keyboard.keys[character == " " ? "space" : text]
		if character == ".", !key.exists {
			let numbers = keyboard.keys.matching(NSPredicate(format: "identifier == 'more' AND label == 'numbers'")).firstMatch
			guard waitForHittableElement(numbers) else {
				attachInputDiagnostics()
				XCTFail("Software keyboard's numbers layout is not reachable")
				return false
			}
			numbers.tap()
		}
		if isASCIILetter {
			let oppositeCase = text == text.uppercased() ? text.lowercased() : text.uppercased()
			// Numeric fields can leave the keyboard on its numbers page. Return to
			// letters once, only when the keyboard exposes that specific action.
			let letters = keyboard.keys.matching(NSPredicate(format: "identifier == 'more' AND label == 'letters'")).firstMatch
			if !key.exists && !keyboard.keys[oppositeCase].exists && letters.exists {
				guard waitForHittableElement(letters) else {
					attachInputDiagnostics()
					XCTFail("Software keyboard's letters layout is not reachable")
					return false
				}
				letters.tap()
			}
			// Select case before sending the character, instead of relying on
			// typeText to synthesize a Shift sequence during keyboard transitions.
			if !key.exists && keyboard.keys[oppositeCase].exists {
				let shift = keyboard.buttons["shift"]
				guard waitForHittableElement(shift) else {
					attachInputDiagnostics()
					XCTFail("Software keyboard cannot select the case for \(String(reflecting: text))")
					return false
				}
				shift.tap()
			}
		}
		guard waitForHittableElement(key) else {
			attachInputDiagnostics()
			XCTFail("Software keyboard has no reachable key for \(String(reflecting: text))")
			return false
		}
		key.tap()
		return true
	}

	/// Fresh simulators can show Apple's swipe-typing lesson instead of keyboard
	/// keys and the input accessory toolbar. Never accept an unrelated Continue.
	@discardableResult
	final func dismissKeyboardIntroductionIfPresent(file: StaticString = #file, line: UInt = #line) -> Bool {
		// A reachable software key means the tutorial is not blocking input.
		// Avoid a whole-app overlay lookup on every focus when input is ready.
		let keyboard = app.keyboards.firstMatch
		let firstKey = keyboard.keys.firstMatch
		if keyboard.exists && firstKey.exists && firstKey.isHittable { return true }
		let introduction = app.otherElements["UIContinuousPathIntroductionView"]
		guard introduction.exists else { return true }
		let continueButton = introduction.buttons["Continue"]
		guard waitForHittableElement(continueButton) else {
			attachInputDiagnostics()
			XCTFail("Keyboard introduction has no reachable Continue button", file: file, line: line)
			return false
		}
		continueButton.tap()
		let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: introduction)
		_ = XCTWaiter.wait(for: [dismissed], timeout: 5)
		guard !introduction.exists else {
			attachInputDiagnostics()
			XCTFail("Keyboard introduction did not close", file: file, line: line)
			return false
		}
		return true
	}

	private func attachInputDiagnostics() {
		let hierarchy = XCTAttachment(string: app.debugDescription)
		hierarchy.name = "Text input accessibility hierarchy"
		hierarchy.lifetime = .keepAlways
		add(hierarchy)
		let screenshot = XCTAttachment(screenshot: app.screenshot())
		screenshot.name = "Text input screen"
		screenshot.lifetime = .keepAlways
		add(screenshot)
	}

	@discardableResult
	final func deleteContentOf(textField: XCUIElement) -> Bool {
		textField.tap()
		guard dismissKeyboardIntroductionIfPresent() else { return false }
		// Some storyboard fields clear on focus. Check again after tapping: an
		// empty field has neither a clear button nor a Select All menu action.
		let currentText = textField.value as? String ?? ""
		if currentText.isEmpty || currentText == textField.placeholderValue {
			return true
		}
		// Tap the trailing lower edge to put the caret after the displayed text,
		// then use the software keyboard's Delete events. No edit-menu selection
		// or attached hardware keyboard is required. The final empty check below
		// prevents a partial deletion from being mistaken for success.
		let frame = textField.frame
		var visibleBottom = frame.maxY - 5
		let keyboard = app.keyboards.firstMatch
		if keyboard.exists { visibleBottom = min(visibleBottom, keyboard.frame.minY - 5) }
		let trailingY = max(0.05, min(0.95, (visibleBottom - frame.minY) / max(frame.height, 1)))
		textField.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: trailingY)).tap()
		let textToDelete = textField.value as? String ?? ""
		if !textToDelete.isEmpty && textToDelete != textField.placeholderValue {
			textField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: textToDelete.utf16.count))
		}
		let empty = NSPredicate { _, _ in
			let value = textField.value as? String ?? ""
			return value.isEmpty || value == textField.placeholderValue
		}
		if !empty.evaluate(with: textField) {
			let cleared = XCTNSPredicateExpectation(predicate: empty, object: textField)
			let result = XCTWaiter.wait(for: [cleared], timeout: 5)
			if result != .completed && !empty.evaluate(with: textField) {
				XCTFail("Text input was not cleared: \(textField.value ?? "nil")")
				return false
			}
		}
		return true
	}

	final func delete(numberOfTags: Int, fromTagsField tagsField: XCUIElement) {
		tagsField.tap()
		for _ in 0 ..< numberOfTags * 2 { // you have to press backspace twice to delete a tag
			app.keyboards.keys["delete"].tap()
		}
	}

	final func setTags(for tagsField: XCUIElement, to tags: [String]? = nil, from originalTags: [String]? = nil) {
		if let originalTags = originalTags {
			tagsField.tap()
			for _ in 0 ..< originalTags.count * 2 { // you have to press backspace twice to delete a tag
				app.keyboards.keys["delete"].tap()
			}
		}
		if let tags = tags {
			for tag in tags {
				tagsField.tap()
				tagsField.typeText(tag + "\n")
			}
		}
	}

	// MARK: - Element Functions

	final func moodNoteButton() -> XCUIElement {
		return app.tables.cells.buttons["set mood note button"]
	}

	final func moodRatingButton() -> XCUIElement {
		return app.tables.cells.buttons["set mood button"]
	}

	final func moodRatingTextField() -> XCUIElement {
		return app.textFields["mood rating"]
	}

	final func activityDefinitionNameField() -> XCUIElement {
		return app.tables.cells.textFields["activity name"]
	}

	final func activityDefinitionAutoNoteField() -> XCUIElement {
		return app.tables.cells.switches["auto note"]
	}

	final func activityDefinitionTagsField() -> XCUIElement {
		return app.tables.children(matching: .cell).element(boundBy: 3).children(matching: .textField).element
	}

	// MARK: - Sample Creators

	typealias Mood = UITestFixtures.Mood
	typealias ActivityDefinition = UITestFixtures.ActivityDefinition
	typealias Medication = UITestFixtures.Medication

	final func createMoods(_ moods: [Mood]) {
		app.tabBars.buttons["Record"].tap()
		for mood in moods {
			if app.sliders["mood slider"].exists {
				moodRatingButton().tap()
				setTextFor(field: moodRatingTextField(), to: String(mood.rating))
				app.toolbars.buttons["Save"].tap()
			} else {
				app.buttons["set mood to \(Int(mood.rating)) button"].tap()
			}
			if let note = mood.note {
				app.tables.buttons["set mood note button"].tap()
				let noteField = app.textViews.allElementsBoundByIndex[0]
				setTextFor(field: noteField, to: note)
				app.toolbars.buttons["Save"].tap()
			}

			app.tables.buttons["save mood button"].tap()
		}
	}

	final func createActivityDefinitions(_ definitions: [ActivityDefinition]) {
		openActivitiesScreen()
		for definition in definitions {
			createActivityDefinition(definition, goToRecordActivitiesScreen: false)
		}
	}

	final func createActivityDefinition(_ definition: ActivityDefinition, goToRecordActivitiesScreen: Bool = true) {
		// Creating another definition already returns here. Avoid popping to the
		// Record menu and reopening the same screen for every fixture record.
		if goToRecordActivitiesScreen { openActivitiesScreen() }
		skipInstructionsIfPresent(.activities)
		app.navigationBars.buttons["+"].tap()
		// Batched typing has dropped this field's last letter on CI, so confirm each key as the description does.
		setTextFor(field: app.tables.textFields["activity name"], to: definition.name, perCharacter: true)
		if let autoNote = definition.autoNote {
			let control = activityDefinitionAutoNoteField()
			guard waitForHittableElement(control) else {
				attachInputDiagnostics()
				XCTFail("The activity auto-note switch is not reachable")
				return
			}
			let currentlyEnabled = control.value as? String == "1"
			if currentlyEnabled != autoNote {
				let frame = control.frame
				let keyboard = app.keyboards.firstMatch
				guard frame.width > 0, frame.height > 0, app.frame.contains(frame),
					!keyboard.exists || !frame.intersects(keyboard.frame) else {
					attachInputDiagnostics()
					XCTFail("The activity auto-note switch's track is not visible")
					return
				}
				// Move the actual thumb once to the requested side of its track.
				// Keep keyboard focus and the existing exact-state assertion below.
				let thumb = control.coordinate(withNormalizedOffset: CGVector(dx: currentlyEnabled ? 0.8 : 0.2, dy: 0.5))
				let destination = control.coordinate(withNormalizedOffset: CGVector(dx: autoNote ? 0.8 : 0.2, dy: 0.5))
				thumb.press(forDuration: 0.2, thenDragTo: destination)
			}
			let expected = autoNote ? "1" : "0"
			let changed = NSPredicate { _, _ in control.value as? String == expected }
			if !changed.evaluate(with: control) {
				let expectation = XCTNSPredicateExpectation(predicate: changed, object: control)
				_ = XCTWaiter.wait(for: [expectation], timeout: 5)
			}
			guard control.value as? String == expected else {
				attachInputDiagnostics()
				XCTFail("The activity auto-note switch did not accept the selected state")
				return
			}
		}
		// This multiline field can lose a suffix from one XCTest typing batch.
		// Send each character once and verify delivery before continuing.
		setTextFor(field: app.tables.cells.textViews["activity description"], to: definition.description, perCharacter: true)
		setTags(for: activityDefinitionTagsField(), to: definition.tags)
		app.buttons["Save"].tap()
	}

	final func createMedication(_ medication: Medication, save: Bool = true) {
		openMedicationsScreen()

		let addButton = app.navigationBars.buttons["+"]
		let ready = NSPredicate(format: "exists == true AND hittable == true")
		if !ready.evaluate(with: addButton) {
			let expectation = XCTNSPredicateExpectation(predicate: ready, object: addButton)
			_ = XCTWaiter.wait(for: [expectation], timeout: 5)
		}
		guard addButton.exists && addButton.isHittable else {
			attachInputDiagnostics()
			XCTFail("Medication creation button did not become hittable")
			return
		}
		// The same button also has a long-press shortcut. Exercise its quick press.
		addButton.press(forDuration: 0.05)

		let nameField = app.textFields["medication name"]
		setTextFor(field: nameField, to: medication.name)

		if let frequency = medication.frequency {
			app.buttons["set frequency button"].tap()
			let numberOfTimesField = app.textFields["number of times"]
			setTextFor(field: numberOfTimesField, to: frequency.times)
			app.pickerWheels["Day"].adjust(toPickerWheelValue: frequency.unit.capitalized)
			app.buttons["save button"].tap()
			guard waitForDisappearance(numberOfTimesField) else {
				XCTFail("The medication frequency picker did not close")
				return
			}
		}

		if let startedOn = medication.startedOn {
			app.buttons["set started on button"].tap()
			setDatePicker(to: startedOn)
			app.buttons["save button"].tap()
			guard waitForDisappearance(app.datePickers.firstMatch) else {
				XCTFail("The medication date picker did not close")
				return
			}
		}

		if let dosage = medication.dosage {
			let dosageField = app.textFields["medication dosage"]
			setTextFor(field: dosageField, to: dosage, tapAtCenter: true)
		}

		if let note = medication.note {
			setTextFor(field: app.textViews["notes"], to: note)
		}

		if save {
			app.buttons["Save"].tap()
		}
	}

	// MARK: - Query Screen Helpers

	final func runQueryForAll(_ type: String) {
		goToQueryScreen()
		setMainDataTypeForQuery(type)
		app.buttons["Run"].tap()
	}

	@discardableResult
	final func addAttributeRestrictionToQuery() -> XCUIElement {
		let rows = app.tables["queryBuilder"].cells
		let newRow = rows.element(boundBy: rows.count)
		app.tables.buttons["Add"].tap()
		app.sheets["What would you like to add?"].buttons["Attribute Restriction"].tap()
		XCTAssertTrue(waitForElement(newRow), "New attribute restriction row did not appear")
		return newRow
	}

	final func addAndToQuery() {
		app.tables.buttons["Add"].tap()
		app.sheets["What would you like to add?"].buttons["And"].tap()
	}

	final func setMainDataTypeForQuery(_ type: String) {
		app.tables.cells.allElementsBoundByIndex[0].tap()
		setPicker(to: type)
		app.buttons["save button"].tap()
	}

	final func addDataTypeToQuery(_ type: String? = nil) {
		app.tables.buttons["Add"].tap()
		app.sheets["What would you like to add?"].buttons["Data Type"].tap()
		if let type = type {
			// A just-inserted restriction can still be missing from the previous
			// accessibility snapshot. Find the new sample row by its stable label.
			let sampleRows = app.tables.cells.matching(identifier: "Data Type")
			guard waitForElement(sampleRows.firstMatch) else {
				XCTFail("New query data type row did not appear")
				return
			}
			sampleRows.element(boundBy: sampleRows.count - 1).tap()
			setPicker("data type", to: type, changeCase: false)
			app.buttons["save data type button"].tap()
		}
	}
}
