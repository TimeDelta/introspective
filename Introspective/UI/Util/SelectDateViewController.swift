//
//  SelectDateViewController.swift
//  Introspective
//
//  Created by Bryan Nova on 10/11/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Instructions
import Presentr
import SwiftDate
import UIKit

import Common
import DependencyInjection
import UIExtensions

public protocol SelectDateViewController: UIViewController {
	var initialDate: Date? { get set }
	var earliestPossibleDate: Date? { get set }
	var latestPossibleDate: Date? { get set }
	var datePickerMode: UIDatePicker.Mode { get set }
	var lastDate: Date? { get set }
	var notificationToSendOnAccept: Notification.Name! { get set }
}

public final class SelectDateViewControllerImpl: UIViewController, @preconcurrency SelectDateViewController {
	// MARK: - Static Variables

	private typealias Me = SelectDateViewControllerImpl

	private static let log = Log()

	public static let preferredHeight: CGFloat = 360

	public static let presenter = injected(UiUtil.self).customPresenter(
		width: .custom(size: 350),
		height: .custom(size: Float(preferredHeight)),
		center: .bottomCenter
	)

	// MARK: - IBOutlets

	@IBOutlet final var datePicker: UIDatePicker!
	@IBOutlet final var toolbar: UIToolbar!
	@IBOutlet final var saveButton: UIButton!

	// MARK: - Instance Variables

	public final var initialDate: Date?
	public final var earliestPossibleDate: Date?
	public final var latestPossibleDate: Date?
	public final var datePickerMode: UIDatePicker.Mode = .dateAndTime {
		didSet {
			if datePickerMode == .countDownTimer {
				Me.log.error("this view is not meant to do timers")
			}
		}
	}

	public final var lastDate: Date?
	public final var notificationToSendOnAccept: Notification.Name!

	// Manual precision is also the signal used by Estimated Dates (%) and entry-
	// accuracy/forgetfulness exploration. Keep automatic/Now/Last precision intact.
	// See docs/timestamp-precision.md for the contract and inference limitations.
	private final var selectedPrecision: Calendar.Component? = .minute

	private final var decrementByThirtyButton: UIBarButtonItem!

	private final var coachMarksController = injected(CoachMarkFactory.self).controller()
	private final var coachMarksDataSourceAndDelegate: CoachMarksDataSourceAndDelegate!
	private lazy final var coachMarksInfo: [CoachMarkInfo] = [
		CoachMarkInfo(
			hint: "Use these buttons to increment / decrement the time by the corresponding number of minutes. You can also long press them to increment / decrement by a time unit of your choosing.",
			useArrow: true,
			view: { [weak self] in self?.decrementByThirtyButton?.value(forKey: "view") as? UIView }
		),
	]

	// MARK: - UIViewController Overrides

	public final override func viewDidLoad() {
		super.viewDidLoad()
		// These fixed-height editors were designed for an always-visible wheel picker.
		if #available(iOS 13.4, *) {
			datePicker.preferredDatePickerStyle = .wheels
		}
		if let date = initialDate {
			datePicker.setDate(date, animated: false)
			selectedPrecision = nil
		}
		datePicker.minimumDate = earliestPossibleDate
		datePicker.maximumDate = latestPossibleDate
		datePicker.datePickerMode = datePickerMode

		var nowButtonTitle = "Now"
		if datePickerMode == .date {
			nowButtonTitle = "Today"
		}

		coachMarksDataSourceAndDelegate = DefaultCoachMarksDataSourceAndDelegate(
			coachMarksInfo,
			instructionsShownKey: .selectDateViewInstructionsShown,
			skipViewLayoutConstraints: DefaultCoachMarksDataSourceAndDelegate.defaultCoachMarkSkipViewConstraints()
		)
		coachMarksController.dataSource = coachMarksDataSourceAndDelegate
		coachMarksController.delegate = coachMarksDataSourceAndDelegate
		coachMarksController.skipView = DefaultCoachMarksDataSourceAndDelegate.defaultSkipInstructionsView()

		let lastButton = UIBarButtonItem(
			title: "Last",
			style: .plain,
			target: self,
			action: #selector(lastButtonPressed)
		)
		lastButton.isEnabled = lastDate != nil
		decrementByThirtyButton = barButton(
			title: "-30",
			quickPress: #selector(quickPressDecrementByThirty),
			longPress: #selector(longPressDecrementByThirty)
		)
		let fixedSpace = UIBarButtonItem(barButtonSystemItem: .fixedSpace, target: nil, action: nil)
		fixedSpace.width = CGFloat(10)
		toolbar.setItems([
			lastButton,
			UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
			decrementByThirtyButton,
			fixedSpace,
			barButton(
				title: "-15",
				quickPress: #selector(quickPressDecrementByFifteen),
				longPress: #selector(longPressDecrementByFifteen)
			),
			UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
			barButton(
				title: "+15",
				quickPress: #selector(quickPressIncrementByFifteen),
				longPress: #selector(longPressIncrementByFifteen)
			),
			fixedSpace,
			barButton(
				title: "+30",
				quickPress: #selector(quickPressIncrementByThirty),
				longPress: #selector(longPressIncrementByThirty)
			),
			UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
			UIBarButtonItem(title: nowButtonTitle, style: .plain, target: self, action: #selector(nowButtonPressed)),
		], animated: false)
		layoutDatePicker()
	}

	public final override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		if !injected(UserDefaultsUtil.self).bool(forKey: .selectDateViewInstructionsShown) {
			coachMarksController.start(in: .window(over: self))
		}
	}

	public final override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		coachMarksController.stop(immediately: true)
	}

	private func layoutDatePicker() {
		// The old fixed-frame storyboard disabled autoresizing translation without
		// supplying constraints. Modern wheel pickers consequently collapsed to zero.
		guard let parent = datePicker.superview, let save = saveButton,
			toolbar.superview === parent, save.superview === parent else { return }
		preferredContentSize = CGSize(width: 350, height: Me.preferredHeight)
		let controls: [UIView] = [datePicker, toolbar, save]
		NSLayoutConstraint.deactivate(parent.constraints.filter { constraint in
			controls.contains { $0 === constraint.firstItem as? UIView || $0 === constraint.secondItem as? UIView }
		})
		for control in controls { control.translatesAutoresizingMaskIntoConstraints = false }
		NSLayoutConstraint.activate([
			toolbar.topAnchor.constraint(equalTo: parent.safeAreaLayoutGuide.topAnchor),
			toolbar.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
			toolbar.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
			toolbar.heightAnchor.constraint(equalToConstant: 44),
			datePicker.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
			datePicker.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
			datePicker.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
			datePicker.heightAnchor.constraint(equalToConstant: 216),
			save.topAnchor.constraint(equalTo: datePicker.bottomAnchor, constant: 8),
			save.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
			save.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
			save.heightAnchor.constraint(equalToConstant: 45),
			save.bottomAnchor.constraint(lessThanOrEqualTo: parent.safeAreaLayoutGuide.bottomAnchor, constant: -8),
		])
	}

	// MARK: - Actions

	@IBAction final func lastButtonPressed(_: Any) {
		if let date = lastDate {
			datePicker.date = date
			selectedPrecision = nil
		} else {
			Me.log.error("last date was unexpectedly nil")
		}
	}

	@IBAction final func quickPressDecrementByThirty() {
		quickPressIncrementOrDecrement(amountToAdd: -30)
	}

	@IBAction final func longPressDecrementByThirty() {
		showChooseTimeUnitActionSheet(amountToAdd: -30)
	}

	@IBAction final func quickPressDecrementByFifteen() {
		quickPressIncrementOrDecrement(amountToAdd: -15)
	}

	@IBAction final func longPressDecrementByFifteen() {
		showChooseTimeUnitActionSheet(amountToAdd: -15)
	}

	@IBAction final func quickPressIncrementByFifteen() {
		quickPressIncrementOrDecrement(amountToAdd: 15)
	}

	@IBAction final func longPressIncrementByFifteen() {
		showChooseTimeUnitActionSheet(amountToAdd: 15)
	}

	@IBAction final func quickPressIncrementByThirty() {
		quickPressIncrementOrDecrement(amountToAdd: 30)
	}

	@IBAction final func longPressIncrementByThirty() {
		showChooseTimeUnitActionSheet(amountToAdd: 30)
	}

	@IBAction final func nowButtonPressed(_: Any) {
		datePicker.date = Date()
		selectedPrecision = nil
	}

	@IBAction func datePickerValueChanged(_: Any) {
		selectedPrecision = .minute
	}

	@IBAction final func acceptButtonPressed(_: Any) {
		var date = datePicker.date
		if datePickerMode == .date {
			date = injected(CalendarUtil.self).start(of: .day, in: date)
		} else if let precision = selectedPrecision {
			date = injected(CalendarUtil.self).start(of: precision, in: date)
		}
		post(notificationToSendOnAccept, object: self, userInfo: [.date: date])
		dismiss(animated: false, completion: nil)
	}

	// MARK: - Helper Functions

	private final func quickPressIncrementOrDecrement(amountToAdd: Int) {
		selectedPrecision = .minute
		if datePickerMode == .date {
			datePicker.date = datePicker.date + amountToAdd.days
		} else {
			datePicker.date = datePicker.date + amountToAdd.minutes
		}
	}

	private final func showChooseTimeUnitActionSheet(amountToAdd: Int) {
		let actionSheet = UIAlertController(title: String(localized: "Which unit?"), message: nil, preferredStyle: .actionSheet)
		actionSheet.addAction(UIAlertAction(title: String(localized: "Months"), style: .default) { _ in
			self.selectedPrecision = .minute
			self.datePicker.date = self.datePicker.date + amountToAdd.months
		})
		actionSheet.addAction(UIAlertAction(title: String(localized: "Weeks"), style: .default) { _ in
			self.selectedPrecision = .minute
			self.datePicker.date = self.datePicker.date + amountToAdd.weeks
		})
		actionSheet.addAction(UIAlertAction(title: String(localized: "Days"), style: .default) { _ in
			self.selectedPrecision = .minute
			self.datePicker.date = self.datePicker.date + amountToAdd.days
		})
		actionSheet.addAction(UIAlertAction(title: String(localized: "Hours"), style: .default) { _ in
			self.selectedPrecision = .minute
			self.datePicker.date = self.datePicker.date + amountToAdd.hours
		})
		actionSheet.addAction(UIAlertAction(title: String(localized: "Minutes"), style: .default) { _ in
			self.selectedPrecision = .minute
			self.datePicker.date = self.datePicker.date + amountToAdd.minutes
		})
		actionSheet.addAction(UIAlertAction(title: String(localized: "Seconds"), style: .default) { _ in
			self.selectedPrecision = .second
			self.datePicker.date = self.datePicker.date + amountToAdd.seconds
		})
		actionSheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel, handler: nil))
		presentView(actionSheet)
	}
}
