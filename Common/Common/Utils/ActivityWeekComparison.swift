import Foundation

/// Two adjacent seven-day periods ending with the selected completed local day.
public struct ActivityComparisonWeeks: Equatable {
	public let recent: DateInterval
	public let prior: DateInterval
	fileprivate let recentDays: [DateInterval]
	fileprivate let priorDays: [DateInterval]

	public init(endingOn day: Date, asOf: Date = Date(), calendar: Calendar = .autoupdatingCurrent) throws {
		// Use one time zone throughout the comparison, even with an autoupdating calendar.
		var calendar = calendar
		calendar.timeZone = TimeZone(identifier: calendar.timeZone.identifier) ?? calendar.timeZone
		guard Self.validDate(day), Self.validDate(asOf),
			let selectedDay = calendar.dateInterval(of: .day, for: day),
			let currentDay = calendar.dateInterval(of: .day, for: asOf) else {
			throw ActivityDayReviewError("Choose a valid day to compare recorded activity.")
		}
		let end = min(selectedDay.end, currentDay.start)
		guard Self.validDate(end),
			let recentStart = Self.weekStart(before: end, calendar: calendar),
			let priorStart = Self.weekStart(before: recentStart, calendar: calendar) else {
			throw ActivityDayReviewError("Choose a valid day to compare recorded activity.")
		}
		let recent = DateInterval(start: recentStart, end: end)
		let prior = DateInterval(start: priorStart, end: recentStart)
		guard let recentDays = Self.days(in: recent, calendar: calendar),
			let priorDays = Self.days(in: prior, calendar: calendar) else {
			throw ActivityDayReviewError("Choose a valid day to compare recorded activity.")
		}
		self.recent = recent
		self.prior = prior
		self.recentDays = recentDays
		self.priorDays = priorDays
	}

	private static func weekStart(before end: Date, calendar: Calendar) -> Date? {
		guard let date = calendar.date(byAdding: .day, value: -7, to: end), validDate(date) else { return nil }
		// The end can be 1 a.m. on a day without midnight. Compute the first
		// instant of the earlier day independently instead of copying that hour.
		let start = calendar.startOfDay(for: date)
		return validDate(start) && start < end ? start : nil
	}

	private static func validDate(_ date: Date) -> Bool {
		date.timeIntervalSinceReferenceDate.isFinite && date >= .distantPast && date <= .distantFuture
	}

	private static func days(in week: DateInterval, calendar: Calendar) -> [DateInterval]? {
		var result: [DateInterval] = []
		var start = week.start
		for _ in 0..<7 {
			guard let day = calendar.dateInterval(of: .day, for: start),
				day.start == start, day.end > start, day.end <= week.end else { return nil }
			result.append(day)
			start = day.end
		}
		return start == week.end ? result : nil
	}
}

public struct ActivityComparisonDay: Equatable {
	public let interval: DateInterval
	public let recordedDuration: TimeInterval
}

public struct ActivityWeekComparisonRow: Equatable {
	public let definitionID: String
	public let name: String
	public let recentDuration: TimeInterval
	public let priorDuration: TimeInterval
	public let recentDays: [ActivityComparisonDay]
	public let priorDays: [ActivityComparisonDay]
}

/// A comparison of saved intervals by activity definition. Overall coverage
/// unions all activities, while each row unions only that activity's records.
public struct ActivityWeekComparison: Equatable {
	public let weeks: ActivityComparisonWeeks
	public let recentRecorded: TimeInterval
	public let priorRecorded: TimeInterval
	public let rows: [ActivityWeekComparisonRow]

	public init(weeks: ActivityComparisonWeeks, records: [ActivityReviewRecord]) {
		self.weeks = weeks
		let ordered = records.filter { record in
			let end = record.end ?? weeks.recent.end
			return record.start.timeIntervalSinceReferenceDate.isFinite && end.timeIntervalSinceReferenceDate.isFinite &&
				end > record.start && record.start < weeks.recent.end && end > weeks.prior.start
		}.sorted { left, right in
			left.start == right.start ? left.id < right.id : left.start < right.start
		}
		var total = WeekCoverage()
		var activities: [String: NamedCoverage] = [:]
		for record in ordered {
			let end = record.end ?? weeks.recent.end
			total.include(start: record.start, end: end, weeks: weeks)
			activities[record.definitionID, default: NamedCoverage(name: record.name, weeks: weeks)]
				.include(start: record.start, end: end)
		}
		recentRecorded = total.recent.duration
		priorRecorded = total.prior.duration
		rows = activities.map { id, activity in
			let recent = activity.recent.days
			let prior = activity.prior.days
			return ActivityWeekComparisonRow(definitionID: id, name: activity.name,
				recentDuration: recent.reduce(0) { $0 + $1.recordedDuration },
				priorDuration: prior.reduce(0) { $0 + $1.recordedDuration },
				recentDays: recent, priorDays: prior)
		}.sorted { left, right in
			if left.recentDuration != right.recentDuration { return left.recentDuration > right.recentDuration }
			if left.priorDuration != right.priorDuration { return left.priorDuration > right.priorDuration }
			if left.name != right.name { return left.name < right.name }
			return left.definitionID < right.definitionID
		}
	}
}

private struct NamedCoverage {
	let name: String
	var recent: DailyCoverage
	var prior: DailyCoverage

	init(name: String, weeks: ActivityComparisonWeeks) {
		self.name = name
		recent = DailyCoverage(intervals: weeks.recentDays)
		prior = DailyCoverage(intervals: weeks.priorDays)
	}

	mutating func include(start: Date, end: Date) {
		recent.include(start: start, end: end)
		prior.include(start: start, end: end)
	}
}

private struct DailyCoverage {
	private let intervals: [DateInterval]
	private var coverage: [IntervalCoverage]

	init(intervals: [DateInterval]) {
		self.intervals = intervals
		coverage = Array(repeating: IntervalCoverage(), count: intervals.count)
	}

	var days: [ActivityComparisonDay] {
		zip(intervals, coverage).map { ActivityComparisonDay(interval: $0, recordedDuration: $1.duration) }
	}

	mutating func include(start: Date, end: Date) {
		for (index, day) in intervals.enumerated() {
			if day.start >= end { break }
			if day.end > start {
				coverage[index].include(start: start, end: end, in: day)
			}
		}
	}
}

private struct WeekCoverage {
	var recent = IntervalCoverage()
	var prior = IntervalCoverage()

	mutating func include(start: Date, end: Date, weeks: ActivityComparisonWeeks) {
		recent.include(start: start, end: end, in: weeks.recent)
		prior.include(start: start, end: end, in: weeks.prior)
	}
}

private struct IntervalCoverage {
	var duration: TimeInterval = 0
	private var coveredThrough: Date?

	// Intervals arrive in start order. Only the newly covered tail adds time.
	mutating func include(start: Date, end: Date, in interval: DateInterval) {
		let clippedStart = max(start, interval.start)
		let uncoveredStart = max(clippedStart, coveredThrough ?? clippedStart)
		let clippedEnd = min(end, interval.end)
		guard clippedEnd > uncoveredStart else { return }
		duration += clippedEnd.timeIntervalSince(uncoveredStart)
		coveredThrough = clippedEnd
	}
}
