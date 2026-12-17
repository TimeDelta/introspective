//
//  RecordActivityTableViewControllerFunctionalTests.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 4/11/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import UIKit
import XCTest
import Hamcrest
import SwiftyMocky
import SwiftDate
import CSV
@testable import Introspective
@testable import DataImport
@testable import DependencyInjection
@testable import Persistence
@testable import Samples
@testable import Settings

final class RecordActivityTableViewControllerFunctionalTests: FunctionalTest {

	private final var controller: RecordActivityTableViewController!

	final override func setUp() {
		super.setUp()
		Given(uiUtil, .setBackButton(for: .any, title: .any, action: .any, willReturn: UIBarButtonItem()))
		let storyboard = UIStoryboard(name: "RecordData", bundle: nil)
		controller = (storyboard.instantiateViewController(withIdentifier: "activitiesTable") as! RecordActivityTableViewController)
	}

	final override func tearDown() {
		if let controller = controller {
			NotificationCenter.default.removeObserver(controller)
			if controller.isViewLoaded {
				for cell in controller.tableView.visibleCells { cell.prepareForReuse() }
				controller.tableView.dataSource = nil
				controller.tableView.delegate = nil
			}
		}
		// Mock invocation history also owns the controller passed to setBackButton.
		uiUtil.resetMock()
		controller = nil
		super.tearDown()
	}

	// MARK: - stopAllButtonPressed()

	func testGivenMultipleActivitiesRuning_stopAllButtonPressed_stopsAllRunningActivities() {
		// given
		injected(Settings.self).setAutoIgnoreEnabled(false)
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: "1")
		let activity1a = ActivityDataTestUtil.createActivity(
			definition: definition1,
			startDate: Date() - 1.hours,
			endDate: nil)
		let activity1b = ActivityDataTestUtil.createActivity(
			definition: definition1,
			startDate: Date() - 1.minutes,
			endDate: nil)
		let activity2 = ActivityDataTestUtil.createActivity(name: "2", startDate: Date() - 1.hours, endDate: nil)

		// when
		controller.stopAllButtonPressed(self)

		// then
		assertThat(activity1a, isStopped())
		assertThat(activity1b, isStopped())
		assertThat(activity2, isStopped())
	}

	func testGivenAutoIgnoreEnabledWithActivityRunningLessThanMinTime_stopAllButtonPressed_deletesThatActivity() {
		// given
		injected(Settings.self).setAutoIgnoreEnabled(true)
		injected(Settings.self).setAutoIgnoreSeconds(15)
		let activity = ActivityDataTestUtil.createActivity(name: "a", startDate: Date())

		// when
		controller.stopAllButtonPressed(self)

		// then
		assertThat(activity, equivalentDoesNotExistInDatabase())
	}

	func testFilteringReorderingAndClearingSearchKeepVisibleRowsConsistent() throws {
		_ = ActivityDataTestUtil.createActivityDefinition(name: "match one", recordScreenIndex: 0)
		_ = ActivityDataTestUtil.createActivityDefinition(name: "other", recordScreenIndex: 1)
		_ = ActivityDataTestUtil.createActivityDefinition(name: "match two", recordScreenIndex: 2)
		_ = ActivityDataTestUtil.createActivityDefinition(name: "match three", recordScreenIndex: 3)
		controller.loadViewIfNeeded()
		controller.tableView.frame = CGRect(x: 0, y: 0, width: 375, height: 700)
		controller.tableView.layoutIfNeeded()
		XCTAssertEqual(controller.tableView.numberOfRows(inSection: 1), 4)
		controller.setSearchText("match")
		controller.updateSearchResults(for: UISearchController())
		controller.tableView.layoutIfNeeded()
		XCTAssertEqual(controller.tableView.numberOfRows(inSection: 1), 3)
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(0), to: inactiveCellIndex(2))
		controller.setSearchText("")
		controller.updateSearchResults(for: UISearchController())
		controller.tableView.layoutIfNeeded()
		XCTAssertEqual(controller.tableView.numberOfRows(inSection: 1), 4)
		let names = (0..<4).map { row -> String? in
			let cell = controller.tableView(controller.tableView, cellForRowAt: inactiveCellIndex(row)) as! RecordActivityDefinitionTableViewCell
			return cell.activityDefinition?.name
		}
		XCTAssertEqual(names, ["other", "match two", "match three", "match one"])
	}

	// MARK: - Reordering

	// MARK: Without running activities

	func testGivenMoveToLowerSpotWhileNotFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "definition 3", recordScreenIndex: 2)
		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(0), to: inactiveCellIndex(1))

		// then
		// note: throws "Attempted to dequeue multiple cells for the same index path" without this lines
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition2.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition1.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition3.name)
	}

	func testGivenMoveToHigherSpotWhileNotFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() {
		// given
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "definition 3", recordScreenIndex: 2)
		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(2), to: inactiveCellIndex(1))

		// then
		// note: throws "Attempted to dequeue multiple cells for the same index path" without this lines
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition1.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition3.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition2.name)
	}

	func testGivenMoveToLowerSpotWhileFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() {
		// given
		let filterString = "filter string"
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: filterString, recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "\(filterString) definition 3", recordScreenIndex: 2)
		let definition4 = ActivityDataTestUtil.createActivityDefinition(name: "definition 4 \(filterString)", recordScreenIndex: 3)
		controller.viewDidLoad()
		filterDefinitions(by: filterString)

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(0), to: inactiveCellIndex(1))

		// then
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		filterDefinitions(by: "") // reset filter string in order to check that all definitions are in correct spot
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition2.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition3.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition1.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, definition4.name)
	}

	func testGivenMoveToHigherSpotWhileFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() {
		// given
		let filterString = "filter string"
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: filterString, recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "\(filterString) definition 3", recordScreenIndex: 2)
		let definition4 = ActivityDataTestUtil.createActivityDefinition(name: "definition 4 \(filterString)", recordScreenIndex: 3)
		controller.viewDidLoad()
		filterDefinitions(by: filterString)

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(1), to: inactiveCellIndex(0))

		// then
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		filterDefinitions(by: "") // reset filter string in order to check that all definitions are in correct spot
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition3.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition1.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition2.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, definition4.name)
	}

	// MARK: With running activity

	func testGivenMoveToLowerSpotWhileActivityRunning_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "definition 3", recordScreenIndex: 2)
		let activity = ActivityDataTestUtil.createActivity(definition: definition2, startDate: Date(), endDate: nil)
		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(0), to: inactiveCellIndex(1))

		// then
		try stopActivity(activity)
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition2.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition3.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition1.name)
	}

	func testGivenMoveToHigherSpotWhileActivityRunning_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "definition 3", recordScreenIndex: 2)
		let activity = ActivityDataTestUtil.createActivity(definition: definition2, startDate: Date(), endDate: nil)
		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(1), to: inactiveCellIndex(0))

		// then
		try stopActivity(activity)
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition3.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition1.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition2.name)
	}

	// MARK: With running activity while filtering

	func testGivenMoveToLowerSpotWithWhileActivityRunningAndFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let filterString = "filter string"
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: filterString, recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "\(filterString) definition 3 (running)", recordScreenIndex: 2)
		let definition4 = ActivityDataTestUtil.createActivityDefinition(name: "definition 4 \(filterString)", recordScreenIndex: 3)
		let definition5 = ActivityDataTestUtil.createActivityDefinition(name: "definition 5 \(filterString)", recordScreenIndex: 4)
		let activity = ActivityDataTestUtil.createActivity(definition: definition3, startDate: Date(), endDate: nil)
		controller.viewDidLoad()
		filterDefinitions(by: filterString)

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(0), to: inactiveCellIndex(1))

		// then
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		try stopActivity(activity)
		filterDefinitions(by: "") // reset filter string in order to check that all definitions are in correct spot
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition2.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition3.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition4.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, definition1.name)
		XCTAssertEqual(getDefinition(atIndex: 4).name, definition5.name)
	}

	func testGivenMoveToHigherSpotWhileActivityRunningAndFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let filterString = "filter string"
		let definition1 = ActivityDataTestUtil.createActivityDefinition(name: filterString, recordScreenIndex: 0)
		let definition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)
		let definition3 = ActivityDataTestUtil.createActivityDefinition(name: "\(filterString) definition 3 (running)", recordScreenIndex: 2)
		let definition4 = ActivityDataTestUtil.createActivityDefinition(name: "definition 4 \(filterString)", recordScreenIndex: 3)
		let definition5 = ActivityDataTestUtil.createActivityDefinition(name: "definition 5 \(filterString)", recordScreenIndex: 4)
		let activity = ActivityDataTestUtil.createActivity(definition: definition3, startDate: Date(), endDate: nil)
		controller.viewDidLoad()
		filterDefinitions(by: filterString)

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(1), to: inactiveCellIndex(0))

		// then
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		try stopActivity(activity)
		filterDefinitions(by: "") // reset filter string in order to check that all definitions are in correct spot
		XCTAssertEqual(getDefinition(atIndex: 0).name, definition4.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, definition1.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definition2.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, definition3.name)
		XCTAssertEqual(getDefinition(atIndex: 4).name, definition5.name)
	}

	// MARK: Imported definitions

	func testGivenMoveToLowerSpotWithImportedDefinitionsWhileNotFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let existingDefinition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let existingDefinition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)

		let importer = try injected(ImporterFactory.self).aTrackerActivityImporter() as! ATrackerActivityImporterImpl
		let importedName1 = "imported definition 1"
		let importedName2 = "imported definition 2"
		setUpActivityImportFileContents([importedName1, importedName2])
		try importer.importData(from: URL(fileURLWithPath: "/"))

		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(0), to: inactiveCellIndex(2))

		// then
		// note: throws "Attempted to dequeue multiple cells for the same index path" without this lines
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, existingDefinition2.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, importedName1)
		XCTAssertEqual(getDefinition(atIndex: 2).name, existingDefinition1.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, importedName2)
	}

	func testGivenMoveToHigherSpotImportedDefinitionsWhileNotFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let existingDefinition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let existingDefinition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)

		let importer = try injected(ImporterFactory.self).aTrackerActivityImporter() as! ATrackerActivityImporterImpl
		let importedName1 = "imported definition 1"
		let importedName2 = "imported definition 2"
		setUpActivityImportFileContents([importedName1, importedName2])
		try importer.importData(from: URL(fileURLWithPath: "/"))

		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(2), to: inactiveCellIndex(0))

		// then
		// note: throws "Attempted to dequeue multiple cells for the same index path" without this lines
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, importedName1)
		XCTAssertEqual(getDefinition(atIndex: 1).name, existingDefinition1.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, existingDefinition2.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, importedName2)
	}

	func testGivenMoveToLowerSpotWithImportedDefinitionsWhileFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let filterString = "filter string"

		let existingDefinition1 = ActivityDataTestUtil.createActivityDefinition(name: filterString, recordScreenIndex: 0)
		let existingDefinition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)

		let importer = try injected(ImporterFactory.self).aTrackerActivityImporter() as! ATrackerActivityImporterImpl
		let importedName1 = "imported definition 1 \(filterString)"
		let importedName2 = "\(filterString) imported definition 2"
		setUpActivityImportFileContents([importedName1, importedName2])
		try importer.importData(from: URL(fileURLWithPath: "/"))

		controller.viewDidLoad()
		filterDefinitions(by: filterString)

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(0), to: inactiveCellIndex(2))

		// then
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		filterDefinitions(by: "") // reset filter string in order to check that all definitions are in correct spot
		XCTAssertEqual(getDefinition(atIndex: 0).name, existingDefinition2.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, importedName1)
		XCTAssertEqual(getDefinition(atIndex: 2).name, importedName2)
		XCTAssertEqual(getDefinition(atIndex: 3).name, existingDefinition1.name)
	}

	func testGivenMoveToHigherSpotWithImportedDefinitionsWhileFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let filterString = "filter string"

		let existingDefinition1 = ActivityDataTestUtil.createActivityDefinition(name: filterString, recordScreenIndex: 0)
		let existingDefinition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)

		let importer = try injected(ImporterFactory.self).aTrackerActivityImporter() as! ATrackerActivityImporterImpl
		let importedName1 = "imported definition 1 \(filterString)"
		let importedName2 = "\(filterString) imported definition 2"
		setUpActivityImportFileContents([importedName1, importedName2])
		try importer.importData(from: URL(fileURLWithPath: "/"))

		controller.viewDidLoad()
		filterDefinitions(by: filterString)

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(2), to: inactiveCellIndex(0))

		// then
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		filterDefinitions(by: "") // reset filter string in order to check that all definitions are in correct spot
		XCTAssertEqual(getDefinition(atIndex: 0).name, importedName2)
		XCTAssertEqual(getDefinition(atIndex: 1).name, existingDefinition1.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, existingDefinition2.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, importedName1)
	}

	func testGivenMoveToLowerSpotWithNonImportedDefinitionCreatedWhileImportingAndNotFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let existingDefinition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let existingDefinition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)

		let importer = try injected(ImporterFactory.self).aTrackerActivityImporter() as! ATrackerActivityImporterImpl
		importer.pauseOnRecord = 2

		let importedName1 = "imported definition 1"
		let importedName2 = "imported definition 2"
		setUpActivityImportFileContents([importedName1, importedName2])
		try importer.importData(from: URL(fileURLWithPath: "/"))

		let definitionCreatedDuringImport1 = ActivityDataTestUtil.createActivityDefinition(
			name: "definition 1 created during import",
			recordScreenIndex: 2)
		let definitionCreatedDuringImport2 = ActivityDataTestUtil.createActivityDefinition(
			name: "definition 2 created during import",
			recordScreenIndex: 3)

		try importer.resume()

		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(2), to: inactiveCellIndex(4))

		// then
		// note: throws "Attempted to dequeue multiple cells for the same index path" without this lines
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until after the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, existingDefinition1.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, existingDefinition2.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, definitionCreatedDuringImport2.name)
		XCTAssertEqual(getDefinition(atIndex: 3).name, importedName1)
		XCTAssertEqual(getDefinition(atIndex: 4).name, definitionCreatedDuringImport1.name)
		XCTAssertEqual(getDefinition(atIndex: 5).name, importedName2)
	}

	func testGivenMoveToHigherSpotWithNonImportedDefinitionCreatedWhileImportingAndNotFiltering_tableViewMoveRowAtTo_correctlyReordersDefinitions() throws {
		// given
		let existingDefinition1 = ActivityDataTestUtil.createActivityDefinition(name: "definition 1", recordScreenIndex: 0)
		let existingDefinition2 = ActivityDataTestUtil.createActivityDefinition(name: "definition 2", recordScreenIndex: 1)

		let importer = try injected(ImporterFactory.self).aTrackerActivityImporter() as! ATrackerActivityImporterImpl
		importer.pauseOnRecord = 2

		let importedName1 = "imported definition 1"
		let importedName2 = "imported definition 2"
		setUpActivityImportFileContents([importedName1, importedName2])
		try importer.importData(from: URL(fileURLWithPath: "/"))

		let definitionCreatedDuringImport1 = ActivityDataTestUtil.createActivityDefinition(
			name: "definition 1 created during import",
			recordScreenIndex: 2)
		let definitionCreatedDuringImport2 = ActivityDataTestUtil.createActivityDefinition(
			name: "definition 2 created during import",
			recordScreenIndex: 3)

		try importer.resume()

		controller.viewDidLoad()

		// when
		controller.tableView(controller.tableView, moveRowAt: inactiveCellIndex(4), to: inactiveCellIndex(2))

		// then
		// note: throws "Attempted to dequeue multiple cells for the same index path" without this lines
		controller.viewDidLoad()
		// note: recordScreenIndex appears to not be updated in the CoreData stack until Fafter the calling thread is done
		//       and cannot use asynchronous asserts
		XCTAssertEqual(getDefinition(atIndex: 0).name, existingDefinition1.name)
		XCTAssertEqual(getDefinition(atIndex: 1).name, existingDefinition2.name)
		XCTAssertEqual(getDefinition(atIndex: 2).name, importedName1)
		XCTAssertEqual(getDefinition(atIndex: 3).name, definitionCreatedDuringImport1.name)
		XCTAssertEqual(getDefinition(atIndex: 4).name, definitionCreatedDuringImport2.name)
		XCTAssertEqual(getDefinition(atIndex: 5).name, importedName2)
	}

	// MARK: - Helper Functions

	private final func getDefinition(atIndex index: Int) -> ActivityDefinition {
		let cell = controller.tableView(controller.tableView, cellForRowAt: IndexPath(row: index, section: 1)) as! RecordActivityDefinitionTableViewCell
		return cell.activityDefinition
	}

	private final func filterDefinitions(by filterString: String) {
		controller.setSearchText(filterString)
		controller.updateSearchResults(for: UISearchController())
	}

	private final func inactiveCellIndex(_ i: Int) -> IndexPath {
		return IndexPath(row: i, section: 1)
	}

	private final func setUpActivityImportFileContents(_ activityNames: [String]) {
		var input = "Task name, Task description, Start time, End time, TimeDuration,TimeDuration in hours, Note, Tag"
		for name in activityNames {
			input += "\n\"\(name)\",\"\",\"2018-02-07 21:17\",\"2018-02-07 23:14\",\"00:41:50\",0.6973508,\"\",\"\""
		}
		Given(ioUtil, .csvReader(
			url: .any,
			hasHeaderRow: .value(true),
			willReturn: try! CSVReader(string: input, hasHeaderRow: true)))
		Given(ioUtil, .contentsOf(.any, willReturn: input))
	}

	private final func stopActivity(_ activity: Activity) throws {
		let transaction = injected(Database.self).transaction()
		let transactionActivity = try transaction.pull(savedObject: activity)
		transactionActivity.end = Date()
		try transaction.commit()
	}
}
