//
//  MultipleSampleTypeBasicXYGraphCustomizationViewControllerUnitTests.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/21/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import UIKit
import XCTest
import Hamcrest
import Presentr

@testable import Introspective
@testable import Common
@testable import Queries
@testable import SampleGroupers
@testable import SampleGroupInformation
@testable import Samples

final class MultipleSampleTypeBasicXYGraphCustomizationViewControllerUnitTests: UnitTest {

	private final var chooseXAxisSampleTypeButton: UIButton!
	private final var clearXAxisQueryButton: UIButton!
	private final var chooseXAxisQueryButton: UIButton!
	private final var chooseXAxisInformationButton: UIButton!
	private final var chooseYAxisSampleTypeButton: UIButton!
	private final var clearYAxisQueryButton: UIButton!
	private final var chooseYAxisQueryButton: UIButton!
	private final var chooseYAxisInformationButton: UIButton!
	private final var clearSeriesGroupingButton: UIButton!
	private final var chooseSeriesGroupingButton: UIButton!
	private final var choosePointGroupingButton: UIButton!
	private final var showGraphButton: UIButton!

	private final var controller: MultipleSampleTypeBasicXYGraphCustomizationViewController!

	override func setUp() {
		super.setUp()

		chooseXAxisSampleTypeButton = UIButton()
		clearXAxisQueryButton = UIButton()
		chooseXAxisQueryButton = UIButton()
		chooseXAxisInformationButton = UIButton()
		chooseYAxisSampleTypeButton = UIButton()
		clearYAxisQueryButton = UIButton()
		chooseYAxisQueryButton = UIButton()
		chooseYAxisInformationButton = UIButton()
		clearSeriesGroupingButton = UIButton()
		chooseSeriesGroupingButton = UIButton()
		choosePointGroupingButton = UIButton()
		showGraphButton = UIButton()

		fakeUiUtil.customPresenterToReturn = Presentr(presentationType: .popup)

		let storyboard = UIStoryboard(name: "BasicXYGraph", bundle: nil)
		controller = (storyboard.instantiateViewController(withIdentifier: "multipleSampleTypeSetup") as! MultipleSampleTypeBasicXYGraphCustomizationViewController)

		controller.chooseXAxisSampleTypeButton = chooseXAxisSampleTypeButton
		controller.clearXAxisQueryButton = clearXAxisQueryButton
		controller.chooseXAxisQueryButton = chooseXAxisQueryButton
		controller.chooseXAxisInformationButton = chooseXAxisInformationButton
		controller.chooseYAxisSampleTypeButton = chooseYAxisSampleTypeButton
		controller.clearYAxisQueryButton = clearYAxisQueryButton
		controller.chooseYAxisQueryButton = chooseYAxisQueryButton
		controller.chooseYAxisInformationButton = chooseYAxisInformationButton
		controller.clearSeriesGroupingButton = clearSeriesGroupingButton
		controller.chooseSeriesGroupingButton = chooseSeriesGroupingButton
		controller.choosePointGroupingButton = choosePointGroupingButton
		controller.showGraphButton = showGraphButton

		controller.viewDidLoad()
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

	// MARK: - clearSeriesGroupingButtonPressed()

	func test_clearSeriesGroupingButtonPressed_clearsSeriesGroupers() {
		// given
		setSeriesGroupers(x: AdvancedSampleGrouper(), y: AdvancedSampleGrouper())

		// when
		controller.clearSeriesGroupingButtonPressed(self)

		// then
		let presentedController = mockChooseGroupersForXYGraphViewController()
		controller.chooseSeriesGroupingButtonPressed(self)
		XCTAssertTrue(presentedController.xGrouperSetValues.contains { $0 == nil })
		XCTAssertTrue(presentedController.yGrouperSetValues.contains { $0 == nil })
	}

	// MARK: - chooseSeriesGroupingButtonPressed()

	func test_chooseSeriesGroupingButtonPressed_setsXAxisSampleTypeOnPresentedController() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()
		let expectedSampleType = HeartRate.self
		fakeUiUtil.stubValue(expectedSampleType, for: .sampleType)
		NotificationCenter.default.post(
			name: NotificationName.xAxisSampleTypeChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.sampleType: expectedSampleType])

		// when
		controller.chooseSeriesGroupingButtonPressed(self)

		// then
		assertThat(presentedController.xSampleType, equals(expectedSampleType))
	}

	func test_chooseSeriesGroupingButtonPressed_setsYAxisSampleTypeOnPresentedController() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()
		let expectedSampleType = HeartRate.self
		fakeUiUtil.stubValue(expectedSampleType, for: .sampleType)
		NotificationCenter.default.post(
			name: NotificationName.yAxisSampleTypeChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.sampleType: expectedSampleType])

		// when
		controller.chooseSeriesGroupingButtonPressed(self)

		// then
		assertThat(presentedController.ySampleType, equals(expectedSampleType))
	}

	func test_chooseSeriesGroupingButtonPressed_setsNavBarTitleOnPresentedControllerToSeriesGrouping() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()

		// when
		controller.chooseSeriesGroupingButtonPressed(self)

		// then
		assertThat(presentedController.navBarTitle, equalTo("Series Grouping"))
	}

	func testGivenSeriesGroupersPreviouslySet_chooseSeriesGroupingButtonPressed_setsCopyOfXGrouperOnPresentedController() {
		// given
		let grouper = mockSampleGrouper(debugDescription: "initial")
		let expectedGrouper = mockSampleGrouper(debugDescription: "expected")
		grouper.copyToReturn = expectedGrouper
		setSeriesGroupers(x: grouper)
		let presentedController = mockChooseGroupersForXYGraphViewController()

		// when
		controller.chooseSeriesGroupingButtonPressed(self)

		// then
		assertThat(presentedController.xGrouper, sameObject(expectedGrouper))
	}

	func testGivenSeriesGroupersPreviouslySet_chooseSeriesGroupingButtonPressed_setsCopyOfYGrouperOnPresentedController() {
		// given
		let grouper = mockSampleGrouper(debugDescription: "initial")
		let expectedGrouper = mockSampleGrouper(debugDescription: "expected")
		grouper.copyToReturn = expectedGrouper
		setSeriesGroupers(y: grouper)
		let presentedController = mockChooseGroupersForXYGraphViewController()

		// when
		controller.chooseSeriesGroupingButtonPressed(self)

		// then
		assertThat(presentedController.yGrouper, sameObject(expectedGrouper))
	}

	func test_chooseSeriesGroupingButtonPressed_setsCurrentAttributeTypeOnPresentedController() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()
		let expectedAttributeType = "fjdsio hfuioerw hqiup n"
		setSeriesGroupers(attributeType: expectedAttributeType)

		// when
		controller.chooseSeriesGroupingButtonPressed(self)

		// then
		assertThat(presentedController.currentAttributeType, equalTo(expectedAttributeType))
	}

	// MARK: - choosePointGroupingButtonPressed()

	func test_choosePointGroupingButtonPressed_setsXAxisSampleTypeOnPresentedController() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()
		let expectedSampleType = HeartRate.self
		fakeUiUtil.stubValue(expectedSampleType, for: .sampleType)
		NotificationCenter.default.post(
			name: NotificationName.xAxisSampleTypeChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.sampleType: expectedSampleType])

		// when
		controller.choosePointGroupingButtonPressed(self)

		// then
		assertThat(presentedController.xSampleType, equals(expectedSampleType))
	}

	func test_choosePointGroupingButtonPressed_setsYAxisSampleTypeOnPresentedController() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()
		let expectedSampleType = HeartRate.self
		fakeUiUtil.stubValue(expectedSampleType, for: .sampleType)
		NotificationCenter.default.post(
			name: NotificationName.yAxisSampleTypeChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.sampleType: expectedSampleType])

		// when
		controller.choosePointGroupingButtonPressed(self)

		// then
		assertThat(presentedController.ySampleType, equals(expectedSampleType))
	}

	func test_choosePointGroupingButtonPressed_setsNavBarTitleOnPresentedControllerToAxisGrouping() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()

		// when
		controller.choosePointGroupingButtonPressed(self)

		// then
		assertThat(presentedController.navBarTitle, equalTo("Point Grouping"))
	}

	func testGivenPointGroupersPreviouslySet_choosePointGroupingButtonPressed_setsCopyOfXGrouperOnPresentedController() {
		// given
		let grouper = mockSampleGrouper(debugDescription: "initial")
		let expectedGrouper = mockSampleGrouper(debugDescription: "expected")
		grouper.copyToReturn = expectedGrouper
		setPointGroupers(x: grouper)
		let presentedController = mockChooseGroupersForXYGraphViewController()

		// when
		controller.choosePointGroupingButtonPressed(self)

		// then
		assertThat(presentedController.xGrouper, sameObject(expectedGrouper))
	}

	func testGivenPointGroupersPreviouslySet_choosePointGroupingButtonPressed_setsCopyOfYGrouperOnPresentedController() {
		// given
		let grouper = mockSampleGrouper(debugDescription: "initial")
		let expectedGrouper = mockSampleGrouper(debugDescription: "expected")
		grouper.copyToReturn = expectedGrouper
		setPointGroupers(y: grouper)
		let presentedController = mockChooseGroupersForXYGraphViewController()

		// when
		controller.choosePointGroupingButtonPressed(self)

		// then
		assertThat(presentedController.yGrouper, sameObject(expectedGrouper))
	}

	func test_choosePointGroupingButtonPressed_setsCurrentAttributeTypeOnPresentedController() {
		// given
		let presentedController = mockChooseGroupersForXYGraphViewController()
		let expectedAttributeType = "fjdsio hfuioerw hqiup n"
		setPointGroupers(attributeType: expectedAttributeType)

		// when
		controller.choosePointGroupingButtonPressed(self)

		// then
		assertThat(presentedController.currentAttributeType, equalTo(expectedAttributeType))
	}

	// MARK: - chooseXAxisSampleTypeButtonPressed()

	func test_chooseXAxisSampleTypeButtonPressed_setsCurrentXAxisSampleTypeOnPresentedController() {
		// given
		let presentedController = mockChooseSampleTypeViewController()
		let expectedSampleType = BodyMassIndex.self
		setXSampleType(expectedSampleType)

		// when
		controller.chooseXAxisSampleTypeButtonPressed(self)

		// then
		assertThat(presentedController.selectedSampleType, equals(expectedSampleType))
	}

	// MARK: - clearXAxisQueryButtonPressed()

	func test_clearXAxisQueryButtonPressed_setsXAxisQueryToNil() {
		// given
		setXAxisQuery(FakeHeartRateQuery())

		// when
		controller.clearXAxisQueryButtonPressed(self)

		// then
		let presentedController = mockQueryViewController()
		controller.chooseXAxisQueryButtonPressed(self)
		XCTAssertTrue(presentedController.initialQuerySetValues.contains { $0 == nil })
	}

	// MARK: - chooseXAxisQueryButtonPressed()

	func test_chooseXAxisQueryButtonPressed_setsFinishedButtonTitleToUseQueryOnPresentedController() {
		// given
		let presentedController = mockQueryViewController()

		// when
		controller.chooseXAxisQueryButtonPressed(self)

		// then
		assertThat(presentedController.finishedButtonTitle, equalTo("Use Query"))
	}

	func test_chooseXAxisQueryButtonPressed_setsTopmostSampleTypeOnPresentedController() {
		// given
		let presentedController = mockQueryViewController()
		let expectedSampleType = HeartRate.self
		setXSampleType(expectedSampleType)

		// when
		controller.chooseXAxisQueryButtonPressed(self)

		// then
		assertThat(presentedController.topmostSampleType, equals(expectedSampleType))
	}

	func test_chooseXAxisQueryButtonPressed_setsInitialQueryOnPresentedController() {
		// given
		let presentedController = mockQueryViewController()
		let expectedQuery = NonRunningSampleQueryStub<HeartRate>()
		expectedQuery.subQuery = (
			matcher: SameDatesSubQueryMatcher(mostRecentOnly: false),
			query: NonRunningSampleQueryStub<BodyMassIndex>()
		)
		setXAxisQuery(expectedQuery)

		// when
		controller.chooseXAxisQueryButtonPressed(self)

		// then
		assertThat(presentedController.initialQuery, equals(expectedQuery))
	}

	// MARK: - chooseXAxisInformationButtonPressed()

	func test_chooseXAxisInformationButtonPressed_setsAttributesOnPresentedControllerToXSampleTypeAttributes() {
		// given
		let presentedController = mockXAxisSetupController()
		let expectedSampleType = HeartRate.self
		setXSampleType(expectedSampleType)

		// when
		controller.chooseXAxisInformationButtonPressed(self)

		// then
		assertThat(
			presentedController.attributes,
			arrayHasExactly(expectedSampleType.attributes, areEqual: { $0.equalTo($1) }))
	}

	func test_chooseXAxisInformationButtonPressed_setsSelectedAttributeOnPresentedController() {
		// given
		let presentedController = mockXAxisSetupController()
		setXSampleType(HeartRate.self)
		let expectedAttribute = HeartRate.heartRate
		let expectedInformation = AverageInformation(expectedAttribute)
		setXAxisInformation(expectedInformation)

		// when
		controller.chooseXAxisInformationButtonPressed(self)

		// then
		assertThat(presentedController.selectedAttribute, equals(expectedAttribute))
	}

	func test_chooseXAxisInformationButtonPressed_setsSelectedInformationOnPresentedController() {
		// given
		let presentedController = mockXAxisSetupController()
		setXSampleType(HeartRate.self)
		let expectedInformation = AverageInformation(HeartRate.heartRate)
		setXAxisInformation(expectedInformation)

		// when
		controller.chooseXAxisInformationButtonPressed(self)

		// then
		assertThat(presentedController.selectedInformation, equals(expectedInformation))
	}

	// MARK: - chooseYAxisSampleTypeButtonPressed()

	func test_chooseYAxisSampleTypeButtonPressed_setsCurrentXAxisSampleTypeOnPresentedController() {
		// given
		let presentedController = mockChooseSampleTypeViewController()
		let expectedSampleType = BodyMassIndex.self
		setYSampleType(expectedSampleType)

		// when
		controller.chooseYAxisSampleTypeButtonPressed(self)

		// then
		assertThat(presentedController.selectedSampleType, equals(expectedSampleType))
	}

	// MARK: - clearYAxisQueryButtonPressed()

	func test_clearYAxisQueryButtonPressed_setsXAxisQueryToNil() {
		// given
		setXAxisQuery(FakeHeartRateQuery())

		// when
		controller.clearYAxisQueryButtonPressed(self)

		// then
		let presentedController = mockQueryViewController()
		controller.chooseYAxisQueryButtonPressed(self)
		XCTAssertTrue(presentedController.initialQuerySetValues.contains { $0 == nil })
	}

	// MARK: - chooseYAxisQueryButtonPressed()

	func test_chooseYAxisQueryButtonPressed_setsFinishedButtonTitleToUseQueryOnPresentedController() {
		// given
		let presentedController = mockQueryViewController()

		// when
		controller.chooseYAxisQueryButtonPressed(self)

		// then
		assertThat(presentedController.finishedButtonTitle, equalTo("Use Query"))
	}

	func test_chooseYAxisQueryButtonPressed_setsTopmostSampleTypeOnPresentedController() {
		// given
		let presentedController = mockQueryViewController()
		let expectedSampleType = HeartRate.self
		setYSampleType(expectedSampleType)

		// when
		controller.chooseYAxisQueryButtonPressed(self)

		// then
		assertThat(presentedController.topmostSampleType, equals(expectedSampleType))
	}

	func test_chooseYAxisQueryButtonPressed_setsInitialQueryOnPresentedController() {
		// given
		let presentedController = mockQueryViewController()
		let expectedQuery = NonRunningSampleQueryStub<HeartRate>()
		expectedQuery.subQuery = (
			matcher: SameDatesSubQueryMatcher(mostRecentOnly: false),
			query: NonRunningSampleQueryStub<BodyMassIndex>()
		)
		setYAxisQuery(expectedQuery)

		// when
		controller.chooseYAxisQueryButtonPressed(self)

		// then
		assertThat(presentedController.initialQuery, equals(expectedQuery))
	}

	// MARK: - chooseYAxisInformationButtonPressed()

	func test_chooseYAxisInformationButtonPressed_setsAttributesOnPresentedControllerToYSampleTypeAttributes() {
		// given
		let presentedController = mockChooseInformationToGraphViewController()
		let expectedSampleType = HeartRate.self
		setYSampleType(expectedSampleType)

		// when
		controller.chooseYAxisInformationButtonPressed(self)

		// then
		assertThat(
			presentedController.attributes,
			arrayHasExactly(expectedSampleType.attributes, areEqual: { $0.equalTo($1) }))
	}

	func test_chooseYAxisInformationButtonPressed_setsChosenInformationOnPresentedController() {
		// given
		let presentedController = mockChooseInformationToGraphViewController()
		setYSampleType(HeartRate.self)
		let expectedAttribute = HeartRate.heartRate
		let expectedInformation = [AverageInformation(expectedAttribute)]
		setYAxisInformation(expectedInformation)

		// when
		controller.chooseYAxisInformationButtonPressed(self)

		// then
		assertThat(
			presentedController.chosenInformation,
			arrayHasExactly(expectedInformation, areEqual: { $0.equalTo($1) }))
	}

	// MARK: - showMeTheGraphButtonPressed()

	func testGivenXAxisQueryNotSet_showMeTheGraphButtonPressed_usesUnconditionalQueryForXSampleType() {
		// given
		mockXYChartViewController()
		let xAxisSampleType = HeartRate.self
		let query = FakeHeartRateQuery()
		fakeQueryFactory.stubQuery(for: xAxisSampleType, returning: query)
		setXSampleType(xAxisSampleType)
		setYAxisQuery(FakeHeartRateQuery())

		// when
		controller.showMeTheGraphButtonPressed(self)

		// then
		XCTAssertTrue(fakeQueryFactory.queryForSampleTypes.contains { $0 == xAxisSampleType })
	}

	func testGivenYAxisQueryNotSet_showMeTheGraphButtonPressed_usesUnconditionalQueryForYSampleType() {
		// given
		mockXYChartViewController()
		let yAxisSampleType = HeartRate.self
		let query = FakeHeartRateQuery()
		fakeQueryFactory.stubQuery(for: yAxisSampleType, returning: query)
		setYSampleType(yAxisSampleType)
		setXAxisQuery(FakeHeartRateQuery())

		// when
		controller.showMeTheGraphButtonPressed(self)

		// then
		XCTAssertTrue(fakeQueryFactory.queryForSampleTypes.contains { $0 == yAxisSampleType })
	}

	func testGivenQueriesSet_showMeTheGraphButtonPressed_setsQueriesOnPresentedController() {
		// given
		let presentedController = mockXYChartViewController()
		let xQuery = NonRunningSampleQueryStub<HeartRate>()
		let yQuery = NonRunningSampleQueryStub<BodyMassIndex>()
		setXAxisQuery(xQuery)
		setYAxisQuery(yQuery)

		// when
		controller.showMeTheGraphButtonPressed(self)

		// then
		assertThat(presentedController.queries, arrayHasExactly([xQuery, yQuery], areEqual: { $0.equalTo($1) }))
	}

	func testGivenChartTypeSet_showMeTheGraphButtonPressed_setsChartTypeOnPresentedController() {
		// given
		let presentedController = mockXYChartViewController()
		let expectedChartType: ChartKind = .line
		controller.chartType = expectedChartType
		setXAxisQuery(FakeHeartRateQuery())
		setYAxisQuery(FakeHeartRateQuery())

		// when
		controller.showMeTheGraphButtonPressed(self)

		// then
		assertThat(presentedController.chartType, equalTo(expectedChartType))
	}

	// MARK: - Graph runs

	func testGivenOnlyTheXAxisQueryFinished_showMeTheGraphButtonPressed_doesNotDrawOrShowAnError() {
		// given
		let chart = mockXYChartViewController()
		let xQuery = FakeHeartRateQuery()
		let yQuery = FakeHeartRateQuery()
		setXAxisQuery(xQuery)
		setYAxisQuery(yQuery)
		controller.showMeTheGraphButtonPressed(self)

		// when
		xQuery.runQueryCallbacks.last?(SampleQueryResult<HeartRate>([HeartRate(70, Date())]), nil)

		// then
		XCTAssertTrue(chart.dataSeriesSetValues.isEmpty)
		XCTAssertTrue(chart.showErrorCalls.isEmpty)
	}

	func testGivenBothQueriesFinished_showMeTheGraphButtonPressed_buildsTheGraphFromThatRun() {
		// given
		// No y-axis information is chosen, so building this run's graph reports that on its chart.
		let chart = mockXYChartViewController()
		let xQuery = FakeHeartRateQuery()
		let yQuery = FakeHeartRateQuery()
		setXAxisQuery(xQuery)
		setYAxisQuery(yQuery)
		controller.showMeTheGraphButtonPressed(self)

		// when
		xQuery.runQueryCallbacks.last?(SampleQueryResult<HeartRate>([HeartRate(70, Date())]), nil)
		yQuery.runQueryCallbacks.last?(SampleQueryResult<HeartRate>([HeartRate(80, Date())]), nil)

		// then
		XCTAssertEqual(chart.showErrorCalls.map { $0.title }, ["Failed to gather the required data"])
	}

	func testGivenAnEarlierRunFinishesLast_showMeTheGraphButtonPressed_eachRunReachesOnlyItsOwnChart() {
		// given
		let xQuery = FakeHeartRateQuery()
		let yQuery = FakeHeartRateQuery()
		setXAxisQuery(xQuery)
		setYAxisQuery(yQuery)
		let firstChart = mockXYChartViewController()
		controller.showMeTheGraphButtonPressed(self)
		let secondChart = mockXYChartViewController()
		controller.showMeTheGraphButtonPressed(self)
		XCTAssertEqual(xQuery.runQueryCallbacks.count, 2)
		XCTAssertEqual(yQuery.runQueryCallbacks.count, 2)

		// when
		// The second run's x-axis result and the first run's y-axis result arrive first.
		xQuery.runQueryCallbacks[1](SampleQueryResult<HeartRate>([HeartRate(70, Date())]), nil)
		yQuery.runQueryCallbacks[0](SampleQueryResult<HeartRate>([HeartRate(80, Date())]), nil)

		// then
		// Neither run has both of its own results yet, so neither chart is built.
		XCTAssertTrue(firstChart.showErrorCalls.isEmpty)
		XCTAssertTrue(secondChart.showErrorCalls.isEmpty)

		// when
		xQuery.runQueryCallbacks[0](SampleQueryResult<HeartRate>([HeartRate(71, Date())]), nil)

		// then
		XCTAssertEqual(firstChart.showErrorCalls.count, 1)
		XCTAssertTrue(secondChart.showErrorCalls.isEmpty)
	}

	func testGivenTheXAxisQueryFails_showMeTheGraphButtonPressed_showsOneErrorAndIgnoresTheOtherResult() {
		// given
		let chart = mockXYChartViewController()
		let xQuery = FakeHeartRateQuery()
		let yQuery = FakeHeartRateQuery()
		setXAxisQuery(xQuery)
		setYAxisQuery(yQuery)
		controller.showMeTheGraphButtonPressed(self)

		// when
		xQuery.runQueryCallbacks.last?(nil, GenericError("x-axis read failed"))
		yQuery.runQueryCallbacks.last?(SampleQueryResult<HeartRate>([HeartRate(80, Date())]), nil)

		// then
		XCTAssertEqual(chart.showErrorCalls.map { $0.title }, ["Failed to run the x-axis query"])
	}

	// MARK: - updateShowGraphButtonState()

	func testGivenAllRequirementsSet_updateShowGraphButtonState_enablesShowGraphButton() {
		// given
		setPointGroupers()
		setXSampleType(HeartRate.self)
		setYSampleType(HeartRate.self)
		setXAxisInformation(AverageInformation(HeartRate.heartRate))
		setYAxisInformation([AverageInformation(HeartRate.heartRate)])

		// then
		assertThat(showGraphButton, isEnabled())
	}

	func testGivenAllRequirementsExceptXSampleTypeSet_updateShowGraphButtonState_disablesShowGraphButton() {
		// given
		setPointGroupers()
		setYSampleType(HeartRate.self)
		setXAxisInformation(AverageInformation(HeartRate.heartRate))
		setYAxisInformation([AverageInformation(HeartRate.heartRate)])

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	func testGivenAllRequirementsExceptYSampleTypeSet_updateShowGraphButtonState_disablesShowGraphButton() {
		// given
		setPointGroupers()
		setXSampleType(HeartRate.self)
		setXAxisInformation(AverageInformation(HeartRate.heartRate))
		setYAxisInformation([AverageInformation(HeartRate.heartRate)])

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	func testGivenAllRequirementsExceptXAxisInformationSet_updateShowGraphButtonState_disablesShowGraphButton() {
		// given
		setPointGroupers()
		setXSampleType(HeartRate.self)
		setYSampleType(HeartRate.self)
		setYAxisInformation([AverageInformation(HeartRate.heartRate)])

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	func testGivenAllRequirementsExceptYAxisInformationSet_updateShowGraphButtonState_disablesShowGraphButton() {
		// given
		setPointGroupers()
		setXSampleType(HeartRate.self)
		setYSampleType(HeartRate.self)
		setXAxisInformation(AverageInformation(HeartRate.heartRate))

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	func testGivenAllRequirementsExceptAxisGroupersSet_updateShowGraphButtonState_disablesShowGraphButton() {
		// given
		setXSampleType(HeartRate.self)
		setYSampleType(HeartRate.self)
		setXAxisInformation(AverageInformation(HeartRate.heartRate))
		setYAxisInformation([AverageInformation(HeartRate.heartRate)])

		// then
		assertThat(showGraphButton, not(isEnabled()))
	}

	// MARK: - Helper Functions

	private final func setSeriesGroupers(
		x: SampleGrouper = SameValueSampleGrouper(sampleType: HeartRate.self),
		y: SampleGrouper = SameValueSampleGrouper(sampleType: HeartRate.self),
		attributeType: String = ""
	) {
		setGroupers(x: x, y: y, attributeType: attributeType, .seriesGrouperEdited)
	}

	private final func setPointGroupers(
		x: SampleGrouper = SameValueSampleGrouper(sampleType: HeartRate.self),
		y: SampleGrouper = SameValueSampleGrouper(sampleType: HeartRate.self),
		attributeType: String = ""
	) {
		setGroupers(x: x, y: y, attributeType: attributeType, .pointGrouperEdited)
	}

	private final func setGroupers(
		x: SampleGrouper = SameValueSampleGrouper(sampleType: HeartRate.self),
		y: SampleGrouper = SameValueSampleGrouper(sampleType: HeartRate.self),
		attributeType: String = "",
		_ notification: NotificationName
	) {
		fakeUiUtil.stubValue(x, for: .x)
		fakeUiUtil.stubValue(y, for: .y)
		fakeUiUtil.stubValue(attributeType, for: .attribute)
		NotificationCenter.default.post(
			name: notification.toName(),
			object: nil,
			userInfo: [
				UserInfoKey.x: x,
				UserInfoKey.y: y,
				UserInfoKey.attribute: attributeType
			])
	}

	private final func setXSampleType(_ sampleType: Sample.Type) {
		controller.viewDidLoad()
		fakeUiUtil.stubValue(sampleType, for: .sampleType)
		NotificationCenter.default.post(
			name: NotificationName.xAxisSampleTypeChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.sampleType: sampleType])
	}

	private final func setYSampleType(_ sampleType: Sample.Type) {
		controller.viewDidLoad()
		fakeUiUtil.stubValue(sampleType, for: .sampleType)
		NotificationCenter.default.post(
			name: NotificationName.yAxisSampleTypeChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.sampleType: sampleType])
	}

	private final func setXAxisQuery(_ query: Query) {
		controller.viewDidLoad()
		fakeUiUtil.stubValue(query, for: .query)
		NotificationCenter.default.post(
			name: NotificationName.xAxisQueryChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.query: query])
	}

	private final func setYAxisQuery(_ query: Query) {
		controller.viewDidLoad()
		fakeUiUtil.stubValue(query, for: .query)
		NotificationCenter.default.post(
			name: NotificationName.yAxisQueryChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.query: query])
	}

	private final func setXAxisInformation(_ information: SampleGroupInformation) {
		controller.viewDidLoad()
		fakeUiUtil.stubValue(information, for: .information)
		NotificationCenter.default.post(
			name: NotificationName.xAxisInformationChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.information: information])
	}

	private final func setYAxisInformation(_ information: [SampleGroupInformation]) {
		controller.viewDidLoad()
		fakeUiUtil.stubValue(information, for: .information)
		NotificationCenter.default.post(
			name: NotificationName.yAxisInformationChanged.toName(),
			object: nil,
			userInfo: [UserInfoKey.information: information])
	}

	private final func mockSampleGrouper(debugDescription: String = "sample grouper") -> FakeSampleGrouper {
		let grouper = FakeSampleGrouper(attributes: [])
		grouper.description = debugDescription
		return grouper
	}

	// MARK: Mock Controllers

	@discardableResult
	private final func mockChooseGroupersForXYGraphViewController() -> FakeChooseGroupersForXYGraphViewController {
		let controller = FakeChooseGroupersForXYGraphViewController()
		fakeUiUtil.stubController(controller, named: "chooseXYGroupers")
		return controller
	}

	@discardableResult
	private final func mockChooseSampleTypeViewController() -> FakeChooseSampleTypeViewController {
		let controller = FakeChooseSampleTypeViewController()
		fakeUiUtil.stubController(controller, named: "chooseSampleType", from: "Util")
		return controller
	}

	@discardableResult
	private final func mockQueryViewController() -> FakeQueryViewController {
		let controller = FakeQueryViewController()
		fakeUiUtil.stubController(controller, named: "queryView", from: "Query")
		return controller
	}

	@discardableResult
	private final func mockSelectInformationViewController() -> FakeSelectSampleGroupInformationViewController {
		let controller = FakeSelectSampleGroupInformationViewController()
		fakeUiUtil.stubController(controller, named: "editSampleGroupInformation", from: "Util")
		return controller
	}

	@discardableResult
	private final func mockChooseInformationToGraphViewController() -> FakeChooseInformationToGraphTableViewController {
		let controller = FakeChooseInformationToGraphTableViewController()
		fakeUiUtil.stubController(controller, named: "chooseInformation")
		return controller
	}

	@discardableResult
	private final func mockXAxisSetupController() -> FakeXAxisSetupViewController {
		let controller = FakeXAxisSetupViewController()
		fakeUiUtil.stubController(controller, named: "xAxisSetup")
		return controller
	}

	@discardableResult
	private final func mockXYChartViewController() -> FakeBasicXYChartViewController {
		let controller = FakeBasicXYChartViewController()
		fakeUiUtil.stubController(controller, named: "BasicXYChartViewController")
		return controller
	}
}
