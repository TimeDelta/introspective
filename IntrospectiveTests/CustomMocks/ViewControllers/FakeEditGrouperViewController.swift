//
//  FakeEditGrouperViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/19/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Common
@testable import SampleGroupers

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeEditGrouperViewController: UIViewController, EditGrouperViewController {
	var currentGrouper: SampleGrouper! {
		didSet { currentGrouperSetValues.append(currentGrouper) }
	}
	private(set) var currentGrouperSetValues = [(SampleGrouper)?]()

	var availableGroupers: [SampleGrouper]! {
		didSet { availableGroupersSetValues.append(availableGroupers) }
	}
	private(set) var availableGroupersSetValues = [([SampleGrouper])?]()

	var notificationToSendWhenAccepted: NotificationName! {
		didSet { notificationToSendWhenAcceptedSetValues.append(notificationToSendWhenAccepted) }
	}
	private(set) var notificationToSendWhenAcceptedSetValues = [(NotificationName)?]()
}
