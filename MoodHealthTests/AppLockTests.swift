import XCTest
import Foundation
import Common

final class AppLockSessionTests: XCTestCase {
	func testLockThatIsOnAtLaunchStartsCoveredAndAsksForAuthentication() {
		var session = AppLockSession(enabled: true)
		XCTAssertTrue(session.isLocked); XCTAssertTrue(session.isCovered)
		XCTAssertTrue(session.didBecomeActive(enabled: true))
	}

	func testLockThatIsOffNeverCoversOrAsks() {
		var session = AppLockSession(enabled: false)
		session.willResignActive(enabled: false)
		session.didEnterBackground(enabled: false)
		XCTAssertFalse(session.didBecomeActive(enabled: false))
		XCTAssertFalse(session.isLocked); XCTAssertFalse(session.isCovered)
	}

	func testBriefInterruptionCoversWithoutLockingAndUncoversOnReturn() {
		var session = unlockedSession()
		session.willResignActive(enabled: true)
		XCTAssertTrue(session.isCovered); XCTAssertFalse(session.isLocked)
		XCTAssertFalse(session.didBecomeActive(enabled: true))
		XCTAssertFalse(session.isCovered)
	}

	func testGoingToTheBackgroundLocksAndReturningAsksForAuthentication() {
		var session = unlockedSession()
		session.willResignActive(enabled: true)
		session.didEnterBackground(enabled: true)
		XCTAssertTrue(session.isLocked)
		XCTAssertTrue(session.didBecomeActive(enabled: true))
		XCTAssertTrue(session.isCovered)
	}

	func testPromptTransitionsDuringAuthenticationDoNotStartAnotherPrompt() {
		var session = AppLockSession(enabled: true)
		XCTAssertTrue(session.didBecomeActive(enabled: true))
		session.authenticationStarted()
		session.willResignActive(enabled: true)
		XCTAssertFalse(session.didBecomeActive(enabled: true))
		XCTAssertFalse(session.showsUnlockButton)
	}

	func testFailedOrCancelledPromptStaysLockedAndOffersTheUnlockButton() {
		var session = AppLockSession(enabled: true)
		session.authenticationStarted()
		session.authenticationFinished(succeeded: false)
		XCTAssertTrue(session.isLocked); XCTAssertTrue(session.isCovered); XCTAssertTrue(session.showsUnlockButton)
	}

	func testSuccessfulPromptUnlocksAndUncovers() {
		let session = unlockedSession()
		XCTAssertFalse(session.isLocked); XCTAssertFalse(session.isCovered); XCTAssertFalse(session.showsUnlockButton)
	}

	func testTurningTheLockOffWhileLockedUncoversOnReturn() {
		var session = AppLockSession(enabled: true)
		XCTAssertFalse(session.didBecomeActive(enabled: false))
		XCTAssertFalse(session.isLocked); XCTAssertFalse(session.isCovered)
	}

	private func unlockedSession() -> AppLockSession {
		var session = AppLockSession(enabled: true)
		session.authenticationStarted()
		session.authenticationFinished(succeeded: true)
		return session
	}
}

final class AppLockPreferencesTests: XCTestCase {
	private var suite: String!
	private var defaults: UserDefaults!
	override func setUp() { super.setUp(); suite = UUID().uuidString; defaults = UserDefaults(suiteName: suite)! }
	override func tearDown() { defaults.removePersistentDomain(forName: suite); defaults = nil; super.tearDown() }

	func testLockIsOffUntilTurnedOnAndTheChoiceSurvivesReopening() {
		let preferences = AppLockPreferences(defaults: defaults)
		XCTAssertFalse(preferences.isEnabled)
		preferences.isEnabled = true
		XCTAssertTrue(AppLockPreferences(defaults: defaults).isEnabled)
		preferences.isEnabled = false
		XCTAssertFalse(AppLockPreferences(defaults: defaults).isEnabled)
	}
}
