//
//  FakeChooseSampleTypeViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/22/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Common
@testable import Samples

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeChooseSampleTypeViewController: UIViewController, ChooseSampleTypeViewController {
	var selectedSampleType: Sample.Type? {
		didSet { selectedSampleTypeSetValues.append(selectedSampleType) }
	}
	private(set) var selectedSampleTypeSetValues = [(Sample.Type)?]()

	var notificationToSendOnAccept: NotificationName! {
		didSet { notificationToSendOnAcceptSetValues.append(notificationToSendOnAccept) }
	}
	private(set) var notificationToSendOnAcceptSetValues = [(NotificationName)?]()
}
