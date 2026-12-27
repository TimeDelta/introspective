//
//  ContinuousMoodRatingTableViewCell.swift
//  Introspective
//
//  Created by Bryan Nova on 12/10/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import UIKit

import Common
import DependencyInjection
import Settings
import UIExtensions

public final class ContinuousMoodRatingTableViewCell: UITableViewCell {
	// MARK: - IBOutlets

	@IBOutlet final var ratingSlider: UISlider!
	@IBOutlet final var ratingTextField: UITextField!
	@IBOutlet final var ratingRangeLabel: UILabel!

	// MARK: - Instance Variables

	public final var rating: Double = 0 {
		didSet { updateUI() }
	}

	public final var minRating: Double = injected(Settings.self).minMood {
		didSet { updateUI() }
	}

	public final var maxRating: Double = injected(Settings.self).maxMood {
		didSet { updateUI() }
	}

	public override func awakeFromNib() {
		super.awakeFromNib()
		// Nibs and storyboards are always loaded on the main thread.
		MainActor.assumeIsolated {
			ratingTextField.clearButtonMode = .whileEditing
		}
	}

	// MARK: - Actions

	@IBAction final func sliderValueChanged(_: Any) {
		let range = maxRating - minRating
		rating = range.isFinite && range > 0 ? minRating + Double(ratingSlider.value) * range : minRating
		sendRatingChangedNotification()
	}

	@IBAction final func textFieldValueChanged(_: Any) {
		let ratingText = ratingTextField.text!
		guard !ratingText.hasSuffix(".") else { return }
		if let rating = Double(ratingText) {
			if minRating <= rating && rating <= maxRating {
				self.rating = rating
			} else if rating > maxRating {
				self.rating = maxRating
				ratingTextField.text = injected(MoodUiUtil.self).valueToString(maxRating)
			} else {
				self.rating = minRating
				ratingTextField.text = injected(MoodUiUtil.self).valueToString(minRating)
			}
			sendRatingChangedNotification()
		}
	}

	// MARK: - Helper Functions

	private final func updateUI() {
		let range = maxRating - minRating
		let hasRange = range.isFinite && range > 0
		ratingSlider.isEnabled = hasRange
		ratingSlider.setValue(hasRange ? Float((rating - minRating) / range) : 0, animated: false)
		if hasRange {
			ratingSlider.thumbTintColor = injected(MoodUiUtil.self)
				.colorForMood(rating: rating, minRating: minRating, maxRating: maxRating)
		} else {
			ratingSlider.thumbTintColor = .gray
		}
		ratingTextField.text = injected(MoodUiUtil.self).valueToString(rating)
		let minText = injected(MoodUiUtil.self).valueToString(minRating)
		let maxText = injected(MoodUiUtil.self).valueToString(maxRating)
		ratingRangeLabel.text = "(\(minText)-\(maxText))"
	}

	private final func sendRatingChangedNotification() {
		post(.moodRatingChanged, userInfo: [.number: rating])
	}
}
