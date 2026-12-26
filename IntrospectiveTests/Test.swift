//
//  Test.swift
//  IntrospectiveTests
//
//  Created by Bryan Nova on 8/12/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import XCTest
import UIKit
import CoreData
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

final class InjectionProviderConcurrencyTests: UnitTest {
	func testConcurrentDependencyCallsAndPropertyReadsKeepEveryRequest() {
		let provider = FakeInjectionProvider()
		provider.types = [String.self]
		provider.register("value", as: String.self)
		DispatchQueue.concurrentPerform(iterations: 1000) { _ in
			do {
				let value = try provider.get(String.self)
				XCTAssertEqual(value, "value")
			} catch {
				XCTFail("Concurrent dependency resolution threw: \(error)")
			}
			XCTAssertEqual(provider.types.count, 1)
		}
		XCTAssertEqual(provider.requestCount(for: String.self), 1000)
	}

	func testTypesWithTheSameNameInDifferentScopesResolveToTheirOwnProviders() {
		// Both types print as "SameName", which the registry once used as its key.
		XCTAssertEqual(String(describing: FirstScope.SameName.self), String(describing: SecondScope.SameName.self))
		let firstProvider = FakeInjectionProvider()
		firstProvider.types = [FirstScope.SameName.self]
		firstProvider.register(FirstScope.SameName(), as: FirstScope.SameName.self)
		let secondProvider = FakeInjectionProvider()
		secondProvider.types = [SecondScope.SameName.self]
		secondProvider.register(SecondScope.SameName(), as: SecondScope.SameName.self)

		DependencyInjector.register([firstProvider, secondProvider])

		_ = injected(FirstScope.SameName.self)
		_ = injected(SecondScope.SameName.self)
		XCTAssertEqual(firstProvider.requestCount(for: FirstScope.SameName.self), 1)
		XCTAssertEqual(secondProvider.requestCount(for: SecondScope.SameName.self), 1)
	}

	private enum FirstScope { struct SameName {} }
	private enum SecondScope { struct SameName {} }

	func testProviderReplacementConfiguresMocksBeforeRetiredObjectsResolveDependencies() {
		var resolvedDuringRetirement: Database?
		var retiring: RetiringDatabaseProvider? = RetiringDatabaseProvider(database: fakeDatabase) {
			resolvedDuringRetirement = injected(Database.self)
		}
		DependencyInjector.register([retiring!])
		retiring = nil // The registry now owns the retiring provider's lifetime.

		registerTypesWithDependencyInjection()

		XCTAssertTrue((resolvedDuringRetirement as? FakeDatabase) === fakeDatabase)
	}

	private final class RetiringDatabaseProvider: InjectionProvider {
		let types: [Any.Type] = [Database.self]
		private let database: Database
		private let onRetirement: () -> Void

		init(database: Database, onRetirement: @escaping () -> Void) {
			self.database = database
			self.onRetirement = onRetirement
		}

		func get<Type>(_: Type.Type) throws -> Type {
			database as! Type
		}

		deinit { onRetirement() }
	}
}

final class ImporterHydrationTests: UnitTest {
	private let entityNames = [ATrackerActivityImporterImpl.entityName, IntrospectiveActivityImporterImpl.entityName,
		EasyPillMedicationImporterImpl.entityName, EasyPillMedicationDoseImporterImpl.entityName,
		IntrospectiveMedicationImporterImpl.entityName, IntrospectiveMoodImporterImpl.entityName,
		WellnessMoodImporterImpl.entityName]

	func testInsertingAndFetchingAllImporterTypesDoesNotOpenTransactions() throws {
		let store = try makeStore()
		let context = store.viewContext
		for name in entityNames { _ = NSEntityDescription.insertNewObject(forEntityName: name, into: context) }
		try context.save()
		context.reset()
		for name in entityNames {
			let objects = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: name))
			XCTAssertEqual(objects.count, 1)
			let importer = try XCTUnwrap(objects.first as? Importer)
			XCTAssertFalse(importer.isCancelled)
			XCTAssertFalse(importer.isPaused)
		}
		XCTAssertEqual(fakeDatabase.transactionCallCount, 0)
		XCTAssertEqual(injectionProvider.requestCount(for: Database.self), 0)
	}

	func testQueuedImporterMergeDoesNotResolveAReplacementDatabase() throws {
		let store = try makeStore()
		let context = store.viewContext
		context.automaticallyMergesChangesFromParent = true
		// Allow construction on the writing side; the replacement deliberately
		// has no transaction stub, reproducing the delayed-merge failure.
		fakeDatabase.transactionToReturn = FakeTransaction()
		let merged = expectation(description: "All importer records merged on the main context")
		let names = Set(entityNames)
		var observed = false
		let observer = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextObjectsDidChange,
			object: context, queue: nil) { notification in
			let inserted = notification.userInfo?[NSInsertedObjectsKey] as? Set<NSManagedObject> ?? []
			if !observed && names.isSubset(of: Set(inserted.compactMap { $0.entity.name })) {
				observed = true
				merged.fulfill()
			}
		}
		defer { NotificationCenter.default.removeObserver(observer) }
		let writer = store.newBackgroundContext()
		var saveError: Error?
		writer.performAndWait {
			for name in entityNames { _ = NSEntityDescription.insertNewObject(forEntityName: name, into: writer) }
			do { try writer.save() } catch { saveError = error }
		}
		if let error = saveError { throw error }
		registerTypesWithDependencyInjection()
		wait(for: [merged], timeout: 5)
		XCTAssertEqual(fakeDatabase.transactionCallCount, 0)
		XCTAssertEqual(injectionProvider.requestCount(for: Database.self), 0)
	}

	private func makeStore() throws -> NSPersistentContainer {
		let store = NSPersistentContainer(name: "Importer hydration", managedObjectModel: ObjectModelContainer.objectModel)
		let description = NSPersistentStoreDescription()
		description.type = NSInMemoryStoreType
		description.shouldAddStoreAsynchronously = false
		store.persistentStoreDescriptions = [description]
		var loadError: Error?
		store.loadPersistentStores { _, error in loadError = error }
		if let error = loadError { throw error }
		return store
	}
}

final class ManagedObjectLifecycleTests: UnitTest {
	func testMainContextObjectsDeallocateWithoutResolvingDatabase() throws {
		try assertObjectsDeallocate(on: .mainQueueConcurrencyType)
	}

	func testPrivateContextObjectsDeallocateWithoutResolvingDatabase() throws {
		try assertObjectsDeallocate(on: .privateQueueConcurrencyType)
	}

	private func assertObjectsDeallocate(on queue: NSManagedObjectContextConcurrencyType,
		file: StaticString = #file, line: UInt = #line) throws {
		let model = ObjectModelContainer.objectModel
		let entityNames = [Activity.entityName, ActivityDefinition.entityName, Medication.entityName, MedicationDose.entityName]
		let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
		try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
		let context = NSManagedObjectContext(concurrencyType: queue)
		context.persistentStoreCoordinator = coordinator
		var references = [WeakManagedObject]()
		injectionProvider.clearRequests()
		context.performAndWait {
			autoreleasepool {
				for name in entityNames {
					let object = NSEntityDescription.insertNewObject(forEntityName: name, into: context)
					references.append(WeakManagedObject(object))
				}
				context.reset()
			}
		}
		XCTAssertEqual(references.count, 4, file: file, line: line)
		XCTAssertTrue(references.allSatisfy { $0.value == nil }, "Reset objects should be released", file: file, line: line)
		XCTAssertEqual(injectionProvider.requestCount(for: Database.self), 0)
	}

	private final class WeakManagedObject {
		weak var value: NSManagedObject?
		init(_ value: NSManagedObject) { self.value = value }
	}
}

final class ManagedObjectCleanupFunctionalTests: FunctionalTest {
	func testCleanupRefaultsPrivateContextObjectWithoutRefaultingMainRecord() throws {
		let original = MoodDataTestUtil.createMood(rating: 4)
		XCTAssertEqual(original.rating, 4) // Realize the main-context record.
		let identifier = original.objectID
		let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
		context.persistentStoreCoordinator = try XCTUnwrap(original.managedObjectContext?.persistentStoreCoordinator)
		var operationError: Error?
		context.performAndWait {
			do {
				let object = try XCTUnwrap(context.existingObject(with: identifier) as? MoodImpl)
				XCTAssertEqual(object.rating, 4)
				XCTAssertFalse(object.isFault)
				database.cleanUpManagedObjectWithStrongReferenceCycle(object)
				XCTAssertTrue(object.isFault)
				XCTAssertEqual(object.rating, 4)
			} catch { operationError = error }
		}
		if let error = operationError { throw error }
		XCTAssertFalse(original.isFault)
		XCTAssertEqual(original.rating, 4)
	}
}

final class MoodEditorCellBehaviorTests: UnitTest {
	override func setUp() {
		super.setUp()
		fakeSettings.minMood = 1
		fakeSettings.maxMood = 10
		fakeMoodUiUtil.stubValueToString("value")
		fakeMoodUiUtil.colorToReturn = .white
		fakeSettings.minFatigue = 1
		fakeSettings.maxFatigue = 10
		fakeSettings.minPain = 1
		fakeSettings.maxPain = 10
		injectionProvider.register(FatigueUiUtilImpl(), as: FatigueUiUtil.self)
		injectionProvider.register(PainUiUtilImpl(), as: PainUiUtil.self)
	}

	func testMoodSliderMapsTheEntireNonzeroMinimumScaleInBothDirections() {
		let cell = ratingCell(min: 2, max: 10)
		for (rating, fraction) in [(2.0, Float(0)), (6.0, Float(0.5)), (10.0, Float(1))] {
			cell.rating = rating
			XCTAssertEqual(cell.ratingSlider.value, fraction, accuracy: 0.000001)
			cell.ratingSlider.value = fraction
			cell.sliderValueChanged(self)
			XCTAssertEqual(cell.rating, rating, accuracy: 0.000001)
		}
	}

	func testMoodSliderMapsNegativeRatingsAndZeroWithoutLosingItsScale() {
		let cell = ratingCell(min: -5, max: 5)
		for (rating, fraction) in [(-5.0, Float(0)), (0.0, Float(0.5)), (5.0, Float(1))] {
			cell.rating = rating
			XCTAssertEqual(cell.ratingSlider.value, fraction, accuracy: 0.000001)
			cell.ratingSlider.value = fraction
			cell.sliderValueChanged(self)
			XCTAssertEqual(cell.rating, rating, accuracy: 0.000001)
		}
	}

	func testConstantMoodScaleDisablesTheSliderAndKeepsItsOnlyRatingFinite() {
		let cell = ratingCell(min: 4, max: 4)
		XCTAssertFalse(cell.ratingSlider.isEnabled)
		XCTAssertEqual(cell.ratingSlider.value, 0)
		XCTAssertTrue(cell.ratingSlider.value.isFinite)
		cell.ratingSlider.value = 1
		cell.sliderValueChanged(self)
		XCTAssertEqual(cell.rating, 4)
		XCTAssertTrue(cell.rating.isFinite)
		XCTAssertEqual(cell.ratingSlider.value, 0)
	}

	func testBindingAndReloadingNoteCellsDoesNotRequestKeyboardFocus() {
		let moodView = FocusProbeTextView()
		let mood = MoodNoteTableViewCell()
		mood.noteView = moodView
		mood.note = "original"
		mood.note = "updated"
		let fatigueView = FocusProbeTextView()
		let fatigue = FatigueNoteTableViewCell()
		fatigue.noteView = fatigueView
		fatigue.note = "original"
		fatigue.note = "updated"
		let painView = FocusProbeTextView()
		let pain = PainNoteTableViewCell()
		pain.noteView = painView
		pain.note = "original"
		pain.note = "updated"
		for view in [moodView, fatigueView, painView] {
			XCTAssertEqual(view.focusRequests, 0)
			XCTAssertEqual(view.text, "updated")
		}
	}

	func testNoteCellsPublishEachEditBeforeTheDelegateReturns() {
		let mood = MoodNoteTableViewCell()
		let moodView = UITextView()
		mood.noteView = moodView
		mood.note = "original"
		mood.notificationToSendOnChange = Notification.Name("MoodNoteSnapshot-" + UUID().uuidString)
		assertNoteSnapshots(cell: mood, view: moodView, name: mood.notificationToSendOnChange) {
			mood.textViewDidChange(moodView)
		}
		let fatigue = FatigueNoteTableViewCell()
		let fatigueView = UITextView()
		fatigue.noteView = fatigueView
		fatigue.note = "original"
		fatigue.notificationToSendOnChange = Notification.Name("FatigueNoteSnapshot-" + UUID().uuidString)
		assertNoteSnapshots(cell: fatigue, view: fatigueView, name: fatigue.notificationToSendOnChange) {
			fatigue.textViewDidChange(fatigueView)
		}
		let pain = PainNoteTableViewCell()
		let painView = UITextView()
		pain.noteView = painView
		pain.note = "original"
		pain.notificationToSendOnChange = Notification.Name("PainNoteSnapshot-" + UUID().uuidString)
		assertNoteSnapshots(cell: pain, view: painView, name: pain.notificationToSendOnChange) {
			pain.textViewDidChange(painView)
		}
	}

	func testFatigueAndPainSlidersMapPositiveAndNegativeScaleEndpointsAndMidpoints() {
		for (min, max) in [(2.0, 10.0), (-5.0, 5.0)] {
			for probe in otherRatingCells(min: min, max: max) {
				for fraction: Float in [0, 0.5, 1] {
					let expected = min + Double(fraction) * (max - min)
					probe.setRating(expected)
					XCTAssertEqual(probe.slider.value, fraction, accuracy: 0.000001, probe.name)
					probe.slider.value = fraction
					probe.sliderChanged()
					XCTAssertEqual(probe.rating(), expected, accuracy: 0.000001, probe.name)
				}
			}
		}
	}

	func testConstantFatigueAndPainScalesDisableSlidersAndKeepTheirOnlyRatingFinite() {
		for probe in otherRatingCells(min: 4, max: 4) {
			XCTAssertFalse(probe.slider.isEnabled, probe.name)
			XCTAssertEqual(probe.slider.value, 0, probe.name)
			probe.slider.value = 1
			probe.sliderChanged()
			XCTAssertEqual(probe.rating(), 4, probe.name)
			XCTAssertTrue(probe.rating().isFinite, probe.name)
			XCTAssertEqual(probe.slider.value, 0, probe.name)
			XCTAssertTrue(probe.slider.value.isFinite, probe.name)
		}
	}

	func testRatingColorsUseTheirEndpointsForPositiveAndNegativeScales() {
		for (name, color, minimum, maximum) in ratingColors() {
			for (min, max) in [(2.0, 10.0), (-5.0, 5.0)] {
				assertColor(color(min, min, max), matches: minimum, name)
				assertColor(color(max, min, max), matches: maximum, name)
			}
		}
	}

	func testRatingColorsClampValuesOutsideTheirScale() {
		for (name, color, minimum, maximum) in ratingColors() {
			assertColor(color(-500, 2, 10), matches: minimum, name)
			assertColor(color(500, 2, 10), matches: maximum, name)
		}
	}

	func testConstantReversedAndNonfiniteRatingScalesProduceFiniteMinimumColors() {
		for (name, color, minimum, _) in ratingColors() {
			for (rating, min, max) in [(4.0, 4.0, 4.0), (3.0, 5.0, 1.0),
				(Double.nan, 0.0, 10.0), (Double.infinity, 0.0, 10.0),
				(2.0, -Double.infinity, Double.infinity)] {
				assertColor(color(rating, min, max), matches: minimum, name)
			}
		}
	}

	func testActivityDescriptionPublishesCurrentTextBeforeEveryDelegateReturns() {
		let cell = ActivityDefinitionDescriptionTableViewCell()
		let view = UITextView()
		cell.descriptionView = view
		cell.activityDescription = "original"
		let name = Notification.Name("ActivityDescriptionSnapshot-" + UUID().uuidString)
		cell.notificationToSendOnChange = name
		var snapshots = [String]()
		let observer = NotificationCenter.default.addObserver(forName: name, object: cell, queue: nil) { notification in
			if let value = notification.userInfo?[UserInfoKey.text] as? String { snapshots.append(value) }
		}
		defer { NotificationCenter.default.removeObserver(observer) }
		cell.textViewDidBeginEditing(view)
		XCTAssertEqual(snapshots, ["original"])
		let multiline = "Updated activity 🌱\nSecond line"
		view.text = multiline
		cell.textViewDidChange(view)
		XCTAssertEqual(snapshots, ["original", multiline])
		view.text = ""
		cell.textViewDidEndEditing(view)
		XCTAssertEqual(snapshots, ["original", multiline, ""])
	}

	private func ratingCell(min: Double, max: Double) -> ContinuousMoodRatingTableViewCell {
		let cell = ContinuousMoodRatingTableViewCell()
		cell.ratingSlider = UISlider()
		cell.ratingTextField = UITextField()
		cell.ratingRangeLabel = UILabel()
		cell.minRating = min
		cell.maxRating = max
		cell.rating = min
		return cell
	}

	private func assertNoteSnapshots(cell: UITableViewCell, view: UITextView, name: Notification.Name,
		didChange: () -> Void, file: StaticString = #file, line: UInt = #line) {
		var snapshots = [String]()
		let observer = NotificationCenter.default.addObserver(forName: name, object: cell, queue: nil) { notification in
			if let value = notification.userInfo?[UserInfoKey.text] as? String { snapshots.append(value) }
		}
		defer { NotificationCenter.default.removeObserver(observer) }
		let multiline = "Updated note 🙂\nSecond line"
		view.text = multiline
		didChange()
		XCTAssertEqual(snapshots, [multiline], file: file, line: line)
		view.text = ""
		didChange()
		XCTAssertEqual(snapshots, [multiline, ""], file: file, line: line)
	}

	private struct RatingCellProbe {
		let name: String
		let slider: UISlider
		let setRating: (Double) -> Void
		let rating: () -> Double
		let sliderChanged: () -> Void
	}

	private func otherRatingCells(min: Double, max: Double) -> [RatingCellProbe] {
		let fatigue = ContinuousFatigueRatingTableViewCell()
		fatigue.ratingSlider = UISlider()
		fatigue.ratingTextField = UITextField()
		fatigue.ratingRangeLabel = UILabel()
		fatigue.minRating = min
		fatigue.maxRating = max
		fatigue.rating = min
		let pain = ContinuousPainRatingTableViewCell()
		pain.ratingSlider = UISlider()
		pain.ratingTextField = UITextField()
		pain.ratingRangeLabel = UILabel()
		pain.minRating = min
		pain.maxRating = max
		pain.rating = min
		return [
			RatingCellProbe(name: "Fatigue", slider: fatigue.ratingSlider,
				setRating: { fatigue.rating = $0 }, rating: { fatigue.rating },
				sliderChanged: { fatigue.sliderValueChanged(fatigue) }),
			RatingCellProbe(name: "Pain", slider: pain.ratingSlider,
				setRating: { pain.rating = $0 }, rating: { pain.rating },
				sliderChanged: { pain.sliderValueChanged(pain) }),
		]
	}

	private func ratingColors() -> [(String, (Double, Double, Double) -> UIColor, UIColor, UIColor)] {
		let mood = MoodUiUtilImpl()
		let fatigue = FatigueUiUtilImpl()
		let pain = PainUiUtilImpl()
		return [
			("Mood", { mood.colorForMood(rating: $0, minRating: $1, maxRating: $2) },
				MoodUiUtilImpl.minRatingColor, MoodUiUtilImpl.maxRatingColor),
			("Fatigue", { fatigue.colorForFatigue(rating: $0, minRating: $1, maxRating: $2) },
				FatigueUiUtilImpl.minRatingColor, FatigueUiUtilImpl.maxRatingColor),
			("Pain", { pain.colorForPain(rating: $0, minRating: $1, maxRating: $2) },
				PainUiUtilImpl.minRatingColor, PainUiUtilImpl.maxRatingColor),
		]
	}

	private func assertColor(_ color: UIColor, matches expected: UIColor, _ name: String,
		file: StaticString = #file, line: UInt = #line) {
		var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
		var expectedRed: CGFloat = 0, expectedGreen: CGFloat = 0, expectedBlue: CGFloat = 0, expectedAlpha: CGFloat = 0
		XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha), name, file: file, line: line)
		XCTAssertTrue(expected.getRed(&expectedRed, green: &expectedGreen, blue: &expectedBlue, alpha: &expectedAlpha),
			name, file: file, line: line)
		for (actual, wanted) in [(red, expectedRed), (green, expectedGreen), (blue, expectedBlue), (alpha, expectedAlpha)] {
			XCTAssertTrue(actual.isFinite, name, file: file, line: line)
			XCTAssertEqual(actual, wanted, accuracy: 0.000001, name, file: file, line: line)
		}
	}

	private final class FocusProbeTextView: UITextView {
		var focusRequests = 0
		override func becomeFirstResponder() -> Bool {
			focusRequests += 1
			return false
		}
	}
}

final class TextAttributeEditorFocusTests: UnitTest {
	func testTextEditorRequestsFocusAfterAppearanceInsteadOfDuringLoading() {
		let controller = TextAttributeValueViewController()
		let text = FocusProbeTextView()
		controller.textView = text
		controller.validationLabel = UILabel()
		controller.textAttribute = Activity.nameAttribute
		controller.currentValue = "Existing text"
		controller.view = UIView()
		controller.viewDidLoad()
		XCTAssertEqual(text.focusRequests, 0)
		XCTAssertEqual(text.text, "Existing text")
		XCTAssertTrue(text.delegate === controller)
		XCTAssertEqual(text.accessibilityIdentifier, "attribute value text")
		controller.viewDidAppear(false)
		XCTAssertEqual(text.focusRequests, 1)
	}

	private final class FocusProbeTextView: UITextView {
		var focusRequests = 0
		override func becomeFirstResponder() -> Bool {
			focusRequests += 1
			return true
		}
	}
}

final class GrouperEditorContainmentTests: UnitTest {
	func testGrouperEditorOwnsItsChooserAndLaysOutTheSaveControl() {
		let storyboard = UIStoryboard(name: "AttributeList", bundle: nil)
		let chooser = storyboard.instantiateViewController(withIdentifier: "attributedChooserViewController") as! AttributedChooserViewController
		let first = storyboard.instantiateViewController(withIdentifier: "attributeView") as! AttributeViewController
		let second = storyboard.instantiateViewController(withIdentifier: "attributeView") as! AttributeViewController
		fakeUiUtil.stubController(chooser, named: "attributedChooserViewController", from: "AttributeList")
		fakeUiUtil.stubController(first, second, named: "attributeView", from: "AttributeList")
		let editor = EditGrouperViewControllerImpl()
		let grouper = SameTimeUnitSampleGrouper(attributes: [CommonSampleAttributes.startDate], .weekOfYear)
		editor.currentGrouper = grouper
		editor.availableGroupers = [grouper]
		editor.notificationToSendWhenAccepted = .backgroundExportFinished
		editor.loadViewIfNeeded()
		editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
		editor.view.layoutIfNeeded()
		XCTAssertEqual(editor.children.count, 1)
		XCTAssertTrue(chooser.parent === editor)
		XCTAssertTrue(chooser.view.superview === editor.view)
		XCTAssertEqual(chooser.view.frame, editor.view.bounds)
		let save = chooser.scrollContentView.subviews.first { $0.accessibilityIdentifier == "save grouper button" }
		XCTAssertNotNil(save)
		if let save = save {
			XCTAssertGreaterThan(save.frame.height, 0)
			XCTAssertTrue(chooser.view.bounds.contains(save.convert(save.bounds, to: chooser.view)))
		}
		NotificationCenter.default.removeObserver(editor)
		NotificationCenter.default.removeObserver(chooser)
	}
}

class Test: XCTestCase {

	/// How long a test waits for UIKit to finish presenting, appearing or running queued main-queue work.
	/// It takes milliseconds locally, but a busy CI simulator has taken more than 5 seconds, so the
	/// same assertions failed or passed depending on the runner. A passing test never spends this budget.
	static let uiKitTimeout: TimeInterval = 20

	public final var injectionProvider: FakeInjectionProvider!

	override func record(_ issue: XCTIssue) {
		// Preserve the original failure and include the caller of a missing mock,
		// rather than only the generated mock's declaration in the result bundle.
		print("XCTest issue in \(name): \(issue.compactDescription)\n" + Thread.callStackSymbols.joined(separator: "\n"))
		super.record(issue)
	}

	override func setUp() {
		super.setUp()
		registerTypesWithDependencyInjection()
	}

	final func registerTypesWithDependencyInjection() {
		injectionProvider = FakeInjectionProvider()
		var types: [Any.Type] = []
		types.append(contentsOf: AttributeRestrictionsInjectionProvider().types)
		types.append(contentsOf: BooleanAlgebraInjectionProvider().types)
		types.append(contentsOf: CommonInjectionProvider().types)
		types.append(contentsOf: DataExportInjectionProvider().types)
		types.append(contentsOf: DataImportInjectionProvider().types)
		types.append(contentsOf: IntrospectiveInjectionProvider().types)
		types.append(contentsOf: PersistenceInjectionProvider(ObjectModelContainer.objectModel).types)
		types.append(contentsOf: QueriesInjectionProvider().types)
		types.append(contentsOf: SamplesInjectionProvider().types)
		types.append(contentsOf: SampleGroupersInjectionProvider().types)
		types.append(contentsOf: SampleGroupInformationInjectionProvider().types)
		types.append(contentsOf: SettingsInjectionProvider().types)

		injectionProvider.types = types
		// Replacing a provider can release managed objects that resolve Database
		// during cleanup. Publish the new provider only after its mocks are ready.
		configureInjectionProvider()
		DependencyInjector.register([injectionProvider])
	}

	func configureInjectionProvider() {}

	// MARK: - Helper Functions

	final func booleanExpressionPartListsMatch(_ first: [BooleanExpressionPart], _ second: [BooleanExpressionPart]) -> Bool {
		first.count == second.count && zip(first, second).allSatisfy { booleanExpressionPartsMatch($0, $1) }
	}

	final func booleanExpressionPartsMatch(_ first: BooleanExpressionPart, _ second: BooleanExpressionPart) -> Bool {
		if first.type != second.type {
			return false
		}
		if first.expression == nil && second.expression == nil {
			return true
		}
		guard let expression1 = first.expression, let expression2 = second.expression else {
			return false
		}
		return expression1.equalTo(expression2)
	}

}
