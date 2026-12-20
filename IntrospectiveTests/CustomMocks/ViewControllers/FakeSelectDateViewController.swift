//
//  FakeSelectDateViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/20/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeSelectDateViewController: UIViewController, SelectDateViewController {
	var initialDate: Date? {
		didSet { initialDateSetValues.append(initialDate) }
	}
	private(set) var initialDateSetValues = [(Date)?]()

	var earliestPossibleDate: Date? {
		didSet { earliestPossibleDateSetValues.append(earliestPossibleDate) }
	}
	private(set) var earliestPossibleDateSetValues = [(Date)?]()

	var latestPossibleDate: Date? {
		didSet { latestPossibleDateSetValues.append(latestPossibleDate) }
	}
	private(set) var latestPossibleDateSetValues = [(Date)?]()

	var datePickerMode: UIDatePicker.Mode {
		get { storedDatePickerMode! }
		set {
			storedDatePickerMode = newValue
			datePickerModeSetValues.append(newValue)
		}
	}
	private var storedDatePickerMode: (UIDatePicker.Mode)?
	private(set) var datePickerModeSetValues = [UIDatePicker.Mode]()

	var lastDate: Date? {
		didSet { lastDateSetValues.append(lastDate) }
	}
	private(set) var lastDateSetValues = [(Date)?]()

	var notificationToSendOnAccept: Notification.Name! {
		didSet { notificationToSendOnAcceptSetValues.append(notificationToSendOnAccept) }
	}
	private(set) var notificationToSendOnAcceptSetValues = [(Notification.Name)?]()
}
