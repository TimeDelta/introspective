import CoreData
import UIKit

import Common
import DependencyInjection
import Persistence
import Samples
import UIExtensions

/// A dated view of recorded activity and unknown intervals. Overlapping records
/// remain separate; only the gap calculation uses their union.
final class ActivityDayReviewViewController: UITableViewController {
	private static let recordChanged = Notification.Name("activityDayReviewRecordChanged")
	private var selectedDay: Date
	private var snapshot: ActivityCatchUpSnapshot?
	private var focusedActivity: ActivityRecordingDefinition?
	private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
	private var pendingActivityID: String?
	private let dayControl = UISegmentedControl(items: ["Today", "Yesterday"])
	private let dateButton = UIButton(type: .system)
	private let previousButton = UIButton(type: .system)
	private let nextButton = UIButton(type: .system)
	private let summaryLabel = UILabel()
	private let gapJumpButton = UIButton(type: .system)
	private let showAllActivitiesButton = UIButton(type: .system)
	private let startActivityButton = UIButton(type: .system)
	private let recordPastActivityButton = UIButton(type: .system)
	private lazy var dateSelection = ActivityReviewDateSelection(owner: self)
	private lazy var recordingUndoToolbar = ActivityRecordingUndoToolbar(owner: self)
	private let calendar = Calendar.autoupdatingCurrent

	init(day: Date? = nil, activityID: String? = nil) {
		let calendar = Calendar.autoupdatingCurrent
		let today = calendar.startOfDay(for: Date())
		let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
		selectedDay = calendar.startOfDay(for: min(day ?? (activityID == nil ? yesterday : today), today))
		pendingActivityID = activityID
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(day:activityID:)") }
	deinit { observers.forEach(NotificationCenter.default.removeObserver) }

	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Activity Review"
		tableView.accessibilityIdentifier = "activityDayReview"
		tableView.rowHeight = UITableView.automaticDimension
		tableView.estimatedRowHeight = 72
		let reminders = UIBarButtonItem(title: "Reminders", style: .plain,
			target: self, action: #selector(openReminders))
		let compare = UIBarButtonItem(image: UIImage(systemName: "chart.bar.xaxis"), style: .plain,
			target: self, action: #selector(openWeekComparison))
		compare.accessibilityLabel = "Compare weeks"
		compare.accessibilityIdentifier = "compareActivityWeeks"
		navigationItem.rightBarButtonItems = [reminders, compare]
		configureHeader()
		for name in [Notification.Name.activityRecordingChanged, NotificationName.persistenceLayerDidRefresh.toName(), Self.recordChanged] {
			observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				MainActor.assumeIsolated {
					guard let self = self, self.isViewLoaded, self.view.window != nil else { return }
					self.reloadReview()
				}
			})
		}
		refreshControl = UIRefreshControl()
		refreshControl?.addTarget(self, action: #selector(reloadReview), for: .valueChanged)
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		recordingUndoToolbar.show()
		reloadReview()
	}
	override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		recordingUndoToolbar.hide()
	}

	override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		recordingUndoToolbar.show()
		guard let id = pendingActivityID else { return }
		pendingActivityID = nil
		if let running = currentRunning.first(where: { $0.id == id }) {
			chooseEndTime(for: running)
		} else {
			openEditor(activityID: id)
		}
	}

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		guard let header = tableView.tableHeaderView else { return }
		let height = header.systemLayoutSizeFitting(CGSize(width: tableView.bounds.width,
			height: UIView.layoutFittingCompressedSize.height), withHorizontalFittingPriority: .required,
			verticalFittingPriority: .fittingSizeLevel).height
		if header.frame.height != height {
			header.frame.size.height = height
			tableView.tableHeaderView = header
		}
	}

	private var currentRunning: [ActivityRecordingItem] {
		guard let snapshot = snapshot else { return [] }
		guard let focusedActivity = focusedActivity else { return snapshot.running }
		return snapshot.review.runningRecords.filter { $0.definitionID == focusedActivity.id }.map {
			ActivityRecordingItem(id: $0.id, definitionID: $0.definitionID, name: $0.name, start: $0.start)
		}
	}
	private var completed: [ActivityReviewRecord] {
		let definitionID = focusedActivity?.id
		return snapshot?.review.records.filter { $0.end != nil && (definitionID == nil || $0.definitionID == definitionID) } ?? []
	}

	private func configureHeader() {
		let header = UIView()
		let buttons = UIStackView(arrangedSubviews: [previousButton, dateButton, nextButton])
		buttons.axis = .horizontal; buttons.alignment = .center; buttons.spacing = 12
		dateButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
		previousButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
		nextButton.setImage(UIImage(systemName: "chevron.right"), for: .normal)
		previousButton.accessibilityLabel = "Previous day"
		nextButton.accessibilityLabel = "Next day"
		previousButton.addTarget(self, action: #selector(previousDay), for: .touchUpInside)
		nextButton.addTarget(self, action: #selector(nextDay), for: .touchUpInside)
		dateButton.addTarget(self, action: #selector(chooseDay), for: .touchUpInside)
		dateButton.accessibilityIdentifier = "chooseActivityReviewDate"
		dateButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
		dateButton.titleLabel?.adjustsFontForContentSizeCategory = true
		dateButton.titleLabel?.numberOfLines = 0
		dayControl.accessibilityIdentifier = "activityReviewDay"
		dayControl.addTarget(self, action: #selector(dayChosen), for: .valueChanged)
		summaryLabel.font = .preferredFont(forTextStyle: .footnote)
		summaryLabel.adjustsFontForContentSizeCategory = true
		summaryLabel.textColor = .secondaryLabel; summaryLabel.numberOfLines = 0
		summaryLabel.accessibilityIdentifier = "activityReviewSummary"
		var gapJumpConfiguration = UIButton.Configuration.plain()
		gapJumpConfiguration.image = UIImage(systemName: "arrow.down")
		gapJumpConfiguration.imagePlacement = .trailing
		gapJumpConfiguration.imagePadding = 8
		gapJumpConfiguration.buttonSize = .large
		gapJumpButton.configuration = gapJumpConfiguration
		gapJumpButton.contentHorizontalAlignment = .leading
		gapJumpButton.accessibilityLabel = "Jump to unrecorded intervals"
		gapJumpButton.accessibilityIdentifier = "jumpToActivityReviewGaps"
		gapJumpButton.addTarget(self, action: #selector(jumpToGaps), for: .touchUpInside)
		gapJumpButton.isHidden = true
		var showAllConfiguration = UIButton.Configuration.plain()
		showAllConfiguration.title = "Show All Activities"
		showAllConfiguration.buttonSize = .large
		showAllActivitiesButton.configuration = showAllConfiguration
		showAllActivitiesButton.accessibilityIdentifier = "showAllActivityReviewActivities"
		showAllActivitiesButton.addTarget(self, action: #selector(showAllActivities), for: .touchUpInside)
		showAllActivitiesButton.isHidden = true
		var startConfiguration = UIButton.Configuration.plain()
		startConfiguration.title = "Start activity…"
		startConfiguration.buttonSize = .large
		startActivityButton.configuration = startConfiguration
		startActivityButton.accessibilityIdentifier = "startActivityFromReview"
		startActivityButton.addTarget(self, action: #selector(chooseActivityToStart), for: .touchUpInside)
		startActivityButton.isHidden = true
		var recordPastConfiguration = UIButton.Configuration.plain()
		recordPastConfiguration.title = "Record past activity…"
		recordPastConfiguration.buttonSize = .large
		recordPastActivityButton.configuration = recordPastConfiguration
		recordPastActivityButton.accessibilityIdentifier = "recordPastActivityFromReview"
		recordPastActivityButton.addTarget(self, action: #selector(recordPastActivity), for: .touchUpInside)
		recordPastActivityButton.isHidden = true
		let stack = UIStackView(arrangedSubviews: [dayControl, buttons, summaryLabel, gapJumpButton,
			showAllActivitiesButton, startActivityButton, recordPastActivityButton])
		stack.axis = .vertical; stack.spacing = 12; stack.translatesAutoresizingMaskIntoConstraints = false
		header.addSubview(stack)
		NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
			stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
			stack.topAnchor.constraint(equalTo: header.topAnchor, constant: 12),
			stack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -12),
			previousButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
			nextButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
			previousButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
			nextButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)])
		header.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 170)
		tableView.tableHeaderView = header
	}

	@objc private func reloadReview() {
		defer { refreshControl?.endRefreshing() }
		do {
			snapshot = try ActivityCatchUpService.loadDay(selectedDay)
			tableView.backgroundView = nil
		} catch {
			snapshot = nil
			let label = UILabel(); label.text = "Could not load activities. Pull to try again."
			label.numberOfLines = 0; label.textAlignment = .center
			tableView.backgroundView = label
			showError(title: String(localized: "Could not load activities"), error: error)
		}
		let today = calendar.startOfDay(for: Date())
		let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
		dayControl.selectedSegmentIndex = calendar.isDate(selectedDay, inSameDayAs: today) ? 0 :
			(yesterday.map { calendar.isDate(selectedDay, inSameDayAs: $0) } == true ? 1 : UISegmentedControl.noSegment)
		dateButton.setTitle(injected(CalendarUtil.self).string(for: selectedDay, dateStyle: .long, timeStyle: .none), for: .normal)
		dateButton.accessibilityLabel = "Choose review date"
		dateButton.accessibilityValue = dateButton.title(for: .normal)
		nextButton.isEnabled = selectedDay < today
		gapJumpButton.isHidden = focusedActivity != nil || (snapshot?.review.gaps.isEmpty ?? true)
		showAllActivitiesButton.isHidden = focusedActivity == nil
		let hasStoppedActivity = snapshot.map { !stoppedDefinitions($0.definitions, running: $0.running).isEmpty } ?? false
		startActivityButton.isHidden = focusedActivity != nil || !hasStoppedActivity
		recordPastActivityButton.isHidden = focusedActivity != nil || (snapshot?.definitions.isEmpty ?? true)
		if let focus = focusedActivity {
			let name = snapshot?.definitions.first { $0.id == focus.id }?.name ?? focus.name
			let empty = snapshot != nil && currentRunning.isEmpty && completed.isEmpty
			summaryLabel.text = empty ? "Showing \(name) · No entries on this date" : "Showing \(name)"
		} else if let review = snapshot?.review {
			let recorded = "\(review.records.count) recorded \(review.records.count == 1 ? "entry" : "entries")"
			let gapCount = review.gaps.count
			let summary = gapCount == 0 ? "\(recorded) · No unrecorded intervals" : recorded
			summaryLabel.text = "\(summary). Overlapping activities are kept."
			let intervals = "\(gapCount) unrecorded \(gapCount == 1 ? "interval" : "intervals")"
			gapJumpButton.configuration?.title = intervals
			gapJumpButton.accessibilityValue = intervals
		} else { summaryLabel.text = nil }
		tableView.reloadData(); view.setNeedsLayout()
	}

	@objc private func jumpToGaps() {
		guard focusedActivity == nil, snapshot?.review.gaps.isEmpty == false else { return }
		let firstGap = IndexPath(row: 0, section: 2)
		tableView.layoutIfNeeded()
		guard tableView.numberOfSections > firstGap.section, tableView.numberOfRows(inSection: firstGap.section) > 0 else { return }
		let voiceOver = UIAccessibility.isVoiceOverRunning
		tableView.scrollToRow(at: firstGap, at: .top, animated: !voiceOver && !UIAccessibility.isReduceMotionEnabled)
		if voiceOver {
			tableView.layoutIfNeeded()
			if let cell = tableView.cellForRow(at: firstGap) {
				UIAccessibility.post(notification: .layoutChanged, argument: cell)
			}
		}
	}

	@objc private func showAllActivities() {
		focusedActivity = nil
		reloadReview()
	}

	@objc private func dayChosen() {
		let today = calendar.startOfDay(for: Date())
		selectedDay = dayControl.selectedSegmentIndex == 0 ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
		reloadReview()
	}
	@objc private func previousDay() { moveDay(-1) }
	@objc private func nextDay() { moveDay(1) }
	private func moveDay(_ amount: Int) {
		guard let date = calendar.date(byAdding: .day, value: amount, to: selectedDay),
			date <= calendar.startOfDay(for: Date()) else { return }
		selectedDay = date; reloadReview()
	}
	@objc private func chooseDay() {
		dateSelection.present(initial: selectedDay, maximum: Date(), mode: .date) { [weak self] date in
			self?.selectedDay = date; self?.reloadReview()
		}
	}
	@objc private func openReminders() {
		navigationController?.pushViewController(ActivityRemindersViewController(style: .grouped), animated: true)
	}
	@objc private func openWeekComparison() {
		let comparison = ActivityWeekComparisonViewController(endingOn: selectedDay) { [weak self] day, activity in
			guard let self = self else { return }
			self.selectedDay = day
			self.focusedActivity = activity
			self.tableView.setContentOffset(CGPoint(x: 0, y: -self.tableView.adjustedContentInset.top), animated: false)
			self.navigationController?.popToViewController(self, animated: true)
		}
		navigationController?.pushViewController(comparison, animated: true)
	}

	override func numberOfSections(in tableView: UITableView) -> Int {
		guard snapshot != nil else { return 0 }
		// Gaps describe the whole day, so they are only shown in the full review.
		return focusedActivity == nil ? 3 : 2
	}
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section { case 0: return currentRunning.count; case 1: return completed.count; default: return snapshot?.review.gaps.count ?? 0 }
	}
	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch section {
		case 0: return currentRunning.isEmpty ? nil : "Still running now"
		case 1:
			if !completed.isEmpty { return "Recorded activities" }
			return focusedActivity == nil ? "No completed activities" : nil
		default: return snapshot?.review.gaps.isEmpty == true ? "No unrecorded intervals" : "No activity recorded"
		}
	}
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		if section == 0, !currentRunning.isEmpty { return "Running timers include activities started on earlier days. Ending one leaves the others running. Swipe an entry to adjust a shared time or merge adjacent records." }
		if section == 1, !completed.isEmpty { return "Swipe an entry to copy it to another time, adjust a shared time or merge adjacent records." }
		if section == 2 { return "Unrecorded time is unknown. Fill only the intervals you remember; a complete day is not required." }
		return nil
	}
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .caption1)
		for label in [cell.textLabel, cell.detailTextLabel] { label?.numberOfLines = 0; label?.adjustsFontForContentSizeCategory = true }
		cell.accessoryType = .disclosureIndicator
		switch indexPath.section {
		case 0:
			let item = currentRunning[indexPath.row]
			cell.textLabel?.text = item.name
			cell.detailTextLabel?.text = subtitle("Started \(display(item.start)) · Still running", activityID: item.id)
			cell.accessibilityIdentifier = "activityReviewRunning.\(item.id)"
		case 1:
			let item = completed[indexPath.row]
			cell.textLabel?.text = item.name
			cell.detailTextLabel?.text = subtitle("\(display(item.start)) – \(display(item.end!))", activityID: item.id)
			cell.accessibilityIdentifier = "activityReviewRecord.\(item.id)"
		default:
			let gap = snapshot!.review.gaps[indexPath.row]
			cell.textLabel?.text = "No activity recorded"
			cell.detailTextLabel?.text = "\(display(gap.start)) – \(display(gap.end))"
			cell.accessibilityIdentifier = "activityReviewGap.\(indexPath.row)"
		}
		return cell
	}
	private func subtitle(_ timing: String, activityID: String) -> String {
		guard let note = snapshot?.notePreviewsByActivityID[activityID] else { return timing }
		return "\(timing)\n\(note)"
	}
	private func display(_ date: Date) -> String {
		injected(CalendarUtil.self).string(for: date,
			dateStyle: calendar.isDate(date, inSameDayAs: selectedDay) ? .none : .short, timeStyle: .medium)
	}
	override func tableView(_ tableView: UITableView,
		trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
		let id: String
		if indexPath.section == 0, currentRunning.indices.contains(indexPath.row) {
			id = currentRunning[indexPath.row].id
		} else if indexPath.section == 1, completed.indices.contains(indexPath.row) {
			id = completed[indexPath.row].id
		} else { return nil }
		let action = UIContextualAction(style: .normal, title: "Merge…") { [weak self] _, _, completion in
			completion(true)
			DispatchQueue.main.async { self?.openMerge(activityID: id) }
		}
		action.accessibilityLabel = "Merge activity records"
		action.backgroundColor = .systemBlue
		let adjust = UIContextualAction(style: .normal, title: "Adjust time…") { [weak self] _, _, completion in
			completion(true)
			DispatchQueue.main.async { self?.openBoundary(activityID: id) }
		}
		adjust.accessibilityLabel = "Adjust shared activity time"
		adjust.backgroundColor = .systemIndigo
		var actions = [adjust, action]
		if indexPath.section == 1 {
			let copy = UIContextualAction(style: .normal, title: "Copy…") { [weak self] _, _, completion in
				completion(true)
				DispatchQueue.main.async { self?.openCopy(activityID: id) }
			}
			copy.accessibilityLabel = "Copy activity record"; copy.backgroundColor = .systemTeal
			actions.append(copy)
		}
		let configuration = UISwipeActionsConfiguration(actions: actions)
		configuration.performsFirstActionWithFullSwipe = false
		return configuration
	}

	private func openCopy(activityID: String) {
		do {
			let snapshot = try ActivityCopyService.snapshot(activityID: activityID)
			let editor = ActivityCopyViewController(snapshot: snapshot) { [weak self] result, start in
				guard let self = self else { return }
				self.selectedDay = self.calendar.startOfDay(for: start)
				self.navigationController?.popToViewController(self, animated: false)
				if let id = result.autoNoteActivityIDs.first { self.openEditor(activityID: id, focusNote: true) }
			}
			navigationController?.pushViewController(editor, animated: true)
		} catch { showError(title: String(localized: "Could not load activity copy"), error: error) }
	}

	private func openBoundary(activityID: String) {
		do {
			let choices = try ActivityBoundaryService.choices(activityID: activityID)
			guard !choices.isEmpty else {
				showError(title: String(localized: "No shared time to adjust"), message: String(localized: "Choose neighboring records with a shared end and start. Gaps and overlaps can be edited in their individual records."))
				return
			}
			if choices.count == 1 { showBoundary(choices[0]) }
			else {
				let chooser = ActivityBoundaryChoicesViewController(activityID: activityID, choices: choices) { [weak self] in self?.showBoundary($0) }
				navigationController?.pushViewController(chooser, animated: true)
			}
		} catch { showError(title: String(localized: "Could not load shared times"), error: error) }
	}

	private func showBoundary(_ snapshot: ActivityBoundarySnapshot) {
		let editor = ActivityBoundaryViewController(snapshot: snapshot) { [weak self] in
			guard let self = self else { return }
			self.navigationController?.popToViewController(self, animated: false)
		}
		navigationController?.pushViewController(editor, animated: true)
	}

	private func openMerge(activityID: String) {
		do {
			let choices = try ActivityMergeService.choices(activityID: activityID)
			guard !choices.isEmpty else {
				showError(title: String(localized: "No adjacent record to merge"), message: String(localized: "Choose two records of the same activity and source that meet at exactly the same time. Gaps and overlaps are kept."))
				return
			}
			if choices.count == 1 { showMerge(choices[0]) }
			else {
				let chooser = ActivityMergeChoicesViewController(activityID: activityID, choices: choices) { [weak self] in self?.showMerge($0) }
				navigationController?.pushViewController(chooser, animated: true)
			}
		} catch { showError(title: String(localized: "Could not load merge choices"), error: error) }
	}

	private func showMerge(_ snapshot: ActivityMergeSnapshot) {
		let editor = ActivityMergeViewController(snapshot: snapshot) { [weak self] in
			guard let self = self else { return }
			self.navigationController?.popToViewController(self, animated: false)
		}
		navigationController?.pushViewController(editor, animated: true)
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		switch indexPath.section {
		case 0:
			guard currentRunning.indices.contains(indexPath.row) else { return }
			showRunningActions(currentRunning[indexPath.row], source: tableView.cellForRow(at: indexPath))
		case 1:
			guard completed.indices.contains(indexPath.row) else { return }
			openEditor(activityID: completed[indexPath.row].id)
		default:
			guard let snapshot = snapshot, snapshot.review.gaps.indices.contains(indexPath.row) else { return }
			openPastActivityEditor(bounds: snapshot.review.gaps[indexPath.row], fillsGap: true)
		}
	}

	@objc private func recordPastActivity() {
		guard let day = calendar.dateInterval(of: .day, for: selectedDay), day.start < Date() else { return }
		openPastActivityEditor(bounds: day, fillsGap: false)
	}

	private func openPastActivityEditor(bounds: DateInterval, fillsGap: Bool) {
		let editor = ActivityPastRecordViewController(bounds: bounds, fillsGap: fillsGap) { [weak self] result in
			self?.showRecordingResult(result)
		}
		navigationController?.pushViewController(editor, animated: true)
	}

	private func showRunningActions(_ item: ActivityRecordingItem, source: UIView?) {
		let sheet = UIAlertController(title: item.name, message: String(localized: "Other running activities keep their own times."), preferredStyle: .actionSheet)
		sheet.addAction(UIAlertAction(title: String(localized: "Stop now"), style: .default) { [weak self] _ in self?.finish(item, at: Date()) })
		sheet.addAction(UIAlertAction(title: String(localized: "End earlier…"), style: .default) { [weak self] _ in
			DispatchQueue.main.async { self?.chooseEndTime(for: item) }
		})
		if let snapshot = snapshot, !stoppedDefinitions(snapshot.definitions, running: snapshot.running).isEmpty {
			sheet.addAction(UIAlertAction(title: String(localized: "Switch now…"), style: .default) { [weak self, weak sheet] _ in
				let choose: () -> Void = { [weak self] in self?.chooseSwitchTarget(for: item) }
				if let sheet = sheet, sheet.presentingViewController != nil {
					sheet.dismiss(animated: false, completion: choose)
				} else {
					choose()
				}
			})
		}
		sheet.addAction(UIAlertAction(title: String(localized: "Edit record"), style: .default) { [weak self] _ in self?.openEditor(activityID: item.id) })
		sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		if let popover = sheet.popoverPresentationController {
			popover.sourceView = source ?? tableView; popover.sourceRect = source?.bounds ?? tableView.bounds
		}
		present(sheet, animated: false)
	}

	private func stoppedDefinitions(_ definitions: [ActivityRecordingDefinition],
		running: [ActivityRecordingItem]) -> [ActivityRecordingDefinition] {
		let runningIDs = Set(running.map(\.definitionID))
		return definitions.filter { !runningIDs.contains($0.id) }
	}

	@objc private func chooseActivityToStart() {
		do {
			let latest = try ActivityQuickRecorder.snapshot()
			showStoppedActivityChooser(latest, title: "Start Activity Now", tableIdentifier: "activityReviewStartTargets",
				rowIdentifierPrefix: "activityReviewStartTarget.") { [weak self] target in
				self?.startNow(target)
			}
		} catch {
			showError(title: String(localized: "Could not load activities"), error: error)
		}
	}

	private func chooseSwitchTarget(for item: ActivityRecordingItem) {
		do {
			let latest = try ActivityQuickRecorder.snapshot()
			guard latest.running.contains(where: { $0.id == item.id }) else {
				reloadReview()
				showError(title: String(localized: "Activity is no longer running"), message: nil)
				return
			}
			showStoppedActivityChooser(latest, title: "Switch now from \(item.name)",
				tableIdentifier: "activityReviewSwitchTargets", rowIdentifierPrefix: "activityReviewSwitchTarget.") { [weak self] target in
				self?.switchNow(from: item, to: target)
			}
		} catch {
			showError(title: String(localized: "Could not load activities"), error: error)
		}
	}

	private func showStoppedActivityChooser(_ latest: ActivityRecordingSnapshot, title: String,
		tableIdentifier: String, rowIdentifierPrefix: String, choose: @escaping (ActivityRecordingDefinition) -> Void) {
		let targets = stoppedDefinitions(latest.definitions, running: latest.running)
		guard !targets.isEmpty else {
			reloadReview()
			showError(title: String(localized: "No stopped activities available"), message: nil)
			return
		}
		let chooser = ActivityDefinitionChooserViewController(definitions: targets, title: title,
			tableIdentifier: tableIdentifier, rowIdentifierPrefix: rowIdentifierPrefix) { [weak self] target in
			DispatchQueue.main.async {
				guard let self = self, self.navigationController?.topViewController === self else { return }
				choose(target)
			}
		}
		chooser.navigationItem.hidesSearchBarWhenScrolling = false
		navigationController?.pushViewController(chooser, animated: true)
	}

	private func startNow(_ target: ActivityRecordingDefinition) {
		let now = Date()
		do {
			let undoable = try ActivityQuickRecorder.startWithUndo(definitionID: target.id, at: now, recordedAt: now)
			ActivityRecordingUndoSession.shared.record(undoable, title: "Started activity")
			showRecordingResult(undoable.recording)
		} catch {
			reloadReview()
			showError(title: String(localized: "Could not start activity"), error: error)
		}
	}

	private func switchNow(from source: ActivityRecordingItem, to target: ActivityRecordingDefinition) {
		let now = Date()
		do {
			let undoable = try ActivityQuickRecorder.switchActivityWithUndo(from: source.id, to: target.id, at: now, recordedAt: now)
			ActivityRecordingUndoSession.shared.record(undoable, title: "Switched activities")
			showRecordingResult(undoable.recording)
		} catch {
			reloadReview()
			showError(title: String(localized: "Could not switch activities"), error: error)
		}
	}

	private func chooseEndTime(for item: ActivityRecordingItem) {
		let now = Date()
		let reviewEnd = snapshot?.review.reviewInterval.end
		let initial = reviewEnd.flatMap { $0 > item.start ? min($0, now) : nil } ?? now
		dateSelection.present(initial: initial, minimum: item.start, maximum: now) { [weak self] date in
			self?.finish(item, at: date)
		}
	}
	private func finish(_ item: ActivityRecordingItem, at date: Date) {
		do {
			let undoable = try ActivityQuickRecorder.stopWithUndo(activityID: item.id, at: date, recordedAt: Date())
			ActivityRecordingUndoSession.shared.record(undoable, title: "Stopped activity")
			showRecordingResult(undoable.recording)
		} catch { reloadReview(); showError(title: String(localized: "Could not finish activity"), error: error) }
	}

	private func showRecordingResult(_ result: ActivityRecordingResult) {
		reloadReview()
		if let id = result.autoNoteActivityIDs.first { openEditor(activityID: id, focusNote: true) }
	}

	private func openEditor(activityID: String, focusNote: Bool = false) {
		do {
			let activity = try ActivityCatchUpService.activity(id: activityID)
			let controller: EditActivityTableViewControllerImpl = viewController(named: "editActivity", fromStoryboard: "RecordData")
			controller.activity = activity; controller.autoFocusNote = focusNote
			controller.notificationToSendOnAccept = Self.recordChanged
			navigationController?.pushViewController(controller, animated: false)
		} catch { reloadReview(); showError(title: String(localized: "Activity unavailable"), error: error) }
	}
}

private final class ActivityPastRecordViewController: UITableViewController {
	private let bounds: DateInterval
	private let fillsGap: Bool
	private var start: Date?
	private var end: Date?
	private var definition: ActivityRecordingDefinition?
	private let noteView = UITextView()
	private lazy var noteCell: UITableViewCell = {
		let cell = UITableViewCell()
		cell.selectionStyle = .none
		noteView.translatesAutoresizingMaskIntoConstraints = false
		cell.contentView.addSubview(noteView)
		let margins = cell.contentView.layoutMarginsGuide
		NSLayoutConstraint.activate([
			noteView.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
			noteView.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
			noteView.topAnchor.constraint(equalTo: margins.topAnchor),
			noteView.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
			noteView.heightAnchor.constraint(equalToConstant: 112),
		])
		return cell
	}()
	private var saving = false
	private let saved: (ActivityRecordingResult) -> Void
	private lazy var dateSelection = ActivityReviewDateSelection(owner: self)
	private var partialDurationMinutes: [Int] {
		fillsGap ? [5, 15, 30].filter { TimeInterval($0 * 60) < bounds.duration } : []
	}
	private var selectedInterval: DateInterval? {
		guard let start = start, let end = end, start < end,
			start >= bounds.start, end <= bounds.end, end <= Date() else { return nil }
		return DateInterval(start: start, end: end)
	}

	init(bounds: DateInterval, fillsGap: Bool, saved: @escaping (ActivityRecordingResult) -> Void) {
		self.bounds = bounds
		self.fillsGap = fillsGap
		self.saved = saved
		if fillsGap {
			start = bounds.start
			end = bounds.end
		}
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(bounds:fillsGap:saved:)") }
	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Record Past Activity"
		tableView.accessibilityIdentifier = fillsGap ? "activityGapEditor" : "activityPastEditor"
		tableView.rowHeight = UITableView.automaticDimension; tableView.estimatedRowHeight = 72
		tableView.keyboardDismissMode = .onDrag
		noteView.font = .preferredFont(forTextStyle: .body)
		noteView.adjustsFontForContentSizeCategory = true
		noteView.backgroundColor = .clear
		noteView.accessibilityLabel = "Activity note"
		noteView.accessibilityIdentifier = "activityRecordingNote"
		UITestFixtureLoader.configureLiteralInputForUITesting(noteView)
		navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Save", style: .done, target: self, action: #selector(save))
		updateSave()
	}
	override func numberOfSections(in tableView: UITableView) -> Int { 2 }
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		section == 1 ? 1 : (partialDurationMinutes.isEmpty ? 3 : 4)
	}
	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		section == 1 ? "Optional note" : nil
	}
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		guard section == 0 else { return nil }
		return fillsGap ? "The interval starts and ends at neighboring records or the day's boundary. Adjust it to the time you remember. Existing activities are not changed." :
			"Choose the start and end on this day. Different activities can overlap."
	}
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		if indexPath.section == 1 { return noteCell }
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil); cell.accessoryType = .disclosureIndicator
		cell.textLabel?.text = ["Activity", "Start", "End", "Use part of this gap"][indexPath.row]
		switch indexPath.row {
		case 0: cell.detailTextLabel?.text = definition?.name ?? "Choose an activity"
		case 1, 2:
			let date = indexPath.row == 1 ? start : end
			cell.detailTextLabel?.text = date.map {
				injected(CalendarUtil.self).string(for: $0, dateStyle: .medium, timeStyle: .medium)
			} ?? "Choose a time"
		default: break
		}
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .caption1)
		for label in [cell.textLabel, cell.detailTextLabel] { label?.numberOfLines = 0; label?.adjustsFontForContentSizeCategory = true }
		let prefix = fillsGap ? "activityGap" : "activityPast"
		cell.accessibilityIdentifier = prefix + ["Definition", "Start", "End", "Part"][indexPath.row]
		return cell
	}
	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		guard indexPath.section == 0 else { return }
		tableView.deselectRow(at: indexPath, animated: false)
		view.endEditing(true)
		switch indexPath.row {
		case 0: chooseDefinition()
		case 3: chooseGapPart(source: tableView.cellForRow(at: indexPath))
		default: chooseTime(changesStart: indexPath.row == 1)
		}
	}

	private func chooseDefinition() {
		let select: (ActivityRecordingDefinition) -> Void = { [weak self] selected in
			self?.definition = selected
			self?.tableView.reloadData()
			self?.updateSave()
		}
		do {
			let context = fillsGap ? try ActivityCatchUpService.choices(for: bounds) : nil
			let definitions = try context?.definitions ?? ActivityQuickRecorder.snapshot().definitions
			let selectedID = definition?.id
			definition = definitions.first { $0.id == selectedID }
			tableView.reloadData(); updateSave()
			guard !definitions.isEmpty else {
				showError(title: String(localized: "No activities available"), message: String(localized: "Create an activity in Record → Activities first."))
				return
			}
			let chooser: UIViewController
			if let context = context {
				chooser = ActivityReviewDefinitionChooser(context: context, selectedID: definition?.id, choose: select)
			} else {
				let all = ActivityDefinitionChooserViewController(definitions: definitions, selectedID: definition?.id,
					title: "Choose Activity", tableIdentifier: "activityPastDefinitions",
					rowIdentifierPrefix: "activityPastChoice.", choose: select)
				all.navigationItem.hidesSearchBarWhenScrolling = false
				chooser = all
			}
			navigationController?.pushViewController(chooser, animated: true)
		} catch {
			showError(title: String(localized: "Could not load activity choices"), error: error)
		}
	}

	private func chooseTime(changesStart: Bool) {
		let minimum = changesStart ? bounds.start : (start ?? bounds.start)
		let maximum = min(changesStart ? (end ?? bounds.end) : bounds.end, Date())
		guard minimum <= maximum else { return }
		let suggested = changesStart ? (end?.addingTimeInterval(-30 * 60) ?? minimum) : minimum.addingTimeInterval(30 * 60)
		let initial = min(maximum, max(minimum, (changesStart ? start : end) ?? suggested))
		dateSelection.present(initial: initial, minimum: minimum, maximum: maximum) { [weak self] date in
			guard let self = self else { return }
			if changesStart { self.start = date } else { self.end = date }
			self.tableView.reloadData(); self.updateSave()
		}
	}

	private func chooseGapPart(source: UIView?) {
		let sheet = UIAlertController(title: String(localized: "Use part of this gap"), message: nil, preferredStyle: .actionSheet)
		let portions = partialDurationMinutes.flatMap { minutes -> [(title: String, start: Date, end: Date)] in
			let duration = TimeInterval(minutes * 60)
			return [
				("First \(minutes) minutes", bounds.start, bounds.start.addingTimeInterval(duration)),
				("Last \(minutes) minutes", bounds.end.addingTimeInterval(-duration), bounds.end),
			]
		}
		for portion in portions + [("Whole gap", bounds.start, bounds.end)] {
			sheet.addAction(UIAlertAction(title: portion.title, style: .default) { [weak self] _ in
				guard let self = self else { return }
				self.start = portion.start
				self.end = portion.end
				self.tableView.reloadData()
				self.updateSave()
			})
		}
		sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		if let popover = sheet.popoverPresentationController {
			popover.sourceView = source ?? tableView
			popover.sourceRect = source?.bounds ?? tableView.bounds
		}
		present(sheet, animated: false)
	}

	private func updateSave() {
		navigationItem.rightBarButtonItem?.isEnabled = !saving && definition != nil && selectedInterval != nil
	}
	@objc private func save() {
		guard !saving, let definition = definition, let interval = selectedInterval else { return }
		saving = true
		updateSave()
		view.endEditing(true)
		do {
			let undoable = fillsGap ? try ActivityCatchUpService.recordGapWithUndo(definitionID: definition.id,
				from: interval.start, to: interval.end, note: noteView.text) : try ActivityQuickRecorder.recordPastWithUndo(
				definitionID: definition.id, from: interval.start, to: interval.end, note: noteView.text)
			ActivityRecordingUndoSession.shared.record(undoable, title: "Recorded past activity")
			guard let navigation = navigationController else { return }
			navigation.popViewController(animated: false)
			saved(undoable.recording)
		} catch {
			saving = false
			if let refreshed = try? ActivityQuickRecorder.snapshot() {
				self.definition = refreshed.definitions.first { $0.id == definition.id }
			}
			tableView.reloadData(); updateSave()
			showError(title: String(localized: "Could not record interval"), error: error)
		}
	}
}

private final class ActivityReviewDefinitionChooser: UITableViewController, UISearchResultsUpdating, UISearchControllerDelegate {
	private struct Choice {
		let definition: ActivityRecordingDefinition
		let detail: String?
		let kind: String
	}
	private struct Section {
		let title: String
		let rows: [Choice]
	}
	private let sections: [Section]
	private let all: [Choice]
	private var shown: [Section]
	private let selectedID: String?
	private let choose: (ActivityRecordingDefinition) -> Void
	private let search = UISearchController(searchResultsController: nil)
	private var pendingSelection: ActivityRecordingDefinition?
	private var selectionInProgress = false
	init(context: ActivityGapChoiceSnapshot, selectedID: String?, choose: @escaping (ActivityRecordingDefinition) -> Void) {
		let definitions = Dictionary(uniqueKeysWithValues: context.definitions.map { ($0.id, $0) })
		let nearby = context.choices.neighbors.compactMap { neighbor -> Choice? in
			guard let definition = definitions[neighbor.definitionID] else { return nil }
			let detail = neighbor.before && neighbor.after ? "Before and after this gap" :
				(neighbor.before ? "Before this gap" : "After this gap")
			return Choice(definition: definition, detail: detail, kind: "neighbor")
		}
		let recent = context.choices.recentDefinitionIDs.compactMap { id -> Choice? in
			guard let definition = definitions[id] else { return nil }
			return Choice(definition: definition, detail: nil, kind: "recent")
		}
		let all = context.definitions.map { Choice(definition: $0, detail: nil, kind: "all") }
		var sections: [Section] = []
		if !nearby.isEmpty { sections.append(Section(title: "Around this gap", rows: nearby)) }
		if !recent.isEmpty { sections.append(Section(title: "Recent", rows: recent)) }
		sections.append(Section(title: "All activities", rows: all))
		self.sections = sections; self.all = all; shown = sections
		self.selectedID = selectedID; self.choose = choose
		super.init(style: .insetGrouped)
	}
	required init?(coder: NSCoder) { fatalError("Use init(context:selectedID:choose:)") }
	override func viewDidLoad() {
		super.viewDidLoad(); title = "Choose Activity"; tableView.accessibilityIdentifier = "activityGapDefinitions"
		tableView.rowHeight = UITableView.automaticDimension; tableView.estimatedRowHeight = 44
		search.searchResultsUpdater = self; search.delegate = self
		search.obscuresBackgroundDuringPresentation = false
		navigationItem.searchController = search; definesPresentationContext = true
	}
	func updateSearchResults(for searchController: UISearchController) {
		let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		shown = query.isEmpty ? sections : [Section(title: "All activities", rows:
			all.filter { $0.definition.name.localizedCaseInsensitiveContains(query) })]
		tableView.reloadData()
	}
	override func numberOfSections(in tableView: UITableView) -> Int { shown.count }
	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { shown[section].rows.count }
	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { shown[section].title }
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let choice = shown[indexPath.section].rows[indexPath.row]
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.textLabel?.text = choice.definition.name
		cell.detailTextLabel?.text = choice.detail
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.detailTextLabel?.font = .preferredFont(forTextStyle: .caption1)
		cell.textLabel?.adjustsFontForContentSizeCategory = true
		cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
		cell.textLabel?.numberOfLines = 0
		cell.detailTextLabel?.numberOfLines = 0
		cell.accessoryType = choice.definition.id == selectedID ? .checkmark : .none
		cell.accessibilityIdentifier = "activityGapChoice.\(choice.kind).\(choice.definition.id)"
		return cell
	}
	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		guard !selectionInProgress else { return }
		let selected = shown[indexPath.section].rows[indexPath.row].definition
		selectionInProgress = true
		if search.isActive {
			// Dismiss the presented search before removing its presentation context.
			pendingSelection = selected
			search.isActive = false
		} else {
			finishSelecting(selected)
		}
	}
	func didDismissSearchController(_ searchController: UISearchController) {
		guard searchController === search, let selected = pendingSelection else { return }
		pendingSelection = nil
		finishSelecting(selected)
	}
	private func finishSelecting(_ selected: ActivityRecordingDefinition) {
		selectionInProgress = false
		guard let navigation = navigationController, navigation.topViewController === self else { return }
		navigation.popViewController(animated: false)
		choose(selected)
	}
}

/// Shared picker adapter: accept unchanged/Now values exactly, and let the
/// existing picker apply its manual lower-unit precision rule.
@MainActor
final class ActivityReviewDateSelection {
	private weak var owner: UIViewController?
	private weak var picker: UIViewController?
	private var accept: ((Date) -> Void)?
	/// Set once in init and read in deinit, which can't be main-actor isolated.
	nonisolated(unsafe) private var observer: NSObjectProtocol?
	private let notification = Notification.Name("activityReviewDate-" + UUID().uuidString)
	init(owner: UIViewController) {
		self.owner = owner
		observer = NotificationCenter.default.addObserver(forName: notification, object: nil, queue: .main) { [weak self] value in
			MainActor.assumeIsolated {
				guard let self = self, let owner = self.owner, let picker = self.picker,
					value.object as AnyObject? === picker, let date: Date = owner.value(for: .date, from: value),
					let accept = self.accept else { return }
				self.accept = nil; self.picker = nil
				DispatchQueue.main.async { [weak owner] in
					guard let owner = owner, owner.viewIfLoaded?.window != nil else { return }
					accept(date)
				}
			}
		}
	}
	deinit { if let observer = observer { NotificationCenter.default.removeObserver(observer) } }
	func present(initial: Date, minimum: Date? = nil, maximum: Date? = nil,
		mode: UIDatePicker.Mode = .dateAndTime, accept: @escaping (Date) -> Void) {
		guard let owner = owner else { return }
		let controller: SelectDateViewControllerImpl = owner.viewController(named: "datePicker", fromStoryboard: "Util")
		controller.initialDate = initial; controller.earliestPossibleDate = minimum; controller.latestPossibleDate = maximum
		controller.datePickerMode = mode; controller.notificationToSendOnAccept = notification
		self.accept = accept; picker = controller
		let present = { [weak owner] in
			guard let owner = owner, owner.viewIfLoaded?.window != nil else { return }
			owner.customPresentViewController(SelectDateViewControllerImpl.presenter, viewController: controller, animated: false)
		}
		if let sheet = owner.presentedViewController as? UIAlertController {
			sheet.dismiss(animated: false, completion: present)
		} else { present() }
	}
}
