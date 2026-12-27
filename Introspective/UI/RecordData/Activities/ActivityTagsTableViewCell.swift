//
//  ActivityTagsTableViewCell.swift
//  Introspective
//
//  Created by Bryan Nova on 11/30/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import CoreData
import UIKit
import WSTagsField

import Common
import DependencyInjection
import Persistence
import Samples
import UIExtensions

public protocol ActivityTagsTableViewCell: UITableViewCell {
	var notificationToSendOnChange: Notification.Name! { get set }
	var tagNames: Set<String> { get set }
}

public final class ActivityTagsTableViewCellImpl: UITableViewCell, @preconcurrency ActivityTagsTableViewCell {
	private typealias Me = ActivityTagsTableViewCellImpl

	private static let log = Log()

	// MARK: - IBOutlets

	/// This field automatically prevents duplication of tags
	@IBOutlet final var tagsField: WSTagsField! {
		didSet {
			oldValue?.onDidAddTag = nil
			oldValue?.onDidRemoveTag = nil
			if oldValue?.textDelegate === self { oldValue?.textDelegate = nil }
			guard let tagsField = tagsField else { return }
			tagsField.spaceBetweenLines = 20
			tagsField.contentInset = .init(top: 8, left: 0, bottom: 0, right: 0)
			tagsField.textField.returnKeyType = .next
			tagsField.onDidAddTag = { [weak self] field, tag in self?.addedTag(field, tag) }
			tagsField.onDidRemoveTag = { [weak self] field, tag in self?.removedTag(field, tag) }
			tagsField.textField.accessibilityLabel = "activity tags"
			tagsField.textDelegate = self
			tagsField.maxHeight = 109
			if #available(iOS 13.0, *) {
				tagsField.textField.textColor = .label
			} // only reason to change is for Dark Mode so not necessary before iOS 13

			do {
				let tags = try injected(Database.self).query(Tag.fetchRequest() as NSFetchRequest<Tag>)
				tagsField.textField.filterStrings(tags.map { $0.name })
			} catch {
				Me.log.error("Auto complete failure: %@", errorInfo(error))
			}
		}
	}

	// MARK: - Instance Variables

	public final var notificationToSendOnChange: Notification.Name!
	public final var tagNames = Set<String>() {
		didSet {
			// this gets executed every time something is inserted into the set
			guard !initialTagsSet else { return }
			tagsField.addTags(tagNames.map { $0 })
			setAccessibilityValue()
			initialTagsSet = true
		}
	}

	private final var initialTagsSet = false

	// MARK: - Helper Functions

	private final func addedTag(_: WSTagsField, _ tag: WSTag) {
		guard initialTagsSet else { return } // avoid sending pointless updates
		tagNames.insert(tag.text)
		setAccessibilityValue()
		sendTagsChangedNotification()
	}

	private final func removedTag(_: WSTagsField, _ tag: WSTag) {
		tagNames.remove(tag.text)
		setAccessibilityValue()
		sendTagsChangedNotification()
	}

	private final func setAccessibilityValue() {
		tagsField.accessibilityValue = tagNames.map { $0 }.joined(separator: ";")
		tagsField.textField.accessibilityValue = tagNames.map { $0 }.joined(separator: ";")
	}

	private final func sendTagsChangedNotification() {
		// Retain the source only until this queued change is delivered.
		DispatchQueue.main.async {
			NotificationCenter.default.post(
				name: self.notificationToSendOnChange,
				object: self,
				userInfo: self.info([
					.tagNames: self.tagNames,
				])
			)
		}
	}
}

extension ActivityTagsTableViewCellImpl: UITextFieldDelegate {
	public func textFieldDidEndEditing(_: UITextField) {
		tagsField.acceptCurrentTextAsTag()
	}
}
