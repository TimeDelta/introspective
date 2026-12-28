import Foundation

/// A medication dose, read off the managed objects' queue so the analysis can run anywhere.
public struct MoodAssociationDose: Equatable {
	public let medicationID: String
	public let name: String
	public let date: Date

	public init(medicationID: String, name: String, date: Date) {
		self.medicationID = medicationID; self.name = name; self.date = date
	}
}

/// Whether a day's factor is compared with that day's mood or with the next day's mood.
public enum MoodAssociationLag: Int, CaseIterable, Equatable {
	case sameDay = 0
	case nextDay = 1
}

public enum MoodAssociationFactorKind: Equatable, Sendable {
	/// Minutes recorded for one activity on each day.
	case activityMinutes
	/// Doses recorded for one medication on each day.
	case medicationDoses
	/// Hours asleep in Apple Health, counted on the day the sleep ended.
	case sleepHours
	/// Steps in Apple Health for each day.
	case steps
	/// Exercise minutes in Apple Health for each day.
	case exerciseMinutes
	/// The day's average resting heart rate in Apple Health, in beats per minute.
	case restingHeartRate
	/// The day's average heart rate variability (SDNN) in Apple Health, in milliseconds.
	case heartRateVariability
	/// Minutes of activities with a restful tag on each day.
	case restfulMinutes
	/// Minutes of activities with a mindful tag on each day.
	case mindfulMinutes

	/// Recorded factors count as zero on a tracked day with nothing recorded. Measured ones, read from
	/// Apple Health, are missing on a day with no measurement, because a phone left on a desk isn't zero steps.
	public var isMeasured: Bool {
		switch self {
		case .activityMinutes, .medicationDoses, .restfulMinutes, .mindfulMinutes: return false
		case .sleepHours, .steps, .exerciseMinutes, .restingHeartRate, .heartRateVariability: return true
		}
	}
}

/// One day's value of a measured factor, such as the steps Apple Health counted that day.
public struct MoodAssociationMeasurement: Equatable, Sendable {
	public let factor: MoodAssociationFactor
	/// Any instant in the local calendar day the value belongs to.
	public let day: Date
	public let value: Double

	public init(factor: MoodAssociationFactor, day: Date, value: Double) {
		self.factor = factor; self.day = day; self.value = value
	}
}

public struct MoodAssociationFactor: Equatable, Sendable {
	public let id: String
	public let name: String
	public let kind: MoodAssociationFactorKind

	public init(id: String, name: String, kind: MoodAssociationFactorKind) {
		self.id = id; self.name = name; self.kind = kind
	}
}

/// One factor compared with mood at one lag, across the days that have both.
public struct MoodAssociation: Equatable {
	public let factor: MoodAssociationFactor
	public let lag: MoodAssociationLag
	/// Days that have both the factor's value and a mood.
	public let pairedDayCount: Int
	/// The paired day count after allowing for each series' day-to-day carryover (Bartlett's adjustment).
	public let effectiveDayCount: Double
	/// Pearson correlation between the factor and the day's average mood position.
	public let correlation: Double
	/// 95% interval from Fisher's z, using the effective day count.
	public let confidenceInterval: ClosedRange<Double>
	/// Two-sided p-value from Student's t with the effective day count minus two degrees of freedom.
	public let pValue: Double
	/// Benjamini–Hochberg adjusted p-value across every factor and lag tested together.
	public let adjustedPValue: Double

	public init(factor: MoodAssociationFactor, lag: MoodAssociationLag, pairedDayCount: Int, effectiveDayCount: Double,
		correlation: Double, confidenceInterval: ClosedRange<Double>, pValue: Double, adjustedPValue: Double) {
		self.factor = factor; self.lag = lag; self.pairedDayCount = pairedDayCount
		self.effectiveDayCount = effectiveDayCount; self.correlation = correlation
		self.confidenceInterval = confidenceInterval; self.pValue = pValue; self.adjustedPValue = adjustedPValue
	}
}

/// One day that went into an association: the factor's value and the mood it was compared with.
public struct MoodAssociationDay: Equatable, Sendable {
	/// The start of the day the mood belongs to. For a next-day link, the factor's value is from the day before.
	public let moodDay: Date
	public let factorValue: Double
	/// The day's average mood position, from 0 (the bottom of the scale) to 1 (the top).
	public let moodPosition: Double

	public init(moodDay: Date, factorValue: Double, moodPosition: Double) {
		self.moodDay = moodDay; self.factorValue = factorValue; self.moodPosition = moodPosition
	}
}

public extension Array where Element == MoodAssociationDay {
	/// The days as comma-separated values with a header row, one day per line, dates as ISO 8601 calendar dates in
	/// `calendar`'s time zone and numbers with a dot for the decimal point. A next-day link's factor value is from
	/// the day before the date shown.
	func csv(factorColumn: String, calendar: Calendar) -> String {
		let dateFormatter = DateFormatter()
		dateFormatter.calendar = Calendar(identifier: .gregorian)
		dateFormatter.locale = Locale(identifier: "en_US_POSIX")
		dateFormatter.timeZone = calendar.timeZone
		dateFormatter.dateFormat = "yyyy-MM-dd"
		let header = ["Mood date", MoodAssociationCSV.quoted(factorColumn), "Mood (0 to 1)"].joined(separator: ",")
		let rows = map { day in
			[dateFormatter.string(from: day.moodDay), MoodAssociationCSV.number(day.factorValue),
			 MoodAssociationCSV.number(day.moodPosition)].joined(separator: ",")
		}
		return MoodAssociationCSV.document(header: header, rows: rows)
	}
}

/// CSV fields written the same way in every Mood Links export: quoted where needed, and numbers with up to six
/// decimals, a point and no grouping, whatever the phone's region.
enum MoodAssociationCSV {
	static func quoted(_ field: String) -> String {
		guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
		return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
	}

	static func number(_ value: Double) -> String {
		value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0 ... 6)))
	}

	static func document(header: String, rows: [String]) -> String {
		([header] + rows).joined(separator: "\n") + "\n"
	}
}

public extension Array where Element == MoodAssociation {
	/// Every link with its statistics, one row each, in the order given.
	func csv() -> String {
		let header = ["Factor", "Kind", "Lag", "Paired days", "Effective days", "Correlation", "Interval low",
			"Interval high", "p", "Adjusted p"].joined(separator: ",")
		let rows = map { association in
			[MoodAssociationCSV.quoted(association.factor.name), association.factor.kind.csvName,
			 association.lag == .sameDay ? "Same day" : "Next day", String(association.pairedDayCount),
			 MoodAssociationCSV.number(association.effectiveDayCount), MoodAssociationCSV.number(association.correlation),
			 MoodAssociationCSV.number(association.confidenceInterval.lowerBound),
			 MoodAssociationCSV.number(association.confidenceInterval.upperBound),
			 MoodAssociationCSV.number(association.pValue), MoodAssociationCSV.number(association.adjustedPValue)]
				.joined(separator: ",")
		}
		return MoodAssociationCSV.document(header: header, rows: rows)
	}
}

extension MoodAssociationFactorKind {
	/// What the factor measures, in the CSV's Kind column.
	var csvName: String {
		switch self {
		case .activityMinutes: return "Activity minutes"
		case .medicationDoses: return "Medication doses"
		case .sleepHours: return "Sleep hours"
		case .steps: return "Steps"
		case .exerciseMinutes: return "Exercise minutes"
		case .restingHeartRate: return "Resting heart rate (beats per minute)"
		case .heartRateVariability: return "Heart rate variability (ms)"
		case .restfulMinutes: return "Restful minutes"
		case .mindfulMinutes: return "Mindful minutes"
		}
	}
}

/// Within-person associations between daily mood and each recorded activity, medication and Apple
/// Health measurement.
///
/// Mood is the average position of the day's valid ratings on their own scales, from 0 (minimum) to 1
/// (maximum). A day counts as tracked when it holds any mood, activity time or dose. On a tracked day a
/// recorded factor with nothing recorded counts as zero; days with nothing recorded at all are left out
/// rather than read as zero. Measured factors use only the days that have a measurement. These are associations in one person's records, not evidence that one causes the
/// other.
public struct MoodAssociationAnalysis {
	public static let minimumPairedDays = 14

	public let interval: DateInterval
	public let trackedDayCount: Int
	public let moodDayCount: Int
	/// Every factor and lag that had enough days, ordered by adjusted p-value and then by strength.
	public let associations: [MoodAssociation]
	/// Factors that had too few paired days, or no variation, at both lags.
	public let untestedFactors: [MoodAssociationFactor]

	/// The start of each local calendar day in the interval, in order.
	private let dayStarts: [Date]
	/// Each day's average mood position, or nil for a day without a valid mood.
	private let moodSeries: [Double?]
	/// Each factor's value per day, by factor id, or nil for a day that doesn't count for that factor.
	private let factorSeriesByID: [String: [Double?]]

	public init(
		moods: [MoodReviewObservation],
		activities: [ActivityReviewRecord],
		doses: [MoodAssociationDose],
		measurements: [MoodAssociationMeasurement] = [],
		restfulMindfulTags: RestfulMindfulTags = RestfulMindfulTags(restfulTags: [], mindfulTags: []),
		interval: DateInterval,
		asOf: Date = Date(),
		calendar: Calendar = .autoupdatingCurrent
	) {
		self.interval = interval
		let days = Self.days(in: interval, calendar: calendar)
		let dayIndexByStart = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1.start, $0) })
		func dayIndex(for date: Date) -> Int? {
			guard date.timeIntervalSinceReferenceDate.isFinite else { return nil }
			return dayIndexByStart[calendar.startOfDay(for: date)]
		}

		var tracked = [Bool](repeating: false, count: days.count)
		var moodSums = [Double](repeating: 0, count: days.count)
		var moodCounts = [Int](repeating: 0, count: days.count)
		for mood in moods {
			guard let index = dayIndex(for: mood.date), mood.date <= asOf else { continue }
			tracked[index] = true
			let span = mood.maximum - mood.minimum
			guard mood.rating.isFinite, span.isFinite, span > 0,
				mood.rating >= mood.minimum, mood.rating <= mood.maximum else { continue }
			moodSums[index] += (mood.rating - mood.minimum) / span
			moodCounts[index] += 1
		}

		var factors = [MoodAssociationFactor]()
		var factorTotals = [String: [Double]]()
		func addToFactor(_ factor: MoodAssociationFactor, day: Int, amount: Double) {
			if factorTotals[factor.id] == nil {
				factors.append(factor)
				factorTotals[factor.id] = [Double](repeating: 0, count: days.count)
			}
			factorTotals[factor.id]![day] += amount
		}

		let countedEnd = min(interval.end, asOf)
		// Restful and mindful time each merge overlapping activities first, so time counts once however many
		// tagged activities share it.
		var restfulIntervals = [DateInterval](), mindfulIntervals = [DateInterval]()
		for record in activities {
			let end = record.end ?? asOf
			guard record.start.timeIntervalSinceReferenceDate.isFinite, end.timeIntervalSinceReferenceDate.isFinite,
				end > record.start else { continue }
			let factor = MoodAssociationFactor(id: "activity:" + record.definitionID, name: record.name, kind: .activityMinutes)
			if restfulMindfulTags.isRestful(tagNames: record.tagNames) { restfulIntervals.append(DateInterval(start: record.start, end: end)) }
			if restfulMindfulTags.isMindful(tagNames: record.tagNames) { mindfulIntervals.append(DateInterval(start: record.start, end: end)) }
			for (index, day) in days.enumerated() {
				let overlapStart = max(day.start, record.start)
				let overlapEnd = min(day.end, end, countedEnd)
				guard overlapEnd > overlapStart else { continue }
				tracked[index] = true
				addToFactor(factor, day: index, amount: overlapEnd.timeIntervalSince(overlapStart) / 60)
			}
		}
		for (factor, intervals) in [(MoodAssociationTime.restful, restfulIntervals), (MoodAssociationTime.mindful, mindfulIntervals)] {
			for merged in MoodAssociationTime.merged(intervals) {
				for (index, day) in days.enumerated() {
					let overlapStart = max(day.start, merged.start)
					let overlapEnd = min(day.end, merged.end, countedEnd)
					guard overlapEnd > overlapStart else { continue }
					addToFactor(factor, day: index, amount: overlapEnd.timeIntervalSince(overlapStart) / 60)
				}
			}
		}
		for dose in doses {
			guard let index = dayIndex(for: dose.date), dose.date <= asOf else { continue }
			tracked[index] = true
			addToFactor(MoodAssociationFactor(id: "medication:" + dose.medicationID, name: dose.name, kind: .medicationDoses),
				day: index, amount: 1)
		}

		var measuredValues = [String: [Double?]]()
		for measurement in measurements where measurement.factor.kind.isMeasured && measurement.value.isFinite {
			guard let index = dayIndex(for: measurement.day), days[index].start <= asOf else { continue }
			if measuredValues[measurement.factor.id] == nil {
				factors.append(measurement.factor)
				measuredValues[measurement.factor.id] = [Double?](repeating: nil, count: days.count)
			}
			measuredValues[measurement.factor.id]![index] = (measuredValues[measurement.factor.id]![index] ?? 0) + measurement.value
		}

		let moodSeries: [Double?] = (0 ..< days.count).map { moodCounts[$0] > 0 ? moodSums[$0] / Double(moodCounts[$0]) : nil }
		dayStarts = days.map(\.start)
		self.moodSeries = moodSeries
		trackedDayCount = tracked.filter { $0 }.count
		moodDayCount = moodSeries.compactMap { $0 }.count
		let moodCarryover = MoodAssociationStatistics.lagOneAutocorrelation(moodSeries) ?? 0

		var tested = [(factor: MoodAssociationFactor, lag: MoodAssociationLag, paired: Int, effective: Double,
			correlation: Double, pValue: Double)]()
		var untested = [MoodAssociationFactor]()
		var factorSeriesByID = [String: [Double?]]()
		for factor in factors {
			let factorSeries: [Double?]
			if let measured = measuredValues[factor.id] {
				factorSeries = measured
			} else {
				let totals = factorTotals[factor.id]!
				factorSeries = (0 ..< days.count).map { tracked[$0] ? totals[$0] : nil }
			}
			factorSeriesByID[factor.id] = factorSeries
			let factorCarryover = MoodAssociationStatistics.lagOneAutocorrelation(factorSeries) ?? 0
			var testedAnyLag = false
			for lag in MoodAssociationLag.allCases where days.count > lag.rawValue {
				var factorValues = [Double](), moodValues = [Double]()
				for day in lag.rawValue ..< days.count {
					guard let factorValue = factorSeries[day - lag.rawValue], let moodValue = moodSeries[day] else { continue }
					factorValues.append(factorValue); moodValues.append(moodValue)
				}
				guard factorValues.count >= Self.minimumPairedDays,
					let correlation = MoodAssociationStatistics.pearsonCorrelation(factorValues, moodValues) else { continue }
				let effective = MoodAssociationStatistics.effectiveSampleSize(
					pairedCount: factorValues.count, firstCarryover: factorCarryover, secondCarryover: moodCarryover)
				guard effective > 3 else { continue }
				let pValue = MoodAssociationStatistics.correlationPValue(correlation, effectiveSampleSize: effective)
				tested.append((factor, lag, factorValues.count, effective, correlation, pValue))
				testedAnyLag = true
			}
			if !testedAnyLag { untested.append(factor) }
		}

		let adjusted = MoodAssociationStatistics.benjaminiHochberg(tested.map { $0.pValue })
		associations = zip(tested, adjusted).map { test, adjustedPValue in
			MoodAssociation(factor: test.factor, lag: test.lag, pairedDayCount: test.paired, effectiveDayCount: test.effective,
				correlation: test.correlation,
				confidenceInterval: MoodAssociationStatistics.correlationConfidenceInterval(test.correlation, effectiveSampleSize: test.effective),
				pValue: test.pValue, adjustedPValue: adjustedPValue)
		}.sorted { left, right in
			if left.adjustedPValue != right.adjustedPValue { return left.adjustedPValue < right.adjustedPValue }
			if abs(left.correlation) != abs(right.correlation) { return abs(left.correlation) > abs(right.correlation) }
			if left.factor.name != right.factor.name { return left.factor.name < right.factor.name }
			return left.lag.rawValue < right.lag.rawValue
		}
		untestedFactors = untested.sorted { $0.name < $1.name }
		self.factorSeriesByID = factorSeriesByID
	}

	/// The days that went into `association`, in date order, with the same pairing the correlation used.
	/// Empty for a factor this analysis doesn't have.
	public func pairedDays(for association: MoodAssociation) -> [MoodAssociationDay] {
		guard let factorSeries = factorSeriesByID[association.factor.id] else { return [] }
		let lag = association.lag.rawValue
		guard dayStarts.count > lag else { return [] }
		return (lag ..< dayStarts.count).compactMap { day in
			guard let factorValue = factorSeries[day - lag], let moodPosition = moodSeries[day] else { return nil }
			return MoodAssociationDay(moodDay: dayStarts[day], factorValue: factorValue, moodPosition: moodPosition)
		}
	}

	/// Local calendar days that start inside the interval, each as long as the calendar says.
	static func days(in interval: DateInterval, calendar: Calendar) -> [DateInterval] {
		var days = [DateInterval]()
		var start = calendar.startOfDay(for: interval.start)
		if start < interval.start, let next = calendar.date(byAdding: .day, value: 1, to: start) { start = next }
		while start < interval.end, let end = calendar.date(byAdding: .day, value: 1, to: start) {
			days.append(DateInterval(start: start, end: end))
			start = end
		}
		return days
	}
}

/// Time across all activities with a restful or a mindful tag.
public enum MoodAssociationTime {
	public static let restful = MoodAssociationFactor(id: "time:restful", name: "Restful time", kind: .restfulMinutes)
	public static let mindful = MoodAssociationFactor(id: "time:mindful", name: "Mindful time", kind: .mindfulMinutes)

	/// The intervals with every overlap or touching pair joined, in start order.
	public static func merged(_ intervals: [DateInterval]) -> [DateInterval] {
		var merged = [DateInterval]()
		for interval in intervals.sorted(by: { $0.start < $1.start }) {
			if let last = merged.last, interval.start <= last.end {
				merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
			} else {
				merged.append(interval)
			}
		}
		return merged
	}
}

/// The Apple Health factors that Mood Links reads.
public enum MoodAssociationHealth {
	public static let sleep = MoodAssociationFactor(id: "health:sleep", name: "Sleep", kind: .sleepHours)
	public static let steps = MoodAssociationFactor(id: "health:steps", name: "Steps", kind: .steps)
	public static let exercise = MoodAssociationFactor(id: "health:exercise", name: "Exercise", kind: .exerciseMinutes)
	public static let restingHeartRate = MoodAssociationFactor(
		id: "health:restingHeartRate", name: "Resting heart rate", kind: .restingHeartRate)
	public static let heartRateVariability = MoodAssociationFactor(
		id: "health:heartRateVariability", name: "Heart rate variability", kind: .heartRateVariability)

	/// Hours asleep for each local calendar day, from asleep intervals that may overlap, such as the same
	/// night recorded by a watch and a phone. Overlaps are merged first, and each merged stretch counts on
	/// the day it ended, so a night's sleep belongs to the morning after.
	public static func dailySleepHours(asleep intervals: [DateInterval], calendar: Calendar) -> [MoodAssociationMeasurement] {
		let sorted = intervals.filter {
			$0.start.timeIntervalSinceReferenceDate.isFinite && $0.end.timeIntervalSinceReferenceDate.isFinite && $0.duration > 0
		}.sorted { $0.start < $1.start }
		var merged = [DateInterval]()
		for interval in sorted {
			if let last = merged.last, interval.start <= last.end {
				merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
			} else {
				merged.append(interval)
			}
		}
		var hoursByDay = [Date: Double]()
		for stretch in merged {
			hoursByDay[calendar.startOfDay(for: stretch.end), default: 0] += stretch.duration / 3_600
		}
		return hoursByDay.keys.sorted().map { MoodAssociationMeasurement(factor: sleep, day: $0, value: hoursByDay[$0]!) }
	}
}

/// The statistics behind `MoodAssociationAnalysis`, kept separate so each can be checked on its own.
public enum MoodAssociationStatistics {
	/// Pearson correlation, or nil when either series has fewer than three values or no variation.
	public static func pearsonCorrelation(_ first: [Double], _ second: [Double]) -> Double? {
		guard first.count == second.count, first.count >= 3 else { return nil }
		let count = Double(first.count)
		let firstMean = first.reduce(0, +) / count, secondMean = second.reduce(0, +) / count
		var crossProducts = 0.0, firstSquares = 0.0, secondSquares = 0.0
		for (firstValue, secondValue) in zip(first, second) {
			let firstDeviation = firstValue - firstMean, secondDeviation = secondValue - secondMean
			crossProducts += firstDeviation * secondDeviation
			firstSquares += firstDeviation * firstDeviation
			secondSquares += secondDeviation * secondDeviation
		}
		guard firstSquares > 0, secondSquares > 0 else { return nil }
		return min(1, max(-1, crossProducts / (firstSquares * secondSquares).squareRoot()))
	}

	/// Correlation between each day's value and the next day's, over pairs of consecutive days that both
	/// have a value. Nil with fewer than three such pairs or no variation.
	public static func lagOneAutocorrelation(_ series: [Double?]) -> Double? {
		var today = [Double](), tomorrow = [Double]()
		for index in series.indices.dropLast() {
			guard let value = series[index], let nextValue = series[index + 1] else { continue }
			today.append(value); tomorrow.append(nextValue)
		}
		return pearsonCorrelation(today, tomorrow)
	}

	/// Bartlett's adjustment for two autocorrelated series: n (1 − ρ₁ρ₂) / (1 + ρ₁ρ₂), never above n.
	public static func effectiveSampleSize(pairedCount: Int, firstCarryover: Double, secondCarryover: Double) -> Double {
		let product = max(-0.99, min(0.99, firstCarryover * secondCarryover))
		return min(Double(pairedCount), Double(pairedCount) * (1 - product) / (1 + product))
	}

	/// Two-sided p-value for a correlation, from Student's t with n − 2 degrees of freedom.
	public static func correlationPValue(_ correlation: Double, effectiveSampleSize: Double) -> Double {
		let degreesOfFreedom = effectiveSampleSize - 2
		guard degreesOfFreedom > 0 else { return 1 }
		guard abs(correlation) < 1 else { return 0 }
		let t = correlation * (degreesOfFreedom / (1 - correlation * correlation)).squareRoot()
		return twoSidedStudentTPValue(t: t, degreesOfFreedom: degreesOfFreedom)
	}

	/// P(|T| ≥ |t|) for Student's t, as the regularized incomplete beta function I_{ν/(ν+t²)}(ν/2, 1/2).
	public static func twoSidedStudentTPValue(t: Double, degreesOfFreedom: Double) -> Double {
		guard t.isFinite else { return 0 }
		let x = degreesOfFreedom / (degreesOfFreedom + t * t)
		return min(1, max(0, regularizedIncompleteBeta(x: x, a: degreesOfFreedom / 2, b: 0.5)))
	}

	/// 95% interval from Fisher's z transform, with standard error 1 / √(n − 3).
	public static func correlationConfidenceInterval(_ correlation: Double, effectiveSampleSize: Double) -> ClosedRange<Double> {
		guard abs(correlation) < 1, effectiveSampleSize > 3 else { return correlation ... correlation }
		let z = atanh(correlation), halfWidth = 1.959963984540054 / (effectiveSampleSize - 3).squareRoot()
		return tanh(z - halfWidth) ... tanh(z + halfWidth)
	}

	/// Benjamini–Hochberg adjusted p-values, in the order the p-values were given.
	public static func benjaminiHochberg(_ pValues: [Double]) -> [Double] {
		let count = pValues.count
		guard count > 0 else { return [] }
		let order = pValues.indices.sorted { pValues[$0] < pValues[$1] }
		var adjusted = [Double](repeating: 1, count: count)
		var smallestSoFar = 1.0
		for rank in stride(from: count, through: 1, by: -1) {
			let index = order[rank - 1]
			smallestSoFar = min(smallestSoFar, pValues[index] * Double(count) / Double(rank))
			adjusted[index] = min(1, smallestSoFar)
		}
		return adjusted
	}

	/// Regularized incomplete beta function, by the continued fraction in Numerical Recipes (§6.4).
	static func regularizedIncompleteBeta(x: Double, a: Double, b: Double) -> Double {
		if x <= 0 { return 0 }
		if x >= 1 { return 1 }
		let logFront = lgamma(a + b) - lgamma(a) - lgamma(b) + a * log(x) + b * log(1 - x)
		if x < (a + 1) / (a + b + 2) {
			return exp(logFront) * betaContinuedFraction(x: x, a: a, b: b) / a
		}
		return 1 - exp(logFront) * betaContinuedFraction(x: 1 - x, a: b, b: a) / b
	}

	private static func betaContinuedFraction(x: Double, a: Double, b: Double) -> Double {
		let tiny = 1e-300, tolerance = 1e-15
		var c = 1.0
		var d = 1 - (a + b) * x / (a + 1)
		if abs(d) < tiny { d = tiny }
		d = 1 / d
		var result = d
		for m in 1 ... 300 {
			let step = Double(m)
			var numerator = step * (b - step) * x / ((a + 2 * step - 1) * (a + 2 * step))
			d = 1 + numerator * d; if abs(d) < tiny { d = tiny }
			c = 1 + numerator / c; if abs(c) < tiny { c = tiny }
			d = 1 / d
			result *= d * c
			numerator = -(a + step) * (a + b + step) * x / ((a + 2 * step) * (a + 2 * step + 1))
			d = 1 + numerator * d; if abs(d) < tiny { d = tiny }
			c = 1 + numerator / c; if abs(c) < tiny { c = tiny }
			d = 1 / d
			let delta = d * c
			result *= delta
			if abs(delta - 1) < tolerance { break }
		}
		return result
	}
}
