import UIKit
import UserNotifications
import Common
import Samples
import UIExtensions

/// Daily reminders to take and record medications. One set of times covers every medication.
final class MedicationRemindersViewController: UITableViewController {
	var preferences: MedicationReminderPreferences = .shared
	var scheduler: MedicationReminderScheduler = .shared
	private var settings = MedicationReminderSettings()
	private let formatter: DateFormatter = {
		let value = DateFormatter(); value.timeStyle = .short; value.timeZone = TimeZone(secondsFromGMT: 0); return value
	}()

	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Medication Reminders"
		tableView.accessibilityIdentifier = "medicationReminders"
		navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Save", style: .done, target: self, action: #selector(save))
		do { settings = try preferences.settings() }
		catch { showError(title: String(localized: "Could not load reminders"), error: error) }
	}

	override func numberOfSections(in tableView: UITableView) -> Int { 2 }

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		section == 0 ? 2 : settings.times.count + (settings.times.count < MedicationReminderSettings.maximumTimes ? 1 : 0)
	}

	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		section == 0 ? "Reminders" : "Daily times"
	}

	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		section == 0
			? "Local notifications with generic text that never names a medication. With skipping on, a dose of any medication recorded in the 2 hours before a reminder time skips that day's reminder. If you then don't open the app for a few days, that time's reminders can stop until you open it again. Changes apply when you tap Save."
			: "Up to four daily times, shared by all medications. Reminders repeat every day at the same local time, including after a time-zone change, and keep coming without opening the app. Tapping one opens Medications."
	}

	private func time(_ minute: Int) -> String {
		// Wall-clock choices, not instants on today's possibly shortened daylight-saving day.
		formatter.string(from: Date(timeIntervalSince1970: Double(minute * 60)))
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
		if indexPath.section == 1 {
			cell.textLabel?.text = indexPath.row < settings.times.count ? time(settings.times[indexPath.row]) : "Add time"
			cell.accessoryType = .disclosureIndicator
		} else if indexPath.row == 0 {
			let toggle = UISwitch()
			toggle.isOn = settings.enabled
			toggle.accessibilityLabel = "Enable reminders"
			toggle.addTarget(self, action: #selector(enabledChanged), for: .valueChanged)
			cell.textLabel?.text = "Enable reminders"
			cell.accessoryView = toggle
		} else {
			let toggle = UISwitch()
			toggle.isOn = settings.skipAfterRecordedDose
			toggle.accessibilityLabel = "Skip after a recorded dose"
			toggle.accessibilityIdentifier = "skipAfterRecordedDoseSwitch"
			toggle.addTarget(self, action: #selector(skipChanged), for: .valueChanged)
			cell.textLabel?.text = "Skip after a recorded dose"
			cell.accessoryView = toggle
		}
		return cell
	}

	@objc private func enabledChanged(_ toggle: UISwitch) { settings.enabled = toggle.isOn }
	@objc private func skipChanged(_ toggle: UISwitch) { settings.skipAfterRecordedDose = toggle.isOn }

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		guard indexPath.section == 1 else { return }
		let editingExisting = indexPath.row < settings.times.count
		let initial = editingExisting ? settings.times[indexPath.row] : 21 * 60
		let controller = MedicationReminderTimeViewController(minute: initial) { [weak self] minute in
			guard let self = self else { return }
			if editingExisting { self.settings.times[indexPath.row] = minute } else { self.settings.times.append(minute) }
			self.settings.times = Array(Set(self.settings.times)).sorted()
			self.tableView.reloadData()
		}
		navigationController?.pushViewController(controller, animated: true)
	}

	override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
		indexPath.section == 1 && indexPath.row < settings.times.count && settings.times.count > 1
	}

	override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
		guard editingStyle == .delete, indexPath.section == 1, settings.times.count > 1 else { return }
		settings.times.remove(at: indexPath.row)
		tableView.reloadData()
	}

	@objc private func save() {
		do { try settings.validate() } catch { showError(title: String(localized: "Check reminder times"), error: error); return }
		guard settings.enabled else { persist(); return }
		navigationItem.rightBarButtonItem?.isEnabled = false
		UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
			DispatchQueue.main.async { [weak self] in
				guard let self = self else { return }
				self.navigationItem.rightBarButtonItem?.isEnabled = true
				guard granted, error == nil else {
					self.showError(title: String(localized: "Notifications unavailable"),
						message: String(localized: "Allow notifications for Introspective in iOS Settings to enable reminders."))
					return
				}
				self.persist()
			}
		}
	}

	private func persist() {
		do {
			try preferences.save(settings: settings)
			navigationItem.rightBarButtonItem?.isEnabled = false
			MedicationReminderService.refresh(preferences: preferences, scheduler: scheduler) { [weak self] error in
				DispatchQueue.main.async { [weak self] in
					guard let self = self else { return }
					self.navigationItem.rightBarButtonItem?.isEnabled = true
					if let error = error { self.showError(title: String(localized: "Could not schedule reminders"), error: error) }
					else { self.navigationController?.popViewController(animated: true) }
				}
			}
		} catch { showError(title: String(localized: "Could not save reminders"), error: error) }
	}
}

private final class MedicationReminderTimeViewController: UIViewController {
	private let picker = UIDatePicker()
	private let initial: Int
	private let accept: (Int) -> Void
	init(minute: Int, accept: @escaping (Int) -> Void) { initial = minute; self.accept = accept; super.init(nibName: nil, bundle: nil) }
	required init?(coder: NSCoder) { fatalError("Use init(minute:accept:)") }
	override func viewDidLoad() {
		super.viewDidLoad(); title = "Choose Time"; view.backgroundColor = .systemBackground
		picker.datePickerMode = .time
		picker.timeZone = TimeZone(secondsFromGMT: 0)
		picker.preferredDatePickerStyle = .wheels
		picker.date = Date(timeIntervalSince1970: Double(initial * 60))
		picker.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(picker)
		NSLayoutConstraint.activate([
			picker.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
			picker.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
			picker.centerYAnchor.constraint(equalTo: view.centerYAnchor),
		])
		navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Done", style: .done, target: self, action: #selector(done))
	}
	@objc private func done() {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		let components = calendar.dateComponents([.hour, .minute], from: picker.date)
		accept((components.hour ?? 0) * 60 + (components.minute ?? 0))
		navigationController?.popViewController(animated: true)
	}
}
