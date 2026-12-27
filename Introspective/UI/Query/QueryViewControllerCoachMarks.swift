//
//  QueryViewControllerCoachMarks.swift
//  Introspective
//

import Instructions
import Presentr
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

import AttributeRestrictions
import BooleanAlgebra
import Common
import DependencyInjection
import Queries
import Samples
import UIExtensions

// MARK: - Instructions

/// This class is used to break retain cycles between `QueryViewController` and the closures used by `CoachMarkInfo`, preventing them from causing memory leaks
/// Main-actor isolated because its coach mark closures read and change the screen. Preconcurrency so that the
/// legacy tests, which aren't checked for concurrency, can still create one directly.
@preconcurrency @MainActor
final class QueryViewControllerCoachMarksDataSourceAndDelegate: CoachMarksDataSourceAndDelegate {
	private typealias Super = DefaultCoachMarksDataSourceAndDelegate
	private typealias ControllerClass = QueryViewControllerImpl

	private weak final var controller: QueryViewControllerImpl?

	private final var addedRestrictionForInstructions = false
	private final var addedSubQueryForInstructions = false

	private lazy final var coachMarksInfo: [CoachMarkInfo] = [
		CoachMarkInfo(
			hint: "This is the main data type. It determines what type of data will be returned by this query. Tap it to change the main data type.",
			useArrow: true,
			view: { [weak self] in self?.controller?.tableView.visibleCells.first }
		),
		CoachMarkInfo(
			hint: "Press the + button to add more parts to the query.",
			useArrow: false,
			view: { [weak self] in self?.controller?.toolbar }
		),
		CoachMarkInfo(
			hint: "This is an attribute restriction. It allows you to restrict which samples are returned based on their attributes. Tap it to edit.",
			useArrow: false,
			view: { [weak self] in
				guard let self = self, let controller = self.controller else { return nil }

				var attributeRestrictionIndexPath = IndexPath(row: 1, section: 0)
				for section in 0 ..< controller.queries.count {
					for row in 0 ..< controller.queries[section].parts.count {
						if self.controller?.queries[section].parts[row].type == .expression {
							attributeRestrictionIndexPath = IndexPath(row: row, section: section)
							break
						}
					}
				}
				self.controller?.tableView.scrollToRow(at: attributeRestrictionIndexPath, at: .bottom, animated: true)
				return self.controller?.tableView.visibleCells.last
			},
			setup: { [weak self] in
				guard let self = self, let controller = self.controller else { return }

				var hasAttributeRestriction = false
				for query in controller.queries {
					for part in query.parts {
						if part.type == .expression {
							hasAttributeRestriction = true
							break
						}
					}
				}
				if !hasAttributeRestriction {
					controller.addOrUpdateAttributeRestrictionFor(nil)
					self.addedRestrictionForInstructions = true
				}
			}
		),
		CoachMarkInfo(
			hint: "This is the start of a subquery. It allows you to restrict what samples are returned based on other types of data. Tap it to edit.",
			useArrow: false,
			view: { [weak self] in
				self?.controller?.tableView.scrollToRow(at: IndexPath(row: 0, section: 1), at: .bottom, animated: true)
				return self?.controller?.tableView.visibleCells.first
			},
			setup: { [weak self] in
				guard let self = self, let controller = self.controller else { return }

				if controller.queries.count < 2 {
					let subQuerySampleType = injected(SampleFactory.self).allTypes()[1]
					controller.queries.append((
						sampleTypeInfo: ControllerClass.SampleTypeInfo(subQuerySampleType),
						parts: []
					))
					controller.partWasAdded()
					self.addedSubQueryForInstructions = true
				}
			}
		),
		CoachMarkInfo(
			hint: "Swipe left on any part of the query (except the main data type) to reveal a button that will remove that part of the query.",
			useArrow: true,
			view: { [weak self] in self?.controller?.tableView.visibleCells.dropFirst(2).first }
		),
	]

	private lazy var delegate: DefaultCoachMarksDataSourceAndDelegate = {
		DefaultCoachMarksDataSourceAndDelegate(
			self.coachMarksInfo,
			instructionsShownKey: .queryViewInstructionsShown,
			cleanup: { [weak self] in
				guard let self = self, let controller = self.controller else { return }

				if self.addedSubQueryForInstructions {
					_ = controller.queries.popLast()
				}
				if self.addedRestrictionForInstructions {
					_ = controller.queries[controller.queries.count - 1].parts.popLast()
				}
				if self.addedSubQueryForInstructions || self.addedRestrictionForInstructions {
					controller.tableView.reloadData()
				}
				self.addedRestrictionForInstructions = false
				self.addedSubQueryForInstructions = false
			},
			skipViewLayoutConstraints: Super.defaultCoachMarkSkipViewConstraints()
		)
	}()

	public init(_ controller: QueryViewControllerImpl) {
		self.controller = controller
	}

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
}
