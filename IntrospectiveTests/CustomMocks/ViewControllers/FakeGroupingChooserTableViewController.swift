//
//  FakeGroupingChooserTableViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/19/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Attributes
@testable import Common
@testable import SampleGroupers
@testable import Samples

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeGroupingChooserTableViewController: UITableViewController, GroupingChooserTableViewController {
	var sampleType: Sample.Type! {
		didSet { sampleTypeSetValues.append(sampleType) }
	}
	private(set) var sampleTypeSetValues = [(Sample.Type)?]()

	var currentGrouper: SampleGrouper! {
		didSet { currentGrouperSetValues.append(currentGrouper) }
	}
	private(set) var currentGrouperSetValues = [(SampleGrouper)?]()

	var limitToAttributes: [Attribute]? {
		didSet { limitToAttributesSetValues.append(limitToAttributes) }
	}
	private(set) var limitToAttributesSetValues = [([Attribute])?]()

	var allowUserToChangeGrouperType: Bool {
		get { storedAllowUserToChangeGrouperType! }
		set {
			storedAllowUserToChangeGrouperType = newValue
			allowUserToChangeGrouperTypeSetValues.append(newValue)
		}
	}
	private var storedAllowUserToChangeGrouperType: (Bool)?
	private(set) var allowUserToChangeGrouperTypeSetValues = [Bool]()

	var notificationToSendOnAccept: NotificationName {
		get { storedNotificationToSendOnAccept! }
		set {
			storedNotificationToSendOnAccept = newValue
			notificationToSendOnAcceptSetValues.append(newValue)
		}
	}
	private var storedNotificationToSendOnAccept: (NotificationName)?
	private(set) var notificationToSendOnAcceptSetValues = [NotificationName]()
}
