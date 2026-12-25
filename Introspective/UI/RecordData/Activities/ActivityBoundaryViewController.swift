import UIKit

import Common
import DependencyInjection
import Samples
import UIExtensions

/// Move the shared end/start while preserving both records and their contents.
final class ActivityBoundaryViewController: UITableViewController {
	private let snapshot: ActivityBoundarySnapshot
	private let saved: () -> Void
	private var time: Date
	private var saving = false
	private lazy var dateSelection = ActivityReviewDateSelection(owner: self)
	init(snapshot: ActivityBoundarySnapshot, saved: @escaping () -> Void) {
		self.snapshot = snapshot; self.saved = saved; time = snapshot.boundary
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(snapshot:saved:)") }
	override func viewDidLoad() {
		super.viewDidLoad(); title = "Adjust Shared Time"
		tableView.accessibilityIdentifier = "activityBoundaryEditor"
		tableView.rowHeight = UITableView.automaticDimension; tableView.estimatedRowHeight = 76
		let save = UIBarButtonItem(title: "Save", style: .done, target: self, action: #selector(saveTime))
		save.accessibilityIdentifier = "saveActivityBoundary"
		navigationItem.rightBarButtonItem = save; updateSave()
	}
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 3 }
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		"Only the shared end and start change. Each record keeps its own notes and tags. Other activities keep their times. Nothing changes until you tap Save; Undo is available afterward."
	}
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.selectionStyle = indexPath.row == 1 ? .default : .none
		if indexPath.row == 1 {
			cell.textLabel?.text = "Shared time"; cell.detailTextLabel?.text = display(time)
			cell.accessoryType = .disclosureIndicator
			cell.accessibilityIdentifier = "activityBoundaryTime"
		} else {
			let first = indexPath.row == 0
			cell.textLabel?.text = first ? snapshot.firstName : snapshot.secondName
			let start = first ? snapshot.start : time
			let end = first ? time : snapshot.end
			var detail = "\(display(start)) – \(end.map(display) ?? "Still running")"
			if let note = first ? snapshot.firstNote : snapshot.secondNote, !note.isEmpty { detail += "\n" + note }
			cell.detailTextLabel?.text = detail
			cell.accessibilityIdentifier = first ? "activityBoundaryFirst" : "activityBoundarySecond"
		}
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .caption1)
		for label in [cell.textLabel, cell.detailTextLabel] {
			label?.numberOfLines = 0; label?.adjustsFontForContentSizeCategory = true
		}
		return cell
	}
	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		guard !saving, indexPath.row == 1 else { return }
		let now = Date()
		let sheet = UIAlertController(title: String(localized: "Shared time"), message: String(localized: "The first activity ends and the second begins at this time."), preferredStyle: .actionSheet)
		for minutes in [5, 15, 30] {
			let date = try? ActivityBackdate.date(value: minutes, unit: .minute, now: now)
			let action = UIAlertAction(title: "\(minutes) minutes ago", style: .default) { [weak self] _ in
				guard let self = self, let date = date else { return }
				self.setTime(date)
			}
			action.isEnabled = date.map { isInterior($0, now: now) } ?? false
			sheet.addAction(action)
		}
		sheet.addAction(UIAlertAction(title: String(localized: "Choose time…"), style: .default) { [weak self] _ in
			guard let self = self else { return }
			self.dateSelection.present(initial: self.time, minimum: self.snapshot.start,
				maximum: min(self.snapshot.end ?? now, now)) { [weak self] date in self?.setTime(date) }
		})
		sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		if let popover = sheet.popoverPresentationController {
			let cell = tableView.cellForRow(at: indexPath)
			popover.sourceView = cell ?? tableView; popover.sourceRect = cell?.bounds ?? tableView.bounds
		}
		present(sheet, animated: false)
	}
	private func display(_ date: Date) -> String {
		injected(CalendarUtil.self).string(for: date, dateStyle: .medium, timeStyle: .medium)
	}
	private func isInterior(_ date: Date, now: Date = Date()) -> Bool {
		date > snapshot.start && date < (snapshot.end ?? now) && date <= now
	}
	private func setTime(_ date: Date) { time = date; tableView.reloadData(); updateSave() }
	private func updateSave() {
		navigationItem.rightBarButtonItem?.isEnabled = !saving && time != snapshot.boundary && isInterior(time)
	}
	@objc private func saveTime() {
		guard !saving, time != snapshot.boundary, isInterior(time) else { return }
		saving = true; updateSave()
		do {
			let result = try ActivityBoundaryService.move(snapshot, to: time, recordedAt: Date())
			ActivityRecordingUndoSession.shared.record(result, title: "Adjusted shared time")
			saved()
		} catch {
			saving = false; updateSave()
			showError(title: String(localized: "Could not adjust shared time"), error: error)
		}
	}
}

final class ActivityBoundaryChoicesViewController: UITableViewController {
	private let activityID: String
	private let choices: [ActivityBoundarySnapshot]
	private let choose: (ActivityBoundarySnapshot) -> Void
	init(activityID: String, choices: [ActivityBoundarySnapshot], choose: @escaping (ActivityBoundarySnapshot) -> Void) {
		self.activityID = activityID; self.choices = choices; self.choose = choose
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(activityID:choices:choose:)") }
	override func viewDidLoad() {
		super.viewDidLoad(); title = "Choose Shared Time"
		tableView.accessibilityIdentifier = "activityBoundaryChoices"
		tableView.rowHeight = UITableView.automaticDimension; tableView.estimatedRowHeight = 96
	}
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { choices.count }
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let snapshot = choices[indexPath.row]
		let previous = snapshot.secondID == activityID
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.textLabel?.text = previous ? "Previous boundary" : "Next boundary"
		let start = previous ? snapshot.start : snapshot.boundary
		let end = previous ? snapshot.boundary : snapshot.end
		var detail = "\(snapshot.firstName) → \(snapshot.secondName)\n\(display(start)) – \(end.map(display) ?? "Still running")"
		if let note = previous ? snapshot.firstNote : snapshot.secondNote, !note.isEmpty { detail += "\n" + note }
		cell.detailTextLabel?.text = detail; cell.accessoryType = .disclosureIndicator
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .caption1)
		for label in [cell.textLabel, cell.detailTextLabel] {
			label?.numberOfLines = 0; label?.adjustsFontForContentSizeCategory = true
		}
		cell.accessibilityIdentifier = "activityBoundaryChoice.\(snapshot.firstID).\(snapshot.secondID)"
		return cell
	}
	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false); choose(choices[indexPath.row])
	}
	private func display(_ date: Date) -> String {
		injected(CalendarUtil.self).string(for: date, dateStyle: .medium, timeStyle: .medium)
	}
}
