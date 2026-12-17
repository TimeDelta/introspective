//
//  RecordActivityTableViewController.swift
//  Introspective
//
//  Created by Bryan Nova on 11/20/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import CoreData
import Instructions
import os
import Presentr
import UIKit

import AttributeRestrictions
import Common
import DependencyInjection
import Persistence
import Queries
import Samples
import Settings
import UIExtensions

public final class RecordActivityTableViewController: UITableViewController {
	// MARK: - Static Variables

	private typealias Me = RecordActivityTableViewController

	// MARK: Notification Names

	private static let activityDefinitionCreated = Notification.Name("activityDefinitionCreated")
	private static let activityEditedOrCreated = Notification.Name("activityEdited")
	private static let activityDefinitionEdited = Notification.Name("activityDefinitionEdited")
	private static let quickRecordingDateSelected = Notification.Name("activityQuickRecordingDateSelected")

	// MARK: Presenters

	private static let presenter = injected(UiUtil.self).customPresenter(
		width: .full,
		height: .custom(size: 300),
		center: .topCenter
	)

	// MARK: Logging / Performance

	private static let signpost =
		Signpost(log: OSLog(subsystem: Bundle.main.bundleIdentifier!, category: "Activity Display"))
	private static let log = Log()

	// MARK: - Instance Variables

	final fileprivate let searchController = UISearchController(searchResultsController: nil)

	private final var finishedLoading = false {
		didSet {
			if Thread.isMainThread {
				updateLoadingState()
			} else {
				DispatchQueue.main.async { [weak self] in self?.updateLoadingState() }
			}
		}
	}
	// A fetched-results controller can change independently of UITableView's last
	// row counts. Publish stable row snapshots and reload them together on main.
	private var activeDefinitions: [ActivityDefinition] = []
	private var inactiveDefinitions: [ActivityDefinition] = []

	private enum QuickRecordingOperation {
		case start(definitionID: String)
		case stop(activityID: String)
		case switchActivity(from: String, to: String)
	}

	private struct QuickRecordingOption {
		let title: String
		let perform: () -> Void
	}

	private var pendingQuickRecording: QuickRecordingOperation?
	private weak var quickRecordingDatePicker: UIViewController?
	private lazy var recordingUndoToolbar = ActivityRecordingUndoToolbar(owner: self)

	private func updateLoadingState() {
		searchController.searchBar.isUserInteractionEnabled = finishedLoading
		tableView.reloadData()
	}

	private final var definitionEditIndex: IndexPath?

	private final var currentSort: NSSortDescriptor?
	private final let defaultSort = NSSortDescriptor(key: "recordScreenIndex", ascending: true)

	private final var activeActivitiesFetchedResultsController: NSFetchedResultsController<ActivityDefinition>!
	private final var inactiveActivitiesFetchedResultsController: NSFetchedResultsController<ActivityDefinition>!

	private final let coachMarksController = CoachMarksController()
	private final var coachMarksDataSourceAndDelegate: CoachMarksDataSourceAndDelegate!

	// MARK: - UIViewController Overrides

	public final override func viewDidLoad() {
		super.viewDidLoad()
		tableView.accessibilityIdentifier = "recordActivities"

		let addButton = barButton(
			title: "+",
			quickPress: #selector(quickPressAddButton),
			longPress: #selector(longPressAddButton)
		)
		let stopAllButton = UIBarButtonItem(
			title: "■",
			style: .plain,
			target: self,
			action: #selector(stopAllButtonPressed)
		)
		let sortButton = barButton(title: "⇅", action: #selector(sortButtonPressed))
		navigationItem.rightBarButtonItems = [addButton, stopAllButton, sortButton]
		let reviewButton = UIBarButtonItem(title: "Review", style: .plain, target: self, action: #selector(reviewActivities))
		reviewButton.accessibilityLabel = "Review activities"
		navigationItem.leftItemsSupplementBackButton = true
		navigationItem.leftBarButtonItem = reviewButton

		searchController.searchResultsUpdater = self
		searchController.obscuresBackgroundDuringPresentation = false
		searchController.searchBar.placeholder = "Search Activities"
		searchController.hidesNavigationBarDuringPresentation = false
		navigationItem.searchController = searchController
		navigationItem.hidesSearchBarWhenScrolling = false
		definesPresentationContext = true

		loadActivitiyDefinitions()

		observe(selector: #selector(activityDefinitionCreated), name: Me.activityDefinitionCreated, object: nil)
		observe(selector: #selector(activityEditedOrCreated), name: Me.activityEditedOrCreated, object: nil)
		observe(selector: #selector(activityDefinitionEdited), name: Me.activityDefinitionEdited, object: nil)
		observe(selector: #selector(quickRecordingDateSelected), name: Me.quickRecordingDateSelected, object: nil)
		observe(selector: #selector(activityRecordingChanged), name: .activityRecordingChanged, object: nil)
		observe(selector: #selector(sortByRecentCount), name: .timePeriodChosen)
		observe(selector: #selector(persistenceLayerDidRefresh), name: .persistenceLayerDidRefresh)
		observe(selector: #selector(persistenceLayerWillRefresh), name: .persistenceLayerWillRefresh)

		reorderOnLongPress(allowReorder: { $0.section == 1 && ($1 == nil || $1?.section == 1) })

		coachMarksDataSourceAndDelegate = RecordActivityTableViewControllerCoachMarksDataSourceAndDelegate(self)
		coachMarksController.dataSource = coachMarksDataSourceAndDelegate
		coachMarksController.delegate = coachMarksDataSourceAndDelegate
		coachMarksController.skipView = DefaultCoachMarksDataSourceAndDelegate.defaultSkipInstructionsView()
	}

	public final override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		recordingUndoToolbar.show()
	}

	public final override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		recordingUndoToolbar.show()
		if !injected(UserDefaultsUtil.self).bool(forKey: .recordActivitiesInstructionsShown) {
			coachMarksController.start(in: .window(over: self))
		}
	}

	public final override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		recordingUndoToolbar.hide()
		coachMarksController.stop(immediately: true)
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	// MARK: - TableView Data Source

	@objc private func reviewActivities() {
		navigationController?.pushViewController(ActivityDayReviewViewController(), animated: true)
	}

	public final override func numberOfSections(in _: UITableView) -> Int {
		if !finishedLoading {
			return 1
		}
		return 2
	}

	public final override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
		if !finishedLoading {
			return 1
		}
		if section == 0 { return activeDefinitions.count }
		if section == 1 { return inactiveDefinitions.count }
		return 0
	}

	// MARK: - TableView Delegate

	public final override func tableView(
		_ tableView: UITableView,
		cellForRowAt indexPath: IndexPath
	) -> UITableViewCell {
		if !finishedLoading {
			return tableView.dequeueReusableCell(withIdentifier: "waiting", for: indexPath)
		}

		let cell = tableView.dequeueReusableCell(
			withIdentifier: "activity",
			for: indexPath
		) as! RecordActivityDefinitionTableViewCell
		cell.activityDefinition = definition(at: indexPath)
		return cell
	}

	public final override func tableView(_: UITableView, heightForRowAt _: IndexPath) -> CGFloat {
		if !finishedLoading {
			return 44
		}
		return 57
	}

	public final override func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
		guard finishedLoading else { return }
		let activityDefinition = definition(at: indexPath)
		guard let cell = visibleCellFor(indexPath) else {
			return
		}
		if cell.running {
			if let activity = getMostRecentlyStartedIncompleteActivity(for: activityDefinition) {
				stopActivity(activity, associatedCell: cell)
			} else {
				Me.log.error("Could not find activity to stop.")
				showError(title: "Failed to stop activity")
			}
		} else {
			startActivity(for: activityDefinition, cell: cell)
		}
		loadActivitiyDefinitions()
	}

	// Swiping adds retrospective recording and explicit switching. A row tap
	// stays immediate, and long press keeps its existing reordering behavior.
	private func quickRecordingOptions(definitionID: String, name: String, sourceRect: CGRect) throws -> [QuickRecordingOption] {
		let snapshot = try ActivityQuickRecorder.snapshot()
		let matching = snapshot.running.filter { $0.definitionID == definitionID }
		var actions: [QuickRecordingOption] = []
		if matching.isEmpty {
			actions.append(QuickRecordingOption(title: "Start earlier…") { [weak self] in
				self?.showQuickRecordingTimes(
					.start(definitionID: definitionID), title: "Start \(name)", sourceRect: sourceRect
				)
			})
			if !snapshot.running.isEmpty {
				actions.append(QuickRecordingOption(title: "Switch from…") { [weak self] in
					self?.chooseRunningActivity(snapshot.running, title: "Switch to \(name)", sourceRect: sourceRect) { [weak self] source in
						self?.showQuickRecordingTimes(
							.switchActivity(from: source.id, to: definitionID),
							title: "\(source.name) → \(name)", sourceRect: sourceRect, earliestDate: source.start,
							includeNow: true
						)
					}
				})
			}
		} else {
			actions.append(QuickRecordingOption(title: "Stop earlier…") { [weak self] in
				self?.chooseRunningActivity(matching, title: "Stop \(name)", sourceRect: sourceRect) { [weak self] source in
					self?.showQuickRecordingTimes(
						.stop(activityID: source.id), title: "Stop \(name)", sourceRect: sourceRect, earliestDate: source.start
					)
				}
			})
			let runningDefinitionIDs = Set(snapshot.running.map { $0.definitionID })
			let targets = snapshot.definitions.filter { !runningDefinitionIDs.contains($0.id) }
			if !targets.isEmpty {
				actions.append(QuickRecordingOption(title: "Switch to…") { [weak self] in
					self?.chooseRunningActivity(matching, title: "Switch from \(name)", sourceRect: sourceRect) { [weak self] source in
						self?.chooseSwitchTarget(targets, from: source, sourceRect: sourceRect)
					}
				})
			}
		}
		return actions
	}

	private func showQuickRecordingOptions(definitionID: String, name: String, sourceRect: CGRect) {
		do {
			let sheet = UIAlertController(title: name, message: nil, preferredStyle: .actionSheet)
			for action in try quickRecordingOptions(definitionID: definitionID, name: name, sourceRect: sourceRect) {
				sheet.addAction(UIAlertAction(title: action.title, style: .default) { _ in action.perform() })
			}
			presentRecordingSheet(sheet, sourceRect: sourceRect)
		} catch {
			showError(title: "Failed to load recording options", error: error)
		}
	}

	private func chooseRunningActivity(
		_ activities: [ActivityRecordingItem], title: String, sourceRect: CGRect,
		completion: @escaping (ActivityRecordingItem) -> Void
	) {
		if activities.count == 1, let activity = activities.first {
			completion(activity)
			return
		}
		let sheet = UIAlertController(
			title: title, message: "Choose the running activity to end. Other activities keep running.", preferredStyle: .actionSheet
		)
		for activity in activities {
			let started = injected(CalendarUtil.self).string(for: activity.start, dateStyle: .short, timeStyle: .short)
			sheet.addAction(UIAlertAction(title: "\(activity.name) · started \(started)", style: .default) { _ in completion(activity) })
		}
		presentRecordingSheet(sheet, sourceRect: sourceRect)
	}

	private func chooseSwitchTarget(_ definitions: [ActivityRecordingDefinition], from source: ActivityRecordingItem, sourceRect: CGRect) {
		let chooser = ActivityDefinitionChooserViewController(definitions: definitions, title: "Switch from \(source.name)",
			tableIdentifier: "activitySwitchTargets", rowIdentifierPrefix: "activitySwitchTarget.") { [weak self] target in
			DispatchQueue.main.async {
				guard let self = self, self.navigationController?.topViewController === self else { return }
				self.showQuickRecordingTimes(
					.switchActivity(from: source.id, to: target.id), title: "\(source.name) → \(target.name)",
					sourceRect: sourceRect, earliestDate: source.start, includeNow: true
				)
			}
		}
		chooser.navigationItem.hidesSearchBarWhenScrolling = false
		dismissRecordingSheet { [weak self] in
			self?.navigationController?.pushViewController(chooser, animated: true)
		}
	}

	private func showQuickRecordingTimes(
		_ operation: QuickRecordingOperation, title: String, sourceRect: CGRect,
		earliestDate: Date? = nil, includeNow: Bool = false
	) {
		let sheet = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
		if includeNow {
			sheet.addAction(UIAlertAction(title: "Now", style: .default) { [weak self] _ in
				let now = Date()
				self?.performQuickRecording(operation, at: now, recordedAt: now)
			})
		}
		for minutes in [5, 15, 30] {
			let action = UIAlertAction(title: "\(minutes) minutes ago", style: .default) { [weak self] _ in
				do {
					let now = Date()
					let date = try ActivityBackdate.date(value: minutes, unit: .minute, now: now)
					self?.performQuickRecording(operation, at: date, recordedAt: now)
				} catch {
					self?.showError(title: "Failed to set activity time", error: error)
				}
			}
			if let earliestDate = earliestDate,
				let date = try? ActivityBackdate.date(value: minutes, unit: .minute), date < earliestDate {
				action.isEnabled = false
			}
			sheet.addAction(action)
		}
		sheet.addAction(UIAlertAction(title: "Choose time…", style: .default) { [weak self] _ in
			self?.showQuickRecordingDatePicker(operation, earliestDate: earliestDate)
		})
		presentRecordingSheet(sheet, sourceRect: sourceRect)
	}

	private func showQuickRecordingDatePicker(_ operation: QuickRecordingOperation, earliestDate: Date?) {
		let controller = viewController(named: "datePicker", fromStoryboard: "Util") as! SelectDateViewController
		let now = Date()
		controller.initialDate = now
		controller.earliestPossibleDate = earliestDate
		controller.latestPossibleDate = now
		controller.notificationToSendOnAccept = Me.quickRecordingDateSelected
		pendingQuickRecording = operation
		quickRecordingDatePicker = controller
		dismissRecordingSheet { [weak self] in
			self?.customPresentViewController(SelectDateViewControllerImpl.presenter, viewController: controller, animated: false)
		}
	}

	@objc private func quickRecordingDateSelected(notification: Notification) {
		guard let operation = pendingQuickRecording, let picker = quickRecordingDatePicker,
			notification.object as AnyObject? === picker, let date: Date = value(for: .date, from: notification) else { return }
		pendingQuickRecording = nil
		quickRecordingDatePicker = nil
		DispatchQueue.main.async { [weak self] in
			self?.performQuickRecording(operation, at: date, recordedAt: Date())
		}
	}

	private func performQuickRecording(_ operation: QuickRecordingOperation, at date: Date, recordedAt: Date) {
		dismissRecordingSheet { [weak self] in
			self?.saveQuickRecording(operation, at: date, recordedAt: recordedAt)
		}
	}

	private func saveQuickRecording(_ operation: QuickRecordingOperation, at date: Date, recordedAt: Date) {
		do {
			let undoable: ActivityUndoableRecordingResult
			let title: String
			switch operation {
			case let .start(definitionID):
				undoable = try ActivityQuickRecorder.startWithUndo(definitionID: definitionID, at: date, recordedAt: recordedAt)
				title = "Started activity"
			case let .stop(activityID):
				undoable = try ActivityQuickRecorder.stopWithUndo(activityID: activityID, at: date, recordedAt: recordedAt)
				title = "Stopped activity"
			case let .switchActivity(sourceID, targetID):
				undoable = try ActivityQuickRecorder.switchActivityWithUndo(from: sourceID, to: targetID, at: date, recordedAt: recordedAt)
				title = "Switched activities"
			}
			ActivityRecordingUndoSession.shared.record(undoable, title: title)
			let result = undoable.recording
			loadActivitiyDefinitions()
			guard result.didChange else { return }
			UINotificationFeedbackGenerator().notificationOccurred(.success)
			openAutoNotes(for: result)
		} catch {
			showError(title: "Failed to record activity", error: error)
		}
	}

	@objc private func activityRecordingChanged(notification _: Notification) {
		loadActivitiyDefinitions()
	}

	private func presentRecordingSheet(_ sheet: UIAlertController, sourceRect: CGRect) {
		sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
		if let popover = sheet.popoverPresentationController {
			popover.sourceView = tableView
			popover.sourceRect = sourceRect
		}
		dismissRecordingSheet { [weak self] in self?.present(sheet, animated: false) }
	}

	private func dismissRecordingSheet(completion: @escaping () -> Void) {
		if let sheet = presentedViewController as? UIAlertController {
			sheet.dismiss(animated: false, completion: completion)
		} else {
			completion()
		}
	}

	// MARK: - TableView Reordering

	public final override func tableView(_: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
		indexPath.section == 1
	}

	public final override func tableView(_ tableView: UITableView, moveRowAt fromIndexPath: IndexPath, to: IndexPath) {
		let definitionsFromIndex = Int(definition(at: fromIndexPath).recordScreenIndex)
		let definitionsToIndex = Int(definition(at: to).recordScreenIndex)
		do {
			let allFetchedResultsController = try getAllFetchedResultsController()
			let transaction = injected(Database.self).transaction()
			if definitionsFromIndex < definitionsToIndex {
				for i in definitionsFromIndex + 1 ... definitionsToIndex {
					if let definition = allFetchedResultsController.fetchedObjects?[i] {
						try transaction.pull(savedObject: definition).recordScreenIndex -= 1
					} else {
						Me.log.error("Failed to get activity definition for index %d", i)
					}
				}
			} else {
				for i in definitionsToIndex ..< definitionsFromIndex {
					if let definition = allFetchedResultsController.fetchedObjects?[i] {
						try transaction.pull(savedObject: definition).recordScreenIndex += 1
					} else {
						Me.log.error("Failed to get activity definition for index %d", i)
					}
				}
			}
			if let definition = allFetchedResultsController.fetchedObjects?[definitionsFromIndex] {
				try transaction.pull(savedObject: definition).recordScreenIndex = Int16(definitionsToIndex)
			} else {
				Me.log.error("Failed to get activity definition for index %d", definitionsFromIndex)
			}
			try retryOnFail({ try transaction.commit() }, maxRetries: 2)
		} catch {
			Me.log.error("Failed to reorder activities: %@", errorInfo(error))
		}
		// Cancel the old row layout instead of animating it while search callbacks
		// publish a different number of rows.
		loadActivitiyDefinitions()
	}

	// MARK: - Swipe Actions

	public final override func tableView(
		_: UITableView,
		leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath
	) -> UISwipeActionsConfiguration? {
		let activityDefinition = definition(at: indexPath)

		var actions = [
			getEditActivityDefinitionActionFor(activityDefinition, at: indexPath),
			getDeleteActivityDefinitionActionFor(activityDefinition, at: indexPath),
		]
		if activityDefinition.activities.count > 0 {
			actions.append(getViewHistoryActionFor(activityDefinition))
		}
		return UISwipeActionsConfiguration(actions: actions)
	}

	public final override func tableView(
		_: UITableView,
		trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
	) -> UISwipeActionsConfiguration? {
		guard finishedLoading else { return nil }
		let activityDefinition = definition(at: indexPath)
		let definitionID = activityDefinition.objectID.uriRepresentation().absoluteString
		let name = activityDefinition.name
		let sourceRect = tableView.rectForRow(at: indexPath)

		let recordingOptions = UIContextualAction(style: .normal, title: "Time / Switch") { [weak self] _, _, completion in
			completion(true)
			self?.showQuickRecordingOptions(definitionID: definitionID, name: name, sourceRect: sourceRect)
		}
		recordingOptions.backgroundColor = .systemBlue
		recordingOptions.accessibilityLabel = "backdate or switch \(activityDefinition.name)"
		var actions: [UIContextualAction] = [recordingOptions, getAddNewActionFor(activityDefinition)]
		if let activity = getMostRecentActivity(activityDefinition) {
			actions.append(getEditLastActionFor(activity))
			actions.append(getDeleteActivityActionFor(activity))
		}

		let configuration = UISwipeActionsConfiguration(actions: actions)
		configuration.performsFirstActionWithFullSwipe = false
		return configuration
	}

	private final func getViewHistoryActionFor(_ definition: ActivityDefinition) -> UIContextualAction {
		let action = injected(UiUtil.self).contextualAction(
			style: .normal,
			title: "History"
		) { _, _, completion in
			let query = injected(QueryFactory.self).activityQuery()
			query.expression = EqualToStringAttributeRestriction(
				restrictedAttribute: Activity.nameAttribute,
				value: definition.name
			)
			let controller = self.viewController(named: "results", fromStoryboard: "Results") as! ResultsViewController
			controller.query = query
			query.runQuery { result, error in
				if error != nil {
					DispatchQueue.main.async {
						controller.showError(title: "Failed to run query", error: error)
					}
					completion(false)
					return
				}
				controller.samples = result?.samples
			}
			controller.query = query
			controller.backButtonTitle = "Activities"
			completion(true)
			self.pushToNavigationController(controller)
		}
		action.accessibilityLabel = "view all history for \(definition.name)"
		action.backgroundColor = .blue
		return action
	}

	private final func getDeleteActivityActionFor(_ activity: Activity) -> UIContextualAction {
		let deleteAction = injected(UiUtil.self).contextualAction(
			style: .destructive,
			title: "🗑️ Last"
		) { _, _, completion in
			let timeText = self.getTimeTextFor(activity)
			let alert = UIAlertController(
				title: "Are you sure you want to delete '\(activity.definition.name)'?",
				message: "This will only delete the most recent instance \(timeText).",
				preferredStyle: .alert
			)
			alert.addAction(UIAlertAction(title: "Yes", style: .destructive) { _ in
				do {
					let transaction = injected(Database.self).transaction()
					try transaction.delete(activity)
					try retryOnFail({ try transaction.commit() }, maxRetries: 2)
					self.loadActivitiyDefinitions()
				} catch {
					Me.log.error("Failed to delete activity: %@", errorInfo(error))
					self.showError(title: "Failed to delete activity instance", error: error)
				}
			})
			alert.addAction(UIAlertAction(title: "No", style: .cancel, handler: nil))
			self.present(alert, animated: false, completion: { completion(true) })
		}
		deleteAction.accessibilityLabel = "delete most recent \(activity.definition.name)"
		return deleteAction
	}

	private final func getEditLastActionFor(_ activity: Activity) -> UIContextualAction {
		let editLast = injected(UiUtil.self).contextualAction(
			style: .normal,
			title: "✎ Last"
		) { _, _, completion in
			completion(true)
			self.showEditScreenForActivity(activity)
		}
		editLast.backgroundColor = .orange
		return editLast
	}

	private final func getAddNewActionFor(_ activityDefinition: ActivityDefinition) -> UIContextualAction {
		let addNew = injected(UiUtil.self).contextualAction(
			style: .normal,
			title: "+"
		) { _, _, completion in
			let controller = self.viewController(named: "editActivity") as! EditActivityTableViewController
			controller.definition = activityDefinition
			controller.notificationToSendOnAccept = Me.activityEditedOrCreated

			completion(true)
			self.navigationController?.pushViewController(controller, animated: false)
		}
		addNew.backgroundColor = .blue
		return addNew
	}

	private final func getDeleteActivityDefinitionActionFor(
		_ activityDefinition: ActivityDefinition,
		at _: IndexPath
	) -> UIContextualAction {
		injected(UiUtil.self).contextualAction(
			style: .destructive,
			title: "🗑️ All"
		) { _, _, completion in
			let alert = UIAlertController(
				title: "Are you sure you want to delete \(activityDefinition.name)?",
				message: "This will delete all history for this activity and cannot be undone.",
				preferredStyle: .alert
			)
			alert.addAction(UIAlertAction(title: "Yes", style: .destructive) { [weak self, weak alert] _ in
				guard let self = self, let alert = alert else { return }
				let secondAlert = UIAlertController(
					title: "Are you sure you want to delete \(activityDefinition.name)?",
					message: "This will delete all history for this activity and cannot be undone.",
					preferredStyle: .alert
				)
				secondAlert.addAction(UIAlertAction(title: "Yes", style: .destructive) { _ in
					do {
						let transaction = injected(Database.self).transaction()
						try transaction.delete(activityDefinition)
						try retryOnFail({ try transaction.commit() }, maxRetries: 2)
						self.loadActivitiyDefinitions()
					} catch {
						Me.log.error("Failed to delete activity definition: %@", errorInfo(error))
						self.showError(title: "Failed to delete activity", error: error)
					}
				})
				secondAlert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
				alert.dismiss(animated: false) {
					self.present(secondAlert, animated: false, completion: nil)
				}
			})
			alert.addAction(UIAlertAction(title: "No", style: .cancel, handler: nil))
			self.present(alert, animated: false, completion: { completion(true) })
		}
	}

	private final func getEditActivityDefinitionActionFor(
		_ activityDefinition: ActivityDefinition,
		at indexPath: IndexPath
	) -> UIContextualAction {
		let editDefinitionAction = injected(UiUtil.self).contextualAction(
			style: .normal,
			title: "✎ All"
		) { _, _, completion in
			self.definitionEditIndex = indexPath
			let controller: EditActivityDefinitionTableViewController = self
				.viewController(named: "editActivityDefinition")
			controller.activityDefinition = activityDefinition
			controller.notificationToSendOnAccept = Me.activityDefinitionEdited

			completion(true)
			self.navigationController?.pushViewController(controller, animated: false)
		}
		editDefinitionAction.backgroundColor = .orange
		editDefinitionAction.accessibilityLabel = "edit \(activityDefinition.name)"
		return editDefinitionAction
	}

	// MARK: - Received Notifications

	@objc private final func activityDefinitionCreated(notification: Notification) {
		if let activityDefinition: ActivityDefinition? = value(for: .activityDefinition, from: notification) {
			do {
				let transaction = injected(Database.self).transaction()
				if let activityDefinition = activityDefinition {
					let allDefinitionsController = try getAllFetchedResultsController()
					let newIndex = Int16(allDefinitionsController.fetchedObjects?.count ?? 1) - 1
					try transaction.pull(savedObject: activityDefinition).recordScreenIndex = newIndex
					try retryOnFail({ try transaction.commit() }, maxRetries: 2)
				}
				loadActivitiyDefinitions()
			} catch {
				Me.log.error("Failed to save activity definition: %@", errorInfo(error))
				showError(
					title: "Failed to save activity",
					error: error,
					tryAgain: { self.activityDefinitionCreated(notification: notification) }
				)
			}
		}
	}

	@objc private final func activityEditedOrCreated(notification _: Notification) {
		loadActivitiyDefinitions()
	}

	@objc private final func activityDefinitionEdited(notification _: Notification) {
		if let indexPath = definitionEditIndex {
			tableView.reloadRows(at: [indexPath], with: .automatic)
		} else {
			Me.log.error(
				"Failed to find activity definition in original set. Resorting to reload of activity definitions."
			)
			loadActivitiyDefinitions()
		}
	}

	@objc private final func sortByRecentCount(notification: Notification) {
		guard let numTimeUnits: Int = value(for: .number, from: notification) else { return }
		guard let timeUnit: Calendar.Component = value(for: .calendarComponent, from: notification) else { return }
		do {
			let transaction = injected(Database.self).transaction()
			let allDefinitions = try transaction.query(ActivityDefinition.fetchRequest())
			var counts = [String: Int]()
			for definition in allDefinitions {
				let recentActivities: NSFetchRequest<NSFetchRequestResult> = Activity.fetchRequest()
				let minStartDate = injected(CalendarUtil.self).ago(numTimeUnits, timeUnit)
				recentActivities.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
					NSPredicate(format: "startDate > %@", minStartDate as NSDate),
					NSPredicate(format: "definition == %@", definition),
				])
				counts[definition.name] = try transaction.count(recentActivities)
			}
			let sortedDefinitions = try allDefinitions.sorted { (definition1, definition2) throws -> Bool in
				if counts[definition1.name]! > counts[definition2.name]! {
					return true
				}
				if counts[definition1.name]! < counts[definition2.name]! {
					return false
				}

				guard let mostRecent1 = self.getMostRecentActivity(definition1) else { return false }
				guard let mostRecent2 = self.getMostRecentActivity(definition2) else { return true }
				return mostRecent1.start.isAfterDate(mostRecent2.start, orEqual: true, granularity: .second)
			}
			var i: Int16 = 0
			for definition in sortedDefinitions {
				definition.recordScreenIndex = i
				i += 1
			}
			try retryOnFail({ try transaction.commit() }, maxRetries: 2)

			currentSort = nil
			loadActivitiyDefinitions()
		} catch {
			showError(title: "Failed to sort by recent count. Sorry for thee inconvenience.")
		}
	}

	@objc private final func persistenceLayerDidRefresh(notification _: Notification) {
		loadActivitiyDefinitions()
	}

	@objc private final func persistenceLayerWillRefresh(notification _: Notification) {
		finishedLoading = false
	}

	// MARK: - Actions

	@IBAction final func quickPressAddButton() {
		showActivityDefinitionCreationScreen()
	}

	@IBAction final func longPressAddButton() {
		quickCreateAndStart()
	}

	@IBAction final func stopAllButtonPressed(_ sender: Any) {
		do {
			let activitiesToAutoNote = try injected(ActivityDAO.self).stopAllActivities()
			ActivityRecordingUndoSession.shared.clear()
			loadActivitiyDefinitions()
			for activity in activitiesToAutoNote {
				showEditScreenForActivity(activity, autoFocusNote: true)
			}
		} catch {
			showError(
				title: "Failed to stop activities",
				message: "Something went wrong while trying to stop all activities. Sorry for the inconvenience.",
				error: error,
				tryAgain: { self.stopAllButtonPressed(sender) }
			)
		}
	}

	@IBAction final func sortButtonPressed() {
		let actionsController = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
		actionsController.addAction(getSortAlphabeticallyAction())
		actionsController.addAction(getSortZetabeticallyAction())
		actionsController.addAction(getManualSortAction())
		actionsController.addAction(getSortByRecentCountAction())
		actionsController.addAction(injected(UiUtil.self).alertAction(
			title: "Cancel",
			style: .cancel,
			handler: nil
		))
		present(actionsController, animated: false, completion: nil)
	}

	private final func getSortAlphabeticallyAction() -> UIAlertAction {
		injected(UiUtil.self).alertAction(
			title: "Sort Alphabetically",
			style: .default,
			handler: { _ in
				self.currentSort = NSSortDescriptor(key: "name", ascending: true)
				self.loadActivitiyDefinitions()
			}
		)
	}

	private final func getSortZetabeticallyAction() -> UIAlertAction {
		injected(UiUtil.self).alertAction(
			title: "Sort Zetabetically",
			style: .default,
			handler: { _ in
				self.currentSort = NSSortDescriptor(key: "name", ascending: false)
				self.loadActivitiyDefinitions()
			}
		)
	}

	private final func getManualSortAction() -> UIAlertAction {
		injected(UiUtil.self).alertAction(
			title: "Manual Sort",
			style: .default,
			handler: { _ in
				self.currentSort = nil
				self.loadActivitiyDefinitions()
			}
		)
	}

	private final func getSortByRecentCountAction() -> UIAlertAction {
		injected(UiUtil.self).alertAction(
			title: "Permanent Sort by Recent Count",
			style: .default,
			handler: { _ in self.presentSortByRecentCountOptions() }
		)
	}

	// MARK: - Helper Functions

	private final func presentSortByRecentCountOptions() {
		let controller = viewController(named: "chooseRecentTimePeriod") as! ChooseRecentTimePeriodViewController
		controller.initialTimeUnit = .weekOfYear
		controller.initialNumTimeUnits = 2
		present(controller, using: Me.presenter)
	}

	final fileprivate func loadActivitiyDefinitions() {
		guard Thread.isMainThread else {
			DispatchQueue.main.async { [weak self] in self?.loadActivitiyDefinitions() }
			return
		}
		resetFetchedResultsControllers()
		activeDefinitions = activeActivitiesFetchedResultsController.fetchedObjects ?? []
		inactiveDefinitions = inactiveActivitiesFetchedResultsController.fetchedObjects ?? []
		finishedLoading = true
	}

	private final func getSearchTextPredicate(_ searchText: String) -> NSPredicate {
		NSPredicate(
			format: "name CONTAINS[cd] %@ OR activityDescription CONTAINS[cd] %@ OR SUBQUERY(tags, $tag, $tag.name CONTAINS[cd] %@) .@count > 0",
			searchText,
			searchText,
			searchText
		)
	}

	final fileprivate func quickCreateAndStart() {
		let searchText = getSearchText()
		if !searchText.isEmpty {
			do {
				guard try !activityDefinitionWithNameExists(searchText) else {
					showError(title: "Activity named '\(searchText)' already exists.")
					return
				}
				let activityDefinition = try injected(ActivityDAO.self).createDefinition(name: searchText)
				let now = Date()
				try injected(ActivityDAO.self).createActivity(
					definition: activityDefinition,
					startDate: now,
					startDateSetAt: now
				)
				ActivityRecordingUndoSession.shared.clear()
				searchController.searchBar.text = ""
				loadActivitiyDefinitions()
			} catch {
				Me.log.error("Failed to quick create / start activity: %@", errorInfo(error))
				showError(
					title: "Failed to create and start",
					message: "Something went wrong while trying to save this activity. Sorry for the inconvenience.",
					error: error
				)
			}
		}
	}

	private final func startActivity(
		for activityDefinition: ActivityDefinition,
		cell: RecordActivityDefinitionTableViewCell
	) {
		do {
			let now = Date()
			let result = try ActivityQuickRecorder.startWithUndo(definitionID: activityDefinition.objectID.uriRepresentation().absoluteString,
				at: now, recordedAt: now)
			ActivityRecordingUndoSession.shared.record(result, title: "Started activity")
			// just calling updateUiElements here doesn't display the progress indicator for some reason
			cell.activityDefinition = try injected(Database.self).pull(savedObject: activityDefinition)
		} catch {
			Me.log.error("Failed to start activity: %@", errorInfo(error))
			showError(title: "Failed to start activity", error: error)
		}
	}

	private final func stopActivity(_ activity: Activity, associatedCell: RecordActivityDefinitionTableViewCell) {
		let now = Date()
		do {
			let result = try ActivityQuickRecorder.stopWithUndo(activityID: activity.objectID.uriRepresentation().absoluteString,
				at: now, recordedAt: now)
			ActivityRecordingUndoSession.shared.record(result, title: "Stopped activity")
			associatedCell.updateUiElements()
			openAutoNotes(for: result.recording)
		} catch {
			showError(title: "Failed to stop activity", error: error)
		}
	}

	private func openAutoNotes(for result: ActivityRecordingResult) {
		for id in result.autoNoteActivityIDs {
			do { showEditScreenForActivity(try ActivityCatchUpService.activity(id: id), autoFocusNote: true) }
			catch { showError(title: "Could not open activity note", message: error.localizedDescription) }
		}
	}

	private final func getTimeTextFor(_ activity: Activity) -> String {
		var timeText: String
		let startsToday = activity.start.isToday()
		if startsToday {
			timeText = TimeOfDay(activity.start).toString()
		} else {
			timeText = injected(CalendarUtil.self)
				.string(for: activity.start, dateStyle: .short, timeStyle: .short)
		}
		if let endDate = activity.end {
			let endDateText: String
			if startsToday {
				endDateText = TimeOfDay(endDate).toString()
			} else {
				endDateText = injected(CalendarUtil.self)
					.string(for: endDate, dateStyle: .short, timeStyle: .short)
			}
			return "from " + timeText + " to " + endDateText
		} else {
			return "starting at " + timeText
		}
	}

	private final func showActivityDefinitionCreationScreen() {
		let controller: EditActivityDefinitionTableViewController = viewController(named: "editActivityDefinition")
		controller.notificationToSendOnAccept = Me.activityDefinitionCreated
		controller.initialName = getSearchText()
		navigationController?.pushViewController(controller, animated: false)
	}

	private final func showEditScreenForActivity(_ activity: Activity, autoFocusNote: Bool = false) {
		let controller = viewController(named: "editActivity") as! EditActivityTableViewController
		controller.activity = activity
		controller.notificationToSendOnAccept = Me.activityEditedOrCreated
		controller.autoFocusNote = autoFocusNote

		pushToNavigationController(controller, animated: false)
	}

	private final func getMostRecentlyStartedIncompleteActivity(
		for activityDefinition: ActivityDefinition
	) -> Activity? {
		do {
			return try injected(ActivityDAO.self)
				.getMostRecentlyStartedIncompleteActivity(for: activityDefinition)
		} catch {
			Me.log.error("Failed to fetch most recent activity: %@", errorInfo(error))
			return nil
		}
	}

	private final func getMostRecentActivity(_ activityDefinition: ActivityDefinition) -> Activity? {
		do {
			return try injected(ActivityDAO.self)
				.getMostRecentlyStartedActivity(for: activityDefinition)
		} catch {
			Me.log.error("Failed to fetch activities while retrieving most recent: %@", errorInfo(error))
			return nil
		}
	}

	private final func getSearchText() -> String {
		searchController.searchBar.text!
	}

	private final func activityDefinitionWithNameExists(_ name: String) throws -> Bool {
		try injected(ActivityDAO.self).activityDefinitionWithNameExists(name)
	}

	private final func definition(at indexPath: IndexPath) -> ActivityDefinition {
		if indexPath.section == 0 { return activeDefinitions[indexPath.row] }
		return inactiveDefinitions[indexPath.row]
	}

	private final func visibleCellFor(_ indexPath: IndexPath) -> RecordActivityDefinitionTableViewCell? {
		let targetDefinition = definition(at: indexPath)
		let cells = tableView.visibleCells.map { $0 as! RecordActivityDefinitionTableViewCell }
		for cell in cells {
			if cell.activityDefinition.equalTo(targetDefinition) {
				return cell
			}
		}
		return nil
	}

	// MARK: FetchedResultsController Helpers

	// These fetches change with the search text and sort order. Core Data caches
	// require an identical fetch; sharing one between filtered and full lists crashes.
	private final func resetFetchedResultsControllers() {
		resetActiveActivitiesFetchedResultsController()
		resetInactiveActivitiesFetchedResultsController()
	}

	private final func resetActiveActivitiesFetchedResultsController() {
		do {
			Me.signpost.begin(name: "resetting active fetched results controller")
			activeActivitiesFetchedResultsController = injected(Database.self).fetchedResultsController(
				type: ActivityDefinition.self,
				sortDescriptors: [currentSort ?? defaultSort],
				cacheName: nil
			)
			let fetchRequest = activeActivitiesFetchedResultsController.fetchRequest

			let isActivePredicate =
				NSPredicate(format: "SUBQUERY(activities, $activity, $activity.endDate == nil) .@count > 0")
			fetchRequest.predicate = isActivePredicate

			let searchText: String = getSearchText()
			if !searchText.isEmpty {
				fetchRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
					isActivePredicate,
					getSearchTextPredicate(searchText),
				])
			}

			try activeActivitiesFetchedResultsController.performFetch()
			Me.signpost.end(name: "resetting active fetched results controller")
		} catch {
			Me.log.error("Failed to fetch active activities: %@", errorInfo(error))
			showError(
				title: "Failed to retrieve activities",
				message: "Something went wrong while trying to retrieve the list of your activities. Sorry for the inconvenience.",
				error: error,
				tryAgain: loadActivitiyDefinitions
			)
		}
	}

	private final func resetInactiveActivitiesFetchedResultsController() {
		do {
			Me.signpost.begin(name: "resetting inactive fetched results controller")
			inactiveActivitiesFetchedResultsController = injected(Database.self).fetchedResultsController(
				type: ActivityDefinition.self,
				sortDescriptors: [currentSort ?? defaultSort],
				cacheName: nil
			)
			let fetchRequest = inactiveActivitiesFetchedResultsController.fetchRequest

			let isInactivePredicate =
				NSPredicate(format: "SUBQUERY(activities, $activity, $activity.endDate == nil) .@count == 0")
			fetchRequest.predicate = isInactivePredicate

			let searchText: String = getSearchText()
			if !searchText.isEmpty {
				fetchRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
					isInactivePredicate,
					getSearchTextPredicate(searchText),
				])
			}

			try inactiveActivitiesFetchedResultsController.performFetch()
			Me.signpost.end(name: "resetting inactive fetched results controller")
		} catch {
			Me.log.error("Failed to fetch activities: %@", errorInfo(error))
			showError(
				title: "Failed to retrieve activities",
				message: "Something went wrong while trying to retrieve the list of your activities. Sorry for the inconvenience.",
				error: error,
				tryAgain: loadActivitiyDefinitions
			)
		}
	}

	private final func getAllFetchedResultsController() throws -> NSFetchedResultsController<ActivityDefinition> {
		Me.signpost.begin(name: "getting all fetched results controller")
		let controller = injected(Database.self).fetchedResultsController(
			type: ActivityDefinition.self,
			sortDescriptors: [currentSort ?? defaultSort],
			cacheName: nil
		)
		try controller.performFetch()
		Me.signpost.end(name: "getting all fetched results controller")
		return controller
	}
}

// MARK: - UISearchResultsUpdating

extension RecordActivityTableViewController: UISearchResultsUpdating {
	/// This is used to provide a hook into setting the search text for testing. For some reason
	/// passing searchController into resetFetchedResultsControllers() directly from
	/// updateSearchResults() to use it instead results in localSearchController.searchBar being
	/// nil in that function even though it is not nil when passed in.
	public func setSearchText(_ text: String) {
		searchController.searchBar.text = text
	}

	public func updateSearchResults(for _: UISearchController) {
		loadActivitiyDefinitions()
	}
}

// MARK: - Instructions

/// This class is used to break retain cycles between `RecordActivityTableViewController` and the closures used by `CoachMarkInfo`, preventing them from causing memory leaks
final class RecordActivityTableViewControllerCoachMarksDataSourceAndDelegate: CoachMarksDataSourceAndDelegate {
	private typealias Me = RecordActivityTableViewControllerCoachMarksDataSourceAndDelegate
	private typealias Super = DefaultCoachMarksDataSourceAndDelegate
	private typealias ControllerClass = RecordActivityTableViewController

	// MARK: Static Variables

	private static let exampleActivityName = "Example activity"

	private static let log = Log()

	// MARK: Instance Variables

	private weak final var controller: RecordActivityTableViewController?

	private lazy final var coachMarksInfo: [CoachMarkInfo] = [
		CoachMarkInfo(
			hint: "Tap the + button to create new activities. You can also type the name of a new activity in the search bar and long press the + button to quickly create and start it.",
			useArrow: true,
			view: { [weak self] in self?.controller?.navigationItem.rightBarButtonItems?.first?.value(forKey: "view") as? UIView }
		),
		CoachMarkInfo(
			hint: "You can filter on the name of an activity, its description or its tags.",
			useArrow: true,
			view: { [weak self] in self?.controller?.searchController.searchBar }
		),
		CoachMarkInfo(
			hint: "This is the name of the activity.",
			useArrow: true,
			view: { [weak self] in self?.getExampleActivityCell()?.nameLabel },
			setup: { [weak self] in
				guard let self = self, let controller = self.controller else { return }
				if controller.tableView.visibleCells.isEmpty {
					controller.searchController.searchBar.text = Me.exampleActivityName
					controller.quickCreateAndStart()
				}
			}
		),
		CoachMarkInfo(
			hint: "If an activity is currently running, meaning it was started and has not yet been stopped, it will have a progress indicator here.",
			useArrow: true,
			view: { [weak self] in self?.getExampleActivityCell()?.progressIndicator }
		),
		CoachMarkInfo(
			hint: "All running activities will be bubbled to the top of the list",
			useArrow: true,
			view: { [weak self] in self?.controller?.tableView.visibleCells.first },
			setup: { [weak self] in
				if let exampleActivityCell = self?.getExampleActivityCell() {
					if !exampleActivityCell.running {
						self?.controller?.searchController.searchBar.text = Me.exampleActivityName
						self?.controller?.quickCreateAndStart()
					}
				}
			}
		),
		CoachMarkInfo(
			hint: "To start or stop an activity now, simply tap it. Swipe left and choose Time / Switch to record an earlier time or switch activities.",
			useArrow: true,
			view: { [weak self] in self?.controller?.tableView.visibleCells.first }
		),
		CoachMarkInfo(
			hint: "You can also stop all activities by tapping this button.",
			useArrow: true,
			view: { [weak self] in self?.controller?.navigationItem.rightBarButtonItems?.dropFirst().first?.value(forKey: "view") as? UIView }
		),
		CoachMarkInfo(
			hint: "This is the total amount of time spent on this activity today.",
			useArrow: true,
			view: { [weak self] in
				self?.getExampleActivityCell()?.totalDurationTodayLabel
			}
		),
		CoachMarkInfo(
			hint: "This is the duration of the most recent time this activity was done.",
			useArrow: true,
			view: { [weak self] in
				self?.getExampleActivityCell()?.currentInstanceDurationLabel
			}
		),
		CoachMarkInfo(
			hint: "This is the start and end timestamps for the most recent instance of this activity.",
			useArrow: true,
			view: { [weak self] in
				self?.getExampleActivityCell()?.mostRecentTimeLabel
			}
		),
		CoachMarkInfo(
			hint: "Swipe left for actions related to individual instances of this activity. Swipe right for actions related to all instances of this activity.",
			useArrow: true,
			view: { [weak self] in self?.controller?.tableView.visibleCells.first }
		),
		CoachMarkInfo(
			hint: "Long press on an activity to reorder it.",
			useArrow: true,
			view: { [weak self] in self?.controller?.tableView.visibleCells.first }
		),
	]

	private lazy var delegate: DefaultCoachMarksDataSourceAndDelegate = {
		DefaultCoachMarksDataSourceAndDelegate(
			coachMarksInfo,
			instructionsShownKey: .recordActivitiesInstructionsShown,
			cleanup: { [weak self] in self?.deleteExampleActivity() },
			skipViewLayoutConstraints: Super.defaultCoachMarkSkipViewConstraints()
		)
	}()

	// MARK: Initializers

	public init(_ controller: RecordActivityTableViewController) {
		self.controller = controller
	}

	// MARK: Functions

	public final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		coachMarkViewsAt index: Int,
		madeFrom coachMark: CoachMark
	) -> (bodyView: UIView & CoachMarkBodyView, arrowView: (UIView & CoachMarkArrowView)?) {
		delegate.coachMarksController(coachMarksController, coachMarkViewsAt: index, madeFrom: coachMark)
	}

	public final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		coachMarkAt index: Int
	) -> CoachMark {
		delegate.coachMarksController(coachMarksController, coachMarkAt: index)
	}

	public final func numberOfCoachMarks(for controller: CoachMarksController) -> Int {
		delegate.numberOfCoachMarks(for: controller)
	}

	public final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		constraintsForSkipView skipView: UIView,
		inParent parentView: UIView
	) -> [NSLayoutConstraint]? {
		delegate.coachMarksController(coachMarksController, constraintsForSkipView: skipView, inParent: parentView)
	}

	public final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		didEndShowingBySkipping skipped: Bool
	) {
		delegate.coachMarksController(coachMarksController, didEndShowingBySkipping: skipped)
	}

	private final func deleteExampleActivity() {
		let definitionFetchRequest: NSFetchRequest<ActivityDefinition> = ActivityDefinition.fetchRequest()
		definitionFetchRequest.predicate = NSPredicate(format: "name == %@", Me.exampleActivityName)
		do {
			let definitions = try injected(Database.self).query(definitionFetchRequest)
			for definition in definitions {
				let transaction = injected(Database.self).transaction()
				try transaction.delete(definition)
				try retryOnFail({ try transaction.commit() }, maxRetries: 2)
				controller?.loadActivitiyDefinitions()
			}
		} catch {
			Me.log.error("Failed to delete example activity: %@", errorInfo(error))
		}
	}

	private final func getExampleActivityCell() -> RecordActivityDefinitionTableViewCell? {
		guard let controller = self.controller else { return nil }
		guard controller.tableView.visibleCells.count > 0 else {
			Me.log.error("No visible cells while trying to present instruction")
			return nil
		}
		let cell = controller.tableView.visibleCells.first
		guard let exampleActivityCell = cell as? RecordActivityDefinitionTableViewCell else {
			Me.log.error(
				"unable to cast to RecordActivityDefinitionTableViewCell: was a %@",
				String(describing: type(of: cell))
			)
			return nil
		}
		return exampleActivityCell
	}
}
