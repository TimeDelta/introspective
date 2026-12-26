import UIKit

import Common
import Samples

/// How each medication's recorded doses compare with the frequency set on it, over full days, weeks or months.
final class DoseScheduleViewController: UITableViewController {
	private enum Section {
		case noMedications
		case scheduled
		case unscheduled
		case unsupported
	}

	private let windowControl = UISegmentedControl(items: DoseScheduleService.windowChoices.map {
		String(localized: "\($0 / 7) weeks")
	})
	private var analysis: DoseScheduleAnalysis?
	private var loadError: Error?
	private var sections = [Section]()

	init() {
		super.init(style: .insetGrouped)
	}

	required init?(coder: NSCoder) { fatalError("Use init()") }

	override func viewDidLoad() {
		super.viewDidLoad()
		title = String(localized: "Dose Schedule")
		tableView.accessibilityIdentifier = "doseSchedule"
		tableView.rowHeight = UITableView.automaticDimension
		tableView.estimatedRowHeight = 72
		windowControl.selectedSegmentIndex = 0
		windowControl.accessibilityLabel = String(localized: "Weeks to look back over")
		windowControl.addTarget(self, action: #selector(reload), for: .valueChanged)
		let header = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 52))
		windowControl.translatesAutoresizingMaskIntoConstraints = false
		header.addSubview(windowControl)
		NSLayoutConstraint.activate([
			windowControl.leadingAnchor.constraint(equalTo: header.layoutMarginsGuide.leadingAnchor),
			windowControl.trailingAnchor.constraint(equalTo: header.layoutMarginsGuide.trailingAnchor),
			windowControl.centerYAnchor.constraint(equalTo: header.centerYAnchor),
		])
		tableView.tableHeaderView = header
		refreshControl = UIRefreshControl()
		refreshControl?.addTarget(self, action: #selector(reload), for: .valueChanged)
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		reload()
	}

	@objc private func reload() {
		defer { refreshControl?.endRefreshing() }
		let days = DoseScheduleService.windowChoices[max(0, windowControl.selectedSegmentIndex)]
		do {
			analysis = try DoseScheduleService.analyze(lastDays: days)
			loadError = nil
		} catch {
			analysis = nil
			loadError = error
		}
		sections = []
		if let analysis = analysis {
			if !analysis.summaries.isEmpty { sections.append(.scheduled) }
			if !analysis.unscheduled.isEmpty { sections.append(.unscheduled) }
			if !analysis.unsupported.isEmpty { sections.append(.unsupported) }
		}
		if sections.isEmpty { sections.append(.noMedications) }
		tableView.reloadData()
	}

	// MARK: - Table View

	override func numberOfSections(in _: UITableView) -> Int { sections.count }

	override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch sections[section] {
		case .noMedications: return 1
		case .scheduled: return analysis?.summaries.count ?? 0
		case .unscheduled: return analysis?.unscheduled.count ?? 0
		case .unsupported: return analysis?.unsupported.count ?? 0
		}
	}

	override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch sections[section] {
		case .noMedications: return nil
		case .scheduled: return String(localized: "Least on schedule first")
		case .unscheduled: return String(localized: "No frequency set")
		case .unsupported: return String(localized: "Frequency can't be checked by day, week or month")
		}
	}

	override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
		guard section == sections.count - 1 else { return nil }
		return String(localized: """
			Each medication is checked against its own frequency, one full day, week or month at a time. Extra \
			doses in one period don't make up for missed doses in another. The period that holds a medication's \
			start date, if it began partway through, and the period still under way aren't counted. A frequency \
			per hour is checked per day. Doses you took but didn't record count as missed here. This is a record \
			of what you logged, not medical advice; ask your prescriber before changing how you take a medication.
			""")
	}

	override func tableView(_: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.selectionStyle = .none
		cell.textLabel?.numberOfLines = 0
		cell.detailTextLabel?.numberOfLines = 0
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .footnote)
		cell.textLabel?.adjustsFontForContentSizeCategory = true
		cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
		cell.detailTextLabel?.textColor = .secondaryLabel
		switch sections[indexPath.section] {
		case .noMedications:
			if loadError != nil {
				cell.textLabel?.text = String(localized: "Couldn't read your medications.")
				cell.detailTextLabel?.text = String(localized: "Pull down to try again.")
			} else {
				cell.textLabel?.text = String(localized: "No medications yet.")
				cell.detailTextLabel?.text = String(localized: "Add a medication with a frequency on the Record screen to check doses against it.")
			}
		case .scheduled:
			guard let summary = analysis?.summaries[indexPath.row] else { break }
			cell.textLabel?.text = summary.name
			let details = DoseScheduleText.details(for: summary)
			cell.detailTextLabel?.text = details.isEmpty
				? DoseScheduleText.headline(for: summary)
				: DoseScheduleText.headline(for: summary) + "\n" + details
			cell.accessibilityLabel = [summary.name, cell.detailTextLabel?.text ?? ""].joined(separator: ", ")
		case .unscheduled:
			cell.textLabel?.text = analysis?.unscheduled[indexPath.row]
			cell.detailTextLabel?.text = String(localized: "Set a frequency on this medication to check its doses.")
		case .unsupported:
			cell.textLabel?.text = analysis?.unsupported[indexPath.row]
			cell.detailTextLabel?.text = String(localized: "Its frequency uses a unit shorter than an hour or longer than a month.")
		}
		return cell
	}
}
