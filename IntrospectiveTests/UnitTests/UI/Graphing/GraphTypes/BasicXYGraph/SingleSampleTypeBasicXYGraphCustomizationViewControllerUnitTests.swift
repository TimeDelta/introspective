//
//  SingleSampleTypeBasicXYGraphCustomizationViewControllerUnitTests.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/31/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import UIKit
import XCTest
import Hamcrest

@testable import Introspective
@testable import Attributes
@testable import Common
@testable import Queries
@testable import SampleGroupers
@testable import SampleGroupInformation
@testable import Samples

final class SingleSampleTypeBasicXYGraphCustomizationViewControllerUnitTests: UnitTest {

	private final let sampleTypes: [Sample.Type] = [Activity.self, HeartRate.self]

	private final var sampleTypePicker: UIPickerView!
	private final var clearSeriesGrouperButton: UIButton!
	private final var chooseSeriesGrouperButton: UIButton!
	private final var clearPointGrouperButton: UIButton!
	private final var choosePointGrouperButton: UIButton!
	private final var queryButton: UIButton!
	private final var xAxisButton: UIButton!
	private final var yAxisButton: UIButton!
	private final var showGraphButton: UIButton!
	private final var clearQueryButton: UIButton!

	private final var controller: SingleSampleTypeBasicXYGraphCustomizationViewController!

	override func setUp() {
		super.setUp()

		sampleTypePicker = UIPickerView()
		clearSeriesGrouperButton = UIButton()
		chooseSeriesGrouperButton = UIButton()
		clearPointGrouperButton = UIButton()
		choosePointGrouperButton = UIButton()
		queryButton = UIButton()
		xAxisButton = UIButton()
		yAxisButton = UIButton()
		showGraphButton = UIButton()
		clearQueryButton = UIButton()

		fakeSampleFactory.allTypesToReturn = sampleTypes

		let storyboard = UIStoryboard(name: "BasicXYGraph", bundle: nil)
		controller = (storyboard.instantiateViewController(withIdentifier: "singleSampleTypeSetup") as! SingleSampleTypeBasicXYGraphCustomizationViewController)

		controller.sampleTypePicker = sampleTypePicker
		controller.clearSeriesGrouperButton = clearSeriesGrouperButton
		controller.chooseSeriesGrouperButton = chooseSeriesGrouperButton
		controller.clearPointGrouperButton = clearPointGrouperButton
		controller.choosePointGrouperButton = choosePointGrouperButton
		controller.queryButton = queryButton
		controller.xAxisButton = xAxisButton
		controller.yAxisButton = yAxisButton
		controller.showGraphButton = showGraphButton
		controller.clearQueryButton = clearQueryButton

		controller.viewDidLoad()
	}

	override func tearDown() {
		if let controller = controller {
			NotificationCenter.default.removeObserver(controller)
		}
		controller = nil
		super.tearDown()
	}

	// MARK: - viewDidLoad()

	func test_viewDidLoad_setsInitialShowGraphButtonStateToDisabled() {
		// given
		showGraphButton.isEnabled = true

		// when
		controller.viewDidLoad()

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	// MARK: - chooseSeriesGroupingButtonPressed()

	func test_chooseSeriesGroupingButtonPressed_setsCorrectSampleTypeOnPresentedController() {
		// given
		let presentedController = mockGroupingChooserTableViewController()

		// when
		controller.chooseSeriesGroupingButtonPressed(chooseSeriesGrouperButton as Any)

		// then
		assertThat(presentedController.sampleType, equals(sampleTypes[0]))
	}

	func testGivenSeriesGrouperAndPointGrouperSelected_chooseSeriesGroupingButtonPressed_setsCopyOfCorrectGrouperOnPresentedController() {
		// given
		let seriesGrouper = mockSampleGrouper(debugDescription: "series")
		seriesGrouper.stubEqualTo(false)
		let seriesGrouperCopy = mockSampleGrouper(debugDescription: "series copy")
		seriesGrouper.copyToReturn = seriesGrouperCopy
		setSeriesGrouper(seriesGrouper)

		let pointGrouper = mockSampleGrouper(debugDescription: "point")
		pointGrouper.stubEqualTo(false)
		setPointGrouper(pointGrouper)

		let presentedController = mockGroupingChooserTableViewController()

		// when
		controller.chooseSeriesGroupingButtonPressed(chooseSeriesGrouperButton as Any)

		// then
		assertThat(presentedController.currentGrouper, sameObject(seriesGrouperCopy))
	}

	func test_chooseSeriesGroupingButtonPressed_setsCorrectTitleForPresentedController() {
		// given
		let presentedController = mockGroupingChooserTableViewController()

		// when
		controller.chooseSeriesGroupingButtonPressed(chooseSeriesGrouperButton as Any)

		// then
		assertThat(presentedController.title, equalTo("Series Grouping"))
	}

	// MARK: - clearSeriesGroupingButtonPressed()

	func test_clearSeriesGroupingButtonPressed_setsSeriesGrouperToNil() {
		// given
		setSeriesGrouper(mockSampleGrouper())

		// when
		controller.clearSeriesGroupingButtonPressed(clearSeriesGrouperButton as Any)

		// then
		let presentedController = mockGroupingChooserTableViewController()
		controller.chooseSeriesGroupingButtonPressed(chooseSeriesGrouperButton as Any)
		XCTAssertTrue(presentedController.currentGrouperSetValues.contains { $0 == nil })
	}

	// MARK: - choosePointGroupingButtonPressed()

	func test_choosePointGroupingButtonPressed_setsCorrectSampleTypeOnPresentedController() {
		// given
		let presentedController = mockGroupingChooserTableViewController()

		// when
		controller.choosePointGroupingButtonPressed(chooseSeriesGrouperButton as Any)

		// then
		assertThat(presentedController.sampleType, equals(sampleTypes[0]))
	}

	func testGivenSeriesGrouperAndPointGrouperSelected_choosePointGroupingButtonPressed_setsCopyOfCorrectGrouperOnPresentedController() {
		// given
		let seriesGrouper = mockSampleGrouper()
		seriesGrouper.stubEqualTo(false)
		setSeriesGrouper(seriesGrouper)

		let pointGrouper = mockSampleGrouper()
		pointGrouper.stubEqualTo(false)
		setPointGrouper(pointGrouper)
		let pointGrouperCopy = mockSampleGrouper()
		pointGrouper.copyToReturn = pointGrouperCopy

		let presentedController = mockGroupingChooserTableViewController()

		// when
		controller.choosePointGroupingButtonPressed(chooseSeriesGrouperButton as Any)

		// then
		assertThat(presentedController.currentGrouper, sameObject(pointGrouperCopy))
	}

	func test_choosePointGroupingButtonPressed_setsCorrectTitleForPresentedController() {
		// given
		let presentedController = mockGroupingChooserTableViewController()

		// when
		controller.choosePointGroupingButtonPressed(chooseSeriesGrouperButton as Any)

		// then
		assertThat(presentedController.title, equalTo("Point Grouping"))
	}

	// MARK: - clearPointGroupingButtonPressed()

	func test_clearPointGroupingButtonPressed_setsPointGrouperToNil() {
		// given
		setPointGrouper(mockSampleGrouper())

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		let presentedController = mockGroupingChooserTableViewController()
		controller.choosePointGroupingButtonPressed(choosePointGrouperButton as Any)
		XCTAssertTrue(presentedController.currentGrouperSetValues.contains { $0 == nil })
	}

	// MARK: - clearQueryButtonPressed()

	func test_clearQueryButtonPressed_setsQueryToNil() {
		// given
		setQuery(FakeQuery())
		let presentedController = mockQueryViewController()

		// when
		controller.clearQueryButtonPressed(clearQueryButton as Any)

		// then
		controller.chooseQueryButtonPressed(queryButton as Any)
		XCTAssertTrue(presentedController.initialQuerySetValues.contains { $0 == nil })
	}

	// MARK: - chooseQueryButtonPressed()

	func test_chooseQueryButtonPressed_setsFinishedButtonTitleOnPresentedControllerToUseQuery() {
		// given
		let presentedController = mockQueryViewController()

		// when
		controller.chooseQueryButtonPressed(queryButton as Any)

		// then
		assertThat(presentedController.finishedButtonTitle, equalTo("Use Query"))
	}

	func test_chooseQueryButtonPressed_setsTopmostSampleTypeOnPresentedControllerToCurrentSampleType() {
		// given
		let presentedController = mockQueryViewController()

		// when
		controller.chooseQueryButtonPressed(queryButton as Any)

		// then
		assertThat(presentedController.topmostSampleType, equals(sampleTypes[0]))
	}

	func test_chooseQueryButtonPressed_setsFinishedButtonNotificationOnPresentedControllerToQueryChanged() {
		// given
		let presentedController = mockQueryViewController()

		// when
		controller.chooseQueryButtonPressed(queryButton as Any)

		// then
		assertThat(presentedController.finishedButtonNotification, equalTo(.queryChanged))
	}

	// MARK: - editXAxis()

	func testGivenXAxisSet_editXAxis_setsSelectedAttributeOnPresentedController() {
		// given
		let presentedController = mockXAxisSetupController()
		let expectedAttribute = TextAttribute(id: 0, name: "f")
		setXAxis(expectedAttribute)

		// when
		controller.editXAxis(xAxisButton as Any)

		// then
		assertThat(presentedController.selectedAttribute, equals(expectedAttribute))
	}

	func testGivenXAxisSet_editXAxis_setsSelectedInformationOnPresentedController() {
		// given
		let presentedController = mockXAxisSetupController()
		let expectedInformation = AverageInformation(TextAttribute(id: 0, name: ""))
		setXAxis(expectedInformation)

		// when
		controller.editXAxis(xAxisButton as Any)

		// then
		assertThat(presentedController.selectedInformation, equals(expectedInformation))
	}

	func testGivenPointGrouperNotNil_editXAxis_setsGroupedToTrueOnPresentedController() {
		// given
		setPointGrouper(mockSampleGrouper())
		let presentedController = mockXAxisSetupController()

		// when
		controller.editXAxis(xAxisButton as Any)

		// then
		XCTAssert(presentedController.grouped)
	}

	func testGivenPointGrouperIsNil_editXAxis_setsGroupedToFalseOnPresentedController() {
		// given
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)
		let presentedController = mockXAxisSetupController()

		// when
		controller.editXAxis(xAxisButton as Any)

		// then
		XCTAssertFalse(presentedController.grouped)
	}

	func testGivenUsePointGroupValueForXAxis_editXAxis_setsUsePointGroupValueOnPresentedController() {
		// given
		setPointGrouper(mockSampleGrouper())
		setXAxis(usePointGroupValue: true)
		let presentedController = mockXAxisSetupController()

		// when
		controller.editXAxis(xAxisButton as Any)

		// then
		XCTAssert(presentedController.usePointGroupValue)
	}

	func test_editXAxis_setsNotificationToSendToXAxisInformationChanged() {
		// given
		let presentedController = mockXAxisSetupController()

		// when
		controller.editXAxis(xAxisButton as Any)

		// then
		assertThat(presentedController.notificationToSendWhenFinished, equalTo(.xAxisInformationChanged))
	}

	// MARK: - editYAxis()

	func testGivenPointGrouperNotSet_editYAxis_setsOnlyGraphableAttributesOnPresentedController() {
		// given
		let graphableAttributes = sampleTypes[0].attributes.filter{ $0 is GraphableAttribute }
		let presentedController = mockChooseAttributesToGraphController()

		// when
		controller.editYAxis(yAxisButton as Any)

		// then
		assertThat(
			presentedController.allowedAttributes,
			arrayHasExactly(graphableAttributes, areEqual: { $0.equalTo($1) }))
	}

	func testGivenPointGrouperNotSetAndYAxisSet_editYAxis_setsSelectedAttributesOnPresentedController() {
		// given
		let attributes = [
			HeartRate.heartRate,
			Weight.weight,
		]
		setYAxis(attributes)
		let presentedController = mockChooseAttributesToGraphController()

		// when
		controller.editYAxis(yAxisButton as Any)

		// then
		assertThat(presentedController.selectedAttributes, arrayHasExactly(attributes, areEqual: { $0.equalTo($1) }))
	}

	func testGivenPointGrouperNotSet_editYAxis_setsNotificationToSendToYAxisInformationChangedOnPresentedController() {
		// given
		let presentedController = mockChooseAttributesToGraphController()

		// when
		controller.editYAxis(yAxisButton as Any)

		// then
		assertThat(presentedController.notificationToSendWhenFinished, equalTo(.yAxisInformationChanged))
	}

	func testGivenPointGrouperSet_editYAxis_setsLimitToNumericInformationToTrue() {
		// given
		setPointGrouper(mockSampleGrouper())
		let presentedController = mockChooseInformationToGraphViewController()

		// when
		controller.editYAxis(yAxisButton as Any)

		// then
		XCTAssert(presentedController.limitToNumericInformation)
	}

	func testGivenPointGrouperSetAndYAxisSet_editYAxis_setsChosenInformationOnPresentedController() {
		// given
		setPointGrouper(mockSampleGrouper())
		let information: [SampleGroupInformation] = [
			AverageInformation(HeartRate.heartRate),
			SumInformation(Weight.weight),
		]
		setYAxis(information)
		let presentedController = mockChooseInformationToGraphViewController()

		// when
		controller.editYAxis(yAxisButton as Any)

		// then
		assertThat(presentedController.chosenInformation, arrayHasExactly(information, areEqual: { $0.equalTo($1) }))
	}

	func testGivenPointGrouperSet_editYAxis_setsNotificationToSendToYAxisInformationChangedOnPresentedController() {
		// given
		setPointGrouper(mockSampleGrouper())
		let presentedController = mockChooseInformationToGraphViewController()

		// when
		controller.editYAxis(yAxisButton as Any)

		// then
		assertThat(presentedController.notificationToSendWhenFinished, equalTo(.yAxisInformationChanged))
	}

	// MARK: - querySet()

	func testGivenQuerySetToNil_querySet_setsCorrectTitleForQueryButton() {
		// given
		setQuery(FakeQuery())

		// when
		controller.clearQueryButtonPressed(clearQueryButton as Any)

		// then
		assertThat(queryButton, hasTitle("Choose query (optional)"))
	}

	func testGivenQuerySetToNil_querySet_disablesAndHidesClearQueryButton() {
		// given
		setQuery(FakeQuery())

		// when
		controller.clearQueryButtonPressed(clearQueryButton as Any)

		// then
		assertCalls(fakeUiUtil.setButtonCalls.filter { call in isSameObject(call.button, clearQueryButton) && call.enabled == false && call.hidden == true })
	}

	func testGivenQuerySetToNonNilValue_querySet_setsCorrectTitleForQueryButton() {
		// when
		setQuery(FakeQuery())

		// then
		assertThat(queryButton, hasTitle("Query chosen (click to change)"))
	}

	func testGivenQuerySetToNonNilValue_querySet_enablesAndShowsClearQueryButton() {
		// when
		setQuery(FakeQuery())

		// then
		assertCalls(fakeUiUtil.setButtonCalls.filter { call in isSameObject(call.button, clearQueryButton) && call.enabled == true && call.hidden == false })
	}

	func test_querySet_setsQueryButtonAccessibilityValueToQueryButtonTitle() {
		// when
		setQuery(FakeQuery())

		// then
		assertThat(queryButton, hasAccessibilityValue(queryButton.currentTitle))
	}

	// MARK: - xAxisSet()

	func testGivenXAxisSetToNilAndUsePointGroupValueTrue_xAxisSet_setsCorrectTitleForXAxisButton() {
		// given
		setPointGrouper(mockSampleGrouper())

		// when
		setXAxis(usePointGroupValue: true)

		// then
		assertThat(xAxisButton, hasTitle("X-Axis: Use point group value"))
	}

	func testGivenXAxisSetToNilAndNoPointGrouper_xAxisSet_setsCorrectTitleForXAxisButton() {
		// when
		setXAxis(usePointGroupValue: true)

		// then
		assertThat(xAxisButton, hasTitle("Choose x-axis information"))
	}

	func testGivenXAxisSetToNilAndUsePointGroupValueFalse_xAxisSet_setsCorrectTitleForXAxisButton() {
		// when
		setXAxis(usePointGroupValue: false)

		// then
		assertThat(xAxisButton, hasTitle("Choose x-axis information"))
	}

	func testGivenUseAttributeForXAxis_xAxisSet_setsCorrectTitleForXAxisButton() {
		// given
		let attribute = TextAttribute(id: 0, name: "fhjidso")

		// when
		setXAxis(attribute)

		// then
		assertThat(xAxisButton, hasTitle("X-Axis: " + attribute.name.localizedLowercase))
	}

	func testGivenUseInformationForXAxis_xAxisSet_setsCorrectTitleForXAxisButton() {
		// given
		let information = AverageInformation(HeartRate.heartRate)

		// when
		setXAxis(information)

		// then
		assertThat(xAxisButton, hasTitle("X-Axis: " + information.description.localizedLowercase))
	}

	func test_xAxisSet_setsXAxisAccessibilityValueToTitle() {
		// when
		setXAxis(usePointGroupValue: true)

		// then
		assertThat(xAxisButton, hasAccessibilityValue(xAxisButton.currentTitle))
	}

	// MARK: - yAxisSet()

	func testGivenYAxisSetToNil_yAxisSet_setsCorrectTitleForYAxisButton() {
		// given
		setPointGrouper(mockSampleGrouper())

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		assertThat(yAxisButton, hasTitle("Choose y-axis information"))
	}

	func testGivenMultipleAttributesForYAxis_yAxisSet_setsYAxisButtonTitleToIncludeAllAttributeNames() {
		// given
		let attributes: [Attribute] = [
			TextAttribute(id: 0, name: "gjnreoq;"),
			DoubleAttribute(id: 0, name: "fdsjkl"),
			DurationAttribute(id: 0, name: "fggregeqmkp"),
		]

		// when
		setYAxis(attributes)

		// then
		for attribute in attributes {
			assertThat(yAxisButton, hasTitle(containsString(attribute.name.localizedLowercase)))
		}
	}

	func test_yAxisSet_setsXAxisAccessibilityValueToTitle() {
		// when
		setYAxis([TextAttribute(id: 0, name: "")])

		// then
		assertThat(yAxisButton, hasAccessibilityValue(yAxisButton.currentTitle))
	}

	// MARK: - seriesGrouperSet()

	func testGivenSeriesGrouperSetToNonNilValue_seriesGrouperSet_enablesAndShowsClearSeriesGrouperButton() {
		// when
		setSeriesGrouper(mockSampleGrouper())

		// then
		assertCalls(fakeUiUtil.setButtonCalls.filter { call in isSameObject(call.button, clearSeriesGrouperButton) && call.enabled == true && call.hidden == false })
	}

	func testGivenSeriesGrouperSetToNonNilValue_seriesGrouperSet_setsCorrectTitleForChooseSeriesGrouperButton() {
		// when
		setSeriesGrouper(mockSampleGrouper())

		// then
		assertThat(chooseSeriesGrouperButton, hasTitle("Series grouping chosen"))
	}

	func testGivenSeriesGrouperSetToNil_seriesGrouperSet_disablesAndHidesClearSeriesGrouperButton() {
		// given
		setSeriesGrouper(mockSampleGrouper())
		mockGroupingChooserTableViewController()

		// when
		controller.clearSeriesGroupingButtonPressed(clearSeriesGrouperButton as Any)

		// then
		assertCalls(fakeUiUtil.setButtonCalls.filter { call in isSameObject(call.button, clearSeriesGrouperButton) && call.enabled == false && call.hidden == true })
	}

	func testGivenSeriesGrouperSetToNil_seriesGrouperSet_setsCorrectTitleForChooseSeriesGrouperButton() {
		// given
		setSeriesGrouper(mockSampleGrouper())
		mockGroupingChooserTableViewController()

		// when
		controller.clearSeriesGroupingButtonPressed(clearSeriesGrouperButton as Any)

		// then
		assertThat(chooseSeriesGrouperButton, hasTitle("Choose series grouping (optional)"))
	}

	// MARK: - pointGrouperSet()

	func testGivenPointGrouperSetToNonNilValue_pointGrouperSet_enablesAndShowsClearPointGrouperButton() {
		// when
		setPointGrouper(mockSampleGrouper())

		// then
		assertCalls(fakeUiUtil.setButtonCalls.filter { call in isSameObject(call.button, clearPointGrouperButton) && call.enabled == true && call.hidden == false })
	}

	func testGivenPointGrouperSetToNonNilValue_pointGrouperSet_setsCorrectTitleForChoosePointGrouperButton() {
		// when
		setPointGrouper(mockSampleGrouper())

		// then
		assertThat(choosePointGrouperButton, hasTitle("Point grouping chosen"))
	}

	func testGivenPointGrouperSetToNonNilValueFromNil_pointGrouperSet_clearsXAxis() {
		// given
		setXAxis(TextAttribute(id: 0, name: "a"))

		// when
		setPointGrouper(mockSampleGrouper())

		// then
		let presentedController = mockXAxisSetupController()
		controller.editXAxis(xAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributeSetValues.contains { $0 == nil })
		XCTAssertTrue(presentedController.selectedInformationSetValues.contains { $0 == nil })
	}

	func testGivenPointGrouperSetToNonNilValueFromNil_pointGrouperSet_clearsYAxis() {
		// given
		setYAxis([TextAttribute(id: 0, name: "a")])

		// when
		setPointGrouper(mockSampleGrouper())

		// then
		let presentedController = mockChooseInformationToGraphViewController()
		controller.editYAxis(yAxisButton as Any)
		XCTAssertTrue(presentedController.chosenInformationSetValues.isEmpty)
	}

	func testGivenPointGrouperSetToNonNilValueFromNonNilValue_pointGrouperSet_doesNotClearXAxis() {
		// given
		let pointGrouper = mockSampleGrouper(debugDescription: "point")
		pointGrouper.stubEqualTo(false)
		pointGrouper.copyToReturn = pointGrouper
		setPointGrouper(pointGrouper)
		setXAxis(TextAttribute(id: 0, name: "a"))

		// when
		setPointGrouper(mockSampleGrouper())

		// then
		let presentedController = mockXAxisSetupController()
		controller.editXAxis(xAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributeSetValues.contains { $0 != nil })
	}

	func testGivenPointGrouperSetToNonNilValueFromNonNilValue_pointGrouperSet_doesNotClearYAxis() {
		// given
		let pointGrouper = mockSampleGrouper(debugDescription: "point")
		pointGrouper.stubEqualTo(false)
		pointGrouper.copyToReturn = pointGrouper
		setPointGrouper(pointGrouper)
		let yAxis = [AverageInformation(TextAttribute(id: 0, name: "a"))]
		setYAxis(yAxis)

		// when
		setPointGrouper(mockSampleGrouper())

		// then
		let presentedController = mockChooseInformationToGraphViewController()
		controller.editYAxis(yAxisButton as Any)
		XCTAssertTrue(presentedController.chosenInformationSetValues.contains { $0.elementsEqual(yAxis, by: { $0.equalTo($1) }) })
	}

	func testGivenPointGrouperSetToNil_pointGrouperSet_disablesAndHidesClearPointGrouperButton() {
		// given
		let pointGrouper = mockSampleGrouper(debugDescription: "point")
		pointGrouper.stubEqualTo(false)
		setPointGrouper(pointGrouper)

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		assertCalls(fakeUiUtil.setButtonCalls.filter { call in isSameObject(call.button, clearPointGrouperButton) && call.enabled == false && call.hidden == true })
	}

	func testGivenPointGrouperSetToNil_pointGrouperSet_setsCorrectTitleForChoosePointGrouperButton() {
		// given
		let pointGrouper = mockSampleGrouper(debugDescription: "point")
		pointGrouper.stubEqualTo(false)
		setPointGrouper(pointGrouper)

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		assertThat(choosePointGrouperButton, hasTitle("Choose point grouping (optional)"))
	}

	func testGivenPointGrouperSetToNilFromNonNilValue_pointGrouperSet_clearsXAxis() {
		// given
		setXAxis(TextAttribute(id: 0, name: "a"))
		let pointGrouper = mockSampleGrouper(debugDescription: "point")
		pointGrouper.stubEqualTo(false)
		setPointGrouper(pointGrouper)

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		let presentedController = mockXAxisSetupController()
		controller.editXAxis(xAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributeSetValues.contains { $0 == nil })
		XCTAssertTrue(presentedController.selectedInformationSetValues.contains { $0 == nil })
	}

	func testGivenPointGrouperSetToNilFromNonNilValue_pointGrouperSet_clearsYAxis() {
		// given
		setYAxis([TextAttribute(id: 0, name: "a")])
		let pointGrouper = mockSampleGrouper(debugDescription: "point")
		pointGrouper.stubEqualTo(false)
		setPointGrouper(pointGrouper)

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		let presentedController = mockChooseAttributesToGraphController()
		controller.editYAxis(yAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributesSetValues.contains { $0 == nil })
	}

	func testGivenPointGrouperSetToNilFromNil_pointGrouperSet_doesNotClearXAxis() {
		// given
		setXAxis(TextAttribute(id: 0, name: "a"))

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		let presentedController = mockXAxisSetupController()
		controller.editXAxis(xAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributeSetValues.contains { $0 != nil })
	}

	func testGivenPointGrouperSetToNilFromNil_pointGrouperSet_doesNotClearYAxis() {
		// given
		let yAxis = [TextAttribute(id: 0, name: "a")]
		setYAxis(yAxis)

		// when
		controller.clearPointGroupingButtonPressed(clearPointGrouperButton as Any)

		// then
		let presentedController = mockChooseAttributesToGraphController()
		controller.editYAxis(yAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributesSetValues.contains { $0?.elementsEqual(yAxis, by: { $0.equalTo($1) }) ?? false })
	}

	// MARK: - showGraph()

	func testGivenQueryFails_showGraph_showsTheErrorOnTheChartItOpened() {
		// given
		let chart = mockXYChartViewController()
		let query = FakeHeartRateQuery()
		setQuery(query)
		setYAxis([TextAttribute(id: 0, name: "")])

		// when
		controller.showGraph(self)
		query.runQueryCallbacks.last?(nil, GenericError("read failed"))

		// then
		XCTAssertEqual(chart.showErrorCalls.map { $0.title }, ["Failed to run the query"])
	}

	func testGivenAnEarlierRunFinishesLast_showGraph_itsResultReachesOnlyItsOwnChart() {
		// given
		let query = FakeHeartRateQuery()
		setQuery(query)
		setYAxis([TextAttribute(id: 0, name: "")])
		let firstChart = mockXYChartViewController()
		controller.showGraph(self)
		let secondChart = mockXYChartViewController()
		controller.showGraph(self)
		XCTAssertEqual(query.runQueryCallbacks.count, 2)

		// when
		query.runQueryCallbacks[0](nil, GenericError("read failed"))

		// then
		XCTAssertEqual(firstChart.showErrorCalls.count, 1)
		XCTAssertTrue(secondChart.showErrorCalls.isEmpty)
	}

	// MARK: - updateShowGraphButtonState()

	func testGivenAllRequirementsSetWithUsePointGroupValue_updateShowGraphButtonState_enablesShowGraphButton() {
		// given
		setPointGrouper(mockSampleGrouper())
		setXAxis(usePointGroupValue: true)
		setYAxis([TextAttribute(id: 0, name: "")])

		// then
		assertThat(showGraphButton, isEnabled())
	}

	func testGivenAllRequirementsSetWithXAxisAttribute_updateShowGraphButtonState_enablesShowGraphButton() {
		// given
		setXAxis(TextAttribute(id: 0, name: ""))
		setYAxis([TextAttribute(id: 0, name: "")])

		// then
		assertThat(showGraphButton, isEnabled())
	}

	func testGivenAllRequirementsSetWithXAxisInformation_updateShowGraphButtonState_enablesShowGraphButton() {
		// given
		setXAxis(AverageInformation(DoubleAttribute(id: 0, name: "")))
		setYAxis([TextAttribute(id: 0, name: "")])

		// then
		assertThat(showGraphButton, isEnabled())
	}

	func testGivenAllRequirementsSetWithYAxisInformation_updateShowGraphButtonState_enablesShowGraphButton() {
		// given
		setXAxis(TextAttribute(id: 0, name: ""))
		setYAxis([AverageInformation(DoubleAttribute(id: 0, name: ""))])

		// then
		assertThat(showGraphButton, isEnabled())
	}

	func testGivenXAxisNotSetAndUsePointGroupValueFalse_updateShowGraphButtonState_disablesGraphButton() {
		// given
		setYAxis([TextAttribute(id: 0, name: "")])

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	func testGivenYAxisNotSet_updateShowGraphButtonState_disablesGraphButton() {
		// given
		setXAxis(TextAttribute(id: 0, name: ""))

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	// MARK: - sampleTypeSet()

	func testGivenQueryNotNilAndSampleTypeSetToDifferentValue_sampleTypeSet_setsQueryToNil() {
		// given
		setQuery(FakeQuery())

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 1, inComponent: 0)

		// then
		let presentedController = mockQueryViewController()
		controller.chooseQueryButtonPressed(queryButton as Any)
		XCTAssertTrue(presentedController.initialQuerySetValues.contains { $0 == nil })
	}

	func testGivenXAxisNotNilAndSampleTypeSetToDifferentValue_sampleTypeSet_setsXAxisToNil() {
		// given
		setXAxis(TextAttribute(id: 0, name: ""))

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 1, inComponent: 0)

		// then
		let presentedController = mockXAxisSetupController()
		controller.editXAxis(xAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributeSetValues.contains { $0 == nil })
		XCTAssertTrue(presentedController.selectedInformationSetValues.contains { $0 == nil })
	}

	func testGivenYAxisNotNilAndSampleTypeSetToDifferentValue_sampleTypeSet_setsYAxisToNil() {
		// given
		setYAxis([TextAttribute(id: 0, name: "")])

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 1, inComponent: 0)

		// then
		let presentedController = mockChooseAttributesToGraphController()
		controller.editYAxis(yAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributesSetValues.contains { $0 == nil })
	}

	func testGivenSeriesGrouperNotNilAndSampleTypeSetToDifferentValue_sampleTypeSet_setsSeriesGrouperToNil() {
		// given
		setSeriesGrouper(mockSampleGrouper())

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 1, inComponent: 0)

		// then
		let presentedController = mockGroupingChooserTableViewController()
		controller.chooseSeriesGroupingButtonPressed(chooseSeriesGrouperButton as Any)
		XCTAssertTrue(presentedController.currentGrouperSetValues.contains { $0 == nil })
	}

	func testGivenPointGrouperNotNilAndSampleTypeSetToDifferentValue_sampleTypeSet_setsPointGrouperToNil() {
		// given
		setPointGrouper(mockSampleGrouper())

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 1, inComponent: 0)

		// then
		let presentedController = mockGroupingChooserTableViewController()
		controller.choosePointGroupingButtonPressed(choosePointGrouperButton as Any)
		XCTAssertTrue(presentedController.currentGrouperSetValues.contains { $0 == nil })
	}

	func testGivenQueryNotNilAndSampleTypeSetToSameValue_sampleTypeSet_doesNotSetQueryToNil() {
		// given
		setQuery(FakeQuery())

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 0, inComponent: 0)

		// then
		let presentedController = mockQueryViewController()
		controller.chooseQueryButtonPressed(queryButton as Any)
		XCTAssertTrue(presentedController.initialQuerySetValues.contains { $0 != nil })
	}

	func testGivenXAxisNotNilAndSampleTypeSetToSameValue_sampleTypeSet_doesNotSetXAxisToNil() {
		// given
		setXAxis(TextAttribute(id: 0, name: ""))

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 0, inComponent: 0)

		// then
		let presentedController = mockXAxisSetupController()
		controller.editXAxis(xAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributeSetValues.contains { $0 != nil })
	}

	func testGivenYAxisNotNilAndSampleTypeSetToSameValue_sampleTypeSet_doesNotSetYAxisToNil() {
		// given
		setYAxis([TextAttribute(id: 0, name: "")])

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 0, inComponent: 0)

		// then
		let presentedController = mockChooseAttributesToGraphController()
		controller.editYAxis(yAxisButton as Any)
		XCTAssertTrue(presentedController.selectedAttributesSetValues.contains { $0 != nil })
	}

	func testGivenSeriesGrouperNotNilAndSampleTypeSetToSameValue_sampleTypeSet_doesNotSetSeriesGrouperToNil() {
		// given
		let grouper = mockSampleGrouper()
		grouper.copyToReturn = grouper
		setSeriesGrouper(grouper)

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 0, inComponent: 0)

		// then
		let presentedController = mockGroupingChooserTableViewController()
		controller.chooseSeriesGroupingButtonPressed(chooseSeriesGrouperButton as Any)
		XCTAssertTrue(presentedController.currentGrouperSetValues.contains { $0 != nil })
	}

	func testGivenPointGrouperNotNilAndSampleTypeSetToSameValue_sampleTypeSet_doesNotSetPointGrouperToNil() {
		// given
		let grouper = mockSampleGrouper()
		grouper.copyToReturn = grouper
		setPointGrouper(grouper)

		// when
		controller.pickerView(sampleTypePicker, didSelectRow: 0, inComponent: 0)

		// then
		let presentedController = mockGroupingChooserTableViewController()
		controller.choosePointGroupingButtonPressed(choosePointGrouperButton as Any)
		XCTAssertTrue(presentedController.currentGrouperSetValues.contains { $0 != nil })
	}

	// MARK: - Helper Functions

	private final func setSeriesGrouper(_ grouper: SampleGrouper) {
		sendGrouperEditedNotification(grouper, .seriesGrouperEdited)
	}

	private final func setPointGrouper(_ grouper: SampleGrouper) {
		sendGrouperEditedNotification(grouper, .pointGrouperEdited)
	}

	private final func sendGrouperEditedNotification(
		_ grouper: SampleGrouper,
		_ notification: NotificationName)
	{
		fakeUiUtil.stubValue(grouper, for: .sampleGrouper)
		NotificationCenter.default.post(
			name: notification.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.sampleGrouper: grouper,
			])
	}

	private final func setXAxis(_ attribute: Attribute) {
		fakeUiUtil.stubValue(attribute, for: .attribute)
		fakeUiUtil.stubValue(nil as SampleGroupInformation?, for: .information)
		fakeUiUtil.stubValue(nil as Bool?, for: .usePointGroupValue)
		NotificationCenter.default.post(
			name: NotificationName.xAxisInformationChanged.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.attribute: attribute,
			])
	}

	private final func setXAxis(_ information: SampleGroupInformation) {
		fakeUiUtil.stubValue(information, for: .information)
		fakeUiUtil.stubValue(nil as Attribute??, for: .attribute)
		fakeUiUtil.stubValue(nil as Bool?, for: .usePointGroupValue)
		NotificationCenter.default.post(
			name: NotificationName.xAxisInformationChanged.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.information: information,
			])
	}

	private final func setXAxis(usePointGroupValue: Bool) {
		fakeUiUtil.stubValue(nil as SampleGroupInformation??, for: .information)
		fakeUiUtil.stubValue(nil as Attribute??, for: .attribute)
		fakeUiUtil.stubValue(usePointGroupValue, for: .usePointGroupValue)
		NotificationCenter.default.post(
			name: NotificationName.xAxisInformationChanged.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.usePointGroupValue: usePointGroupValue,
			])
	}

	private final func setYAxis(_ attributes: [Attribute]) {
		fakeUiUtil.stubValue(attributes, for: .attributes)
		fakeUiUtil.stubValue(nil as [SampleGroupInformation]?, for: .information)
		NotificationCenter.default.post(
			name: NotificationName.yAxisInformationChanged.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.attributes: attributes,
			])
	}

	private final func setYAxis(_ information: [SampleGroupInformation]) {
		fakeUiUtil.stubValue(nil as [Attribute]?, for: .attributes)
		fakeUiUtil.stubValue(information, for: .information)
		NotificationCenter.default.post(
			name: NotificationName.yAxisInformationChanged.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.information: information,
			])
	}

	private final func setQuery(_ query: Query) {
		fakeUiUtil.stubValue(query, for: .query)
		NotificationCenter.default.post(
			name: NotificationName.queryChanged.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.query: query,
			])
	}

	private final func mockSampleGrouper(debugDescription: String = "sample grouper") -> FakeSampleGrouper {
		let grouper = FakeSampleGrouper(attributes: [])
		grouper.description = debugDescription
		grouper.stubEqualTo(false)
		grouper.stubEqualTo(true, when: { [weak grouper] in ($0 as AnyObject) === grouper })
		return grouper
	}

	// MARK: Mock Controllers

	private final func mockXYChartViewController() -> FakeBasicXYChartViewController {
		let controller = FakeBasicXYChartViewController()
		fakeUiUtil.stubController(controller, named: "BasicXYChartViewController")
		return controller
	}

	@discardableResult
	private final func mockGroupingChooserTableViewController() -> FakeGroupingChooserTableViewController {
		let controller = FakeGroupingChooserTableViewController()
		fakeUiUtil.stubController(controller, named: "chooseGrouper", from: "Util")
		return controller
	}

	@discardableResult
	private final func mockXAxisSetupController() -> FakeXAxisSetupViewController {
		let controller = FakeXAxisSetupViewController()
		fakeUiUtil.stubController(controller, named: "xAxisSetup")
		return controller
	}

	@discardableResult
	private final func mockChooseAttributesToGraphController() -> FakeChooseAttributesToGraphTableViewController {
		let controller = FakeChooseAttributesToGraphTableViewController()
		fakeUiUtil.stubController(controller, named: "chooseAttributes")
		return controller
	}

	@discardableResult
	private final func mockChooseInformationToGraphViewController() -> FakeChooseInformationToGraphTableViewController {
		let controller = FakeChooseInformationToGraphTableViewController()
		fakeUiUtil.stubController(controller, named: "chooseInformation")
		return controller
	}

	@discardableResult
	private final func mockXYChartViewController() -> FakeBasicXYChartViewController {
		let controller = FakeBasicXYChartViewController()
		fakeUiUtil.stubController(controller, named: "BasicXYChartViewController")
		return controller
	}

	@discardableResult
	private final func mockQueryViewController() -> FakeQueryViewController {
		let controller = FakeQueryViewController()
		fakeUiUtil.stubController(controller, named: "queryView", from: "Query")
		return controller
	}
}
