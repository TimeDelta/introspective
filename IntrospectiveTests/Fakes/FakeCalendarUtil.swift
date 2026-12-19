//
//  FakeCalendarUtil.swift
//  IntrospectiveTests
//

import Foundation

@testable import Common

/// A calendar helper that answers with the real `CalendarUtilImpl` unless a test stubs an answer.
/// When several stubs match a call, the one added last wins. A `nil` argument in a stub matches any value.
final class FakeCalendarUtil: CalendarUtil {
	let realCalendarUtil = CalendarUtilImpl()

	private struct Stub<Arguments, StubResult> {
		let matches: (Arguments) -> Bool
		let result: StubResult
	}

	private var conversionStubs = [Stub<Date, Date>]()
	private var startStubs = [Stub<(Calendar.Component, Date), Date>]()
	private var endStubs = [Stub<(Calendar.Component, Date), Date>]()
	private var formattedStringStubs = [Stub<Date, String>]()
	private var styledStringStubs = [Stub<Date, String>]()
	private var parsedDateStubs = [Stub<String, Date?>]()
	private var sameComponentStubs = [Stub<(Date, Calendar.Component, Date), Bool>]()
	private var comparisonStubs = [Stub<(Date?, Date?), ComparisonResult>]()
	private var daysOfWeekStubs = [Stub<(Date, Set<DayOfWeek>), Bool>]()
	private var dayOfWeekStubs = [Stub<Date, DayOfWeek>]()
	private var distanceStubs = [Stub<Void, Result<Int, Error>>]()
	var timeZone: TimeZone?

	private(set) var startCalls = [(component: Calendar.Component, date: Date)]()
	private(set) var formattedStringCalls = [(date: Date, format: String)]()
	private(set) var styledStringCalls = [Date]()
	private(set) var distanceCalls = [(from: Date, to: Date, unit: Calendar.Component)]()

	// MARK: - Stubbing

	func stubConversion(of date: Date, returning result: Date) {
		conversionStubs.append(Stub(matches: { $0 == date }, result: result))
	}

	func stubStart(of component: Calendar.Component, in date: Date? = nil, returning result: Date) {
		startStubs.append(Stub(matches: { $0.0 == component && (date == nil || $0.1 == date) }, result: result))
	}

	func stubEnd(of component: Calendar.Component, in date: Date? = nil, returning result: Date) {
		endStubs.append(Stub(matches: { $0.0 == component && (date == nil || $0.1 == date) }, result: result))
	}

	/// Stubs `string(for:inFormat:)` for any format.
	func stubFormattedString(_ text: String, for date: Date? = nil) {
		formattedStringStubs.append(Stub(matches: { date == nil || $0 == date }, result: text))
	}

	/// Stubs `string(for:dateStyle:timeStyle:)` for any styles.
	func stubStyledString(_ text: String, for date: Date? = nil) {
		styledStringStubs.append(Stub(matches: { date == nil || $0 == date }, result: text))
	}

	/// Stubs `date(from:format:)` for any format.
	func stubParsedDate(_ result: Date?, from dateString: String? = nil) {
		parsedDateStubs.append(Stub(matches: { dateString == nil || $0 == dateString }, result: result))
	}

	func stubSameComponent(_ result: Bool, for firstDate: Date, _ component: Calendar.Component, as secondDate: Date) {
		sameComponentStubs.append(Stub(matches: { $0.0 == firstDate && $0.1 == component && $0.2 == secondDate }, result: result))
	}

	func stubComparison(of firstDate: Date?, and secondDate: Date?, returning result: ComparisonResult) {
		comparisonStubs.append(Stub(matches: { $0.0 == firstDate && $0.1 == secondDate }, result: result))
	}

	func stubDate<DaysOfWeek: Collection>(_ date: Date? = nil, isOnOneOf daysOfWeek: DaysOfWeek, returning result: Bool)
		where DaysOfWeek.Element == DayOfWeek {
		let expectedDaysOfWeek = Set(daysOfWeek)
		daysOfWeekStubs.append(Stub(matches: { (date == nil || $0.0 == date) && $0.1 == expectedDaysOfWeek }, result: result))
	}

	func stubDayOfWeek(_ dayOfWeek: DayOfWeek, for date: Date) {
		dayOfWeekStubs.append(Stub(matches: { $0 == date }, result: dayOfWeek))
	}

	/// Stubs `distance(from:to:in:)` for any arguments.
	func stubDistance(_ result: Int) {
		distanceStubs.append(Stub(matches: { _ in true }, result: .success(result)))
	}

	/// Makes `distance(from:to:in:)` throw for any arguments.
	func stubDistanceError(_ error: Error) {
		distanceStubs.append(Stub(matches: { _ in true }, result: .failure(error)))
	}

	private func stubbedResult<Arguments, StubResult>(_ stubs: [Stub<Arguments, StubResult>], _ arguments: Arguments) -> StubResult? {
		stubs.last { $0.matches(arguments) }?.result
	}

	// MARK: - CalendarUtil

	func convert(_ date: Date, from fromTimeZone: TimeZone, to toTimeZone: TimeZone) -> Date {
		stubbedResult(conversionStubs, date) ?? realCalendarUtil.convert(date, from: fromTimeZone, to: toTimeZone)
	}

	func start(of component: Calendar.Component, in date: Date) -> Date {
		startCalls.append((component: component, date: date))
		return stubbedResult(startStubs, (component, date)) ?? realCalendarUtil.start(of: component, in: date)
	}

	func end(of component: Calendar.Component, in date: Date) -> Date {
		stubbedResult(endStubs, (component, date)) ?? realCalendarUtil.end(of: component, in: date)
	}

	func string(for date: Date, inFormat format: String) -> String {
		formattedStringCalls.append((date: date, format: format))
		return stubbedResult(formattedStringStubs, date) ?? realCalendarUtil.string(for: date, inFormat: format)
	}

	func string(for date: Date, dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style) -> String {
		styledStringCalls.append(date)
		return stubbedResult(styledStringStubs, date)
			?? realCalendarUtil.string(for: date, dateStyle: dateStyle, timeStyle: timeStyle)
	}

	func date(from dateString: String, dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style) -> Date? {
		realCalendarUtil.date(from: dateString, dateStyle: dateStyle, timeStyle: timeStyle)
	}

	func date(_ date1: Date, occursOnSame component: Calendar.Component, as date2: Date) -> Bool {
		stubbedResult(sameComponentStubs, (date1, component, date2))
			?? realCalendarUtil.date(date1, occursOnSame: component, as: date2)
	}

	func compare(_ date1: Date?, _ date2: Date?) -> ComparisonResult {
		stubbedResult(comparisonStubs, (date1, date2)) ?? realCalendarUtil.compare(date1, date2)
	}

	func date<CollectionType: Collection>(_ date: Date, isOnOneOf daysOfWeek: CollectionType) -> Bool
		where CollectionType.Element == DayOfWeek {
		stubbedResult(daysOfWeekStubs, (date, Set(daysOfWeek))) ?? realCalendarUtil.date(date, isOnOneOf: daysOfWeek)
	}

	func date(_ date: Date, isOnA dayOfWeek: DayOfWeek) -> Bool {
		realCalendarUtil.date(date, isOnA: dayOfWeek)
	}

	func date(from dateStr: String, format: String?) -> Date? {
		if let stubbedDate = stubbedResult(parsedDateStubs, dateStr) { return stubbedDate }
		return realCalendarUtil.date(from: dateStr, format: format)
	}

	func dayOfWeek(forDate date: Date) -> DayOfWeek {
		stubbedResult(dayOfWeekStubs, date) ?? realCalendarUtil.dayOfWeek(forDate: date)
	}

	func distance(from date1: Date, to date2: Date, in unit: Calendar.Component) throws -> Int {
		distanceCalls.append((from: date1, to: date2, unit: unit))
		if let stubbedDistance = stubbedResult(distanceStubs, ()) {
			return try stubbedDistance.get()
		}
		return try realCalendarUtil.distance(from: date1, to: date2, in: unit)
	}

	func currentTimeZone() -> TimeZone {
		timeZone ?? realCalendarUtil.currentTimeZone()
	}

	func ago(_ numUnits: Int, _ timeUnit: Calendar.Component) -> Date {
		realCalendarUtil.ago(numUnits, timeUnit)
	}
}
