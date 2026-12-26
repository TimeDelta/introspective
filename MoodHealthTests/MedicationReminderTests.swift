import XCTest
import UserNotifications
import Common
@testable import Notifications

private final class MedicationReminderDeliveryProbe: MoodReminderDelivery {
	private let lock = NSLock()
	private var requests: [String: UNNotificationRequest] = [:]
	var failAdds = false
	func pending(_ completion: @escaping @Sendable ([UNNotificationRequest]) -> Void) { completion(snapshot()) }
	func remove(_ identifiers: [String]) { lock.lock(); defer { lock.unlock() }; for identifier in identifiers { requests.removeValue(forKey: identifier) } }
	func add(_ request: UNNotificationRequest, completion: @escaping @Sendable (Error?) -> Void) {
		if failAdds { completion(NSError(domain: "MedicationReminderTests", code: 1)); return }
		lock.lock(); requests[request.identifier] = request; lock.unlock()
		completion(nil)
	}
	func snapshot() -> [UNNotificationRequest] { lock.lock(); defer { lock.unlock() }; return Array(requests.values) }
}

final class MedicationReminderTests: XCTestCase {
	func testSettingsRejectEmptyDuplicateTooManyAndOutOfRangeTimes() {
		var settings = MedicationReminderSettings()
		XCTAssertNoThrow(try settings.validate())
		for invalidTimes in [[], [480, 480], [60, 120, 180, 240, 300], [-1], [1440]] {
			settings.times = invalidTimes
			XCTAssertThrowsError(try settings.validate(), "\(invalidTimes)")
		}
		settings.times = [0, 480, 1200, 1439]
		XCTAssertNoThrow(try settings.validate())
	}

	func testPreferencesRoundTripAndDefaultToDisabled() throws {
		let suite = "MedicationReminderTests.\(UUID().uuidString)"
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
		defer { defaults.removePersistentDomain(forName: suite) }
		let preferences = MedicationReminderPreferences(defaults: defaults)
		XCTAssertFalse(try preferences.settings().enabled)
		var settings = MedicationReminderSettings()
		settings.enabled = true; settings.times = [8 * 60, 20 * 60 + 30]
		try preferences.save(settings: settings)
		XCTAssertEqual(try preferences.settings(), settings)
		settings.times = []
		XCTAssertThrowsError(try preferences.save(settings: settings))
	}

	func testRequestsRepeatDailyAtWallClockTimeWithGenericContent() throws {
		let request = MedicationReminderScheduler.request(minute: 20 * 60 + 30)
		XCTAssertEqual(request.identifier, MedicationReminderScheduler.identifierPrefix + "1230")
		XCTAssertEqual(request.content.title, "Medication reminder")
		XCTAssertEqual(request.content.body, "Time for your scheduled medications. Tap to record a dose.")
		XCTAssertTrue(request.content.userInfo.isEmpty)
		XCTAssertEqual(request.content.categoryIdentifier, MedicationReminderScheduler.categoryIdentifier)
		let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
		XCTAssertTrue(trigger.repeats)
		XCTAssertEqual(trigger.dateComponents.hour, 20)
		XCTAssertEqual(trigger.dateComponents.minute, 30)
		XCTAssertNil(trigger.dateComponents.day)
		XCTAssertNil(trigger.dateComponents.timeZone)
	}

	func testReplaceSchedulesEachTimeOnceAndLeavesOtherNotificationsAlone() {
		let delivery = MedicationReminderDeliveryProbe()
		for identifier in [MoodReminderScheduler.identifierPrefix + "existing", MedicationReminderScheduler.identifierPrefix + "600"] {
			delivery.add(UNNotificationRequest(identifier: identifier, content: UNMutableNotificationContent(), trigger: nil)) { _ in }
		}
		let scheduler = MedicationReminderScheduler(delivery: delivery)
		var settings = MedicationReminderSettings()
		settings.enabled = true; settings.times = [21 * 60, 8 * 60]
		let scheduled = expectation(description: "Scheduled")
		scheduler.replace(settings: settings) { error in XCTAssertNil(error); scheduled.fulfill() }
		wait(for: [scheduled], timeout: 5)
		XCTAssertEqual(Set(delivery.snapshot().map { $0.identifier }), Set([
			MoodReminderScheduler.identifierPrefix + "existing",
			MedicationReminderScheduler.identifierPrefix + "480",
			MedicationReminderScheduler.identifierPrefix + "1260",
		]))

		settings.enabled = false
		let removed = expectation(description: "Removed")
		scheduler.replace(settings: settings) { error in XCTAssertNil(error); removed.fulfill() }
		wait(for: [removed], timeout: 5)
		XCTAssertEqual(delivery.snapshot().map { $0.identifier }, [MoodReminderScheduler.identifierPrefix + "existing"])
	}

	func testDeliveryFailureIsReportedAndLaterReplacementStillRuns() {
		let delivery = MedicationReminderDeliveryProbe()
		delivery.failAdds = true
		let scheduler = MedicationReminderScheduler(delivery: delivery)
		var settings = MedicationReminderSettings()
		settings.enabled = true
		let failed = expectation(description: "Failed")
		scheduler.replace(settings: settings) { error in XCTAssertNotNil(error); failed.fulfill() }
		wait(for: [failed], timeout: 5)
		delivery.failAdds = false
		let recovered = expectation(description: "Recovered")
		scheduler.replace(settings: settings) { error in XCTAssertNil(error); recovered.fulfill() }
		wait(for: [recovered], timeout: 5)
		XCTAssertEqual(delivery.snapshot().map { $0.identifier }, [MedicationReminderScheduler.identifierPrefix + "540"])
	}

	func testNotificationDelegateRegistersTheMedicationReminderCategory() {
		XCTAssertTrue(UserNotificationDelegate.categories.contains { $0.identifier == MedicationReminderScheduler.categoryIdentifier })
	}
}
