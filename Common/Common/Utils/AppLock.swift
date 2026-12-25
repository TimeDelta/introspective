//
//  AppLock.swift
//  Common
//

import Foundation

/// Whether the app asks for Face ID, Touch ID or the device passcode before showing its screens.
/// Kept in the app's own defaults: widgets and Siri never read it, so they keep working while the app is locked.
///
/// Unchecked because UserDefaults, documented as thread-safe, isn't marked Sendable in this SDK; its only
/// stored property is a constant.
public final class AppLockPreferences: @unchecked Sendable {
	public static let shared = AppLockPreferences(defaults: .standard)
	private static let enabledKey = "appLock.enabled.v1"
	private let defaults: UserDefaults

	public init(defaults: UserDefaults) { self.defaults = defaults }

	public var isEnabled: Bool {
		get { defaults.bool(forKey: Self.enabledKey) }
		set { defaults.set(newValue, forKey: Self.enabledKey) }
	}
}

/// What the app lock shows as the app moves between foreground and background.
/// A cover hides the screens (also in the app switcher); a lock also needs authentication to lift the cover.
/// The system's Face ID and passcode prompts make the app resign and regain active state,
/// so those transitions are ignored while authentication is under way.
public struct AppLockSession: Equatable, Sendable {
	public private(set) var isLocked: Bool
	public private(set) var isCovered: Bool
	public private(set) var isAuthenticating = false

	/// A lock that is on at launch starts locked, so nothing shows before the first unlock.
	public init(enabled: Bool) {
		isLocked = enabled
		isCovered = enabled
	}

	/// Shows the unlock button once a prompt has ended without unlocking.
	public var showsUnlockButton: Bool { isLocked && !isAuthenticating }

	public mutating func willResignActive(enabled: Bool) {
		guard enabled, !isAuthenticating else { return }
		isCovered = true
	}

	public mutating func didEnterBackground(enabled: Bool) {
		guard enabled else { return }
		isLocked = true
		isCovered = true
	}

	/// Returns true when the caller should start authentication now.
	public mutating func didBecomeActive(enabled: Bool) -> Bool {
		guard enabled else {
			self = AppLockSession(enabled: false)
			return false
		}
		guard !isAuthenticating else { return false }
		if isLocked { return true }
		isCovered = false
		return false
	}

	public mutating func authenticationStarted() {
		guard isLocked else { return }
		isAuthenticating = true
	}

	public mutating func authenticationFinished(succeeded: Bool) {
		isAuthenticating = false
		guard succeeded else { return }
		isLocked = false
		isCovered = false
	}
}
