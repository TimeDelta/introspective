//
//  FakeSelectSampleGroupInformationViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/23/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Attributes
@testable import Common
@testable import SampleGroupInformation

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeSelectSampleGroupInformationViewController: UIViewController, SelectSampleGroupInformationViewController {
	var attributes: [Attribute]! {
		didSet { attributesSetValues.append(attributes) }
	}
	private(set) var attributesSetValues = [([Attribute])?]()

	var selectedAttribute: Attribute! {
		didSet { selectedAttributeSetValues.append(selectedAttribute) }
	}
	private(set) var selectedAttributeSetValues = [(Attribute)?]()

	var selectedInformation: SampleGroupInformation! {
		didSet { selectedInformationSetValues.append(selectedInformation) }
	}
	private(set) var selectedInformationSetValues = [(SampleGroupInformation)?]()

	var limitToNumericInformation: Bool {
		get { storedLimitToNumericInformation! }
		set {
			storedLimitToNumericInformation = newValue
			limitToNumericInformationSetValues.append(newValue)
		}
	}
	private var storedLimitToNumericInformation: (Bool)?
	private(set) var limitToNumericInformationSetValues = [Bool]()

	var notificationToSendWhenFinished: NotificationName! {
		didSet { notificationToSendWhenFinishedSetValues.append(notificationToSendWhenFinished) }
	}
	private(set) var notificationToSendWhenFinishedSetValues = [(NotificationName)?]()

	var notificationFilter: Any? {
		didSet { notificationFilterSetValues.append(notificationFilter) }
	}
	private(set) var notificationFilterSetValues = [(Any)?]()
}
