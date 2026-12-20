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
	var fakeUiUtil: FakeUiUtil!
	var fakeUserDefaultsUtil: FakeUserDefaultsUtil!

	var fakeSampleFactory: FakeSampleFactory!
	var fakeQueryFactory: FakeQueryFactory!
	var fakeImporterFactory: FakeImporterFactory!
	var fakeCoachMarkFactory: FakeCoachMarkFactory!
	var fakeSampleGrouperFactory: FakeSampleGrouperFactory!
	var fakeAttributeRestrictionFactory: FakeAttributeRestrictionFactory!
	var fakeSampleGroupInformationFactory: FakeSampleGroupInformationFactory!

	var fakeMoodDAO: FakeMoodDAO!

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

		fakeSampleFactory = FakeSampleFactory()
		injectionProvider.register(fakeSampleFactory, as: SampleFactory.self)

		fakeQueryFactory = FakeQueryFactory()
		injectionProvider.register(fakeQueryFactory, as: QueryFactory.self)

		fakeImporterFactory = FakeImporterFactory()
		injectionProvider.register(fakeImporterFactory, as: ImporterFactory.self)

		fakeCoachMarkFactory = FakeCoachMarkFactory()
		injectionProvider.register(fakeCoachMarkFactory, as: CoachMarkFactory.self)

		fakeSampleGrouperFactory = FakeSampleGrouperFactory()
		injectionProvider.register(fakeSampleGrouperFactory, as: SampleGrouperFactory.self)

		fakeAttributeRestrictionFactory = FakeAttributeRestrictionFactory()
		injectionProvider.register(fakeAttributeRestrictionFactory, as: AttributeRestrictionFactory.self)

		fakeSampleGroupInformationFactory = FakeSampleGroupInformationFactory()
		injectionProvider.register(fakeSampleGroupInformationFactory, as: SampleGroupInformationFactory.self)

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

		fakeUiUtil = FakeUiUtil()
		injectionProvider.register(fakeUiUtil, as: UiUtil.self)

		fakeUserDefaultsUtil = FakeUserDefaultsUtil()
		injectionProvider.register(fakeUserDefaultsUtil, as: UserDefaultsUtil.self)
	}

	private final func setUpDAOMocks() {
		injectionProvider.register(ActivityDAOImpl(), as: ActivityDAO.self)
		injectionProvider.register(MedicationDAOImpl(), as: MedicationDAO.self)
		fakeMoodDAO = FakeMoodDAO()
		injectionProvider.register(fakeMoodDAO, as: MoodDAO.self)
		injectionProvider.register(TagDAOImpl(), as: TagDAO.self)
	}
}
