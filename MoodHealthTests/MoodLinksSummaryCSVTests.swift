//
//  MoodLinksSummaryCSVTests.swift
//  MoodHealthTests
//
//  Covers the CSV of every Mood Links result shared from the Mood Links screen.
//

import XCTest
import Common

final class MoodLinksSummaryCSVTests: XCTestCase {
	private func link(_ name: String, kind: MoodAssociationFactorKind, lag: MoodAssociationLag, correlation: Double)
		-> MoodAssociation {
		MoodAssociation(factor: MoodAssociationFactor(id: name, name: name, kind: kind), lag: lag, pairedDayCount: 30,
			effectiveDayCount: 27.5, correlation: correlation, confidenceInterval: -0.125 ... 0.75, pValue: 0.0123456789,
			adjustedPValue: 0.05)
	}

	func testEachLinkIsOneRowUnderAHeader() {
		let csv = [link("Walk", kind: .activityMinutes, lag: .sameDay, correlation: 0.5),
			link("Sleep", kind: .sleepHours, lag: .nextDay, correlation: -0.25)].csv()

		XCTAssertEqual(csv, """
			Factor,Kind,Lag,Paired days,Effective days,Correlation,Interval low,Interval high,p,Adjusted p
			Walk,Activity minutes,Same day,30,27.5,0.5,-0.125,0.75,0.012346,0.05
			Sleep,Sleep hours,Next day,30,27.5,-0.25,-0.125,0.75,0.012346,0.05

			""")
	}

	func testNamesWithCommasOrQuotesAreQuoted() {
		let csv = [link("Read, \"slowly\"", kind: .activityMinutes, lag: .sameDay, correlation: 0.1)].csv()

		XCTAssertTrue(csv.contains("\n\"Read, \"\"slowly\"\"\",Activity minutes,"))
	}

	func testNoLinksGivesOnlyTheHeader() {
		XCTAssertEqual([MoodAssociation]().csv(),
			"Factor,Kind,Lag,Paired days,Effective days,Correlation,Interval low,Interval high,p,Adjusted p\n")
	}

	func testFileNameSaysWhichWindow() {
		XCTAssertEqual(MoodAssociationsViewController.csvFileName(days: 180), "Mood Links, last 180 days.csv")
	}
}
