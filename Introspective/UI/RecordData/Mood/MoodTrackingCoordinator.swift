import Foundation
import CoreData
import UIKit
import WidgetKit
import Common
import Samples

/// App lifecycle integration; widgets also refresh the same reminder plan after saving.
@MainActor final class MoodTrackingCoordinator {
	private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
	private var refreshQueued = false
	deinit { for observer in observers { NotificationCenter.default.removeObserver(observer) } }
	func start() {
		guard observers.isEmpty else { return }
		let center = NotificationCenter.default
		observers.append(center.addObserver(forName: .NSManagedObjectContextDidSave, object: nil, queue: nil) { [weak self] notification in
			// Inspect the entity names on the saving context's queue; never pass managed objects to the UI queue.
			let affectsCheckIns = [NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey].contains { key in
				(notification.userInfo?[key] as? Set<NSManagedObject>)?.contains {
					["Mood", "MoodWheelCheckIn", "StressCheckIn"].contains($0.entity.name ?? "")
				} == true
			}
			if affectsCheckIns { DispatchQueue.main.async { [weak self] in self?.queueRefresh() } }
		})
		for name in [UIApplication.didBecomeActiveNotification, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
			observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				MainActor.assumeIsolated { self?.queueRefresh() }
			})
		}
		queueRefresh()
	}
	private func queueRefresh() {
		guard !refreshQueued else { return }; refreshQueued = true
		DispatchQueue.main.async { [weak self] in
			guard let self = self else { return }; self.refreshQueued = false
			MoodReminderService.refresh()
			StressReminderService.refresh()
		}
	}
}
