//
//  DoseScheduleAnalysis.swift
//  Common
//
//  Copyright © 2026 Bryan Nova. All rights reserved.
//

import Foundation

/// A medication's recorded doses and set frequency, read off the managed objects' queue so the
/// analysis can run anywhere.
public struct DoseScheduleMedication: Equatable, Sendable {
	public let id: String
	public let name: String
	/// Nil when the medication has no frequency set.
	public let timesPerTimeUnit: Double?
	public let timeUnit: Calendar.Component?
	public let startedOn: Date?
	public let doseDates: [Date]

	public init(id: String, name: String, timesPerTimeUnit: Double?, timeUnit: Calendar.Component?, startedOn: Date?,
		doseDates: [Date]) {
		self.id = id; self.name = name; self.timesPerTimeUnit = timesPerTimeUnit; self.timeUnit = timeUnit
		self.startedOn = startedOn; self.doseDates = doseDates
	}
}

/// One calendar day, week or month of a medication's schedule.
public struct DoseSchedulePeriod: Equatable, Sendable {
	public let interval: DateInterval
	public let expectedDoses: Double
	public let recordedDoses: Int

	/// Recorded doses that count toward the schedule: extra doses in one period don't make up for missed ones in another.
	public var countedDoses: Double { min(Double(recordedDoses), expectedDoses) }
	public var extraDoses: Double { max(0, Double(recordedDoses) - expectedDoses) }
	public var isShort: Bool { Double(recordedDoses) < expectedDoses }
}

/// How a medication's recorded doses compare with its frequency over the complete periods in a window.
public struct DoseScheduleSummary: Equatable, Sendable {
	/// The period length that the comparison uses, such as `.day` for "2 times per day".
	public enum PeriodUnit: Equatable, Sendable {
		case day, week, month
	}

	public let medicationID: String
	public let name: String
	public let periodUnit: PeriodUnit
	public let expectedPerPeriod: Double
	/// Complete periods inside the window and on or after the start date, newest first.
	public let periods: [DoseSchedulePeriod]
	/// The period that contains `asOf`, which hasn't finished and so isn't in the totals.
	public let currentPeriod: DoseSchedulePeriod?

	public var expectedDoses: Double { periods.reduce(0) { $0 + $1.expectedDoses } }
	public var recordedDoses: Int { periods.reduce(0) { $0 + $1.recordedDoses } }

	/// With at least one dose expected per period, each period is capped on its own. Below one, such as
	/// "3 times per week" read day by day would be, a single period can't tell a missed dose from a dose on
	/// another day, so the whole window is capped once.
	public var countedDoses: Double {
		if expectedPerPeriod >= 1 { return periods.reduce(0) { $0 + $1.countedDoses } }
		return min(Double(recordedDoses), expectedDoses)
	}

	public var extraDoses: Double {
		if expectedPerPeriod >= 1 { return periods.reduce(0) { $0 + $1.extraDoses } }
		return max(0, Double(recordedDoses) - expectedDoses)
	}

	/// Nil when the medication has fewer than one dose expected per period, for the reason under `countedDoses`.
	public var shortPeriods: Int? {
		expectedPerPeriod >= 1 ? periods.filter(\.isShort).count : nil
	}

	/// Counted doses as a share of expected doses, or nil with no complete period yet.
	public var fractionTaken: Double? {
		let expected = expectedDoses
		return expected > 0 ? countedDoses / expected : nil
	}
}

/// Compares each medication's recorded doses with its set frequency, period by period.
///
/// Only complete periods count: the period that holds the start date, if it started partway through, and
/// the period still under way are left out of the totals, so a medication started on a Wednesday isn't
/// short for that Monday and Tuesday.
public struct DoseScheduleAnalysis: Equatable, Sendable {
	public let interval: DateInterval
	public let summaries: [DoseScheduleSummary]
	/// Medications with no frequency set.
	public let unscheduled: [String]
	/// Medications whose frequency uses a unit too short or too long to check by day, week or month.
	public let unsupported: [String]

	public init(medications: [DoseScheduleMedication], interval: DateInterval, asOf: Date, calendar: Calendar) {
		self.interval = interval
		var summaries = [DoseScheduleSummary]()
		var unscheduled = [String](), unsupported = [String]()
		for medication in medications {
			guard let times = medication.timesPerTimeUnit, times > 0, let unit = medication.timeUnit else {
				unscheduled.append(medication.name)
				continue
			}
			guard let schedule = Self.period(for: unit, timesPerTimeUnit: times) else {
				unsupported.append(medication.name)
				continue
			}
			summaries.append(Self.summary(for: medication, periodUnit: schedule.unit, expectedPerPeriod: schedule.expected,
				interval: interval, asOf: asOf, calendar: calendar))
		}
		self.summaries = summaries.sorted { lhs, rhs in
			switch (lhs.fractionTaken, rhs.fractionTaken) {
			case let (left?, right?) where left != right: return left < right
			case (_?, nil): return true
			case (nil, _?): return false
			default: return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
			}
		}
		self.unscheduled = unscheduled.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
		self.unsupported = unsupported.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
	}

	/// Hourly frequencies are checked by day, since "1 time per 8 hours" means 3 doses a day.
	static func period(for unit: Calendar.Component, timesPerTimeUnit: Double)
		-> (unit: DoseScheduleSummary.PeriodUnit, expected: Double)? {
		switch unit {
		case .hour: return (.day, timesPerTimeUnit * 24)
		case .day: return (.day, timesPerTimeUnit)
		case .weekOfYear, .weekOfMonth: return (.week, timesPerTimeUnit)
		case .month: return (.month, timesPerTimeUnit)
		default: return nil
		}
	}

	private static func component(for unit: DoseScheduleSummary.PeriodUnit) -> Calendar.Component {
		switch unit {
		case .day: return .day
		case .week: return .weekOfYear
		case .month: return .month
		}
	}

	private static func summary(for medication: DoseScheduleMedication, periodUnit: DoseScheduleSummary.PeriodUnit,
		expectedPerPeriod: Double, interval: DateInterval, asOf: Date, calendar: Calendar) -> DoseScheduleSummary {
		let component = Self.component(for: periodUnit)
		let earliest = max(interval.start, medication.startedOn ?? interval.start)
		let latest = min(interval.end, asOf)
		let doses = medication.doseDates.sorted()

		func period(_ periodInterval: DateInterval) -> DoseSchedulePeriod {
			let recorded = doses.filter { periodInterval.start <= $0 && $0 < periodInterval.end }.count
			return DoseSchedulePeriod(interval: periodInterval, expectedDoses: expectedPerPeriod, recordedDoses: recorded)
		}

		var periods = [DoseSchedulePeriod]()
		var currentPeriod: DoseSchedulePeriod?
		if earliest < latest, var periodInterval = calendar.dateInterval(of: component, for: earliest) {
			// A period that began before the start date or the window isn't complete for this medication.
			if periodInterval.start < earliest, let next = calendar.dateInterval(of: component, for: periodInterval.end) {
				periodInterval = next
			}
			while periodInterval.end <= latest {
				periods.append(period(periodInterval))
				guard let next = calendar.dateInterval(of: component, for: periodInterval.end),
					next.start > periodInterval.start else { break }
				periodInterval = next
			}
			if periodInterval.start < asOf, asOf < periodInterval.end, periodInterval.start >= earliest {
				currentPeriod = period(periodInterval)
			}
		}
		return DoseScheduleSummary(medicationID: medication.id, name: medication.name, periodUnit: periodUnit,
			expectedPerPeriod: expectedPerPeriod, periods: periods.reversed(), currentPeriod: currentPeriod)
	}
}

/// Plain-language lines for a `DoseScheduleSummary`, kept here so tests can check them.
public enum DoseScheduleText {
	public static func amount(_ value: Double) -> String {
		let rounded = (value * 10).rounded() / 10
		return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
	}

	static func periodName(_ unit: DoseScheduleSummary.PeriodUnit, count: Int) -> String {
		switch unit {
		case .day: return count == 1 ? String(localized: "day") : String(localized: "days")
		case .week: return count == 1 ? String(localized: "week") : String(localized: "weeks")
		case .month: return count == 1 ? String(localized: "month") : String(localized: "months")
		}
	}

	/// "Recorded 13 of 14 expected doses (93%) over 7 full days."
	public static func headline(for summary: DoseScheduleSummary) -> String {
		guard let fraction = summary.fractionTaken else {
			return String(localized: "No full \(periodName(summary.periodUnit, count: 1)) since this medication started.")
		}
		let percent = Int((fraction * 100).rounded())
		let count = summary.periods.count
		return String(localized: "Recorded \(amount(summary.countedDoses)) of \(amount(summary.expectedDoses)) expected doses (\(percent)%) over \(count) full \(periodName(summary.periodUnit, count: count)).")
	}

	/// "1 day had fewer than 2 doses. 1 extra dose." Empty when nothing was short or extra.
	public static func details(for summary: DoseScheduleSummary) -> String {
		var parts = [String]()
		if let short = summary.shortPeriods, short > 0 {
			parts.append(String(localized: "\(short) \(periodName(summary.periodUnit, count: short)) had fewer than \(amount(summary.expectedPerPeriod)) \(summary.expectedPerPeriod == 1 ? String(localized: "dose") : String(localized: "doses"))."))
		}
		let extra = summary.extraDoses
		if extra > 0 {
			let word = extra == 1 ? String(localized: "extra dose") : String(localized: "extra doses")
			parts.append(String(localized: "\(amount(extra)) \(word) beyond the schedule."))
		}
		if let current = summary.currentPeriod {
			parts.append(String(localized: "This \(periodName(summary.periodUnit, count: 1)) so far: \(current.recordedDoses) of \(amount(current.expectedDoses))."))
		}
		return parts.joined(separator: " ")
	}
}
