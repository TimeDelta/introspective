import UIKit

import Common
import Samples

/// A comparison of recorded time across two completed weeks of local calendar days.
final class ActivityWeekComparisonViewController: UITableViewController {
	private let day: Date
	private var comparison: ActivityWeekComparison?
	private let dateFormatter: DateIntervalFormatter = {
		let formatter = DateIntervalFormatter()
		formatter.locale = .autoupdatingCurrent
		formatter.calendar = .autoupdatingCurrent
		formatter.timeZone = .autoupdatingCurrent
		formatter.dateStyle = .medium
		formatter.timeStyle = .none
		return formatter
	}()
	private let durationFormatter: DateComponentsFormatter = {
		let formatter = DateComponentsFormatter()
		formatter.allowedUnits = [.hour, .minute, .second]
		formatter.unitsStyle = .abbreviated
		formatter.maximumUnitCount = 2
		return formatter
	}()

	init(endingOn day: Date) {
		self.day = day
		super.init(style: .insetGrouped)
	}

	required init?(coder: NSCoder) { fatalError("Use init(endingOn:)") }

	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Compare Activity Weeks"
		tableView.accessibilityIdentifier = "activityWeekComparison"
		tableView.rowHeight = UITableView.automaticDimension
		tableView.estimatedRowHeight = 86
		refreshControl = UIRefreshControl()
		refreshControl?.addTarget(self, action: #selector(reloadComparison), for: .valueChanged)
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		reloadComparison()
	}

	@objc private func reloadComparison() {
		defer { refreshControl?.endRefreshing() }
		comparison = try? ActivityCatchUpService.compareWeeks(endingOn: day)
		tableView.reloadData()
	}

	override func numberOfSections(in tableView: UITableView) -> Int { comparison == nil ? 1 : 2 }

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		guard let comparison = comparison else { return 1 }
		return section == 0 ? 2 : max(1, comparison.rows.count)
	}

	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		guard comparison != nil else { return nil }
		return section == 0 ? "Recorded time" : "Time by activity"
	}

	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		guard comparison != nil else { return nil }
		if section == 0 {
			return "Each week uses seven complete days. Recorded time counts overlapping entries once, and unrecorded time is unknown."
		}
		return "An activity counts its overlapping entries once. Different activities can share time. Running entries count through the end of each week."
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: "activityWeekComparisonRow") ??
			UITableViewCell(style: .subtitle, reuseIdentifier: "activityWeekComparisonRow")
		cell.selectionStyle = .none
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
		for label in [cell.textLabel, cell.detailTextLabel] {
			label?.numberOfLines = 0
			label?.adjustsFontForContentSizeCategory = true
		}

		guard let comparison = comparison else {
			cell.textLabel?.text = "Could not load activity weeks"
			cell.detailTextLabel?.text = "Pull down to try again."
			cell.accessibilityIdentifier = "activityWeekComparisonError"
			return cell
		}
		if indexPath.section == 0 {
			let recent = indexPath.row == 0
			let week = recent ? comparison.weeks.recent : comparison.weeks.prior
			let recorded = recent ? comparison.recentRecorded : comparison.priorRecorded
			cell.textLabel?.text = recent ? "Recent week" : "Previous week"
			// The model uses an exclusive end. Show the last calendar day included.
			let range = dateFormatter.string(from: week.start, to: week.end.addingTimeInterval(-1))
			let total = recorded > 0 ? "\(durationText(recorded)) recorded" : "No entries"
			cell.detailTextLabel?.text = "\(range)\n\(total)"
			cell.accessibilityIdentifier = recent ? "activityWeekComparisonRecent" : "activityWeekComparisonPrior"
		} else if comparison.rows.isEmpty {
			cell.textLabel?.text = "No activities recorded in these weeks"
			cell.detailTextLabel?.text = nil
			cell.accessibilityIdentifier = "activityWeekComparisonEmpty"
		} else {
			let row = comparison.rows[indexPath.row]
			cell.textLabel?.text = row.name
			cell.detailTextLabel?.text = "Recent week · \(durationText(row.recentDuration))\n" +
				"Previous week · \(durationText(row.priorDuration))"
			cell.accessibilityIdentifier = "activityWeekComparisonActivity.\(row.definitionID)"
		}
		return cell
	}

	private func durationText(_ duration: TimeInterval) -> String {
		guard duration > 0 else { return "No entries" }
		guard duration >= 1 else { return "Less than a second" }
		return durationFormatter.string(from: duration) ?? "Unavailable"
	}
}
