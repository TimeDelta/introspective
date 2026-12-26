import Foundation
import UIKit

import Samples
import UIExtensions

/// One successful in-app recording can be undone during this app session.
/// The recorder validates the token against current saved and pending data.
@MainActor
final class ActivityRecordingUndoSession {
	enum Action { case recording, split }
	static let shared = ActivityRecordingUndoSession()
	static let changed = Notification.Name("activityRecordingUndoSessionChanged")
	private var token: ActivityRecordingUndoToken?
	private(set) var title = ""
	private(set) var action = Action.recording
	var canUndo: Bool { token != nil }

	func record(_ result: ActivityUndoableRecordingResult, title: String, action: Action = .recording) {
		guard result.recording.didChange else { return }
		self.token = result.undoToken
		self.title = result.undoToken == nil ? "" : title
		self.action = action
		NotificationCenter.default.post(name: Self.changed, object: self)
	}

	func clear() {
		guard token != nil else { return }
		token = nil; title = ""; action = .recording
		NotificationCenter.default.post(name: Self.changed, object: self)
	}

	@discardableResult func undo() throws -> ActivityRecordingResult {
		guard let token = token else { return ActivityRecordingResult() }
		let result = try ActivityQuickRecorder.undo(token)
		clear()
		// The activity write has succeeded even if notification delivery fails.
		ActivityReminderService.refresh()
		return result
	}
}

/// Share the same last action between the activity recorder and day review.
@MainActor
final class ActivityRecordingUndoToolbar: NSObject {
	private weak var owner: UIViewController?
	/// Set once in init and read in deinit, which can't be main-actor isolated.
	nonisolated(unsafe) private var observer: NSObjectProtocol?
	private var active = false
	private var undoing = false
	private let action: ActivityRecordingUndoSession.Action?
	private let didUndo: ((ActivityRecordingResult) -> Void)?

	init(owner: UIViewController, action: ActivityRecordingUndoSession.Action? = nil,
		didUndo: ((ActivityRecordingResult) -> Void)? = nil) {
		self.owner = owner
		self.action = action
		self.didUndo = didUndo
		super.init()
		observer = NotificationCenter.default.addObserver(forName: ActivityRecordingUndoSession.changed,
			object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
	}
	deinit { if let observer = observer { NotificationCenter.default.removeObserver(observer) } }

	func show() { active = true; update() }
	func hide() {
		active = false
		owner?.navigationController?.setToolbarHidden(true, animated: false)
	}

	private func update() {
		guard active, let owner = owner, let navigation = owner.navigationController,
			navigation.topViewController === owner else { return }
		let session = ActivityRecordingUndoSession.shared
		guard session.canUndo, action == nil || action == session.action else {
			owner.setToolbarItems(nil, animated: false)
			navigation.setToolbarHidden(true, animated: false)
			return
		}
		let status = UIBarButtonItem(title: session.title, style: .plain, target: nil, action: nil)
		status.isEnabled = false
		status.accessibilityIdentifier = "activityRecordingUndoStatus"
		let undo = UIBarButtonItem(title: "Undo", style: .plain, target: self, action: #selector(undoRecording))
		undo.accessibilityIdentifier = "undoActivityRecording"
		undo.accessibilityLabel = "Undo activity recording"
		owner.setToolbarItems([status, UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), undo], animated: false)
		navigation.setToolbarHidden(false, animated: false)
	}

	@objc private func undoRecording() {
		let session = ActivityRecordingUndoSession.shared
		guard !undoing, session.canUndo, action == nil || action == session.action else { return }
		undoing = true
		defer { undoing = false }
		do {
			let result = try ActivityRecordingUndoSession.shared.undo()
			didUndo?(result)
			UINotificationFeedbackGenerator().notificationOccurred(.success)
		} catch {
			owner?.showError(title: String(localized: "Could not undo activity"), message: error.localizedDescription)
		}
	}
}
