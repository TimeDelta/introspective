//
//  FakeChooseGroupersForXYGraphViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/22/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Common
@testable import SampleGroupers
@testable import Samples

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeChooseGroupersForXYGraphViewController: UIViewController, ChooseGroupersForXYGraphViewController {
	var xSampleType: Sample.Type! {
		didSet { xSampleTypeSetValues.append(xSampleType) }
	}
	private(set) var xSampleTypeSetValues = [(Sample.Type)?]()

	var ySampleType: Sample.Type! {
		didSet { ySampleTypeSetValues.append(ySampleType) }
	}
	private(set) var ySampleTypeSetValues = [(Sample.Type)?]()

	var navBarTitle: String! {
		didSet { navBarTitleSetValues.append(navBarTitle) }
	}
	private(set) var navBarTitleSetValues = [(String)?]()

	var xGrouper: SampleGrouper! {
		didSet { xGrouperSetValues.append(xGrouper) }
	}
	private(set) var xGrouperSetValues = [(SampleGrouper)?]()

	var yGrouper: SampleGrouper! {
		didSet { yGrouperSetValues.append(yGrouper) }
	}
	private(set) var yGrouperSetValues = [(SampleGrouper)?]()

	var currentAttributeType: String! {
		didSet { currentAttributeTypeSetValues.append(currentAttributeType) }
	}
	private(set) var currentAttributeTypeSetValues = [(String)?]()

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
