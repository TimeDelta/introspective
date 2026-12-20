//
//  FakeDateRangeViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/12/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeDateRangeViewController: UIViewController, DateRangeViewController {
	var datePickerMode: UIDatePicker.Mode {
		get { storedDatePickerMode! }
		set {
			storedDatePickerMode = newValue
			datePickerModeSetValues.append(newValue)
		}
	}
	private var storedDatePickerMode: (UIDatePicker.Mode)?
	private(set) var datePickerModeSetValues = [UIDatePicker.Mode]()

	var initialFromDate: Date? {
		didSet { initialFromDateSetValues.append(initialFromDate) }
	}
	private(set) var initialFromDateSetValues = [(Date)?]()

	var minFromDate: Date? {
		didSet { minFromDateSetValues.append(minFromDate) }
	}
	private(set) var minFromDateSetValues = [(Date)?]()

	var maxFromDate: Date? {
		didSet { maxFromDateSetValues.append(maxFromDate) }
	}
	private(set) var maxFromDateSetValues = [(Date)?]()

	var initialToDate: Date? {
		didSet { initialToDateSetValues.append(initialToDate) }
	}
	private(set) var initialToDateSetValues = [(Date)?]()

	var minToDate: Date? {
		didSet { minToDateSetValues.append(minToDate) }
	}
	private(set) var minToDateSetValues = [(Date)?]()

	var maxToDate: Date? {
		didSet { maxToDateSetValues.append(maxToDate) }
	}
	private(set) var maxToDateSetValues = [(Date)?]()

	var notificationToSendOnAccept: Notification.Name! {
		didSet { notificationToSendOnAcceptSetValues.append(notificationToSendOnAccept) }
	}
	private(set) var notificationToSendOnAcceptSetValues = [(Notification.Name)?]()
}
