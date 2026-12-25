//
//  CalendarUtil.swift
//  Introspective
//
//  Created by Bryan Nova on 7/3/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation
import SwiftDate

public let defaultDateFormat = "MMMM d yyyy 'at' H:mm:ss"

public protocol CalendarUtil {
	func convert(_ date: Date, from fromTimeZone: TimeZone, to toTimeZone: TimeZone) -> Date
	/// Set all components of the specified date less than the specified component to the minimum value for that component.
	/// - Parameter component: Must be one of the following values: `.year`, `.month`, `.weekOfYear`, `.day`, `.hour`, `.minute`, `.second`, `.nanosecond`
	func start(of component: Calendar.Component, in date: Date) -> Date
	/// Set all components of the specified date less than the specified component to the maximum value for that component.
	/// - Parameter component: Must be one of the following values: `.year`, `.month`, `.weekOfYear`, `.day`, `.hour`, `.minute`, `.second`, `.nanosecond`
	func end(of component: Calendar.Component, in date: Date) -> Date
	func string(for date: Date, inFormat format: String) -> String
	func string(for date: Date, dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style) -> String
	func date(from dateString: String, dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style) -> Date?
	func date(_ date1: Date, occursOnSame component: Calendar.Component, as date2: Date) -> Bool
	func compare(_ date1: Date?, _ date2: Date?) -> ComparisonResult
	func date<CollectionType: Collection>(_ date: Date, isOnOneOf daysOfWeek: CollectionType) -> Bool
		where CollectionType.Element == DayOfWeek
	func date(_ date: Date, isOnA dayOfWeek: DayOfWeek) -> Bool
	/// If `format` is `nil`, will attempt to convert the date string to a date using standard formats,
	/// otherwise will only attempt using the given format.
	/// - Returns: The date represented by the passed String if it can be converted, otherwise `nil`.
	func date(from dateStr: String, format: String?) -> Date?
	func dayOfWeek(forDate date: Date) -> DayOfWeek
	func distance(from date1: Date, to date2: Date, in unit: Calendar.Component) throws -> Int
	// need to inject this dependency for testing
	func currentTimeZone() -> TimeZone
	func ago(_ numUnits: Int, _ timeUnit: Calendar.Component) -> Date
}

public extension CalendarUtil {
	func string(for date: Date, inFormat format: String = defaultDateFormat) -> String {
		string(for: date, inFormat: format)
	}

	/// If `format` is `nil`, will attempt to convert the date string to a date using standard formats,
	/// otherwise will only attempt using the given format.
	/// - Returns: The date represented by the passed String if it can be converted, otherwise `nil`.
	func date(from dateStr: String, format: String? = nil) -> Date? {
		date(from: dateStr, format: format)
	}
}

/// Unchecked because the time zone override is a variable; it is read and written only while holding timeZoneLock.
public final class CalendarUtilImpl: CalendarUtil, @unchecked Sendable {
	private typealias Me = CalendarUtilImpl
	private static let log = Log()

	private let timeZoneLock = NSLock()
	/// This is only used for testing. Read and written only while holding timeZoneLock.
	private final var timeZone: TimeZone?

	public enum Errors: String, Error {
		case invalidCalendarComponent
	}

	public final func convert(_ date: Date, from fromTimeZone: TimeZone, to toTimeZone: TimeZone) -> Date {
		let delta = TimeInterval(toTimeZone.secondsFromGMT() - fromTimeZone.secondsFromGMT())
		return date.addingTimeInterval(delta)
	}

	/// Set all components of the specified date less than the specified component to the minimum value for that component.
	/// - Parameter component: Must be one of the following values: `.year`, `.month`, `.weekOfYear`, `.day`, `.hour`, `.minute`, `.second`, `.nanosecond`
	public final func start(of component: Calendar.Component, in date: Date) -> Date {
		if component == .nanosecond { return date }
		let calendar = Calendar.autoupdatingCurrent
		let dateInRegion = DateInRegion(date, region: Region(calendar: calendar, zone: calendar.timeZone))
		let start = dateInRegion.dateAtStartOf(component)
		return start.date
	}

	/// Set all components of the specified date less than the specified component to the maximum value for that component.
	/// - Parameter component: Must be one of the following values: `.year`, `.month`, `.weekOfYear`, `.day`, `.hour`, `.minute`, `.second`, `.nanosecond`
	public final func end(of component: Calendar.Component, in date: Date) -> Date {
		if component == .nanosecond { return date }
		let calendar = Calendar.autoupdatingCurrent
		let dateInRegion = DateInRegion(date, region: Region(calendar: calendar, zone: calendar.timeZone))
		let end = dateInRegion.dateAtEndOf(component)
		return end.date
	}

	public final func string(for date: Date, inFormat format: String) -> String {
		let calendar = Calendar.autoupdatingCurrent
		let dateInRegion = DateInRegion(date, region: Region(calendar: calendar, zone: calendar.timeZone))
		return dateInRegion.toFormat(format)
	}

	public final func string(for date: Date, dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style) -> String {
		let formatter = CalendarStyleFormatterCache.shared.formatter(dateStyle: dateStyle, timeStyle: timeStyle)
		return formatter.string(from: date)
	}

	public final func date(
		from dateString: String,
		dateStyle: DateFormatter.Style,
		timeStyle: DateFormatter.Style
	) -> Date? {
		let formatter = DateFormatter()
		formatter.dateStyle = dateStyle
		formatter.timeStyle = timeStyle
		formatter.timeZone = nil
		return formatter.date(from: dateString)
	}

	public final func date(_ date1: Date, occursOnSame component: Calendar.Component, as date2: Date) -> Bool {
		let startOfDate1 = start(of: component, in: date1)
		let startOfDate2 = start(of: component, in: date2)
		return startOfDate1 == startOfDate2
	}

	public final func compare(_ date1: Date?, _ date2: Date?) -> ComparisonResult {
		if date1 != nil && date2 != nil {
			return date1!.compare(date2!)
		}
		if date1 != nil { return .orderedAscending }
		if date2 != nil { return .orderedDescending }
		return .orderedSame
	}

	public final func date<CollectionType: Collection>(_ date: Date, isOnOneOf daysOfWeek: CollectionType) -> Bool
		where CollectionType.Element == DayOfWeek {
		let calendar = Calendar.current
		let dayOfWeekIntForDate = calendar.component(.weekday, from: date) - 1
		let dayOfWeekForDate = DayOfWeek.fromInt(dayOfWeekIntForDate)
		return daysOfWeek.contains(dayOfWeekForDate)
	}

	public final func date(_ date: Date, isOnA dayOfWeek: DayOfWeek) -> Bool {
		let calendar = Calendar.current
		let dayOfWeekIntForDate = calendar.component(.weekday, from: date) - 1
		let dayOfWeekForDate = DayOfWeek.fromInt(dayOfWeekIntForDate)
		return dayOfWeekForDate == dayOfWeek
	}

	/// If `format` is `nil`, will attempt to convert the date string to a date using standard formats,
	/// otherwise will only attempt using the given format.
	/// - Returns: The date represented by the passed String if it can be converted, otherwise `nil`.
	public final func date(from dateStr: String, format: String?) -> Date? {
		let realFormat = format ?? defaultDateFormat
		let calendar = Calendar.autoupdatingCurrent
		let region = Region(calendar: calendar, zone: calendar.timeZone)
		if let date = Date(dateStr, format: realFormat, region: region) {
			return date
		}
		if format == nil {
			if let dateDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
				let fullRangeOfString = NSRange(location: 0, length: dateStr.count)
				let matches = dateDetector.matches(in: dateStr, range: fullRangeOfString)
				let possibleDates = matches.filter { $0.range == fullRangeOfString }.compactMap { $0.date }
				if !possibleDates.isEmpty {
					return possibleDates[0]
				}
			}
		}
		return nil
	}

	public final func dayOfWeek(forDate date: Date) -> DayOfWeek {
		let calendar = Calendar.current
		let dayOfWeekIntForDate = calendar.component(.weekday, from: date) - 1
		return DayOfWeek.fromInt(dayOfWeekIntForDate)
	}

	public final func distance(from date1: Date, to date2: Date, in unit: Calendar.Component) throws -> Int {
		guard let distance = Calendar.autoupdatingCurrent.dateComponents([unit], from: date1, to: date2).in(unit) else {
			Me.log.error("Unable to calculate date distance in %@", unit.description)
			throw Errors.invalidCalendarComponent
		}
		return distance
	}

	// need to inject this dependency for testing
	public final func currentTimeZone() -> TimeZone {
		timeZoneLock.withLock { timeZone } ?? TimeZone.autoupdatingCurrent
	}

	/// This is used only for testing
	public final func setTimeZone(_ timeZone: TimeZone) {
		timeZoneLock.withLock { self.timeZone = timeZone }
	}

	public final func ago(_ numUnits: Int, _ timeUnit: Calendar.Component) -> Date {
		switch timeUnit {
		case .year: return Date() - numUnits.years
		case .month: return Date() - numUnits.months
		case .weekOfYear: return Date() - numUnits.weeks
		case .day: return Date() - numUnits.days
		case .hour: return Date() - numUnits.hours
		case .minute: return Date() - numUnits.minutes
		case .second: return Date() - numUnits.seconds
		default:
			Me.log.error("Unsupported time unit %@: ", timeUnit.description)
			return Date()
		}
	}
}

/// Reuses immutable style formatters for display and CSV output. Foundation supports concurrent formatting.
/// Parsing keeps a fresh formatter: reuse made parsing slower in the macOS benchmark.
/// The cache holds at most the 25 style pairs for one set of system defaults.
/// Unchecked because its variables are read and written only while holding `lock`.
internal final class CalendarStyleFormatterCache: @unchecked Sendable {
	static let shared = CalendarStyleFormatterCache()

	private struct Key: Hashable {
		let date: DateFormatter.Style
		let time: DateFormatter.Style
	}
	private struct Defaults: Equatable {
		let locale: Locale
		let calendar: Calendar
		let zone: TimeZone
		static var current: Defaults { Defaults(locale: .current, calendar: .current, zone: NSTimeZone.default) }
	}

	private let lock = NSLock()
	private var formatters = [Key: DateFormatter]()
	private var defaults: Defaults?
	private var generation: UInt = 0
	private let center: NotificationCenter
	private var observers = [NSObjectProtocol]()
	private let createFormatter: @Sendable (DateFormatter.Style, DateFormatter.Style) -> DateFormatter

	convenience init(center: NotificationCenter = .default) {
		self.init(center: center, createFormatter: { dateStyle, timeStyle in
			let formatter = DateFormatter()
			formatter.dateStyle = dateStyle
			formatter.timeStyle = timeStyle
			formatter.timeZone = nil
			return formatter
		})
	}

	init(center: NotificationCenter, createFormatter: @escaping @Sendable (DateFormatter.Style, DateFormatter.Style) -> DateFormatter) {
		self.center = center
		self.createFormatter = createFormatter
		for name in [NSLocale.currentLocaleDidChangeNotification, .NSSystemTimeZoneDidChange] {
			observers.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
				self?.invalidate()
			})
		}
	}

	deinit { for observer in observers { center.removeObserver(observer) } }

	func formatter(dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style) -> DateFormatter {
		let key = Key(date: dateStyle, time: timeStyle)
		while true {
			let snapshot = Defaults.current
			lock.lock()
			if defaults != snapshot {
				formatters.removeAll(keepingCapacity: true)
				defaults = snapshot
				generation &+= 1
			}
			let token = generation
			if let cached = formatters[key] { lock.unlock(); return cached }
			lock.unlock()

			// Foundation work stays outside the lock; notifications may arrive while it runs.
			let formatter = createFormatter(dateStyle, timeStyle)
			let current = Defaults.current
			lock.lock()
			guard token == generation && current == snapshot else { lock.unlock(); continue }
			if let cached = formatters[key] { lock.unlock(); return cached }
			formatters[key] = formatter
			lock.unlock()
			return formatter
		}
	}

	private func invalidate() {
		lock.lock(); defer { lock.unlock() }
		formatters.removeAll(keepingCapacity: true)
		defaults = nil
		generation &+= 1
	}
}
