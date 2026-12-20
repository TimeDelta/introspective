//
//  FakeSelectDurationViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/20/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Common

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeSelectDurationViewController: UIViewController, SelectDurationViewController {
	var initialDuration: TimeDuration? {
		didSet { initialDurationSetValues.append(initialDuration) }
	}
	private(set) var initialDurationSetValues = [(TimeDuration)?]()

	var notificationToSendOnAccept: Notification.Name! {
		didSet { notificationToSendOnAcceptSetValues.append(notificationToSendOnAccept) }
	}
	private(set) var notificationToSendOnAcceptSetValues = [(Notification.Name)?]()
}
