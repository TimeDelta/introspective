import Foundation
@preconcurrency import UserNotifications

/// Daily medication reminder times. The notification text never names a medication, because
/// it can show on a locked screen.
public struct MedicationReminderSettings: Codable, Equatable, Sendable {
	public static let maximumTimes = 4
	/// A dose recorded this long before a reminder time, or up to that time, skips that day's reminder.
	public static let skipWindow: TimeInterval = 2 * 60 * 60
	public var enabled = false
	/// Local wall-clock minutes after midnight.
	public var times: [Int] = [9 * 60]
	/// Off by default, because the reminders are shared by every medication: a dose of one medication
	/// skips the reminder for all of them.
	public var skipAfterRecordedDose = false
	public init() {}

	private enum CodingKeys: String, CodingKey { case enabled, times, skipAfterRecordedDose }

	/// Settings saved before `skipAfterRecordedDose` existed decode with it off.
	public init(from decoder: Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		enabled = try container.decode(Bool.self, forKey: .enabled)
		times = try container.decode([Int].self, forKey: .times)
		skipAfterRecordedDose = try container.decodeIfPresent(Bool.self, forKey: .skipAfterRecordedDose) ?? false
	}

	public func validate() throws {
		guard !times.isEmpty, times.count <= Self.maximumTimes, Set(times).count == times.count,
			times.allSatisfy({ (0..<1440).contains($0) }) else {
			throw MoodTrackingError("Choose one to four distinct reminder times.")
		}
	}
}

/// Unchecked because UserDefaults, documented as thread-safe, isn't marked Sendable in this SDK; every other
/// stored property is a constant.
public final class MedicationReminderPreferences: @unchecked Sendable {
	public static let shared = MedicationReminderPreferences(defaults: UserDefaults(suiteName:
		CommandLine.arguments.contains("--ui-testing") ? "com.bnova.Introspective.medication-reminder-ui-tests" : MoodTrackingPreferences.groupIdentifier)!)
	private let defaults: UserDefaults
	private let key = "medicationReminders.v1"
	public init(defaults: UserDefaults) { self.defaults = defaults }
	public func settings() throws -> MedicationReminderSettings {
		guard let data = defaults.data(forKey: key) else { return MedicationReminderSettings() }
		let value = try JSONDecoder().decode(MedicationReminderSettings.self, from: data)
		try value.validate()
		return value
	}
	public func save(settings: MedicationReminderSettings) throws {
		try settings.validate()
		defaults.set(try JSONEncoder().encode(settings), forKey: key)
	}
}

/// Uses one repeating request per daily time, so medication reminders take at most four of iOS's
/// 64 pending requests and keep firing without the app being opened. A repeating calendar trigger
/// with no time zone fires at the same wall-clock time wherever the phone is.
///
/// iOS can't skip one day of a repeating request, so a skipped time is scheduled as one-time requests
/// for the days after the skipped one instead, using the slots the other times leave free. The next plan
/// made after the skipped time has passed puts the repeating request back.
/// Unchecked because its variables are read and written only on `queue`, which the compiler can't check.
public final class MedicationReminderScheduler: @unchecked Sendable {
	public static let shared = MedicationReminderScheduler(delivery: SystemMedicationReminderDelivery())
	public static let identifierPrefix = "medication-dose."
	public static let categoryIdentifier = "medication-dose-reminder"
	public static let title = "Medication reminder"
	public static let body = "Time for your scheduled medications. Tap to record a dose."
	private let delivery: MoodReminderDelivery
	private let queue = DispatchQueue(label: "Introspective.medication-reminder-scheduler")
	private var running = false
	private var pendingPlan: (requests: [UNNotificationRequest], completion: @Sendable (Error?) -> Void)?
	private var remainingAdds = 0
	private var firstAddError: Error?
	public init(delivery: MoodReminderDelivery) { self.delivery = delivery }

	/// Replaces every medication reminder with the given settings; disabled settings remove them all.
	/// `doseDates` are recorded dose times near `now`; they matter only when `skipAfterRecordedDose` is on.
	public func replace(settings: MedicationReminderSettings, doseDates: [Date] = [], now: Date = Date(),
		calendar: Calendar = .autoupdatingCurrent, completion: @escaping @Sendable (Error?) -> Void = { _ in }) {
		let requests = Self.requests(settings: settings, doseDates: doseDates, now: now, calendar: calendar)
		queue.async {
			self.pendingPlan?.completion(nil)
			self.pendingPlan = (requests, completion)
			self.drain()
		}
	}

	/// The times whose next reminder is skipped, each with that reminder's date: a dose was recorded in the
	/// `skipWindow` before it. A dose at 11:00 PM can skip a 12:30 AM reminder the next day.
	public static func skippedReminders(settings: MedicationReminderSettings, doseDates: [Date], now: Date,
		calendar: Calendar) -> [Int: Date] {
		guard settings.enabled, settings.skipAfterRecordedDose else { return [:] }
		var skipped = [Int: Date]()
		for minute in Self.minutes(settings) {
			guard let next = nextOccurrence(of: minute, after: now, calendar: calendar) else { continue }
			let windowStart = next.addingTimeInterval(-MedicationReminderSettings.skipWindow)
			if doseDates.contains(where: { $0 >= windowStart && $0 <= next }) { skipped[minute] = next }
		}
		return skipped
	}

	/// Every request the settings call for, never more than `MedicationReminderSettings.maximumTimes`.
	public static func requests(settings: MedicationReminderSettings, doseDates: [Date], now: Date,
		calendar: Calendar) -> [UNNotificationRequest] {
		let reminderMinutes = Self.minutes(settings)
		let skipped = skippedReminders(settings: settings, doseDates: doseDates, now: now, calendar: calendar)
		guard !skipped.isEmpty else { return reminderMinutes.map { request(minute: $0) } }
		let freeSlots = MedicationReminderSettings.maximumTimes - (reminderMinutes.count - skipped.count)
		let daysPerSkippedTime = max(1, freeSlots / skipped.count)
		return reminderMinutes.flatMap { minute -> [UNNotificationRequest] in
			guard let skippedDate = skipped[minute] else { return [request(minute: minute)] }
			return (1...daysPerSkippedTime).compactMap { dayOffset in
				guard let day = calendar.date(byAdding: .day, value: dayOffset, to: skippedDate) else { return nil }
				return request(minute: minute, onDayOf: day, dayOffset: dayOffset, calendar: calendar)
			}
		}
	}

	private static func minutes(_ settings: MedicationReminderSettings) -> [Int] {
		settings.enabled ? Array(Set(settings.times.filter { (0..<1440).contains($0) })).sorted() : []
	}

	/// When the repeating reminder fires next. A time that a daylight-saving change skips moves to the next valid time.
	private static func nextOccurrence(of minute: Int, after now: Date, calendar: Calendar) -> Date? {
		calendar.nextDate(after: now, matching: DateComponents(hour: minute / 60, minute: minute % 60, second: 0),
			matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
	}

	private static func content() -> UNMutableNotificationContent {
		let content = UNMutableNotificationContent()
		content.title = title
		content.body = body
		content.categoryIdentifier = categoryIdentifier
		content.threadIdentifier = "medication-doses"
		content.sound = .default
		return content
	}

	/// A one-time request at the wall-clock time on `day`'s date, with no time zone, like the repeating ones.
	public static func request(minute: Int, onDayOf day: Date, dayOffset: Int, calendar: Calendar) -> UNNotificationRequest {
		var components = calendar.dateComponents([.year, .month, .day], from: day)
		components.hour = minute / 60
		components.minute = minute % 60
		return UNNotificationRequest(identifier: identifierPrefix + String(minute) + ".day" + String(dayOffset),
			content: content(), trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
	}

	public static func request(minute: Int) -> UNNotificationRequest {
		var components = DateComponents()
		components.hour = minute / 60
		components.minute = minute % 60
		return UNNotificationRequest(identifier: identifierPrefix + String(minute), content: content(),
			trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true))
	}

	private func drain() {
		guard !running, let plan = pendingPlan else { return }
		pendingPlan = nil; running = true
		delivery.pending { requests in
			self.queue.async {
				self.delivery.remove(requests.map { $0.identifier }.filter { $0.hasPrefix(Self.identifierPrefix) })
				guard !plan.requests.isEmpty else { self.finish(plan.completion, error: nil); return }
				self.remainingAdds = plan.requests.count
				self.firstAddError = nil
				for request in plan.requests {
					self.delivery.add(request) { error in
						self.queue.async {
							if self.firstAddError == nil { self.firstAddError = error }
							self.remainingAdds -= 1
							if self.remainingAdds == 0 { self.finish(plan.completion, error: self.firstAddError) }
						}
					}
				}
			}
		}
	}

	private func finish(_ completion: (Error?) -> Void, error: Error?) {
		running = false
		completion(error)
		drain()
	}
}

private final class SystemMedicationReminderDelivery: MoodReminderDelivery {
	let center = UNUserNotificationCenter.current()
	func pending(_ completion: @escaping @Sendable ([UNNotificationRequest]) -> Void) { center.getPendingNotificationRequests(completionHandler: completion) }
	func remove(_ identifiers: [String]) { center.removePendingNotificationRequests(withIdentifiers: identifiers) }
	func add(_ request: UNNotificationRequest, completion: @escaping @Sendable (Error?) -> Void) { center.add(request, withCompletionHandler: completion) }
}
