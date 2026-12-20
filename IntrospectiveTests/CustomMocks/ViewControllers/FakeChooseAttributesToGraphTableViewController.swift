//
//  FakeChooseAttributesToGraphTableViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/31/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Attributes
@testable import Common

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeChooseAttributesToGraphTableViewController: UITableViewController, ChooseAttributesToGraphTableViewController {
	var notificationToSendWhenFinished: NotificationName! {
		didSet { notificationToSendWhenFinishedSetValues.append(notificationToSendWhenFinished) }
	}
	private(set) var notificationToSendWhenFinishedSetValues = [(NotificationName)?]()

	var allowedAttributes: [Attribute]! {
		didSet { allowedAttributesSetValues.append(allowedAttributes) }
	}
	private(set) var allowedAttributesSetValues = [([Attribute])?]()

	var selectedAttributes: [Attribute]! {
		didSet { selectedAttributesSetValues.append(selectedAttributes) }
	}
	private(set) var selectedAttributesSetValues = [([Attribute])?]()
}
