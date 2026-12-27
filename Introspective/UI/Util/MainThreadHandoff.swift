//
//  MainThreadHandoff.swift
//  Introspective
//
//  Copyright © 2026 Bryan Nova. All rights reserved.
//

import Foundation

/// Carries a value between queues when only one of them uses it at a time: a
/// main-actor callback that the receiver calls on the main thread, or a value that
/// the sender stops using once it hands the value over.
struct MainThreadHandoff<Value>: @unchecked Sendable {
	let value: Value
}

/// Runs `action` on the main thread: now when already there, otherwise on the next main-queue turn.
func onMainThread(_ action: @escaping @MainActor () -> Void) {
	if Thread.isMainThread { MainActor.assumeIsolated(action) }
	else {
		let handoff = MainThreadHandoff(value: action)
		DispatchQueue.main.async { MainActor.assumeIsolated(handoff.value) }
	}
}
