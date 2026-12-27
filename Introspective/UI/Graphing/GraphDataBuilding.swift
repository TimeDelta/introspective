//
//  GraphDataBuilding.swift
//  Introspective
//
//  Copyright © 2026 Bryan Nova. All rights reserved.
//

import CoreData
import Foundation

import Samples

/// Builds chart data where its samples may be read, then delivers it on the main thread.
///
/// Core Data samples belong to the main thread's context, so their data is built on the
/// main thread. Health samples are plain values, so their data is built on a background
/// queue to keep the screen responsive.
@MainActor func buildGraphData(
	reading samples: [Sample],
	using build: @escaping () throws -> GraphData,
	then deliver: @escaping @MainActor (Result<GraphData, Error>) -> Void
) {
	if samples.contains(where: { $0 is NSManagedObject }) {
		deliver(Result { try build() })
		return
	}
	// The worker is the only user of `build` and its samples until it finishes.
	let work = MainThreadHandoff(value: build)
	let callback = MainThreadHandoff(value: deliver)
	DispatchQueue.global(qos: .userInitiated).async {
		let result = Result { try work.value() }
		DispatchQueue.main.async { MainActor.assumeIsolated { callback.value(result) } }
	}
}
