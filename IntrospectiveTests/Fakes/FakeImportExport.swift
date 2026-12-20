//
//  FakeImportExport.swift
//  IntrospectiveTests
//
//  Hand-written fakes for importers and exporters. Imports and exports run on worker threads, so
//  the recorded calls are guarded by a lock.
//

import Foundation

@testable import Common
@testable import DataExport
@testable import DataImport
@testable import Samples

class FakeImporter: Importer {
	var dataTypePluralName = "fake records"
	var sourceName = "Fake source"
	var customImportMessage: String?
	var lastImport: Date?
	var isCancelled = false
	var importOnlyNewData = true
	var percentCompleteToReturn: Double = 0
	/// Thrown by `importData(from:)` after the call is recorded.
	var importDataError: Error?
	/// Runs each time `importData(from:)` is called, on the caller's thread.
	var onImportData: ((URL) -> Void)?
	/// Without a stub, an importer only equals itself.
	var equalToAnswer: ((Importer) -> Bool)?

	private let lock = NSLock()
	private var isPausedAnswers = StubAnswers<Bool>()
	private var recordedImportUrls = [URL]()
	private var recordedResetLastImportDateCallCount = 0
	private var recordedCancelCallCount = 0
	private var recordedPauseCallCount = 0
	private var recordedResumeCallCount = 0

	var importedUrls: [URL] { lock.withLock { recordedImportUrls } }
	var resetLastImportDateCallCount: Int { lock.withLock { recordedResetLastImportDateCallCount } }
	var cancelCallCount: Int { lock.withLock { recordedCancelCallCount } }
	var pauseCallCount: Int { lock.withLock { recordedPauseCallCount } }
	var resumeCallCount: Int { lock.withLock { recordedResumeCallCount } }

	var isPaused: Bool {
		lock.withLock { isPausedAnswers.next() } ?? false
	}

	init() {}

	/// Makes `isPaused` give these answers in order, one for each read.
	func stubIsPaused(_ answers: Bool...) {
		lock.withLock { isPausedAnswers.set(answers) }
	}

	func importData(from url: URL) throws {
		lock.withLock { recordedImportUrls.append(url) }
		onImportData?(url)
		if let importDataError = importDataError { throw importDataError }
	}

	func resetLastImportDate() throws {
		lock.withLock { recordedResetLastImportDateCallCount += 1 }
	}

	func percentComplete() -> Double {
		percentCompleteToReturn
	}

	func cancel() {
		lock.withLock { recordedCancelCallCount += 1 }
	}

	func pause() {
		lock.withLock { recordedPauseCallCount += 1 }
	}

	func resume() throws {
		lock.withLock { recordedResumeCallCount += 1 }
	}

	func equalTo(_ other: Importer) -> Bool {
		equalToAnswer?(other) ?? ((other as AnyObject) === self)
	}
}

final class FakeATrackerActivityImporter: FakeImporter, ATrackerActivityImporter {}

class FakeExporter: Exporter {
	var dataTypePluralName = "fake records"
	var isCancelled = false
	var url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fake-export.csv")
	var percentCompleteToReturn: Double = 0
	/// Thrown by `exportData()` after the call is recorded.
	var exportDataError: Error?
	/// Without a stub, an exporter only equals itself.
	var equalToAnswer: ((Exporter) -> Bool)?

	private let lock = NSLock()
	private var isPausedAnswers = StubAnswers<Bool>()
	private var recordedExportDataCallCount = 0
	private var recordedCancelCallCount = 0
	private var recordedPauseCallCount = 0
	private var recordedResumeCallCount = 0

	var exportDataCallCount: Int { lock.withLock { recordedExportDataCallCount } }
	var cancelCallCount: Int { lock.withLock { recordedCancelCallCount } }
	var pauseCallCount: Int { lock.withLock { recordedPauseCallCount } }
	var resumeCallCount: Int { lock.withLock { recordedResumeCallCount } }

	var isPaused: Bool {
		lock.withLock { isPausedAnswers.next() } ?? false
	}

	init() {}

	/// Makes `isPaused` give these answers in order, one for each read.
	func stubIsPaused(_ answers: Bool...) {
		lock.withLock { isPausedAnswers.set(answers) }
	}

	func exportData() throws {
		lock.withLock { recordedExportDataCallCount += 1 }
		if let exportDataError = exportDataError { throw exportDataError }
	}

	func percentComplete() -> Double {
		percentCompleteToReturn
	}

	func cancel() {
		lock.withLock { recordedCancelCallCount += 1 }
	}

	func pause() {
		lock.withLock { recordedPauseCallCount += 1 }
	}

	func resume() throws {
		lock.withLock { recordedResumeCallCount += 1 }
	}

	func equalTo(_ other: Exporter) -> Bool {
		equalToAnswer?(other) ?? ((other as AnyObject) === self)
	}
}

final class FakeActivityExporter: FakeExporter, ActivityExporter {}
