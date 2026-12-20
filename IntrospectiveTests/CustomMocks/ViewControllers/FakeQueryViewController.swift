//
//  FakeQueryViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/22/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Common
@testable import Queries
@testable import Samples

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeQueryViewController: UITableViewController, QueryViewController {
	var finishedButtonTitle: String {
		get { storedFinishedButtonTitle! }
		set {
			storedFinishedButtonTitle = newValue
			finishedButtonTitleSetValues.append(newValue)
		}
	}
	private var storedFinishedButtonTitle: (String)?
	private(set) var finishedButtonTitleSetValues = [String]()

	var finishedButtonNotification: NotificationName {
		get { storedFinishedButtonNotification! }
		set {
			storedFinishedButtonNotification = newValue
			finishedButtonNotificationSetValues.append(newValue)
		}
	}
	private var storedFinishedButtonNotification: (NotificationName)?
	private(set) var finishedButtonNotificationSetValues = [NotificationName]()

	var topmostSampleType: Sample.Type? {
		didSet { topmostSampleTypeSetValues.append(topmostSampleType) }
	}
	private(set) var topmostSampleTypeSetValues = [(Sample.Type)?]()

	var initialQuery: Query? {
		didSet { initialQuerySetValues.append(initialQuery) }
	}
	private(set) var initialQuerySetValues = [(Query)?]()
}
