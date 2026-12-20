//
//  FakeXAxisSetupViewController.swift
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
@testable import SampleGroupInformation

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeXAxisSetupViewController: UIViewController, XAxisSetupViewController {
	var usePointGroupValue: Bool {
		get { storedUsePointGroupValue! }
		set {
			storedUsePointGroupValue = newValue
			usePointGroupValueSetValues.append(newValue)
		}
	}
	private var storedUsePointGroupValue: (Bool)?
	private(set) var usePointGroupValueSetValues = [Bool]()

	var grouped: Bool {
		get { storedGrouped! }
		set {
			storedGrouped = newValue
			groupedSetValues.append(newValue)
		}
	}
	private var storedGrouped: (Bool)?
	private(set) var groupedSetValues = [Bool]()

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

	var notificationToSendWhenFinished: NotificationName! {
		didSet { notificationToSendWhenFinishedSetValues.append(notificationToSendWhenFinished) }
	}
	private(set) var notificationToSendWhenFinishedSetValues = [(NotificationName)?]()
}
