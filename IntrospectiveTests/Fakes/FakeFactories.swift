//
//  FakeFactories.swift
//  IntrospectiveTests
//
//  Hand-written fakes for factories and data access objects. Each one answers with the real
//  implementation unless a test stubs an answer, and records the calls that tests check.
//

import CoreData
import Foundation
import HealthKit

@testable import AttributeRestrictions
@testable import Attributes
@testable import DataImport
@testable import Introspective
@testable import Persistence
@testable import Queries
@testable import BooleanAlgebra
@testable import SampleGroupers
@testable import SampleGroupInformation
@testable import Samples

/// The error a fake throws for a throwing call that its test did not stub.
struct FakeNotStubbedError: Error, CustomStringConvertible {
	let call: String
	var description: String { "\(call) was not stubbed" }
}

final class FakeSampleFactory: SampleFactory {
	let realSampleFactory = SampleFactoryImpl()
	var allTypesToReturn: [Sample.Type]?
	var moodToReturn: Mood?
	private(set) var allTypesCallCount = 0

	func sampleTypeId(for sampleType: Sample.Type) -> Int16 {
		realSampleFactory.sampleTypeId(for: sampleType)
	}

	func sampleType(for id: Int16) throws -> Sample.Type {
		try realSampleFactory.sampleType(for: id)
	}

	func allTypes() -> [Sample.Type] {
		allTypesCallCount += 1
		return allTypesToReturn ?? realSampleFactory.allTypes()
	}

	func healthKitTypes() -> [HealthKitSample.Type] {
		realSampleFactory.healthKitTypes()
	}

	func activity(using transaction: Transaction) throws -> Activity {
		try realSampleFactory.activity(using: transaction)
	}

	func fatigue(using transaction: Transaction) throws -> Fatigue {
		try realSampleFactory.fatigue(using: transaction)
	}

	func heartRate(_ value: Double, _ date: Date) -> HeartRate {
		realSampleFactory.heartRate(value, date)
	}

	func heartRate(value: Double) -> HeartRate {
		realSampleFactory.heartRate(value: value)
	}

	func heartRate(_ sample: HKQuantitySample) -> HeartRate {
		realSampleFactory.heartRate(sample)
	}

	func medicationDose(using transaction: Transaction) throws -> MedicationDose {
		try realSampleFactory.medicationDose(using: transaction)
	}

	func mood(using transaction: Transaction) throws -> Mood {
		if let moodToReturn = moodToReturn { return moodToReturn }
		return try realSampleFactory.mood(using: transaction)
	}
}

final class FakeSampleGrouperFactory: SampleGrouperFactory {
	let realSampleGrouperFactory = SampleGrouperFactoryImpl()
	/// Returned by `groupDefinition(_:)` for any sample type when set.
	var groupDefinitionToReturn: GroupDefinition?
	private var grouperTypesByAttributes = [(attributes: [Attribute], types: [SampleGrouper.Type])]()

	func stubTypes(for attributes: [Attribute], returning types: [SampleGrouper.Type]) {
		grouperTypesByAttributes.append((attributes: attributes, types: types))
	}

	func typesFor(sampleType: Sample.Type) -> [SampleGrouper.Type] {
		realSampleGrouperFactory.typesFor(sampleType: sampleType)
	}

	func typesFor(attributes: [Attribute]) -> [SampleGrouper.Type] {
		let stub = grouperTypesByAttributes.last {
			$0.attributes.count == attributes.count && zip($0.attributes, attributes).allSatisfy { $0.equalTo($1) }
		}
		return stub?.types ?? realSampleGrouperFactory.typesFor(attributes: attributes)
	}

	func groupersFor(sampleType: Sample.Type) -> [SampleGrouper] {
		realSampleGrouperFactory.groupersFor(sampleType: sampleType)
	}

	func groupersFor(attributes: [Attribute]) -> [SampleGrouper] {
		realSampleGrouperFactory.groupersFor(attributes: attributes)
	}

	func groupDefinition(_ sampleType: Sample.Type) -> GroupDefinition {
		groupDefinitionToReturn ?? realSampleGrouperFactory.groupDefinition(sampleType)
	}
}

final class FakeSampleGroupInformationFactory: SampleGroupInformationFactory {
	let realSampleGroupInformationFactory = SampleGroupInformationFactoryImpl()
	/// Returned by `initInformation(_:_:)` for any arguments when set.
	var informationToReturn: SampleGroupInformation?
	/// Returned by `getApplicableInformationTypes(forAttribute:)` for any attribute when set.
	var applicableInformationTypesToReturn: [SampleGroupInformation.Type]?

	func getApplicableInformationTypes(forAttribute attribute: Attribute) -> [SampleGroupInformation.Type] {
		applicableInformationTypesToReturn
			?? realSampleGroupInformationFactory.getApplicableInformationTypes(forAttribute: attribute)
	}

	func getApplicableNumericInformationTypes(forAttribute attribute: Attribute) -> [SampleGroupInformation.Type] {
		realSampleGroupInformationFactory.getApplicableNumericInformationTypes(forAttribute: attribute)
	}

	func initInformation(_ informationType: SampleGroupInformation.Type, _ attribute: Attribute) -> SampleGroupInformation {
		informationToReturn ?? realSampleGroupInformationFactory.initInformation(informationType, attribute)
	}
}

final class FakeImporterFactory: ImporterFactory {
	var aTrackerActivityImporterToReturn: ATrackerActivityImporter?

	func wellnessMoodImporter() throws -> WellnessMoodImporter {
		throw FakeNotStubbedError(call: "wellnessMoodImporter()")
	}

	func introspectiveMoodImporter() throws -> IntrospectiveMoodImporter {
		throw FakeNotStubbedError(call: "introspectiveMoodImporter()")
	}

	func easyPillMedicationImporter() throws -> EasyPillMedicationImporter {
		throw FakeNotStubbedError(call: "easyPillMedicationImporter()")
	}

	func easyPillMedicationDoseImporter() throws -> EasyPillMedicationDoseImporter {
		throw FakeNotStubbedError(call: "easyPillMedicationDoseImporter()")
	}

	func introspectiveMedicationImporter() throws -> IntrospectiveMedicationImporter {
		throw FakeNotStubbedError(call: "introspectiveMedicationImporter()")
	}

	func aTrackerActivityImporter() throws -> ATrackerActivityImporter {
		guard let importer = aTrackerActivityImporterToReturn else {
			throw FakeNotStubbedError(call: "aTrackerActivityImporter()")
		}
		return importer
	}

	func introspectiveActivityImporter() throws -> IntrospectiveActivityImporter {
		throw FakeNotStubbedError(call: "introspectiveActivityImporter()")
	}
}

final class FakeAttributeRestrictionFactory: AttributeRestrictionFactory {
	let realAttributeRestrictionFactory = AttributeRestrictionFactoryImpl()
	private var restrictionTypesByAttribute = [(attribute: Attribute, types: [AttributeRestriction.Type])]()
	private var initializedRestrictions = [(type: AttributeRestriction.Type, attribute: Attribute, restriction: AttributeRestriction)]()

	func stubInitialize(
		type: AttributeRestriction.Type,
		forAttribute attribute: Attribute,
		returning restriction: AttributeRestriction
	) {
		initializedRestrictions.append((type: type, attribute: attribute, restriction: restriction))
	}

	func stubTypes(for attribute: Attribute, returning types: [AttributeRestriction.Type]) {
		restrictionTypesByAttribute.append((attribute: attribute, types: types))
	}

	func typesFor(_ attribute: Attribute) -> [AttributeRestriction.Type] {
		restrictionTypesByAttribute.last { $0.attribute.equalTo(attribute) }?.types
			?? realAttributeRestrictionFactory.typesFor(attribute)
	}

	func initialize(type: AttributeRestriction.Type, forAttribute attribute: Attribute) -> AttributeRestriction {
		if let stub = initializedRestrictions.last(where: { $0.type == type && $0.attribute.equalTo(attribute) }) {
			return stub.restriction
		}
		return realAttributeRestrictionFactory.initialize(type: type, forAttribute: attribute)
	}
}

final class FakeCoachMarkFactory: CoachMarkFactory {
	var controllerToReturn: CoachMarksControllerProtocol?

	func controller() -> CoachMarksControllerProtocol {
		controllerToReturn ?? CoachMarkFactoryImpl().controller()
	}
}

final class FakeMoodDAO: MoodDAO {
	struct CreatedMood {
		let timestamp: Date
		let rating: Double
		let min: Double?
		let max: Double?
		let note: String?
	}

	/// Returned by `getMoods(from:to:)` for any dates. When `nil`, the call throws.
	var moodsToReturn: [Mood]?
	var onGetMoods: ((Date?, Date?) -> Void)?
	/// Thrown by `getMoods(from:to:)` when set.
	var getMoodsError: Error?
	var createdMoodToReturn: Mood?
	var mostRecentMoodToReturn: Mood?
	private(set) var getMoodsCallCount = 0
	private(set) var createdMoods = [CreatedMood]()

	func getMoods(from minDate: Date?, to maxDate: Date?) throws -> [Mood] {
		getMoodsCallCount += 1
		onGetMoods?(minDate, maxDate)
		if let getMoodsError = getMoodsError { throw getMoodsError }
		guard let moods = moodsToReturn else { throw FakeNotStubbedError(call: "getMoods(from:to:)") }
		return moods
	}

	func createMood(timestamp: Date, rating: Double, min: Double?, max: Double?, note: String?) throws -> Mood {
		createdMoods.append(CreatedMood(timestamp: timestamp, rating: rating, min: min, max: max, note: note))
		guard let mood = createdMoodToReturn else { throw FakeNotStubbedError(call: "createMood(timestamp:rating:min:max:note:)") }
		return mood
	}

	func getMostRecentMood() throws -> Mood? {
		mostRecentMoodToReturn
	}
}

/// The real activity data access object, except that a test sets the most recent activity end date.
final class FakeActivityDAO: ActivityDAO {
	let realActivityDAO = ActivityDAOImpl()
	var mostRecentActivityEndDate: Date?

	func getActivities(from minDate: Date?, to maxDate: Date?) throws -> [Activity] {
		try realActivityDAO.getActivities(from: minDate, to: maxDate)
	}

	func getAllActivitiesForToday(_ activityDefinition: ActivityDefinition) throws -> [Activity] {
		try realActivityDAO.getAllActivitiesForToday(activityDefinition)
	}

	func getMostRecentActivityEndDate() throws -> Date? {
		mostRecentActivityEndDate
	}

	func getMostRecentlyStartedActivity(for activityDefinition: ActivityDefinition) throws -> Activity? {
		try realActivityDAO.getMostRecentlyStartedActivity(for: activityDefinition)
	}

	func getMostRecentlyStartedIncompleteActivity(for activityDefinition: ActivityDefinition) throws -> Activity? {
		try realActivityDAO.getMostRecentlyStartedIncompleteActivity(for: activityDefinition)
	}

	func getDefinitionWith(name: String) throws -> ActivityDefinition? {
		try realActivityDAO.getDefinitionWith(name: name)
	}

	func activityDefinitionWithNameExists(_ name: String) throws -> Bool {
		try realActivityDAO.activityDefinitionWithNameExists(name)
	}

	func hasUnfinishedActivity(_ activityDefinition: ActivityDefinition) throws -> Bool {
		try realActivityDAO.hasUnfinishedActivity(activityDefinition)
	}

	@discardableResult
	func startActivity(_ definition: ActivityDefinition, withNote note: String?) throws -> Activity {
		try realActivityDAO.startActivity(definition, withNote: note)
	}

	@discardableResult
	func stopMostRecentlyStartedIncompleteActivity(for activityDefinition: ActivityDefinition) throws -> Activity {
		try realActivityDAO.stopMostRecentlyStartedIncompleteActivity(for: activityDefinition)
	}

	@discardableResult
	func stopMostRecentlyStartedIncompleteActivity() throws -> Activity {
		try realActivityDAO.stopMostRecentlyStartedIncompleteActivity()
	}

	@discardableResult
	func stopAllActivities() throws -> [Activity] {
		try realActivityDAO.stopAllActivities()
	}

	func autoIgnoreIfAppropriate(_ activity: Activity, end: Date) -> Bool {
		realActivityDAO.autoIgnoreIfAppropriate(activity, end: end)
	}

	@discardableResult
	func createDefinition(
		name: String,
		description: String?,
		source: Sources.ActivitySourceNum,
		recordScreenIndex: Int16?,
		autoNote: Bool?,
		using transaction: Transaction?
	) throws -> ActivityDefinition {
		try realActivityDAO.createDefinition(
			name: name,
			description: description,
			source: source,
			recordScreenIndex: recordScreenIndex,
			autoNote: autoNote,
			using: transaction
		)
	}

	@discardableResult
	func createActivity(
		definition: ActivityDefinition,
		startDate: Date,
		startDateSetAt: Date?,
		source: Sources.ActivitySourceNum,
		endDate: Date?,
		endDateSetAt: Date?,
		note: String?,
		extraTags: [Tag],
		using transaction: Transaction?
	) throws -> Activity {
		try realActivityDAO.createActivity(
			definition: definition,
			startDate: startDate,
			startDateSetAt: startDateSetAt,
			source: source,
			endDate: endDate,
			endDateSetAt: endDateSetAt,
			note: note,
			extraTags: extraTags,
			using: transaction
		)
	}
}

/// The real query factory, except for the queries a test stubs. Records the parts each stubbable query was built from.
final class FakeQueryFactory: QueryFactory {
	let realQueryFactory = QueryFactoryImpl()

	var activityQueryResult: Result<ActivityQuery, Error>?
	var bloodPressureQueryResult: Result<BloodPressureQuery, Error>?
	var bmiQueryResult: Result<BodyMassIndexQuery, Error>?
	var leanBodyMassQueryResult: Result<LeanBodyMassQuery, Error>?
	var medicationDoseQueryResult: Result<MedicationDoseQuery, Error>?
	var restingHeartRateQueryResult: Result<RestingHeartRateQuery, Error>?
	var sexualActivityQueryResult: Result<SexualActivityQuery, Error>?
	var heartRateQueryResult: Result<HeartRateQuery, Error>?
	var moodQueryResult: Result<MoodQuery, Error>?
	var sleepQueryResult: Result<SleepQuery, Error>?
	var weightQueryResult: Result<WeightQuery, Error>?
	/// What `sampleTypeFor(_:)` gives. Without it, the real factory answers.
	var sampleTypeForResult: Result<Sample.Type, Error>?
	private var queriesBySampleType = [(sampleType: Sample.Type, query: Query)]()
	private var queriesForAnySampleType = StubAnswers<Query>()

	private(set) var heartRateQueryParts = [[BooleanExpressionPart]]()
	private(set) var moodQueryParts = [[BooleanExpressionPart]]()
	private(set) var queryForSampleTypes = [Sample.Type]()

	func stubQuery(for sampleType: Sample.Type, returning query: Query) {
		queriesBySampleType.append((sampleType: sampleType, query: query))
	}

	/// Makes `queryFor(_:)` give these queries in order for any sample type that has no stub of its own.
	func stubQueries(_ queries: [Query]) {
		queriesForAnySampleType.set(queries)
	}

	func activityQuery() -> ActivityQuery { realQueryFactory.activityQuery() }
	func activityQuery(_ parts: [BooleanExpressionPart]) throws -> ActivityQuery {
		if let activityQueryResult = activityQueryResult { return try activityQueryResult.get() }
		return try realQueryFactory.activityQuery(parts)
	}
	func bloodPressureQuery() -> BloodPressureQuery { realQueryFactory.bloodPressureQuery() }
	func bloodPressureQuery(_ parts: [BooleanExpressionPart]) throws -> BloodPressureQuery {
		if let bloodPressureQueryResult = bloodPressureQueryResult { return try bloodPressureQueryResult.get() }
		return try realQueryFactory.bloodPressureQuery(parts)
	}
	func bmiQuery() -> BodyMassIndexQuery { realQueryFactory.bmiQuery() }
	func bmiQuery(_ parts: [BooleanExpressionPart]) throws -> BodyMassIndexQuery {
		if let bmiQueryResult = bmiQueryResult { return try bmiQueryResult.get() }
		return try realQueryFactory.bmiQuery(parts)
	}
	func dietarySugarQuery() -> DietarySugarQuery { realQueryFactory.dietarySugarQuery() }
	func dietarySugarQuery(_ parts: [BooleanExpressionPart]) throws -> DietarySugarQuery {
		try realQueryFactory.dietarySugarQuery(parts)
	}
	func fatigueQuery() -> FatigueQuery { realQueryFactory.fatigueQuery() }
	func fatigueQuery(_ parts: [BooleanExpressionPart]) throws -> FatigueQuery { try realQueryFactory.fatigueQuery(parts) }
	func heartRateQuery() -> HeartRateQuery { realQueryFactory.heartRateQuery() }
	func heartRateQuery(_ parts: [BooleanExpressionPart]) throws -> HeartRateQuery {
		heartRateQueryParts.append(parts)
		if let heartRateQueryResult = heartRateQueryResult { return try heartRateQueryResult.get() }
		return try realQueryFactory.heartRateQuery(parts)
	}
	func leanBodyMassQuery() -> LeanBodyMassQuery { realQueryFactory.leanBodyMassQuery() }
	func leanBodyMassQuery(_ parts: [BooleanExpressionPart]) throws -> LeanBodyMassQuery {
		if let leanBodyMassQueryResult = leanBodyMassQueryResult { return try leanBodyMassQueryResult.get() }
		return try realQueryFactory.leanBodyMassQuery(parts)
	}
	func medicationDoseQuery() -> MedicationDoseQuery { realQueryFactory.medicationDoseQuery() }
	func medicationDoseQuery(_ parts: [BooleanExpressionPart]) throws -> MedicationDoseQuery {
		if let medicationDoseQueryResult = medicationDoseQueryResult { return try medicationDoseQueryResult.get() }
		return try realQueryFactory.medicationDoseQuery(parts)
	}
	func moodQuery() -> MoodQuery { realQueryFactory.moodQuery() }
	func moodQuery(_ parts: [BooleanExpressionPart]) throws -> MoodQuery {
		moodQueryParts.append(parts)
		if let moodQueryResult = moodQueryResult { return try moodQueryResult.get() }
		return try realQueryFactory.moodQuery(parts)
	}
	func painQuery() -> PainQuery { realQueryFactory.painQuery() }
	func painQuery(_ parts: [BooleanExpressionPart]) throws -> PainQuery { try realQueryFactory.painQuery(parts) }
	func restingHeartRateQuery() -> RestingHeartRateQuery { realQueryFactory.restingHeartRateQuery() }
	func restingHeartRateQuery(_ parts: [BooleanExpressionPart]) throws -> RestingHeartRateQuery {
		if let restingHeartRateQueryResult = restingHeartRateQueryResult { return try restingHeartRateQueryResult.get() }
		return try realQueryFactory.restingHeartRateQuery(parts)
	}
	func sexualActivityQuery() -> SexualActivityQuery { realQueryFactory.sexualActivityQuery() }
	func sexualActivityQuery(_ parts: [BooleanExpressionPart]) throws -> SexualActivityQuery {
		if let sexualActivityQueryResult = sexualActivityQueryResult { return try sexualActivityQueryResult.get() }
		return try realQueryFactory.sexualActivityQuery(parts)
	}
	func sleepQuery() -> SleepQuery { realQueryFactory.sleepQuery() }
	func sleepQuery(_ parts: [BooleanExpressionPart]) throws -> SleepQuery {
		if let sleepQueryResult = sleepQueryResult { return try sleepQueryResult.get() }
		return try realQueryFactory.sleepQuery(parts)
	}
	func stepsQuery() -> StepsQuery { realQueryFactory.stepsQuery() }
	func stepsQuery(_ parts: [BooleanExpressionPart]) throws -> StepsQuery { try realQueryFactory.stepsQuery(parts) }
	func weightQuery() -> WeightQuery { realQueryFactory.weightQuery() }
	func weightQuery(_ parts: [BooleanExpressionPart]) throws -> WeightQuery {
		if let weightQueryResult = weightQueryResult { return try weightQueryResult.get() }
		return try realQueryFactory.weightQuery(parts)
	}

	func queryFor(_ sampleType: Sample.Type) throws -> Query {
		queryForSampleTypes.append(sampleType)
		if let stub = queriesBySampleType.last(where: { $0.sampleType == sampleType }) { return stub.query }
		if let query = queriesForAnySampleType.next() { return query }
		return try realQueryFactory.queryFor(sampleType)
	}

	func sampleTypeFor(_ query: Query) throws -> Sample.Type {
		if let sampleTypeForResult = sampleTypeForResult { return try sampleTypeForResult.get() }
		return try realQueryFactory.sampleTypeFor(query)
	}
}
