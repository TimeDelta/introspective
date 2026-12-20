//
//  FakeChooseInformationToGraphTableViewController.swift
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
final class FakeChooseInformationToGraphTableViewController: UITableViewController, ChooseInformationToGraphTableViewController {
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

	var attributes: [Attribute]! {
		didSet { attributesSetValues.append(attributes) }
	}
	private(set) var attributesSetValues = [([Attribute])?]()

	var chosenInformation: [SampleGroupInformation] {
		get { storedChosenInformation! }
		set {
			storedChosenInformation = newValue
			chosenInformationSetValues.append(newValue)
		}
	}
	private var storedChosenInformation: ([SampleGroupInformation])?
	private(set) var chosenInformationSetValues = [[SampleGroupInformation]]()
}
