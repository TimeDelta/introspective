//
//  DefaultCoachMarksDataSourceAndDelegate.swift
//  Introspective
//
//  Created by Bryan Nova on 2/18/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import Instructions

import Common
import DependencyInjection
import UIExtensions

public protocol CoachMarksDataSourceAndDelegate: CoachMarksControllerDataSource, CoachMarksControllerDelegate {}

/// Main-actor isolated because it runs the coach mark closures and builds views. Instructions calls its data source and
/// delegate on the main thread, so each protocol method below is nonisolated and asserts that before doing any work.
@MainActor
public final class DefaultCoachMarksDataSourceAndDelegate: CoachMarksDataSourceAndDelegate {
	// MARK: - Static Variables

	private typealias Me = DefaultCoachMarksDataSourceAndDelegate

	private static let log = Log()

	// MARK: - Static Functions

	static func defaultSkipInstructionsView() -> UIView & CoachMarkSkipView {
		let skipView = CoachMarkSkipDefaultView()
		skipView.setTitle("Skip instructions", for: .normal)
		skipView.accessibilityIdentifier = "skip instructions"
		skipView.frame = CGRect(x: 0.0, y: 0.0, width: skipView.frame.width, height: skipView.frame.height)
		return skipView
	}

	static func defaultCoachMarkSkipViewConstraints() -> [CoachMarkSkipViewConstraint] {
		[
			HorizontallyCenteredCoachMarkSkipViewConstraint(),
			GenericCoachMarkSkipViewConstraint(
				skipViewAttribute: .bottom,
				relatedBy: .equal,
				parentViewAttribute: .bottomMargin
			),
		]
	}

	// MARK: - Instance Variables

	private final let _coachMarksInfo: [WeakRef<CoachMarkInfo>]
	private final let instructionsShownKey: UserDefaultKey
	private final let cleanup: (@MainActor () -> Void)?
	private final let skipViewLayoutConstraints: [CoachMarkSkipViewConstraint]?

	// MARK: - Initializers

	/// - Parameter instructionsShownKey: The UserDefaults key to be used when determining if the instructions for this screen have been shown yet.
	/// - Parameter cleanup: When the user either skips the remaining instructions or finishes the instructions, this will run.
	public init(
		_ coachMarksInfo: [CoachMarkInfo],
		instructionsShownKey: UserDefaultKey,
		cleanup: (@MainActor () -> Void)? = nil,
		skipViewLayoutConstraints: [CoachMarkSkipViewConstraint]? = nil
	) {
		_coachMarksInfo = coachMarksInfo.map { WeakRef($0) }
		self.instructionsShownKey = instructionsShownKey
		self.cleanup = cleanup
		self.skipViewLayoutConstraints = skipViewLayoutConstraints
	}

	// MARK: - CoachMarksControllerDataSource

	public nonisolated final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		coachMarkViewsAt index: Int,
		madeFrom coachMark: CoachMark
	) -> (bodyView: UIView & CoachMarkBodyView, arrowView: (UIView & CoachMarkArrowView)?) {
		let controllerAndCoachMark = MainThreadHandoff(value: (coachMarksController, coachMark))
		return MainActor.assumeIsolated {
			let (coachMarksController, coachMark) = controllerAndCoachMark.value
			return MainThreadHandoff(value: coachMarkViews(from: coachMarksController, at: index, madeFrom: coachMark))
		}.value
	}

	public nonisolated final func coachMarksController(
		_ coachMarksController: CoachMarksController,
		coachMarkAt index: Int
	) -> CoachMark {
		let controllerHandoff = MainThreadHandoff(value: coachMarksController)
		return MainActor.assumeIsolated {
			MainThreadHandoff(value: coachMark(from: controllerHandoff.value, at: index))
		}.value
	}

	public nonisolated final func numberOfCoachMarks(for _: CoachMarksController) -> Int {
		MainActor.assumeIsolated {
			_coachMarksInfo.count
		}
	}

	public nonisolated final func coachMarksController(
		_: CoachMarksController,
		constraintsForSkipView skipView: UIView,
		inParent parentView: UIView
	) -> [NSLayoutConstraint]? {
		let views = MainThreadHandoff(value: (skipView, parentView))
		return MainActor.assumeIsolated {
			let (skipView, parentView) = views.value
			return MainThreadHandoff(value: skipViewLayoutConstraints?.map {
				$0.constraint(skipView: skipView, parentView: parentView)
			})
		}.value
	}

	// MARK: - CoachMarksControllerDelegate

	public nonisolated final func coachMarksController(
		_: CoachMarksController,
		didEndShowingBySkipping skipped: Bool
	) {
		MainActor.assumeIsolated {
			if skipped {
				injected(UserDefaultsUtil.self).setUserDefault(true, forKey: instructionsShownKey)
			}
			if let cleanup = cleanup {
				cleanup()
			}
		}
	}

	// MARK: - Helper Functions

	private final func coachMarkViews(
		from coachMarksController: CoachMarksController,
		at index: Int,
		madeFrom coachMark: CoachMark
	) -> (bodyView: UIView & CoachMarkBodyView, arrowView: (UIView & CoachMarkArrowView)?) {
		let info = coachMarksInfo(index)
		let coachViews = coachMarksController.helper.makeDefaultCoachViews(
			withArrow: info.useArrow,
			arrowOrientation: coachMark.arrowOrientation
		)

		coachViews.bodyView.hintLabel.text = info.hintText
		coachViews.bodyView.nextLabel.text = info.nextText

		return (bodyView: coachViews.bodyView, arrowView: coachViews.arrowView)
	}

	private final func coachMark(from coachMarksController: CoachMarksController, at index: Int) -> CoachMark {
		let info = coachMarksInfo(index)
		if let runSetup = info.setup {
			runSetup()
		}
		if index == _coachMarksInfo.count - 1 {
			injected(UserDefaultsUtil.self).setUserDefault(true, forKey: instructionsShownKey)
		}
		return coachMarksController.helper.makeCoachMark(for: info.view)
	}

	private final func coachMarksInfo(_ index: Int) -> CoachMarkInfo {
		guard let coachMark = _coachMarksInfo[index].value else {
			Me.log.error("Unable to resolve CoachMarkInfo")
			return CoachMarkInfo(hint: "", useArrow: false)
		}
		return coachMark
	}
}
