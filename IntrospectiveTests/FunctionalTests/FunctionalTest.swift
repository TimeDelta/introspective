//
//  FunctionalTest.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 7/19/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import XCTest
import UIKit
import SwiftyMocky
import Hamcrest
import CoreData
@testable import Introspective
@testable import AttributeRestrictions
@testable import Attributes
@testable import BooleanAlgebra
@testable import Common
@testable import DataExport
@testable import DataImport
@testable import DependencyInjection
@testable import Globals
@testable import Notifications
@testable import Persistence
@testable import Queries
@testable import Samples
@testable import SampleGroupers
@testable import SampleGroupInformation
@testable import Settings
@testable import UIExtensions

class FunctionalTest: Test {

	final var database: FunctionalTestDatabase!
	final var settings: SettingsImpl!

	final var attributeRestrictionFactory: AttributeRestrictionFactoryImpl!
	final var sampleGroupInformationFactory: SampleGroupInformationFactoryImpl!
	final var importerFactory: ImporterFactoryImpl!
	final var queryFactory: QueryFactoryImpl!
	final var sampleFactory: SampleFactoryImpl!
	final var sampleGrouperFactory: SampleGrouperFactoryImpl!
	final var subQueryMatcherFactory: SubQueryMatcherFactoryImpl!

	final var ioUtil: IOUtilMock!
	final var uiUtil: UiUtilMock!
	final var exporterUtil: ExporterUtilMock!

	override func configureInjectionProvider() {
		super.configureInjectionProvider()
		Globals.testing = true

		database = FunctionalTestDatabase(ObjectModelContainer.objectModel)
		injectionProvider.register(database, as: Database.self)

		let transaction = database.transaction()
		settings = try! transaction.new(SettingsImpl.self)
		try! transaction.commit()
		// must pull from main database context or context will go out of scope and get deleted,
		// causing CoreData to be unable to fulfill a fault
		settings = try! database.pull(savedObject: settings)
		injectionProvider.register(settings, as: Settings.self)

		attributeRestrictionFactory = AttributeRestrictionFactoryImpl()
		queryFactory = QueryFactoryImpl()
		sampleFactory = SampleFactoryImpl()
		subQueryMatcherFactory = SubQueryMatcherFactoryImpl()
		sampleGroupInformationFactory = SampleGroupInformationFactoryImpl()
		sampleGrouperFactory = SampleGrouperFactoryImpl()
		importerFactory = ImporterFactoryImpl()

		injectionProvider.register(attributeRestrictionFactory, as: AttributeRestrictionFactory.self)
		injectionProvider.register(sampleGroupInformationFactory, as: SampleGroupInformationFactory.self)
		injectionProvider.register(importerFactory, as: ImporterFactory.self)
		injectionProvider.register(queryFactory, as: QueryFactory.self)
		injectionProvider.register(sampleFactory, as: SampleFactory.self)
		injectionProvider.register(sampleGrouperFactory, as: SampleGrouperFactory.self)
		injectionProvider.register(subQueryMatcherFactory, as: SubQueryMatcherFactory.self)

		ioUtil = IOUtilMock()
		injectionProvider.register(ioUtil, as: IOUtil.self)

		uiUtil = UiUtilMock()
		injectionProvider.register(uiUtil, as: UiUtil.self)

		exporterUtil = ExporterUtilMock()
		injectionProvider.register(exporterUtil, as: ExporterUtil.self)

		injectionProvider.register(AsyncUtilImpl(), as: AsyncUtil.self)
		injectionProvider.register(CalendarUtilImpl(), as: CalendarUtil.self)
		injectionProvider.register(CoreDataSampleUtilImpl(), as: CoreDataSampleUtil.self)
		injectionProvider.register(HealthKitUtilImpl(), as: HealthKitUtil.self)
		injectionProvider.register(MoodUiUtilImpl(), as: MoodUiUtil.self)
		injectionProvider.register(MoodUtilImpl(), as: MoodUtil.self)
		injectionProvider.register(NotificationUtilImpl(), as: NotificationUtil.self)
		injectionProvider.register(NumericSampleUtilImpl(), as: NumericSampleUtil.self)
		injectionProvider.register(SampleUtilImpl(), as: SampleUtil.self)
		injectionProvider.register(SearchUtilImpl(), as: SearchUtil.self)
		injectionProvider.register(StringUtilImpl(), as: StringUtil.self)
		injectionProvider.register(TextNormalizationUtilImpl(), as: TextNormalizationUtil.self)
		injectionProvider.register(UserDefaultsUtilImpl(), as: UserDefaultsUtil.self)

		injectionProvider.register(ActivityDAOImpl(), as: ActivityDAO.self)
		injectionProvider.register(MedicationDAOImpl(), as: MedicationDAO.self)

		HamcrestReportFunction = {message, file, line in XCTFail(message, file: file, line: line)}
	}

	/// Detach a table before this fixture replaces the dependencies used by its
	/// data source. UIKit can otherwise lay out an old table in a later test.
	final func detachTableController(_ controller: UITableViewController?) {
		guard let controller = controller else { return }
		NotificationCenter.default.removeObserver(controller)
		if let table = controller.viewIfLoaded as? UITableView {
			table.dataSource = nil
			table.delegate = nil
		}
	}

	override func tearDown() {
		AppDelegate.registerDependencies()
		Globals.testing = false
		super.tearDown()
	}
}
