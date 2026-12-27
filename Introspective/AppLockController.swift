//
//  AppLockController.swift
//  Introspective
//

import LocalAuthentication
import UIKit

import Common

/// Covers the app's screens with a separate window while the optional app lock is on, and lifts the cover
/// after Face ID, Touch ID or the device passcode. The cover sits above alerts and presented screens,
/// and it also hides the app's content in the app switcher. Widgets and Siri are not affected.
@MainActor
final class AppLockController {
	private typealias Me = AppLockController
	private nonisolated static let log = Log(category: "AppLock")

	private let preferences: AppLockPreferences
	private var session: AppLockSession
	private var coverWindow: UIWindow?
	/// The app's own window, made key again when the cover lifts so VoiceOver and keyboard focus return to it.
	weak var appWindow: UIWindow?
	private weak var unlockButton: UIButton?

	init(preferences: AppLockPreferences = .shared) {
		self.preferences = preferences
		session = AppLockSession(enabled: preferences.isEnabled)
	}

	// MARK: - App lifecycle

	func applicationDidFinishLaunching() { render() }

	func applicationWillResignActive() {
		session.willResignActive(enabled: preferences.isEnabled)
		render()
	}

	func applicationDidEnterBackground() {
		session.didEnterBackground(enabled: preferences.isEnabled)
		render()
	}

	func applicationDidBecomeActive() {
		let shouldAuthenticate = session.didBecomeActive(enabled: preferences.isEnabled)
		render()
		if shouldAuthenticate { authenticate() }
	}

	// MARK: - Turning the lock on

	/// The words for the switch, such as "Require Face ID", or nil when the device has no passcode,
	/// in which case the lock can't be turned on.
	static func lockSwitchTitle() -> String? {
		let context = LAContext()
		var error: NSError?
		guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return nil }
		switch context.biometryType {
		case .faceID: return "Require Face ID"
		case .touchID: return "Require Touch ID"
		case .opticID: return "Require Optic ID"
		default: return "Require Passcode"
		}
	}

	/// Asks for authentication once before the lock is turned on, so the person knows it works.
	static func confirmTurningOn(_ completion: @escaping @MainActor @Sendable (Bool) -> Void) {
		LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Turn on the lock for Introspective") { succeeded, error in
			if let error = error { Me.log.info("App lock was not turned on: %@", errorInfo(error)) }
			DispatchQueue.main.async { completion(succeeded) }
		}
	}

	// MARK: - Helpers

	private func authenticate() {
		session.authenticationStarted()
		render()
		let context = LAContext()
		context.localizedCancelTitle = "Not Now"
		var error: NSError?
		guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
			// The passcode was removed after the lock was turned on, so nothing can unlock it. Turn it off.
			Me.log.error("App lock can't authenticate, turning it off: %@", errorInfo(error ?? NSError(domain: "AppLock", code: 0)))
			preferences.isEnabled = false
			session.authenticationFinished(succeeded: true)
			render()
			return
		}
		context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Introspective") { [weak self] succeeded, _ in
			DispatchQueue.main.async { [weak self] in
				MainActor.assumeIsolated {
					self?.session.authenticationFinished(succeeded: succeeded)
					self?.render()
				}
			}
		}
	}

	private func render() {
		guard session.isCovered else {
			guard let window = coverWindow else { return }
			window.isHidden = true
			coverWindow = nil
			appWindow?.makeKey()
			return
		}
		let window = coverWindow ?? makeCoverWindow()
		coverWindow = window
		// Key, so VoiceOver stays on the cover instead of reading the screens under it.
		window.makeKeyAndVisible()
		unlockButton?.isHidden = !session.showsUnlockButton
		if session.showsUnlockButton {
			UIAccessibility.post(notification: .screenChanged, argument: unlockButton)
		}
	}

	private func makeCoverWindow() -> UIWindow {
		let window = UIWindow(frame: UIScreen.main.bounds)
		window.windowLevel = .alert + 1
		let controller = UIViewController()
		let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
		blur.translatesAutoresizingMaskIntoConstraints = false
		controller.view.addSubview(blur)

		let title = UILabel()
		title.text = "Introspective is locked"
		title.font = .preferredFont(forTextStyle: .headline)
		title.adjustsFontForContentSizeCategory = true
		title.textAlignment = .center
		title.numberOfLines = 0

		let button = UIButton(type: .system)
		button.configuration = .filled()
		button.configuration?.title = "Unlock"
		button.accessibilityIdentifier = "unlock app button"
		button.addAction(UIAction { [weak self] _ in self?.authenticate() }, for: .primaryActionTriggered)
		button.isHidden = true
		unlockButton = button

		let stack = UIStackView(arrangedSubviews: [title, button])
		stack.axis = .vertical
		stack.spacing = 16
		stack.alignment = .center
		stack.translatesAutoresizingMaskIntoConstraints = false
		controller.view.addSubview(stack)

		NSLayoutConstraint.activate([
			blur.topAnchor.constraint(equalTo: controller.view.topAnchor),
			blur.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor),
			blur.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
			blur.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
			stack.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor),
			stack.leadingAnchor.constraint(equalTo: controller.view.layoutMarginsGuide.leadingAnchor),
			stack.trailingAnchor.constraint(equalTo: controller.view.layoutMarginsGuide.trailingAnchor),
		])
		window.rootViewController = controller
		return window
	}
}
