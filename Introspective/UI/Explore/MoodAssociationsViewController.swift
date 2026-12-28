import Charts
import SwiftUI
import UIKit

import Common
import Samples

/// Which recorded activities and medications tend to go with higher or lower mood, the same day or the
/// next, within the user's own records.
final class MoodAssociationsViewController: UITableViewController {
	/// Associations at or below this adjusted p-value are listed first, as the clearer ones.
	static let clearerAdjustedPValue = 0.10

	private enum Section {
		case notEnoughMoods
		case clearer
		case unclear
		case untested
	}

	private let windowControl = UISegmentedControl(items: MoodAssociationService.windowChoices.map {
		String(localized: "\($0) days")
	})
	private var analysis: MoodAssociationAnalysis?
	private var loadError: Error?
	private var sections = [Section]()
	private var clearer = [MoodAssociation]()
	private var unclear = [MoodAssociation]()
	/// Apple Health values for the window shown, kept so that a pull to refresh doesn't drop them.
	private var healthMeasurements = [MoodAssociationMeasurement]()
	private var healthMeasurementsDays: Int?
	/// Counts each load so that a slow Health read for an old window can't replace a newer one.
	private var loadGeneration = 0
	private let mindfulExport = MindfulSessionHealthExport()
	private lazy var shareButton = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(shareLinks))

	init() {
		super.init(style: .insetGrouped)
	}

	required init?(coder: NSCoder) { fatalError("Use init()") }

	override func viewDidLoad() {
		super.viewDidLoad()
		title = String(localized: "Mood Links")
		tableView.accessibilityIdentifier = "moodAssociations"
		tableView.rowHeight = UITableView.automaticDimension
		tableView.estimatedRowHeight = 72
		windowControl.selectedSegmentIndex = 1
		windowControl.accessibilityLabel = String(localized: "Days to look back over")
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
		// Built each time it opens, so the automatic-saving item shows whether it's on.
		let tagsButton = UIBarButtonItem(title: String(localized: "Tags"), menu: UIMenu(children: [
			UIDeferredMenuElement.uncached { [weak self] provide in
				MainActor.assumeIsolated { provide(self?.tagsMenuItems() ?? []) }
			},
		]))
		tagsButton.accessibilityIdentifier = "restful and mindful tags"
		tagsButton.accessibilityHint = String(localized: "Sets which activity tags count as restful or mindful time")
		shareButton.accessibilityIdentifier = "share mood links"
		shareButton.accessibilityLabel = String(localized: "Share links as CSV")
		shareButton.isEnabled = false
		navigationItem.rightBarButtonItems = [tagsButton, shareButton]
		refreshControl = UIRefreshControl()
		refreshControl?.addTarget(self, action: #selector(reload), for: .valueChanged)
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		reload()
	}

	/// Asks which tags count as restful and as mindful, as comma-separated lists, and saves them.
	private func editRestfulMindfulTags() {
		let current = RestfulMindfulTagPreferences.shared.tags
		let alert = UIAlertController(title: String(localized: "Restful and mindful tags"),
			message: String(localized: """
				Time on activities with any of these tags, on the activity or its type, counts as restful or mindful \
				time. Separate tags with commas.
				"""), preferredStyle: .alert)
		alert.addTextField { field in
			field.placeholder = String(localized: "Restful tags")
			field.text = RestfulMindfulTags.list(of: current.restfulTags)
			field.accessibilityIdentifier = "restful tags"
			field.autocapitalizationType = .none
		}
		alert.addTextField { field in
			field.placeholder = String(localized: "Mindful tags")
			field.text = RestfulMindfulTags.list(of: current.mindfulTags)
			field.accessibilityIdentifier = "mindful tags"
			field.autocapitalizationType = .none
		}
		alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		alert.addAction(UIAlertAction(title: String(localized: "Save"), style: .default) { [weak self, weak alert] _ in
			let restful = alert?.textFields?.first?.text ?? ""
			let mindful = alert?.textFields?.last?.text ?? ""
			RestfulMindfulTagPreferences.shared.tags = RestfulMindfulTags(
				restfulTags: RestfulMindfulTags.tags(fromList: restful), mindfulTags: RestfulMindfulTags.tags(fromList: mindful))
			self?.reload()
		})
		present(alert, animated: true)
	}

	private func tagsMenuItems() -> [UIMenuElement] {
		let automatic = UIAction(title: String(localized: "Add Mindful Time to Health Automatically"),
			image: UIImage(systemName: "heart.text.square")) { [weak self] _ in
			self?.setAutomaticMindfulSaving(!MindfulHealthSyncPreferences.shared.isAutomatic)
		}
		automatic.state = MindfulHealthSyncPreferences.shared.isAutomatic ? .on : .off
		return [
			UIAction(title: String(localized: "Choose Restful and Mindful Tags"), image: UIImage(systemName: "tag")) {
				[weak self] _ in self?.editRestfulMindfulTags()
			},
			automatic,
			UIAction(title: String(localized: "Save Mindful Time to Health Now"), image: UIImage(systemName: "arrow.clockwise")) {
				[weak self] _ in self?.saveMindfulTimeToHealth(turningOnAutomaticSaving: false)
			},
		]
	}

	/// Turning it on saves at once, which asks for permission the first time; it stays off if that fails. Turning it
	/// off leaves what was already saved in Apple Health.
	private func setAutomaticMindfulSaving(_ on: Bool) {
		if on {
			saveMindfulTimeToHealth(turningOnAutomaticSaving: true)
		} else {
			MindfulHealthSyncPreferences.shared.isAutomatic = false
		}
	}

	/// Replaces the mindful sessions this app saved to Apple Health with the current mindful-tagged activities.
	private func saveMindfulTimeToHealth(turningOnAutomaticSaving: Bool) {
		mindfulExport.save { [weak self] result in
			MainActor.assumeIsolated {
				if turningOnAutomaticSaving, case .success = result { MindfulHealthSyncPreferences.shared.isAutomatic = true }
				guard let self = self else { return }
				let alert: UIAlertController
				switch result {
				case let .success(count):
					let message = Self.mindfulSaveMessage(count: count)
					alert = UIAlertController(title: String(localized: "Saved to Health"),
						message: turningOnAutomaticSaving ? message + " " + Self.automaticSavingOnMessage : message,
						preferredStyle: .alert)
				case let .failure(error):
					alert = UIAlertController(title: String(localized: "Couldn't save to Health"),
						message: error.localizedDescription, preferredStyle: .alert)
				}
				alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
				self.present(alert, animated: true)
			}
		}
	}

	static let automaticSavingOnMessage = String(localized: """
		From now on, mindful time goes to Apple Health each time you leave Introspective.
		""")

	/// For example, "Saved 12 mindful sessions as Mindful Minutes in Apple Health."
	static func mindfulSaveMessage(count: Int) -> String {
		switch count {
		case 0:
			return String(localized: """
				No finished activities have a mindful tag, so there was nothing to save. Any mindful sessions saved before \
				were removed.
				""")
		case 1: return String(localized: "Saved 1 mindful session as Mindful Minutes in Apple Health.")
		default: return String(localized: "Saved \(count) mindful sessions as Mindful Minutes in Apple Health.")
		}
	}

	/// Shares every link on screen, clearer ones first, as a CSV file.
	@objc private func shareLinks() {
		let links = clearer + unclear
		guard !links.isEmpty else { return }
		let days = MoodAssociationService.windowChoices[max(0, windowControl.selectedSegmentIndex)]
		let file = FileManager.default.temporaryDirectory.appendingPathComponent(Self.csvFileName(days: days))
		do {
			try links.csv().write(to: file, atomically: true, encoding: .utf8)
		} catch {
			let alert = UIAlertController(title: String(localized: "Couldn't prepare the CSV file"),
				message: error.localizedDescription, preferredStyle: .alert)
			alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
			present(alert, animated: true)
			return
		}
		let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
		controller.popoverPresentationController?.barButtonItem = shareButton
		present(controller, animated: true)
	}

	/// For example, "Mood Links, last 180 days.csv".
	static func csvFileName(days: Int) -> String {
		"Mood Links, last \(days) days.csv"
	}

	@objc private func reload() {
		defer { refreshControl?.endRefreshing() }
		let days = MoodAssociationService.windowChoices[max(0, windowControl.selectedSegmentIndex)]
		loadGeneration += 1
		let generation = loadGeneration
		show(days: days, measurements: healthMeasurementsDays == days ? healthMeasurements : [])
		// Recorded data shows at once; Apple Health values join the analysis once they arrive.
		MoodAssociationService.loadHealthMeasurements(lastDays: days) { [weak self] measurements in
			guard let self = self, generation == self.loadGeneration else { return }
			self.healthMeasurements = measurements
			self.healthMeasurementsDays = days
			self.show(days: days, measurements: measurements)
		}
	}

	private func show(days: Int, measurements: [MoodAssociationMeasurement]) {
		do {
			analysis = try MoodAssociationService.analyze(lastDays: days, measurements: measurements)
			loadError = nil
		} catch {
			analysis = nil
			loadError = error
		}
		let associations = analysis?.associations ?? []
		clearer = associations.filter { $0.adjustedPValue <= Self.clearerAdjustedPValue }
		unclear = associations.filter { $0.adjustedPValue > Self.clearerAdjustedPValue }
		sections = []
		if let analysis = analysis, analysis.moodDayCount < MoodAssociationAnalysis.minimumPairedDays {
			sections.append(.notEnoughMoods)
		}
		if !clearer.isEmpty { sections.append(.clearer) }
		if !unclear.isEmpty { sections.append(.unclear) }
		if !(analysis?.untestedFactors.isEmpty ?? true) { sections.append(.untested) }
		if sections.isEmpty { sections.append(.notEnoughMoods) }
		shareButton.isEnabled = !associations.isEmpty
		tableView.reloadData()
	}

	// MARK: - Table View

	override func numberOfSections(in _: UITableView) -> Int { sections.count }

	override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch sections[section] {
		case .notEnoughMoods: return 1
		case .clearer: return clearer.count
		case .unclear: return unclear.count
		case .untested: return analysis?.untestedFactors.count ?? 0
		}
	}

	override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch sections[section] {
		case .notEnoughMoods: return nil
		case .clearer: return String(localized: "Clearer links")
		case .unclear: return String(localized: "Weak or unclear")
		case .untested: return String(localized: "Not enough days to compare")
		}
	}

	override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
		guard section == sections.count - 1 else { return nil }
		return String(localized: """
			These links come from your own records and show what tended to happen together, not what causes what. \
			Mood is each day's average position on its rating scale. On a day with any record, an activity or \
			medication with nothing recorded counts as zero; days with no records at all are left out. Restful and \
			mindful time add up activities with a restful or mindful tag, on the activity or its type, counting \
			overlapping activities once; the Tags button at the top of this screen sets which tags count. Sleep, steps, \
			exercise, resting heart rate and heart rate variability come from Apple Health when Introspective can \
			read them, and only days Health measured count; a night's sleep belongs to the day it ended. The \
			interval and p-values allow for how much each value carries over from one day to the next, and the \
			p-values are adjusted for testing many links at once. "Clearer" means an adjusted p-value of 0.10 or less.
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
		case .notEnoughMoods:
			if loadError != nil {
				cell.textLabel?.text = String(localized: "Your records couldn't be read. Pull down to try again.")
			} else {
				cell.textLabel?.text = String(localized: """
					Record your mood on at least \(MoodAssociationAnalysis.minimumPairedDays) days in this period to see links.
					""")
			}
		case .clearer:
			configure(cell, with: clearer[indexPath.row])
		case .unclear:
			configure(cell, with: unclear[indexPath.row])
		case .untested:
			let factor = analysis!.untestedFactors[indexPath.row]
			cell.textLabel?.text = factor.name
			cell.detailTextLabel?.text = String(localized: """
				Needs at least \(MoodAssociationAnalysis.minimumPairedDays) days with both a mood and this record, and some variation.
				""")
		}
		return cell
	}

	private func configure(_ cell: UITableViewCell, with association: MoodAssociation) {
		cell.textLabel?.text = Self.summary(for: association)
		cell.detailTextLabel?.text = Self.details(for: association)
		cell.selectionStyle = .default
		cell.accessoryType = .disclosureIndicator
		cell.accessibilityHint = String(localized: "Shows each day that went into this link")
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		guard let analysis = analysis else { return }
		let association: MoodAssociation
		switch sections[indexPath.section] {
		case .clearer: association = clearer[indexPath.row]
		case .unclear: association = unclear[indexPath.row]
		case .notEnoughMoods, .untested: return
		}
		let detail = MoodAssociationDetailView(association: association, days: analysis.pairedDays(for: association))
		let controller = UIHostingController(rootView: detail)
		controller.title = association.factor.name
		navigationController?.pushViewController(controller, animated: true)
	}

	/// What the x-axis of a link's chart measures, for example "Minutes of Walk the day before".
	static func valueAxisTitle(for association: MoodAssociation) -> String {
		let name = association.factor.name
		let sameDay = association.lag == .sameDay
		switch association.factor.kind {
		case .activityMinutes:
			return sameDay ? String(localized: "Minutes of \(name)") : String(localized: "Minutes of \(name) the day before")
		case .medicationDoses:
			return sameDay ? String(localized: "Doses of \(name)") : String(localized: "Doses of \(name) the day before")
		case .sleepHours:
			return sameDay ? String(localized: "Hours asleep the night before") : String(localized: "Hours asleep two nights before")
		case .steps:
			return sameDay ? String(localized: "Steps") : String(localized: "Steps the day before")
		case .exerciseMinutes:
			return sameDay ? String(localized: "Exercise minutes") : String(localized: "Exercise minutes the day before")
		case .restingHeartRate:
			return sameDay
				? String(localized: "Resting heart rate (beats per minute)")
				: String(localized: "Resting heart rate the day before (beats per minute)")
		case .heartRateVariability:
			return sameDay
				? String(localized: "Heart rate variability (ms)")
				: String(localized: "Heart rate variability the day before (ms)")
		case .restfulMinutes:
			return sameDay ? String(localized: "Minutes of restful time") : String(localized: "Minutes of restful time the day before")
		case .mindfulMinutes:
			return sameDay ? String(localized: "Minutes of mindful time") : String(localized: "Minutes of mindful time the day before")
		}
	}

	/// For example, "More time on Walk went with a higher mood the same day".
	static func summary(for association: MoodAssociation) -> String {
		let higher = association.correlation >= 0
		let name = association.factor.name
		switch (association.factor.kind, association.lag, higher) {
		case (.activityMinutes, .sameDay, true): return String(localized: "More time on \(name) went with a higher mood the same day")
		case (.activityMinutes, .sameDay, false): return String(localized: "More time on \(name) went with a lower mood the same day")
		case (.activityMinutes, .nextDay, true): return String(localized: "More time on \(name) went with a higher mood the next day")
		case (.activityMinutes, .nextDay, false): return String(localized: "More time on \(name) went with a lower mood the next day")
		case (.medicationDoses, .sameDay, true): return String(localized: "More doses of \(name) went with a higher mood the same day")
		case (.medicationDoses, .sameDay, false): return String(localized: "More doses of \(name) went with a lower mood the same day")
		case (.medicationDoses, .nextDay, true): return String(localized: "More doses of \(name) went with a higher mood the next day")
		case (.medicationDoses, .nextDay, false): return String(localized: "More doses of \(name) went with a lower mood the next day")
		case (.sleepHours, .sameDay, true): return String(localized: "More sleep the night before went with a higher mood")
		case (.sleepHours, .sameDay, false): return String(localized: "More sleep the night before went with a lower mood")
		case (.sleepHours, .nextDay, true): return String(localized: "More sleep went with a higher mood a day later")
		case (.sleepHours, .nextDay, false): return String(localized: "More sleep went with a lower mood a day later")
		case (.steps, .sameDay, true): return String(localized: "More steps went with a higher mood the same day")
		case (.steps, .sameDay, false): return String(localized: "More steps went with a lower mood the same day")
		case (.steps, .nextDay, true): return String(localized: "More steps went with a higher mood the next day")
		case (.steps, .nextDay, false): return String(localized: "More steps went with a lower mood the next day")
		case (.exerciseMinutes, .sameDay, true): return String(localized: "More exercise went with a higher mood the same day")
		case (.exerciseMinutes, .sameDay, false): return String(localized: "More exercise went with a lower mood the same day")
		case (.exerciseMinutes, .nextDay, true): return String(localized: "More exercise went with a higher mood the next day")
		case (.exerciseMinutes, .nextDay, false): return String(localized: "More exercise went with a lower mood the next day")
		case (.restingHeartRate, .sameDay, true): return String(localized: "A higher resting heart rate went with a higher mood the same day")
		case (.restingHeartRate, .sameDay, false): return String(localized: "A higher resting heart rate went with a lower mood the same day")
		case (.restingHeartRate, .nextDay, true): return String(localized: "A higher resting heart rate went with a higher mood the next day")
		case (.restingHeartRate, .nextDay, false): return String(localized: "A higher resting heart rate went with a lower mood the next day")
		case (.heartRateVariability, .sameDay, true): return String(localized: "Higher heart rate variability went with a higher mood the same day")
		case (.heartRateVariability, .sameDay, false): return String(localized: "Higher heart rate variability went with a lower mood the same day")
		case (.heartRateVariability, .nextDay, true): return String(localized: "Higher heart rate variability went with a higher mood the next day")
		case (.heartRateVariability, .nextDay, false): return String(localized: "Higher heart rate variability went with a lower mood the next day")
		case (.restfulMinutes, .sameDay, true): return String(localized: "More restful time went with a higher mood the same day")
		case (.restfulMinutes, .sameDay, false): return String(localized: "More restful time went with a lower mood the same day")
		case (.restfulMinutes, .nextDay, true): return String(localized: "More restful time went with a higher mood the next day")
		case (.restfulMinutes, .nextDay, false): return String(localized: "More restful time went with a lower mood the next day")
		case (.mindfulMinutes, .sameDay, true): return String(localized: "More mindful time went with a higher mood the same day")
		case (.mindfulMinutes, .sameDay, false): return String(localized: "More mindful time went with a lower mood the same day")
		case (.mindfulMinutes, .nextDay, true): return String(localized: "More mindful time went with a higher mood the next day")
		case (.mindfulMinutes, .nextDay, false): return String(localized: "More mindful time went with a lower mood the next day")
		}
	}

	/// For example, "r = 0.58 (95% interval 0.27 to 0.78) · 30 days · adjusted p = 0.002".
	static func details(for association: MoodAssociation) -> String {
		let twoPlaces = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))
		let correlation = association.correlation.formatted(twoPlaces)
		let lower = association.confidenceInterval.lowerBound.formatted(twoPlaces)
		let upper = association.confidenceInterval.upperBound.formatted(twoPlaces)
		let pValue = association.adjustedPValue < 0.001
			? String(localized: "< 0.001")
			: association.adjustedPValue.formatted(.number.precision(.significantDigits(2)))
		return String(localized: """
			r = \(correlation) (95% interval \(lower) to \(upper)) · \(association.pairedDayCount) days · adjusted p = \(pValue)
			""")
	}
}

/// Each day that went into one Mood Links result: the factor's value across, the day's mood up.
struct MoodAssociationDetailView: View {
	let association: MoodAssociation
	let days: [MoodAssociationDay]

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 12) {
				Text(MoodAssociationsViewController.summary(for: association))
					.font(.headline)
				Text(MoodAssociationsViewController.details(for: association))
					.font(.footnote)
					.foregroundStyle(.secondary)
				Chart(days, id: \.moodDay) { day in
					PointMark(
						x: .value(MoodAssociationsViewController.valueAxisTitle(for: association), day.factorValue),
						y: .value(String(localized: "Mood"), day.moodPosition)
					)
					.accessibilityLabel(day.moodDay.formatted(date: .abbreviated, time: .omitted))
				}
				.chartYScale(domain: 0 ... 1)
				.chartXAxisLabel(MoodAssociationsViewController.valueAxisTitle(for: association), alignment: .center)
				.chartYAxisLabel(String(localized: "Mood"))
				.frame(minHeight: 280)
				.accessibilityIdentifier("mood link days")
				Text(String(localized: """
					Each dot is one day with both values. Mood runs from 0, the bottom of your rating scale, to 1, the top; \
					a day with several moods shows their average.
					"""))
					.font(.footnote)
					.foregroundStyle(.secondary)
				ShareLink(
					item: days.csv(
						factorColumn: MoodAssociationsViewController.valueAxisTitle(for: association),
						calendar: .autoupdatingCurrent
					),
					subject: Text(association.factor.name),
					preview: SharePreview(String(localized: "Days behind this Mood Link"))
				) {
					Label(String(localized: "Share days as CSV"), systemImage: "square.and.arrow.up")
				}
				.accessibilityIdentifier("share mood link days")
			}
			.padding()
		}
	}
}
