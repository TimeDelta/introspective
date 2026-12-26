//
//  UserNotificationDelegate.swift
//  Introspective
//
//  Created by Bryan Nova on 3/10/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

@preconcurrency import NotificationBannerSwift
import UIKit
@preconcurrency import UserNotifications

import Common
import DependencyInjection
import Queries
import Samples

/// Unchecked because UIKit state (the window and its tab bar) is touched only on the main queue,
/// which the compiler can't see for delegate callbacks that may arrive on another queue.
public final class UserNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
	// MARK: - Static Variables

	private typealias Me = UserNotificationDelegate

	private static let log = Log()

	public static let generalError = basicCategory(id: "error occurred")

	public static let extendTime = UNNotificationAction(identifier: "extendTime", title: "Continue")
	public static let cancelTask = UNNotificationAction(identifier: "cancelTask", title: "Cancel Task")
	public static let timeExpired = basicCategory(id: "time expired", actions: [extendTime, cancelTask])

	// MARK: Activity Import

	public static let showActivityHistory = UNNotificationAction(
		identifier: "showActivityHistory",
		title: "Show Activities",
		options: .foreground
	)
	public static let finishedImportingActivities = basicCategory(
		id: "finished importing activities",
		actions: [showActivityHistory]
	)

	// MARK: Medication Import

	public static let showMedicationHistory = UNNotificationAction(
		identifier: "showMedicationHistory",
		title: "Show Medications",
		options: .foreground
	)
	public static let finishedImportingMedications = basicCategory(
		id: "finished importing medications",
		actions: [showMedicationHistory]
	)

	// MARK: Mood Import

	public static let showMoodHistory = UNNotificationAction(
		identifier: "showMoodHistory",
		title: "Show Moods",
		options: .foreground
	)
	public static let finishedImportingMoods = basicCategory(id: "finished importing moods", actions: [showMoodHistory])
	public static let moodCheckInReminder = UNNotificationCategory(identifier: MoodReminderScheduler.categoryIdentifier,
		actions: [], intentIdentifiers: [], options: [])
	public static let stressCheckInReminder = UNNotificationCategory(identifier: StressReminderScheduler.categoryIdentifier,
		actions: [], intentIdentifiers: [], options: [])
	public static let medicationDoseReminder = UNNotificationCategory(identifier: MedicationReminderScheduler.categoryIdentifier,
		actions: [], intentIdentifiers: [], options: [])
	public static let activityReminder = UNNotificationCategory(identifier: ActivityReminderService.categoryIdentifier,
		actions: [
			UNNotificationAction(identifier: ActivityReminderService.continueActionIdentifier, title: "Continue", options: [.authenticationRequired]),
			UNNotificationAction(identifier: ActivityReminderService.stopActionIdentifier, title: "Stop now", options: [.foreground, .authenticationRequired]),
			UNNotificationAction(identifier: ActivityReminderService.reviewActionIdentifier, title: "End earlier", options: [.foreground, .authenticationRequired]),
		], intentIdentifiers: [], options: [])

	// MARK: Export

	public static let finishedExportingActivities = basicCategory(id: "finished exporting activities")
	public static let finishedExportingMedications = basicCategory(id: "finished exporting medications")
	public static let finishedExportingRecords = basicCategory(id: "finished exporting records")
	public static let finishedExportingMoods = basicCategory(id: "finished exporting moods")

	public static let categories = Set([
		generalError,
		timeExpired,
		finishedImportingActivities,
		finishedImportingMedications,
		finishedImportingMoods,
		moodCheckInReminder,
		stressCheckInReminder,
		medicationDoseReminder,
		activityReminder,
		finishedExportingRecords,
	])

	// MARK: - Instance Variables

	private final let window: UIWindow?

	// MARK: - Initializers

	public init(_ window: UIWindow?) {
		self.window = window
	}

	// MARK: - Delegate Methods

	public final func userNotificationCenter(
		_: UNUserNotificationCenter,
		willPresent notification: UNNotification,
		withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
	) {
		let content = notification.request.content
		if content.categoryIdentifier == ActivityReminderService.categoryIdentifier {
			completionHandler([.banner, .sound])
			return
		}
		if content.categoryIdentifier != Me.timeExpired.identifier {
			let bannerStyle: BannerStyle = isSuccessfulNotification(notification) ? .success : .danger
			let title = content.title, body = content.body
			// The banner is UIKit; the callback may arrive on another queue.
			DispatchQueue.main.async { NotificationBanner(title: title, subtitle: body, style: bannerStyle).show() }
			completionHandler([])
		} else {
			completionHandler([.banner, .list, .sound])
		}
	}

	public final func userNotificationCenter(
		_: UNUserNotificationCenter,
		didReceive response: UNNotificationResponse,
		withCompletionHandler completionHandler: @escaping () -> Void
	) {
		let content = response.notification.request.content
		if content.categoryIdentifier == ActivityReminderService.categoryIdentifier {
			ActivityReminderService.handleResponse(actionIdentifier: response.actionIdentifier, userInfo: content.userInfo) { result in
				defer { completionHandler() }
				do {
					let value = try result.get()
					if let id = value.autoNoteActivityID {
						try ActivityCatchUpRouting.shared.request(activityID: id, openNote: true)
					} else if let id = value.activityID, value.shouldOpenReview ||
						(response.actionIdentifier == ActivityReminderService.stopActionIdentifier && value.didChange) {
						try ActivityCatchUpRouting.shared.request(activityID: id, editEndTime: value.shouldOpenReview)
					}
				} catch {
					Me.log.error("Could not handle activity reminder: %@", errorInfo(error))
					let message = error.localizedDescription
					DispatchQueue.main.async {
						NotificationBanner(title: "Could not update activity", subtitle: message, style: .danger).show()
					}
				}
			}
			return
		}
		let actionIdentifier = response.actionIdentifier
		switch actionIdentifier {
		case UNNotificationDismissActionIdentifier:
			processDismissAction(response)
			break
		case UNNotificationDefaultActionIdentifier:
			processDefaultAction(response)
			break
		case Me.showActivityHistory.identifier:
			showActivityHistory()
			break
		case Me.showMedicationHistory.identifier:
			showMedicationHistory()
			break
		case Me.showMoodHistory.identifier:
			showMoodHistory()
			break
		case Me.extendTime.identifier:
			let content = response.notification.request.content
			sendNotificationForTimeExpiredAction(.extendBackgroundTaskTime, content)
			break
		case Me.cancelTask.identifier:
			let content = response.notification.request.content
			sendNotificationForTimeExpiredAction(.cancelBackgroundTask, content)
			break
		default:
			Me.log.error("Unknown response action identifier: %@", actionIdentifier)
		}
		completionHandler()
	}

	// MARK: - Action Functions

	private final func processDismissAction(_ response: UNNotificationResponse) {
		let content = response.notification.request.content
		let category = content.categoryIdentifier
		switch category {
		case Me.timeExpired.identifier:
			sendNotificationForTimeExpiredAction(.cancelBackgroundTask, content)
			break
		default:
			Me.log.debug("Unhandled dismiss action category: %@", category)
		}
	}

	private final func processDefaultAction(_ response: UNNotificationResponse) {
		let content = response.notification.request.content
		let category = content.categoryIdentifier
		switch category {
		case Me.timeExpired.identifier:
			sendNotificationForTimeExpiredAction(.extendBackgroundTaskTime, content)
			break
		case MoodReminderScheduler.categoryIdentifier:
			showRecordDataScreen()
			NotificationCenter.default.post(name: MoodReminderScheduler.openCheckInNotification, object: nil)
		case StressReminderScheduler.categoryIdentifier:
			openStressCheckIn()
		case MedicationReminderScheduler.categoryIdentifier:
			openRecordMedications()
		default:
			Me.log.debug("Unhandled default action category: %@", category)
		}
	}

	/// Notification responses can arrive off-main; both tab selection and the
	/// navigation notification must reach UIKit on the main queue.
	internal final func openStressCheckIn() {
		guard Thread.isMainThread else {
			DispatchQueue.main.async { [weak self] in self?.openStressCheckIn() }
			return
		}
		showRecordDataScreen()
		NotificationCenter.default.post(name: StressReminderScheduler.openCheckInNotification, object: nil)
	}

	/// Notification responses can arrive off-main; UIKit navigation must happen on the main queue.
	internal final func openRecordMedications() {
		guard Thread.isMainThread else {
			DispatchQueue.main.async { [weak self] in self?.openRecordMedications() }
			return
		}
		showMedicationHistory()
	}

	private final func showActivityHistory() {
		showRecordDataScreen()
		injected(NotificationUtil.self).post(.showRecordActivitiesScreen, object: self)
	}

	private final func showMedicationHistory() {
		showRecordDataScreen()
		injected(NotificationUtil.self).post(.showRecordMedicationsScreen, object: self)
	}

	private final func showMoodHistory() {
		showResultsScreenWith(forQuery: MoodQueryImpl())
	}

	// MARK: - Helper Functions

	private final func sendNotificationForTimeExpiredAction(
		_ name: NotificationName,
		_ content: UNNotificationContent
	) {
		guard let taskId = content.userInfo[UserInfoKey.backgroundTaskId.description] else {
			Me.log.error(
				"Missing background task id on time expired user notification. Title: %@. Body: %@",
				content.title,
				content.body
			)
			return
		}
		injected(NotificationUtil.self).post(name, object: self, userInfo: [.backgroundTaskId: taskId])
	}

	private final func showRecordDataScreen() {
		setTabBarIndex(0)
	}

	private final func showResultsScreenWith(forQuery query: Query) {
		setTabBarIndex(1)
		injected(NotificationUtil.self).post(.showResultsScreen, object: self, userInfo: [.query: query])
	}

	private final func setTabBarIndex(_ index: Int) {
		guard Thread.isMainThread else {
			DispatchQueue.main.async { [weak self] in self?.setTabBarIndex(index) }
			return
		}
		MainActor.assumeIsolated { selectTab(index) }
	}

	@MainActor private final func selectTab(_ index: Int) {
		if let tabController = window?.rootViewController as? UITabBarController {
			tabController.selectedIndex = index
		} else {
			Me.log.error("unable to find tab bar")
		}
	}

	private final func isSuccessfulNotification(_ notification: UNNotification) -> Bool {
		let id = notification.request.identifier
		return id != Me.generalError.identifier
	}

	private static func basicCategory(id: String, actions: [UNNotificationAction] = []) -> UNNotificationCategory {
		UNNotificationCategory(
			identifier: id,
			actions: actions,
			intentIdentifiers: [],
			options: [
				.hiddenPreviewsShowTitle,
				.hiddenPreviewsShowSubtitle,
			]
		)
	}
}
