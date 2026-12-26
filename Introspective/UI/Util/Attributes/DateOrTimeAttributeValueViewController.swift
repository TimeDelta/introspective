//
//  DateOrTimeAttributeValueViewController.swift
//  Introspective
//
//  Created by Bryan Nova on 8/1/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import UIKit

import Attributes
import Common
import DependencyInjection

public final class DateOrTimeAttributeValueViewController: AttributeValueTypeViewController {
	// MARK: - Static Variables

	private typealias Me = DateOrTimeAttributeValueViewController

	private static let log = Log()

	// MARK: - IBOutlets

	@IBOutlet final var datePicker: UIDatePicker!

	// MARK: - Instance Variables

	public final var dateAttribute: DateAttribute!
	public final var timeOfDayAttribute: TimeOfDayAttribute!

	// MARK: - UIViewController Overrides

	public final override func viewDidLoad() {
		super.viewDidLoad()
		// These fixed-height editors were designed for an always-visible wheel picker.
		if #available(iOS 13.4, *) {
			datePicker.preferredDatePickerStyle = .wheels
		}

		if dateAttribute != nil {
			if dateAttribute.includeTime {
				datePicker.datePickerMode = .dateAndTime
			} else {
				datePicker.datePickerMode = .date
			}

			datePicker.minimumDate = dateAttribute.earliestDate
			datePicker.maximumDate = dateAttribute.latestDate
		} else {
			datePicker.datePickerMode = .time
		}

		datePicker.calendar = Calendar.autoupdatingCurrent
		datePicker.timeZone = Calendar.autoupdatingCurrent.timeZone
		datePicker.locale = Calendar.autoupdatingCurrent.locale

		if let date = currentValue as? Date {
			datePicker.setDate(date, animated: false)
		} else if let time = currentValue as? TimeOfDay {
			datePicker.setDate(Date(time), animated: false)
		} else {
			// With no value yet the picker shows its default date. Record that date so Save stores what is shown.
			if timeOfDayAttribute != nil || dateAttribute != nil { dateValueChanged(datePicker as Any) }
		}
	}

	// MARK: - Actions

	@IBAction final func dateValueChanged(_: Any) {
		if timeOfDayAttribute != nil {
			currentValue = TimeOfDay(injected(CalendarUtil.self).start(of: .minute, in: datePicker.date))
		} else if dateAttribute.includeTime {
			currentValue = injected(CalendarUtil.self).start(of: .minute, in: datePicker.date)
		} else {
			currentValue = injected(CalendarUtil.self).start(of: .day, in: datePicker.date)
		}
	}
}
