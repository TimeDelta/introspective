//
//  FakeActivityTagsTableViewCell.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/20/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeActivityTagsTableViewCell: UITableViewCell, ActivityTagsTableViewCell {
	var notificationToSendOnChange: Notification.Name! {
		didSet { notificationToSendOnChangeSetValues.append(notificationToSendOnChange) }
	}
	private(set) var notificationToSendOnChangeSetValues = [(Notification.Name)?]()

	var tagNames: Set<String> {
		get { storedTagNames! }
		set {
			storedTagNames = newValue
			tagNamesSetValues.append(newValue)
		}
	}
	private var storedTagNames: (Set<String>)?
	private(set) var tagNamesSetValues = [Set<String>]()
}
