//
//  UnitTest.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 6/28/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import UIKit
import XCTest
import HealthKit
import SwiftyMocky
@testable import Introspective
@testable import AttributeRestrictions
@testable import Attributes
@testable import BooleanAlgebra
@testable import Common
@testable import DataExport
@testable import DataImport
@testable import DependencyInjection
@testable import Notifications
@testable import Persistence
@testable import Queries
@testable import Samples
@testable import SampleGroupers
@testable import SampleGroupInformation
@testable import Settings
@testable import UIExtensions

class UnitTest: Test {

	var fakeDatabase: FakeDatabase!

	var fakeSettings: FakeSettings!

	var fakeAsyncUtil: FakeAsyncUtil!
	var fakeCalendarUtil: FakeCalendarUtil!
	var fakeMoodUiUtil: FakeMoodUiUtil!
	var fakeNotificationUtil: FakeNotificationUtil!
	var fakeNumericSampleUtil: FakeNumericSampleUtil!
	var fakeSampleUtil: FakeSampleUtil!
	var fakeStringUtil: FakeStringUtil!
	var mockUiUtil: UiUtilMock!
	var fakeUserDefaultsUtil: FakeUserDefaultsUtil!

	var mockSampleFactory: SampleFactoryMock!
	var mockQueryFactory: QueryFactoryMock!
	var mockImporterFactory: ImporterFactoryMock!
	var mockCoachMarkFactory: CoachMarkFactoryMock!
	var mockSampleGrouperFactory: SampleGrouperFactoryMock!
	var mockAttributeRestrictionFactory: AttributeRestrictionFactoryMock!
	var mockSampleGroupInformationFactory: SampleGroupInformationFactoryMock!

	var mockActivityDAO: ActivityDAOMock!
	var mockMedicationDAO: MedicationDAOMock!
	var mockMoodDAO: MoodDAOMock!
	var mockTagDAO: TagDAOMock!

	override func configureInjectionProvider() {
		setMocks()
	}

	override func tearDown() {
		AppDelegate.registerDependencies()
		resetButtonDescriber()
		super.tearDown()
	}

	func oldDate() -> Date {
		var dateComponents: DateComponents = DateComponents()
		dateComponents.year = 1998
		dateComponents.month = 1
		dateComponents.day = 1

		return Calendar.autoupdatingCurrent.date(from: dateComponents)!
	}

	private func setMocks() {
		fakeDatabase = FakeDatabase()
		injectionProvider.register(fakeDatabase, as: Database.self)

		fakeSettings = FakeSettings()
		injectionProvider.register(fakeSettings, as: Settings.self)

		mockSampleFactory = SampleFactoryMock()
		injectionProvider.register(mockSampleFactory, as: SampleFactory.self)

		mockQueryFactory = QueryFactoryMock()
		injectionProvider.register(mockQueryFactory, as: QueryFactory.self)

		mockImporterFactory = ImporterFactoryMock()
		injectionProvider.register(mockImporterFactory, as: ImporterFactory.self)

		mockCoachMarkFactory = CoachMarkFactoryMock()
		injectionProvider.register(mockCoachMarkFactory, as: CoachMarkFactory.self)

		mockSampleGrouperFactory = SampleGrouperFactoryMock()
		injectionProvider.register(mockSampleGrouperFactory, as: SampleGrouperFactory.self)

		mockAttributeRestrictionFactory = AttributeRestrictionFactoryMock()
		injectionProvider.register(mockAttributeRestrictionFactory, as: AttributeRestrictionFactory.self)

		mockSampleGroupInformationFactory = SampleGroupInformationFactoryMock()
		injectionProvider.register(mockSampleGroupInformationFactory, as: SampleGroupInformationFactory.self)

		setUpUtilMocks()
		setUpDAOMocks()
	}

	// MARK: - Helper Functions

	private final func setUpUtilMocks() {
		fakeAsyncUtil = FakeAsyncUtil()
		injectionProvider.register(fakeAsyncUtil, as: AsyncUtil.self)

		fakeCalendarUtil = FakeCalendarUtil()
		injectionProvider.register(fakeCalendarUtil, as: CalendarUtil.self)

		injectionProvider.register(ExporterUtilImpl(), as: ExporterUtil.self)

		fakeMoodUiUtil = FakeMoodUiUtil()
		injectionProvider.register(fakeMoodUiUtil, as: MoodUiUtil.self)

		fakeNotificationUtil = FakeNotificationUtil()
		injectionProvider.register(fakeNotificationUtil, as: NotificationUtil.self)

		fakeNumericSampleUtil = FakeNumericSampleUtil()
		injectionProvider.register(fakeNumericSampleUtil, as: NumericSampleUtil.self)

		fakeSampleUtil = FakeSampleUtil()
		injectionProvider.register(fakeSampleUtil, as: SampleUtil.self)

		injectionProvider.register(SearchUtilImpl(), as: SearchUtil.self)

		fakeStringUtil = FakeStringUtil()
		injectionProvider.register(fakeStringUtil, as: StringUtil.self)

		injectionProvider.register(TextNormalizationUtilImpl(), as: TextNormalizationUtil.self)

		mockUiUtil = UiUtilMock()
		injectionProvider.register(mockUiUtil, as: UiUtil.self)

		fakeUserDefaultsUtil = FakeUserDefaultsUtil()
		injectionProvider.register(fakeUserDefaultsUtil, as: UserDefaultsUtil.self)
	}

	private final func setUpDAOMocks() {
		mockActivityDAO = ActivityDAOMock()
		injectionProvider.register(mockActivityDAO, as: ActivityDAO.self)
		mockMedicationDAO = MedicationDAOMock()
		injectionProvider.register(mockMedicationDAO, as: MedicationDAO.self)
		mockMoodDAO = MoodDAOMock()
		injectionProvider.register(mockMoodDAO, as: MoodDAO.self)
		mockTagDAO = TagDAOMock()
		injectionProvider.register(mockTagDAO, as: TagDAO.self)
	}
}
