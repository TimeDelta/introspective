//
//  FakeChooseTextViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 5/27/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Common

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeChooseTextViewController: UIViewController, ChooseTextViewController {
	var notificationToSendOnAccept: NotificationName! {
		didSet { notificationToSendOnAcceptSetValues.append(notificationToSendOnAccept) }
	}
	private(set) var notificationToSendOnAcceptSetValues = [(NotificationName)?]()

	var availableChoices: [String]! {
		didSet { availableChoicesSetValues.append(availableChoices) }
	}
	private(set) var availableChoicesSetValues = [([String])?]()

	var selectedText: String? {
		didSet { selectedTextSetValues.append(selectedText) }
	}
	private(set) var selectedTextSetValues = [(String)?]()
}
