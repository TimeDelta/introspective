import Foundation
@preconcurrency import UserNotifications

/// Daily medication reminder times. The notification text never names a medication, because
/// it can show on a locked screen.
public struct MedicationReminderSettings: Codable, Equatable, Sendable {
	public static let maximumTimes = 4
	public var enabled = false
	/// Local wall-clock minutes after midnight.
	public var times: [Int] = [9 * 60]
	public init() {}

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
	private var pendingPlan: (minutes: [Int], completion: @Sendable (Error?) -> Void)?
	private var remainingAdds = 0
	private var firstAddError: Error?
	public init(delivery: MoodReminderDelivery) { self.delivery = delivery }

	/// Replaces every medication reminder with the given settings; disabled settings remove them all.
	public func replace(settings: MedicationReminderSettings, completion: @escaping @Sendable (Error?) -> Void = { _ in }) {
		let minutes = settings.enabled ? Array(Set(settings.times.filter { (0..<1440).contains($0) })).sorted() : []
		queue.async {
			self.pendingPlan?.completion(nil)
			self.pendingPlan = (minutes, completion)
			self.drain()
		}
	}

	public static func request(minute: Int) -> UNNotificationRequest {
		let content = UNMutableNotificationContent()
		content.title = title
		content.body = body
		content.categoryIdentifier = categoryIdentifier
		content.threadIdentifier = "medication-doses"
		content.sound = .default
		var components = DateComponents()
		components.hour = minute / 60
		components.minute = minute % 60
		return UNNotificationRequest(identifier: identifierPrefix + String(minute), content: content,
			trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true))
	}

	private func drain() {
		guard !running, let plan = pendingPlan else { return }
		pendingPlan = nil; running = true
		delivery.pending { requests in
			self.queue.async {
				self.delivery.remove(requests.map { $0.identifier }.filter { $0.hasPrefix(Self.identifierPrefix) })
				guard !plan.minutes.isEmpty else { self.finish(plan.completion, error: nil); return }
				self.remainingAdds = plan.minutes.count
				self.firstAddError = nil
				for minute in plan.minutes {
					self.delivery.add(Self.request(minute: minute)) { error in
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
