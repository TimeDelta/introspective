//
//  FakeActivityEndDateTableViewCell.swift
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
final class FakeActivityEndDateTableViewCell: UITableViewCell, ActivityEndDateTableViewCell {
	var notificationToSendOnDateChange: Notification.Name! {
		didSet { notificationToSendOnDateChangeSetValues.append(notificationToSendOnDateChange) }
	}
	private(set) var notificationToSendOnDateChangeSetValues = [(Notification.Name)?]()

	var endDate: Date? {
		didSet { endDateSetValues.append(endDate) }
	}
	private(set) var endDateSetValues = [(Date)?]()
}
