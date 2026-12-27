//
//  RecordActivityTableViewControllerCoachMarks.swift
//  Introspective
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

// MARK: - Instructions

/// This class is used to break retain cycles between `RecordActivityTableViewController` and the closures used by `CoachMarkInfo`, preventing them from causing memory leaks
/// Main-actor isolated because its coach mark closures read and change the screen. Preconcurrency so that the
/// legacy tests, which aren't checked for concurrency, can still create one directly.
@preconcurrency @MainActor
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

	public nonisolated final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		coachMarkViewsAt index: Int,
		madeFrom coachMark: CoachMark
	) -> (bodyView: UIView & CoachMarkBodyView, arrowView: (UIView & CoachMarkArrowView)?) {
		let delegate = MainActor.assumeIsolated { self.delegate }
		return delegate.coachMarksController(coachMarksController, coachMarkViewsAt: index, madeFrom: coachMark)
	}

	public nonisolated final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		coachMarkAt index: Int
	) -> CoachMark {
		let delegate = MainActor.assumeIsolated { self.delegate }
		return delegate.coachMarksController(coachMarksController, coachMarkAt: index)
	}

	public nonisolated final func numberOfCoachMarks(for controller: CoachMarksController) -> Int {
		let delegate = MainActor.assumeIsolated { self.delegate }
		return delegate.numberOfCoachMarks(for: controller)
	}

	public nonisolated final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		constraintsForSkipView skipView: UIView,
		inParent parentView: UIView
	) -> [NSLayoutConstraint]? {
		let delegate = MainActor.assumeIsolated { self.delegate }
		return delegate.coachMarksController(coachMarksController, constraintsForSkipView: skipView, inParent: parentView)
	}

	public nonisolated final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		didEndShowingBySkipping skipped: Bool
	) {
		let delegate = MainActor.assumeIsolated { self.delegate }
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
