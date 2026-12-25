import UIKit

import Common
import DependencyInjection
import Samples
import UIExtensions

/// Preview the exact range and combined content before saving either record.
final class ActivityMergeViewController: UITableViewController {
	private let snapshot: ActivityMergeSnapshot
	private let saved: () -> Void
	private var saving = false
	init(snapshot: ActivityMergeSnapshot, saved: @escaping () -> Void) {
		self.snapshot = snapshot; self.saved = saved
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(snapshot:saved:)") }
	override func viewDidLoad() {
		super.viewDidLoad(); title = "Merge Activities"
		tableView.accessibilityIdentifier = "activityMergeEditor"
		tableView.rowHeight = UITableView.automaticDimension; tableView.estimatedRowHeight = 72
		let merge = UIBarButtonItem(title: "Merge", style: .done, target: self, action: #selector(saveMerge))
		merge.accessibilityIdentifier = "saveActivityMerge"
		navigationItem.rightBarButtonItem = merge
	}
	override func numberOfSections(in tableView: UITableView) -> Int { 2 }
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 3 : 2 }
	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		section == 0 ? snapshot.name : "Combined content"
	}
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		section == 0 ? "These two records will become one. Other activities keep their own times." :
			"Nothing changes until you tap Merge. Both records' notes and tags are kept. Undo is available after saving."
	}
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.selectionStyle = .none
		if indexPath.section == 0 {
			cell.textLabel?.text = ["First record", "Second record", "Merged record"][indexPath.row]
			let start = indexPath.row == 1 ? snapshot.boundary : snapshot.start
			let end = indexPath.row == 0 ? snapshot.boundary : snapshot.end
			cell.detailTextLabel?.text = "\(display(start)) – \(end.map(display) ?? "Still running")"
			cell.accessibilityIdentifier = ["activityMergeFirst", "activityMergeSecond", "activityMergeResult"][indexPath.row]
		} else if indexPath.row == 0 {
			cell.textLabel?.text = "Notes"; cell.detailTextLabel?.text = snapshot.mergedNote ?? "No notes"
			cell.accessibilityIdentifier = "activityMergeNotes"
		} else {
			cell.textLabel?.text = "Tags"
			cell.detailTextLabel?.text = snapshot.tagNames.isEmpty ? "No additional tags" : snapshot.tagNames.joined(separator: ", ")
			cell.accessibilityIdentifier = "activityMergeTags"
		}
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .caption1)
		for label in [cell.textLabel, cell.detailTextLabel] {
			label?.numberOfLines = 0; label?.adjustsFontForContentSizeCategory = true
		}
		return cell
	}
	private func display(_ date: Date) -> String {
		injected(CalendarUtil.self).string(for: date, dateStyle: .medium, timeStyle: .medium)
	}
	@objc private func saveMerge() {
		guard !saving else { return }
		saving = true; navigationItem.rightBarButtonItem?.isEnabled = false
		do {
			let result = try ActivityMergeService.merge(snapshot, recordedAt: Date())
			ActivityRecordingUndoSession.shared.record(result, title: "Merged activities")
			saved()
		} catch {
			saving = false; navigationItem.rightBarButtonItem?.isEnabled = true
			showError(title: String(localized: "Could not merge activities"), error: error)
		}
	}
}

/// Intentional overlaps can produce several neighbors at the same boundary.
/// Choose one saved pair explicitly instead of merging an arbitrary match.
final class ActivityMergeChoicesViewController: UITableViewController {
	private let activityID: String
	private let choices: [ActivityMergeSnapshot]
	private let choose: (ActivityMergeSnapshot) -> Void
	init(activityID: String, choices: [ActivityMergeSnapshot], choose: @escaping (ActivityMergeSnapshot) -> Void) {
		self.activityID = activityID; self.choices = choices; self.choose = choose
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(activityID:choices:choose:)") }
	override func viewDidLoad() {
		super.viewDidLoad(); title = "Choose Adjacent Record"
		tableView.accessibilityIdentifier = "activityMergeChoices"
		tableView.rowHeight = UITableView.automaticDimension; tableView.estimatedRowHeight = 72
	}
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { choices.count }
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let snapshot = choices[indexPath.row]
		let previous = snapshot.secondID == activityID
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.textLabel?.text = previous ? "Merge with previous" : "Merge with next"
		let start = previous ? snapshot.start : snapshot.boundary
		let end = previous ? snapshot.boundary : snapshot.end
		let note = previous ? snapshot.firstNote : snapshot.secondNote
		var detail = "\(display(start)) – \(end.map(display) ?? "Still running")"
		if let note = note, !note.isEmpty { detail += "\n" + note }
		cell.detailTextLabel?.text = detail
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .caption1)
		for label in [cell.textLabel, cell.detailTextLabel] {
			label?.numberOfLines = 0; label?.adjustsFontForContentSizeCategory = true
		}
		cell.accessoryType = .disclosureIndicator
		cell.accessibilityIdentifier = "activityMergeChoice.\(snapshot.firstID).\(snapshot.secondID)"
		return cell
	}
	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		choose(choices[indexPath.row])
	}
	private func display(_ date: Date) -> String {
		injected(CalendarUtil.self).string(for: date, dateStyle: .medium, timeStyle: .medium)
	}
}
