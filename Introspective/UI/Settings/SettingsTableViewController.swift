//
//  SettingsTableViewController.swift
//  Introspective
//
//  Created by Bryan Nova on 8/30/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import UIKit

import Common
import DependencyInjection
import Globals
import UIExtensions

public final class SettingsTableViewController: UITableViewController {
	private typealias Me = SettingsTableViewController

	public static let disableGenerateTestData = Notification.Name("disableGenerateTestData")
	public static let enableGenerateTestData = Notification.Name("enableGenerateTestData")
	private static let resetInstructionPromptsCellIdentifier = "resetInstructionPrompts"
	private static let versionCellIdentifier = "version"
	private static let appLockCellIdentifier = "appLock"
	private static let identifiers = [
		(
			section: "Settings",
			rows: [
				"general",
				"activitySettings",
				"fatigueSettings",
				"moodSettings",
				"painSettings",
			]
		),
		(
			section: "Privacy",
			rows: [appLockCellIdentifier]
		),
		(
			section: "Other",
			rows: [
				"export",
				resetInstructionPromptsCellIdentifier,
				versionCellIdentifier,
			]
		),
	]

	// MARK: - Instance Variables

	private final var disableGenerateTestDataCell = false

	// MARK: - UIViewController Overrides

	public final override func viewDidLoad() {
		observe(selector: #selector(enableGenerateTestData), name: Me.enableGenerateTestData)
		observe(selector: #selector(disableGenerateTestData), name: Me.disableGenerateTestData)
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	// MARK: - Table view data source

	public final override func numberOfSections(in _: UITableView) -> Int {
		Me.identifiers.count + (Globals.testing ? 1 : 0)
	}

	public final override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
		if Globals.testing && section == 0 {
			return 2
		}
		let section = Globals.testing ? section - 1 : section
		return Me.identifiers[section].rows.count
	}

	public final override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
		if Globals.testing && section == 0 {
			return "Testing Only"
		}
		let section = Globals.testing ? section - 1 : section
		return Me.identifiers[section].section
	}

	public final override func tableView(
		_ tableView: UITableView,
		cellForRowAt indexPath: IndexPath
	) -> UITableViewCell {
		if Globals.testing && indexPath.section == 0 {
			if indexPath.row == 0 {
				if disableGenerateTestDataCell {
					return tableView.dequeueReusableCell(withIdentifier: "progress", for: indexPath)
				}
				return tableView.dequeueReusableCell(withIdentifier: "generateTestData", for: indexPath)
			}
			return tableView.dequeueReusableCell(withIdentifier: "deleteCoreData", for: indexPath)
		}
		let rowIdentifier = identifier(for: indexPath)
		if rowIdentifier == Me.appLockCellIdentifier {
			return appLockCell()
		}
		return tableView.dequeueReusableCell(withIdentifier: rowIdentifier, for: indexPath)
	}

	public final override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
		guard indexPathIsNonTestOnlySection(IndexPath(row: 0, section: section)),
			Me.identifiers[Globals.testing ? section - 1 : section].rows == [Me.appLockCellIdentifier] else { return nil }
		guard AppLockController.lockSwitchTitle() != nil else {
			return "Set a passcode in the Settings app to lock Introspective."
		}
		return "Asks before showing your records each time you return to the app. Widgets and Siri keep working."
	}

	// MARK: - Table view delegate

	public final override func tableView(_ tableView: UITableView, didSelectRowAt _indexPath: IndexPath) {
		if indexPath(_indexPath, isNonTestOnlySectionRowNamed: Me.resetInstructionPromptsCellIdentifier) {
			injected(UserDefaultsUtil.self).resetInstructionPrompts()
			tableView.deselectRow(at: _indexPath, animated: false)
		} else if Globals.testing && disableGenerateTestDataCell && _indexPath.section == 0 && _indexPath.row == 0 {
			tableView.deselectRow(at: _indexPath, animated: false)
		} else if indexPath(_indexPath, isNonTestOnlySectionRowNamed: Me.versionCellIdentifier) {
			let pasteboard = UIPasteboard.general
			pasteboard.string = versionString()
			tableView.deselectRow(at: _indexPath, animated: false)
		}
	}

	// MARK: - App lock

	private final func appLockCell() -> UITableViewCell {
		let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
		let lockSwitch = UISwitch()
		let title = AppLockController.lockSwitchTitle()
		cell.textLabel?.text = title ?? "Require Passcode"
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.textLabel?.adjustsFontForContentSizeCategory = true
		cell.textLabel?.numberOfLines = 0
		cell.selectionStyle = .none
		lockSwitch.isOn = AppLockPreferences.shared.isEnabled
		lockSwitch.isEnabled = title != nil || lockSwitch.isOn
		lockSwitch.accessibilityIdentifier = "app lock switch"
		lockSwitch.addAction(UIAction { [weak lockSwitch] _ in
			guard let lockSwitch = lockSwitch else { return }
			Me.appLockSwitchChanged(lockSwitch)
		}, for: .valueChanged)
		cell.accessoryView = lockSwitch
		return cell
	}

	private static func appLockSwitchChanged(_ lockSwitch: UISwitch) {
		guard lockSwitch.isOn else {
			AppLockPreferences.shared.isEnabled = false
			return
		}
		lockSwitch.isEnabled = false
		AppLockController.confirmTurningOn { succeeded in
			AppLockPreferences.shared.isEnabled = succeeded
			lockSwitch.setOn(succeeded, animated: true)
			lockSwitch.isEnabled = true
		}
	}

	// MARK: - Received Notifications

	@objc private final func disableGenerateTestData(notification _: Notification) {
		disableGenerateTestDataCell = true
		tableView.reloadData()
	}

	@objc private final func enableGenerateTestData(notification _: Notification) {
		disableGenerateTestDataCell = false
		tableView.reloadData()
	}

	// MARK: - Helper Functions

	private final func indexPath(_ indexPath: IndexPath, isNonTestOnlySectionRowNamed rowIdentifier: String) -> Bool {
		indexPathIsNonTestOnlySection(indexPath) && identifier(for: indexPath) == rowIdentifier
	}

	private final func indexPathIsNonTestOnlySection(_ indexPath: IndexPath) -> Bool {
		!Globals.testing || indexPath.section != 0
	}

	private final func identifier(for indexPath: IndexPath) -> String {
		let section = Globals.testing ? indexPath.section - 1 : indexPath.section
		return Me.identifiers[section].rows[indexPath.row]
	}
}
