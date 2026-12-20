//
//  FakeMedicationDoseEditorViewController.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/12/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Common
@testable import Samples

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeMedicationDoseEditorViewController: UIViewController, MedicationDoseEditorViewController {
	var medicationDose: MedicationDose? {
		didSet { medicationDoseSetValues.append(medicationDose) }
	}
	private(set) var medicationDoseSetValues = [(MedicationDose)?]()

	var medication: Medication! {
		didSet { medicationSetValues.append(medication) }
	}
	private(set) var medicationSetValues = [(Medication)?]()

	var notificationToSendOnAccept: Notification.Name? {
		didSet { notificationToSendOnAcceptSetValues.append(notificationToSendOnAccept) }
	}
	private(set) var notificationToSendOnAcceptSetValues = [(Notification.Name)?]()

	var userInfoKey: UserInfoKey {
		get { storedUserInfoKey! }
		set {
			storedUserInfoKey = newValue
			userInfoKeySetValues.append(newValue)
		}
	}
	private var storedUserInfoKey: (UserInfoKey)?
	private(set) var userInfoKeySetValues = [UserInfoKey]()

	var indexPath: IndexPath? {
		didSet { indexPathSetValues.append(indexPath) }
	}
	private(set) var indexPathSetValues = [(IndexPath)?]()
}
