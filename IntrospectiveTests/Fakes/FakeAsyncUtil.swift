//
//  FakeAsyncUtil.swift
//  IntrospectiveTests
//

import Foundation

@testable import Common

/// Records the work that code under test hands to `run(qos:code:)` without running it,
/// unless a test sets `onRun`.
final class FakeAsyncUtil: AsyncUtil {
	private let lock = NSLock()
	private var jobs = [() -> Void]()

	/// Called with each submitted job instead of running it in the background.
	var onRun: ((@escaping () -> Void) -> Void)?

	var submittedJobs: [() -> Void] {
		lock.withLock { jobs }
	}

	func reset() {
		lock.withLock { jobs.removeAll() }
		onRun = nil
	}

	func run(qos: DispatchQoS.QoSClass, code: @escaping @Sendable () -> Void) {
		lock.withLock { jobs.append(code) }
		onRun?(code)
	}
}
