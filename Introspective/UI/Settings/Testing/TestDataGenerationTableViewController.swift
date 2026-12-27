//
//  TestDataGenerationTableViewController.swift
//  Introspective
//
//  Created by Bryan Nova on 8/31/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import NotificationBannerSwift
import SwiftDate
import UIKit

import Common
import DependencyInjection
import Persistence
import Samples
import Settings

final class TestDataGenerationTableViewController: UITableViewController {
	// MARK: - Static Variables

	private typealias Me = TestDataGenerationTableViewController
	// These are the Health fixture constructors implemented below. Other legacy
	// and catalog types must not prompt for access when this screen generates data.
	private static let generatedHealthTypes: [Sample.Type] = [BloodPressure.self, BodyMassIndex.self,
		HeartRate.self, LeanBodyMass.self, RestingHeartRate.self, SexualActivity.self, Sleep.self, Weight.self]

	// MARK: Notification Names

	public static let numberOfDaysChanged = Notification.Name("numberOfDaysChanged")
	public static let samplesPerHourChanged = Notification.Name("samplesPerHourChanged")
	public static let shouldGenerateSampleTypeChanged = Notification.Name("shouldGenerateSampleTypeChanged")

	// MARK: - Structs / Enums / Classes

	public struct Options: Sendable {
		public var shouldGenerate: Bool = false
		public var numberOfDays: Int = 5
		public var samplesPerHour: Int = 5
		public init() {}
	}

	// MARK: - Instance Variables

	private final var sampleTypeOptions = [String: Options]()
	private final var generateTestDataButton: UIBarButtonItem!
	// Keep new read-only Health types out of the existing developer fixture controls.
	private lazy var generationTypes: [Sample.Type] = injected(SampleFactory.self).allTypes()
		.filter { !($0 is HealthCatalogSample.Type) }

	// MARK: - UIViewController Overrides

	public final override func viewDidLoad() {
		super.viewDidLoad()

		generateTestDataButton = UIBarButtonItem(
			title: "Generate",
			style: .done,
			target: self,
			action: #selector(generateTestData)
		)
		let enableAllButton = barButton(title: "☑️ All", action: #selector(enableAllDataTypes))
		navigationItem.rightBarButtonItems = [
			generateTestDataButton,
			enableAllButton,
		]

		observe(selector: #selector(samplesPerHourChanged), name: Me.samplesPerHourChanged)
		observe(selector: #selector(numberOfDaysChanged), name: Me.numberOfDaysChanged)
		observe(selector: #selector(shouldGenerateSampleTypeChanged), name: Me.shouldGenerateSampleTypeChanged)
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	// MARK: - Table View Data Source

	public final override func numberOfSections(in _: UITableView) -> Int {
		1
	}

	public final override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int {
		generationTypes.count
	}

	public final override func tableView(
		_ tableView: UITableView,
		cellForRowAt indexPath: IndexPath
	) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(
			withIdentifier: "sampleType",
			for: indexPath
		) as! TestDataCreationSampleTypeTableViewCell
		cell.sampleType = generationTypes[indexPath.row]
		cell.options = getOptions(for: cell.sampleType)
		return cell
	}

	// MARK: - Table View Delegate

	public final override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		let sampleType = generationTypes[indexPath.row]
		setShouldGenerate(for: sampleType, to: !shouldGenerate(sampleType))
		tableView.deselectRow(at: indexPath, animated: false)
		tableView.reloadData()
	}

	public final override func tableView(_: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
		let sampleType = generationTypes[indexPath.row]
		if shouldGenerate(sampleType) {
			return 139
		}
		return 49
	}

	// MARK: - Received Notifications

	@objc private final func shouldGenerateSampleTypeChanged(notification: Notification) {
		if
			let sampleType: Sample.Type? = value(for: .sampleType, from: notification),
			let generate: Bool = value(for: .shouldGenerate, from: notification) {
			setShouldGenerate(for: sampleType!, to: generate)
			tableView.reloadData()
		}
	}

	@objc private final func numberOfDaysChanged(notification: Notification) {
		if
			let sampleType: Sample.Type? = value(for: .sampleType, from: notification),
			let days: Int = value(for: .number, from: notification) {
			setNumberOfDays(for: sampleType!, to: days)
		}
	}

	@objc private final func samplesPerHourChanged(notification: Notification) {
		if
			let sampleType: Sample.Type? = value(for: .sampleType, from: notification),
			let samplesPerHour: Int = value(for: .number, from: notification) {
			setSamplesPerHour(for: sampleType!, to: samplesPerHour)
		}
	}

	// MARK: - Button Actions

	@objc private func enableAllDataTypes(_: Any) {
		for type in generationTypes {
			setShouldGenerate(for: type, to: true)
		}
		DispatchQueue.main.async { self.tableView.reloadData() }
	}

	@objc private final func generateTestData(_: Any) {
		navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = false }
		tableView.isUserInteractionEnabled = false
		post(SettingsTableViewController.disableGenerateTestData)

		let selectedHealthTypes = Me.generatedHealthTypes.filter { shouldGenerate($0) }
		// Generation runs off the main thread, so it works from a copy of the choices on screen.
		let generator = TestDataGenerator(options: sampleTypeOptions)
		HealthKitDataTestUtil.requestGenerationAuthorization(for: selectedHealthTypes) { error in
			if let error = error {
				self.finishedGenerating(error: error)
				return
			}
			DispatchQueue.global(qos: .userInitiated).async {
				do {
					try generator.generate()
					self.finishedGenerating(error: nil)
				} catch { self.finishedGenerating(error: error) }
			}
			DispatchQueue.main.async {
				self.navigationController?.popViewController(animated: false)
			}
		}
	}

	private nonisolated func finishedGenerating(error: Error?) {
		DispatchQueue.main.async { MainActor.assumeIsolated {
			self.navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = true }
			self.tableView.isUserInteractionEnabled = true
			self.post(SettingsTableViewController.enableGenerateTestData)
			if let error = error {
				NotificationBanner(title: "Could not generate test data", subtitle: error.localizedDescription, style: .danger).show()
			} else {
				NotificationBanner(title: "Finished generating test data", style: .success).show()
			}
		} }
	}

	// MARK: - Helper Functions

	private final func getOptions(for sampleType: Sample.Type) -> Options {
		sampleTypeOptions[sampleType.name] ?? Options()
	}

	private final func shouldGenerate(_ sampleType: Sample.Type) -> Bool {
		getOptions(for: sampleType).shouldGenerate
	}

	private final func numberOfDays(for sampleType: Sample.Type) -> Int {
		getOptions(for: sampleType).numberOfDays
	}

	private final func samplesPerHour(for sampleType: Sample.Type) -> Int {
		getOptions(for: sampleType).samplesPerHour
	}

	private final func setShouldGenerate(for sampleType: Sample.Type, to value: Bool) {
		setOption(sampleType) { options in options.shouldGenerate = value }
	}

	private final func setNumberOfDays(for sampleType: Sample.Type, to value: Int) {
		setOption(sampleType) { options in options.numberOfDays = value }
	}

	private final func setSamplesPerHour(for sampleType: Sample.Type, to value: Int) {
		setOption(sampleType) { options in options.samplesPerHour = value }
	}

	private final func setOption(_ sampleType: Sample.Type, _ setter: @escaping (inout Options) -> Void) {
		var options: Options = getOptions(for: sampleType)
		setter(&options)
		sampleTypeOptions[sampleType.name] = options
	}
}

/// Builds the fixture data. It holds only a copy of the screen's choices, so it can run off the main thread.
private struct TestDataGenerator: Sendable {
	private typealias Me = TestDataGenerator
	typealias Options = TestDataGenerationTableViewController.Options

	// MARK: Value Ranges

	private static let activityDurationHoursRange: (min: Int, max: Int) = (min: 1, max: 10)
	private static let activityDurationMinutesRange: (min: Int, max: Int) = (min: 0, max: 60)
	private static let bloodPressureRange: (
		systolic: (min: Double, max: Double),
		diastolic: (min: Double, max: Double)
	) = (systolic: (min: 100, max: 140), diastolic: (min: 50, max: 100))
	private static let bmiRange: (min: Double, max: Double) = (min: 15, max: 50)
	private static let heartRateRange: (min: Double, max: Double) = (min: 45, max: 200)
	private static let leanBodyMassRange: (min: Double, max: Double) = (min: 120, max: 150)
	private static let medicationDoseAmountRange: (min: Double, max: Double) = (min: 10, max: 100)
	private static let moodRatingRange: (min: Double, max: Double) = (
		min: 0,
		max: injected(Settings.self).maxMood
	)
	private static let sleepHoursRange: (min: Int, max: Int) = (min: 5, max: 10)
	private static let weightRange: (min: Double, max: Double) = (min: 100, max: 200)

	// MARK: Fake Data Strings

	private static let names = [
		"1a",
		"2b",
		"3c",
		"4d",
		"abcd",
	]
	private static let moodNotes = [
		"Not feeling too great", nil,
		"Today was a great day", nil,
		"I'm a little teapot", nil,
		"This\nhas\nmultiple\nlines", nil,
		"This is a note", nil,
	]

	// MARK: - Instance Variables

	let options: [String: Options]

	// MARK: - Generation

	func generate() throws {
		var activityDefinitions = [ActivityDefinition]()
		if shouldGenerate(Activity.self) {
			let transaction = injected(Database.self).transaction()
			activityDefinitions = createRandomActivityDefinitions(using: transaction)
			try! transaction.commit()
		}
		var medications = [Medication]()
		if shouldGenerate(MedicationDose.self) {
			let transaction = injected(Database.self).transaction()
			medications = createRandomMedications(using: transaction)
			try! transaction.commit()
		}

		createSamples(Activity.self) { date, transaction in
			let hoursAgo = try! abs(
				injected(CalendarUtil.self)
					.distance(from: date, to: Date(), in: .hour)
			)
			createRandomActivity(Date() - hoursAgo.hours, activityDefinitions, using: transaction)
		}
		try createSamples(BloodPressure.self) { bloodPressures, date in
			bloodPressures.append(randomBloodPressure(date))
		}
		try createSamples(BodyMassIndex.self) { bmis, date in
			bmis.append(BodyMassIndex(randomDouble(Me.bmiRange), date))
		}
		try createSamples(HeartRate.self) { heartRates, date in
			heartRates.append(HeartRate(randomDouble(Me.heartRateRange), date))
		}
		try createSamples(LeanBodyMass.self) { leanBodyMasses, date in
			leanBodyMasses.append(LeanBodyMass(randomDouble(Me.leanBodyMassRange), date))
		}
		createSamples(MedicationDose.self) { date, transaction in
			createRandomMedicationDose(date, medications, using: transaction)
		}
		createSamples(MoodImpl.self) { date, transaction in
			createRandomMood(date, using: transaction)
		}
		try createSamples(RestingHeartRate.self) { restingHeartRates, date in
			restingHeartRates.append(RestingHeartRate(randomDouble(Me.heartRateRange), date))
		}
		try createSamples(SexualActivity.self) { sexualActivities, date in
			sexualActivities.append(randomSexualActivity(date))
		}
		try createSamples(Sleep.self) { sleepRecords, date in
			let daysAgo = try! abs(
				injected(CalendarUtil.self)
					.distance(from: date, to: Date(), in: .day)
			)
			sleepRecords.append(randomSleepSample(daysAgo))
		}
		try createSamples(Weight.self) { weights, date in
			weights.append(Weight(randomDouble(Me.weightRange), date))
		}
	}

	// MARK: - Data Generation Helper Functions

	func createSamples<SampleType: CoreDataSample>(
		_ sampleType: SampleType.Type,
		_ createSample: (Date, Transaction) -> Void
	) {
		let transaction = injected(Database.self).transaction()

		for daysAgo in 0 ... numberOfDays(for: sampleType) {
			for hoursAgo in 0 ... 23 {
				for sampleNum in 0 ... samplesPerHour(for: sampleType) {
					if shouldGenerate(sampleType) {
						let minutesAgo: Int = 60 * sampleNum / samplesPerHour(for: sampleType)
						let date = Date() - daysAgo.days - hoursAgo.hours - minutesAgo.minutes
						createSample(date, transaction)
					}
				}
			}
		}

		try! transaction.commit()
	}

	func createSamples<SampleType: HealthKitSample>(
		_ sampleType: SampleType.Type,
		_ createSample: (inout [SampleType], Date) -> Void
	) throws {
		guard shouldGenerate(sampleType) else { return }

		var samples = [SampleType]()

		for daysAgo in 0 ... numberOfDays(for: sampleType) {
			for hoursAgo in 0 ... 23 {
				for sampleNum in 0 ... samplesPerHour(for: sampleType) {
					let minutesAgo: Int = 60 * sampleNum / samplesPerHour(for: sampleType)
					let date = Date() - daysAgo.days - hoursAgo.hours - minutesAgo.minutes
					createSample(&samples, date)
				}
			}
		}

		try HealthKitDataTestUtil.saveGeneratedSamples(samples)
	}

	func createRandomActivity(
		_ date: Date,
		_ activityDefinitions: [ActivityDefinition],
		using transaction: Transaction
	) {
		let activity = try! transaction.new(Activity.self)
		activity.definition = try! transaction.pull(savedObject: randomEntry(activityDefinitions))
		activity.start = date
		if randomInt((min: 0, max: 1)) == 0 {
			activity.end = date + randomInt(Me.activityDurationHoursRange)
				.hours + randomInt(Me.activityDurationMinutesRange).minutes
		}
	}

	func createRandomActivityDefinitions(using transaction: Transaction) -> [ActivityDefinition] {
		var activityDefinitions = try! injected(Database.self).query(ActivityDefinition.fetchRequest())
		let numberOfDefinitionsToCreate = max(0, Me.names.count - activityDefinitions.count)
		for i in 0 ..< numberOfDefinitionsToCreate {
			let definition = try! transaction.new(ActivityDefinition.self)
			definition.name = Me.names[i]
			definition.recordScreenIndex = Int16(activityDefinitions.count)
			activityDefinitions.append(definition)
		}
		return activityDefinitions
	}

	func randomBloodPressure(_ date: Date) -> BloodPressure {
		BloodPressure(
			systolic: randomDouble(Me.bloodPressureRange.systolic),
			diastolic: randomDouble(Me.bloodPressureRange.diastolic),
			date
		)
	}

	func createRandomMedications(using transaction: Transaction) -> [Medication] {
		var medications = try! transaction.query(Medication.fetchRequest())
		let numberOfMedicationsToCreate = Me.names.count - medications.count
		for i in 0 ..< numberOfMedicationsToCreate {
			let medication = try! transaction.new(Medication.self)
			medication.name = Me.names[i]
			medication.recordScreenIndex = Int16(medications.count)
			medications.append(medication)
		}
		return medications
	}

	func createRandomMedicationDose(
		_ date: Date,
		_ medications: [Medication],
		using transaction: Transaction
	) {
		let medicationDose = try! transaction.new(MedicationDose.self)
		medicationDose.date = date
		medicationDose.dosage = Dosage(randomDouble(Me.medicationDoseAmountRange), "mg")
		medicationDose.medication = try! transaction.pull(savedObject: randomEntry(medications))
		medicationDose.medication.addToDoses(medicationDose)
	}

	func createRandomMood(_ date: Date, using transaction: Transaction) {
		let mood = try! transaction.new(MoodImpl.self)
		mood.date = date
		mood.maxRating = injected(Settings.self).maxMood
		mood.rating = randomDouble(Me.moodRatingRange)
		mood.note = randomEntry(Me.moodNotes)
	}

	func randomSexualActivity(_ date: Date) -> SexualActivity {
		let sexualActivity = SexualActivity(date)
		sexualActivity.protectionUsed = randomEntry(SexualActivity.Protection.allValues)
		return sexualActivity
	}

	func randomSleepSample(_ daysAgo: Int) -> Sleep {
		let sleepStartDate = injected(CalendarUtil.self).start(of: .day, in: Date() - daysAgo.days) -
			randomInt((min: 0, max: 2)).hours -
			randomInt((min: 0, max: 59)).minutes
		let sleep = Sleep(startDate: sleepStartDate, endDate: sleepStartDate + randomInt(Me.sleepHoursRange).hours)
		sleep.state = randomEntry(Sleep.State.allValues)
		return sleep
	}

	func randomEntry<EntryType>(_ array: [EntryType]) -> EntryType {
		array[randomInt((min: 0, max: array.count - 1))]
	}

	func randomInt(_ range: (min: Int, max: Int)) -> Int {
		Int.random(in: range.min ... range.max)
	}

	func randomDouble(_ range: (min: Double, max: Double)) -> Double {
		Double.random(in: range.min ... range.max)
	}

	// MARK: - Options

	private func shouldGenerate(_ sampleType: Sample.Type) -> Bool {
		(options[sampleType.name] ?? Options()).shouldGenerate
	}

	private func numberOfDays(for sampleType: Sample.Type) -> Int {
		(options[sampleType.name] ?? Options()).numberOfDays
	}

	private func samplesPerHour(for sampleType: Sample.Type) -> Int {
		(options[sampleType.name] ?? Options()).samplesPerHour
	}
}
