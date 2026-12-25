import UIKit

import Common
import DependencyInjection
import Samples
import UIExtensions

/// Copy remembered details only after the user chooses a new past interval.
final class ActivityCopyViewController: UITableViewController {
	private let snapshot: ActivityCopySnapshot
	private let saved: (ActivityRecordingResult, Date) -> Void
	private var start: Date?
	private var end: Date?
	private var endFollowsDuration = true
	private var saving = false
	private lazy var dateSelection = ActivityReviewDateSelection(owner: self)
	private var duration: TimeInterval { snapshot.end.timeIntervalSince(snapshot.start) }
	init(snapshot: ActivityCopySnapshot, saved: @escaping (ActivityRecordingResult, Date) -> Void) {
		self.snapshot = snapshot; self.saved = saved
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(snapshot:saved:)") }
	override func viewDidLoad() {
		super.viewDidLoad(); title = "Copy Activity"
		tableView.accessibilityIdentifier = "activityCopyEditor"
		tableView.rowHeight = UITableView.automaticDimension; tableView.estimatedRowHeight = 80
		let save = UIBarButtonItem(title: "Save", style: .done, target: self, action: #selector(saveCopy))
		save.accessibilityIdentifier = "saveActivityCopy"
		navigationItem.rightBarButtonItem = save; updateSave()
	}
	override func numberOfSections(in tableView: UITableView) -> Int { 2 }
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : 2 }
	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		section == 0 ? "Copy from" : "New recording"
	}
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		section == 0 ? "The original record stays unchanged. Its activity, note and additional tags will be copied." :
			"Choose Start. End uses the original elapsed duration when it ends in the past; you can adjust it. The new interval can overlap other activities, but cannot overlap another record of this activity. Nothing changes until Save; Undo is available afterward."
	}
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		if indexPath.section == 0 {
			cell.textLabel?.text = snapshot.name
			var detail = "\(display(snapshot.start)) – \(display(snapshot.end))"
			if let note = snapshot.note, !note.isEmpty { detail += "\n" + note }
			if !snapshot.tagNames.isEmpty { detail += "\nTags: " + snapshot.tagNames.joined(separator: ", ") }
			cell.detailTextLabel?.text = detail; cell.selectionStyle = .none
			cell.accessibilityIdentifier = "activityCopySource"
		} else {
			let first = indexPath.row == 0
			cell.textLabel?.text = first ? "Start" : "End"
			cell.detailTextLabel?.text = (first ? start : end).map(display) ?? "Choose time"
			cell.accessoryType = .disclosureIndicator
			cell.accessibilityIdentifier = first ? "activityCopyStart" : "activityCopyEnd"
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
		guard !saving, indexPath.section == 1 else { return }
		chooseTime(changesStart: indexPath.row == 0, source: tableView.cellForRow(at: indexPath))
	}
	private func chooseTime(changesStart: Bool, source: UIView?) {
		let now = Date()
		let sheet = UIAlertController(title: changesStart ? "Start" : "End", message: nil, preferredStyle: .actionSheet)
		if !changesStart {
			let action = UIAlertAction(title: String(localized: "Now"), style: .default) { [weak self] _ in self?.setTime(now, changesStart: false) }
			action.isEnabled = start.map { $0 < now } ?? true
			sheet.addAction(action)
		}
		for minutes in [5, 15, 30] {
			let date = try? ActivityBackdate.date(value: minutes, unit: .minute, now: now)
			let action = UIAlertAction(title: "\(minutes) minutes ago", style: .default) { [weak self] _ in
				guard let date = date else { return }; self?.setTime(date, changesStart: changesStart)
			}
			action.isEnabled = date.map { candidate in
				changesStart ? (endFollowsDuration || end.map { candidate < $0 } ?? true) : (start.map { candidate > $0 } ?? true)
			} ?? false
			sheet.addAction(action)
		}
		sheet.addAction(UIAlertAction(title: String(localized: "Choose time…"), style: .default) { [weak self] _ in
			guard let self = self else { return }
			let initial: Date
			if changesStart {
				let upper = self.endFollowsDuration ? now : min(self.end ?? now, now)
				let suggested = upper.addingTimeInterval(-self.duration)
				initial = self.start ?? Calendar.autoupdatingCurrent.dateInterval(of: .minute, for: suggested)?.start ?? suggested
			} else { initial = self.end ?? min(self.start?.addingTimeInterval(self.duration) ?? now, now) }
			let minimum = changesStart ? nil : self.start
			let maximum = changesStart && !self.endFollowsDuration ? min(self.end ?? now, now) : now
			let bounded = min(max(initial, minimum ?? .distantPast), maximum)
			self.dateSelection.present(initial: bounded, minimum: minimum, maximum: maximum) { [weak self] date in
				self?.setTime(date, changesStart: changesStart)
			}
		})
		sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		if let popover = sheet.popoverPresentationController {
			popover.sourceView = source ?? tableView; popover.sourceRect = source?.bounds ?? tableView.bounds
		}
		present(sheet, animated: false)
	}
	private func setTime(_ date: Date, changesStart: Bool) {
		if changesStart {
			start = date
			if endFollowsDuration {
				let suggested = date.addingTimeInterval(duration)
				end = suggested <= Date() ? suggested : nil
			}
		} else { end = date; endFollowsDuration = false }
		tableView.reloadData(); updateSave()
	}
	private func display(_ date: Date) -> String {
		injected(CalendarUtil.self).string(for: date, dateStyle: .medium, timeStyle: .medium)
	}
	private func validInterval() -> Bool {
		guard let start = start, let end = end else { return false }
		return start < end && end <= Date()
	}
	private func updateSave() { navigationItem.rightBarButtonItem?.isEnabled = !saving && validInterval() }
	@objc private func saveCopy() {
		guard !saving, validInterval(), let start = start, let end = end else { return }
		saving = true; updateSave()
		do {
			let result = try ActivityCopyService.copy(snapshot, from: start, to: end, recordedAt: Date())
			ActivityRecordingUndoSession.shared.record(result, title: "Copied activity")
			saved(result.recording, start)
		} catch {
			saving = false
			updateSave()
			if let recordingError = error as? ActivityRecordingError {
				showError(title: String(localized: "Could not copy activity"), message: recordingError.message)
			} else {
				showError(title: String(localized: "Could not copy activity"), error: error)
			}
		}
	}
}
