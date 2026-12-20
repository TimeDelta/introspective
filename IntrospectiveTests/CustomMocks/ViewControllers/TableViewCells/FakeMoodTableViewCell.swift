//
//  FakeMoodTableViewCell.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/16/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import UIKit
@testable import Introspective
@testable import Samples

/// Hand-written stand-in that keeps every value assigned to its properties so tests can check them.
/// Reading a non-optional property before anything sets it stops the test.
final class FakeMoodTableViewCell: UITableViewCell, MoodTableViewCell {
	var mood: Mood! {
		didSet { moodSetValues.append(mood) }
	}
	private(set) var moodSetValues = [(Mood)?]()
}
