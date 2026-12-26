import XCTest
import UserNotifications
import CoreData
import Common
@testable import Notifications
@testable import Samples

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

	// MARK: - Skipping after a recorded dose

	private var newYork: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "America/New_York")!
		return calendar
	}

	private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
		newYork.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
	}

	private func skipping(_ times: [Int]) -> MedicationReminderSettings {
		var settings = MedicationReminderSettings()
		settings.enabled = true; settings.times = times; settings.skipAfterRecordedDose = true
		return settings
	}

	func testSettingsSavedBeforeSkippingExistedDecodeWithSkippingOff() throws {
		let saved = Data(#"{"enabled":true,"times":[480]}"#.utf8)
		let settings = try JSONDecoder().decode(MedicationReminderSettings.self, from: saved)
		XCTAssertTrue(settings.enabled)
		XCTAssertEqual(settings.times, [480])
		XCTAssertFalse(settings.skipAfterRecordedDose)
		var withSkipping = settings; withSkipping.skipAfterRecordedDose = true
		XCTAssertEqual(try JSONDecoder().decode(MedicationReminderSettings.self, from: JSONEncoder().encode(withSkipping)), withSkipping)
	}

	func testOnlyADoseInTheTwoHoursBeforeTheNextReminderSkipsIt() {
		let now = date(2026, 6, 10, 8, 30)
		let nine = 9 * 60
		XCTAssertEqual(MedicationReminderScheduler.skippedReminders(settings: skipping([nine]),
			doseDates: [date(2026, 6, 10, 8, 15)], now: now, calendar: newYork), [nine: date(2026, 6, 10, 9, 0)])
		XCTAssertTrue(MedicationReminderScheduler.skippedReminders(settings: skipping([nine]),
			doseDates: [date(2026, 6, 10, 6, 59)], now: now, calendar: newYork).isEmpty, "Earlier than two hours before")
		var notSkipping = skipping([nine]); notSkipping.skipAfterRecordedDose = false
		XCTAssertTrue(MedicationReminderScheduler.skippedReminders(settings: notSkipping,
			doseDates: [date(2026, 6, 10, 8, 15)], now: now, calendar: newYork).isEmpty, "Skipping is off")
		XCTAssertTrue(MedicationReminderScheduler.skippedReminders(settings: skipping([nine]),
			doseDates: [date(2026, 6, 10, 8, 15)], now: date(2026, 6, 10, 9, 30), calendar: newYork).isEmpty,
			"Once today's time has passed, the next reminder is tomorrow's, two hours after which nothing was recorded")
		let halfPastMidnight = 30
		XCTAssertEqual(MedicationReminderScheduler.skippedReminders(settings: skipping([halfPastMidnight]),
			doseDates: [date(2026, 6, 10, 23, 0)], now: date(2026, 6, 10, 23, 10), calendar: newYork),
			[halfPastMidnight: date(2026, 6, 11, 0, 30)], "A late-evening dose skips the reminder just after midnight")
	}

	func testASkippedTimeUsesTheFreeSlotsForTheFollowingDaysAndNeverMoreThanFour() throws {
		let now = date(2026, 6, 10, 8, 30)
		let dose = [date(2026, 6, 10, 8, 15)]
		let single = MedicationReminderScheduler.requests(settings: skipping([9 * 60]), doseDates: dose, now: now, calendar: newYork)
		XCTAssertEqual(single.map { $0.identifier }, (1...4).map { MedicationReminderScheduler.identifierPrefix + "540.day\($0)" })
		for (offset, request) in single.enumerated() {
			let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
			XCTAssertFalse(trigger.repeats)
			XCTAssertEqual(trigger.dateComponents.year, 2026)
			XCTAssertEqual(trigger.dateComponents.month, 6)
			XCTAssertEqual(trigger.dateComponents.day, 11 + offset)
			XCTAssertEqual(trigger.dateComponents.hour, 9)
			XCTAssertEqual(trigger.dateComponents.minute, 0)
			XCTAssertNil(trigger.dateComponents.timeZone)
			XCTAssertEqual(request.content.body, MedicationReminderScheduler.body)
			XCTAssertEqual(request.content.categoryIdentifier, MedicationReminderScheduler.categoryIdentifier)
		}

		let four = MedicationReminderScheduler.requests(settings: skipping([9 * 60, 13 * 60, 18 * 60, 21 * 60]),
			doseDates: dose, now: now, calendar: newYork)
		XCTAssertEqual(Set(four.map { $0.identifier }), Set(["540.day1", "780", "1080", "1260"].map { MedicationReminderScheduler.identifierPrefix + $0 }))
		XCTAssertEqual(four.filter { ($0.trigger as? UNCalendarNotificationTrigger)?.repeats == true }.count, 3)

		let two = MedicationReminderScheduler.requests(settings: skipping([9 * 60, 10 * 60]),
			doseDates: dose, now: now, calendar: newYork)
		XCTAssertEqual(Set(two.map { $0.identifier }), Set(["540.day1", "540.day2", "600.day1", "600.day2"]
			.map { MedicationReminderScheduler.identifierPrefix + $0 }), "Two skipped times share four slots")
		XCTAssertLessThanOrEqual(two.count, MedicationReminderSettings.maximumTimes)
	}

	func testOneTimeRequestsKeepTheWallClockTimeAcrossADaylightSavingChange() throws {
		// New York moves its clocks forward at 2 AM on Sunday, March 8, 2026.
		let requests = MedicationReminderScheduler.requests(settings: skipping([9 * 60]),
			doseDates: [date(2026, 3, 7, 8, 0)], now: date(2026, 3, 7, 8, 30), calendar: newYork)
		let days = try requests.map { try XCTUnwrap($0.trigger as? UNCalendarNotificationTrigger).dateComponents }
		XCTAssertEqual(days.map { $0.day }, [8, 9, 10, 11])
		XCTAssertEqual(Set(days.map { $0.hour }), [9])
	}

	func testReplacingAfterTheSkippedTimePassesPutsTheRepeatingReminderBack() {
		let delivery = MedicationReminderDeliveryProbe()
		let scheduler = MedicationReminderScheduler(delivery: delivery)
		let settings = skipping([9 * 60])
		let skipped = expectation(description: "Skipped")
		scheduler.replace(settings: settings, doseDates: [date(2026, 6, 10, 8, 15)], now: date(2026, 6, 10, 8, 30),
			calendar: newYork) { error in XCTAssertNil(error); skipped.fulfill() }
		wait(for: [skipped], timeout: 5)
		XCTAssertEqual(delivery.snapshot().count, 4)
		XCTAssertTrue(delivery.snapshot().allSatisfy { $0.identifier.hasPrefix(MedicationReminderScheduler.identifierPrefix + "540.day") })

		let restored = expectation(description: "Restored")
		scheduler.replace(settings: settings, doseDates: [date(2026, 6, 10, 8, 15)], now: date(2026, 6, 10, 9, 5),
			calendar: newYork) { error in XCTAssertNil(error); restored.fulfill() }
		wait(for: [restored], timeout: 5)
		XCTAssertEqual(delivery.snapshot().map { $0.identifier }, [MedicationReminderScheduler.identifierPrefix + "540"])
	}

	func testOnlySavesThatChangeDosesCountAsDoseChanges() throws {
		let model = NSManagedObjectModel()
		let dose = NSEntityDescription(); dose.name = MedicationDose.entityName
		let other = NSEntityDescription(); other.name = "Mood"
		model.entities = [dose, other]
		let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
		_ = try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
		let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
		context.persistentStoreCoordinator = coordinator
		let doseObject = NSManagedObject(entity: dose, insertInto: context)
		let moodObject = NSManagedObject(entity: other, insertInto: context)
		XCTAssertTrue(MedicationReminderService.changesDoses([NSDeletedObjectsKey: Set([doseObject])]))
		XCTAssertFalse(MedicationReminderService.changesDoses([NSInsertedObjectsKey: Set([moodObject])]))
		XCTAssertFalse(MedicationReminderService.changesDoses(nil))
	}
}
