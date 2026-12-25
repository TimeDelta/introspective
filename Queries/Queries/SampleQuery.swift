//
//  BaseSampleQuery.swift
//  Introspective
//
//  Created by Bryan Nova on 7/17/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation

import BooleanAlgebra
import Common
import DependencyInjection
import Persistence
import Samples

public protocol SampleQuery: Query {
	associatedtype SampleType: Sample

	var mostRecentEntryOnly: Bool { get set }

	func runQuery(callback: @escaping (SampleQueryResult<SampleType>?, Error?) -> Void)
}

public class SampleQueryImpl<SampleType: Sample>: SampleQuery, ReadContextQuery {
	public final var expression: BooleanExpression?
	public final var mostRecentEntryOnly: Bool
	public final var subQuery: (matcher: SubQueryMatcher, query: Query)?
	public final var readContext: QueryReadContext?

	final var stopped = false

	private final var callback: ((SampleQueryResult<SampleType>?, Error?) -> Void)!

	private final var subQueryCallbackParameters: (result: QueryResult?, error: Error?)?
	private final var queryCallbackParameters: (result: SampleQueryResult<SampleType>?, error: Error?)?
	/// The query and its sub-query can finish on different queues at the same time, such as two Health
	/// queries. This guards the callback and both results so that exactly one of them calls back.
	private final let callbackLock = NSLock()

	private final let log = Log()

	public init() {
		expression = nil
		mostRecentEntryOnly = false
	}

	public required init(parts: [BooleanExpressionPart]) throws {
		if !parts.isEmpty {
			expression = try injected(BooleanExpressionParser.self).parse(parts)
		} else {
			expression = nil
		}
		mostRecentEntryOnly = false
	}

	public final func runQuery(callback: @escaping (SampleQueryResult<SampleType>?, Error?) -> Void) {
		guard readContext?.isCancelled != true else { return }
		callbackLock.lock()
		self.callback = callback
		queryCallbackParameters = nil
		subQueryCallbackParameters = nil
		callbackLock.unlock()
		stopped = false
		subQuery?.query.runQuery(callback: { [weak self] (result: QueryResult?, error: Error?) in
			guard let self = self else { return }
			self.callbackLock.lock()
			self.subQueryCallbackParameters = (result, error)
			self.callbackLock.unlock()
			self.filterAndCallBack()
		})
		run()
	}

	public final func runQuery(callback: @escaping (QueryResult?, Error?) -> Void) {
		runQuery { (result: SampleQueryResult<SampleType>?, error: Error?) in
			callback(result, error)
		}
	}

	func run() {
		log.error("Must override and call queryDone() when finished")
	}

	public func stop() {
		stopped = true
		callbackLock.lock()
		callback = nil
		queryCallbackParameters = nil
		subQueryCallbackParameters = nil
		callbackLock.unlock()
		subQuery?.query.stop()
	}

	public final func resetStoppedState() {
		stopped = false
		subQuery?.query.resetStoppedState()
	}

	public final func stored(withName name: String, using transaction: Transaction? = nil) throws -> StoredQuery {
		let ownsTransaction = transaction == nil
		let transaction = try transaction ?? injected(Database.self).viewContextTransaction(for: StoredQuery.self, sortedBy: "name")
		let stored = try transaction.new(StoredQuery.self)
		try stored.populate(from: self, withName: name, using: transaction)
		if ownsTransaction { try transaction.commit() }
		return stored
	}

	/// This should be called by any subclasses after finishing the query.
	final func queryDone(_ result: SampleQueryResult<SampleType>?, _ error: Error?) {
		callbackLock.lock()
		queryCallbackParameters = (result, error)
		callbackLock.unlock()
		filterAndCallBack()
	}

	func samplePassesFilters(_ sample: Sample) throws -> Bool {
		guard !stopped, readContext?.isCancelled != true else { return false }
		guard let expression = expression else {
			return true
		}
		guard expression.predicate() == nil else { return true }
		return try expression.evaluate([.sample: sample])
	}

	/// Calls back once both the query and any sub-query have finished. Whichever finishes second gets here
	/// with both results; the first finds the other missing and returns.
	private final func filterAndCallBack() {
		callbackLock.lock()
		guard
			let completion = callback,
			let queryParameters = queryCallbackParameters,
			subQuery == nil || subQueryCallbackParameters != nil
		else {
			callbackLock.unlock()
			return
		}
		let subQueryParameters = subQueryCallbackParameters
		// Clear this run before calling client code, which may start another run.
		callback = nil
		queryCallbackParameters = nil
		subQueryCallbackParameters = nil
		callbackLock.unlock()

		var result: SampleQueryResult<SampleType>?
		var failure = subQueryParameters?.error ?? queryParameters.error
		if failure == nil {
			do { result = try filterResults(queryParameters.result, subQueryParameters?.result) }
			catch { failure = error }
		}
		completion(result, failure)
	}

	private final func filterResults(
		_ queryResult: SampleQueryResult<SampleType>?,
		_ subQueryResult: QueryResult?
	) throws -> SampleQueryResult<SampleType>? {
		guard let queryResult = queryResult else {
			throw GenericError("query result is nil")
		}

		guard let subQuery = subQuery else {
			return queryResult
		}
		let querySamples = queryResult.typedSamples
		guard let subQuerySamples = subQueryResult?.samples else {
			throw GenericError("cannot retrieve subQuery samples")
		}

		let filteredSamples = try subQuery.matcher.getSamples(from: querySamples, matching: subQuerySamples)
		let filteredResult = SampleQueryResult<SampleType>(filteredSamples)

		return filteredResult
	}
}
