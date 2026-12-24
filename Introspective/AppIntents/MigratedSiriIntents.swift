//
//  MigratedSiriIntents.swift
//  Introspective
//
//  App Intents that replace the SiriKit custom intents in SiriIntents/*.intentdefinition.
//  Each one adopts CustomIntentMigratedAppIntent with the old intent's class name, and its
//  parameters keep the old names and equivalent types, so shortcuts that people already built
//  with the old actions keep working. They run in the app, which the system launches in the
//  background, so the app's own dependency setup applies.
//

import AppIntents
import CoreData
import Foundation
import SwiftDate

import Common
import DependencyInjection
import Persistence
import Samples
import Settings

// MARK: - Shared helpers

/// The error text the old handlers spoke, kept so a failed shortcut reads the same.
struct MigratedIntentError: Error, CustomLocalizedStringResourceConvertible {
	let message: String
	init(_ message: String) { self.message = message }
	init(_ error: Error) {
		if let displayable = error as? DisplayableError {
			var text = displayable.displayableTitle
			if let description = displayable.displayableDescription { text += ": " + description }
			message = text
		} else if let localized = (error as? LocalizedError)?.errorDescription {
			message = localized
		} else {
			message = "Something went wrong. Sorry for the inconvenience."
		}
	}
	var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// A recorded activity, returned by the activity actions in place of the old ActivityIntentInfo
/// output. It keeps that type's property names.
struct ActivityIntentInfoEntity: TransientAppEntity {
	static var typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"

	@Property(title: "Name") var displayString: String
	@Property(title: "Start date") var startDate: Date
	@Property(title: "End date") var endDate: Date?
	@Property(title: "Duration (seconds)") var duration: Double
	@Property(title: "Note") var note: String?
	@Property(title: "Extra tags") var extraTags: [String]

	var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(displayString)") }

	init() {
		displayString = ""
		startDate = Date()
		endDate = nil
		duration = 0
		note = nil
		extraTags = []
	}

	init(_ activity: Activity) {
		displayString = activity.definition.name
		startDate = activity.start
		endDate = activity.end
		duration = (activity.end ?? Date()).timeIntervalSince(activity.start)
		note = activity.note
		extraTags = activity.tagsArray().map { $0.name }
	}
}

struct ActivityNameOptionsProvider: DynamicOptionsProvider {
	@MainActor func results() async throws -> [String] {
		let fetchRequest: NSFetchRequest<ActivityDefinition> = ActivityDefinition.fetchRequest()
		fetchRequest.sortDescriptors = [NSSortDescriptor(key: "recordScreenIndex", ascending: true)]
		return try injected(Database.self).query(fetchRequest).map { $0.name }
	}
}

struct MedicationNameOptionsProvider: DynamicOptionsProvider {
	@MainActor func results() async throws -> [String] {
		try injected(Database.self).query(Medication.fetchRequest()).map { $0.name }
	}
}

struct TimeUnitOptionsProvider: DynamicOptionsProvider {
	static let supportedTimeUnits: [Calendar.Component] = [.year, .month, .weekOfYear, .day, .hour, .minute, .second]
	func results() async throws -> [String] { Self.supportedTimeUnits.map { $0.pluralDescription } }
}

@MainActor private func activityDefinition(named name: String) throws -> ActivityDefinition {
	guard let definition = try injected(ActivityDAO.self).getDefinitionWith(name: name) else {
		throw MigratedIntentError("Activity named \"\(name)\" does not exist.")
	}
	return definition
}

/// Waits for activity reminders to be rescheduled after a write, as the old handlers did.
/// Reminder errors don't change the result of an activity that was already saved.
@MainActor private func refreshActivityReminders() async {
	await withCheckedContinuation { continuation in
		ActivityReminderService.refresh { _ in continuation.resume() }
	}
}

@MainActor private func refreshMoodReminders() async {
	await withCheckedContinuation { continuation in
		MoodReminderService.refreshIfEnabled { continuation.resume() }
	}
}

private func listText(_ names: [String]) -> String {
	ListFormatter.localizedString(byJoining: names)
}

// MARK: - Activities

struct StartActivitiesAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "StartActivitiesIntent"
	static var title: LocalizedStringResource = "Start Multiple Activities"
	static var description = IntentDescription("Start an instance of each specified activity")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Activity Names", optionsProvider: ActivityNameOptionsProvider())
	var activityNames: [String]

	@MainActor func perform() async throws -> some IntentResult & ReturnsValue<[ActivityIntentInfoEntity]> & ProvidesDialog {
		do {
			var started = [Activity]()
			for name in activityNames {
				started.append(try injected(ActivityDAO.self).startActivity(activityDefinition(named: name)))
			}
			await refreshActivityReminders()
			let names = started.map { $0.definition.name }
			return .result(value: started.map(ActivityIntentInfoEntity.init), dialog: "I've started \(listText(names)).")
		} catch let error as MigratedIntentError { throw error } catch { throw MigratedIntentError(error) }
	}
}

struct StopActivitiesAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "StopActivitiesIntent"
	static var title: LocalizedStringResource = "Stop Specific Activities"
	static var description = IntentDescription("Stop all instances of the specified activities")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Activity Names", optionsProvider: ActivityNameOptionsProvider())
	var activityNames: [String]

	@MainActor func perform() async throws -> some IntentResult & ReturnsValue<[ActivityIntentInfoEntity]> & ProvidesDialog {
		do {
			var stopped = [Activity]()
			for name in activityNames {
				stopped.append(try injected(ActivityDAO.self)
					.stopMostRecentlyStartedIncompleteActivity(for: activityDefinition(named: name)))
			}
			await refreshActivityReminders()
			let names = stopped.map { $0.definition.name }
			return .result(value: stopped.map(ActivityIntentInfoEntity.init), dialog: "I've stopped \(listText(names)).")
		} catch let error as MigratedIntentError { throw error } catch { throw MigratedIntentError(error) }
	}
}

struct StopAllActivitiesAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "StopAllActivitiesIntent"
	static var title: LocalizedStringResource = "Stop All Activities"
	static var description = IntentDescription("Stop all currently running activities")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
		do {
			_ = try injected(ActivityDAO.self).stopAllActivities()
			await refreshActivityReminders()
			return .result(dialog: "Successfully stopped all activities.")
		} catch { throw MigratedIntentError(error) }
	}
}

struct StopLastStartedActivityAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "StopLastStartedActivityIntent"
	static var title: LocalizedStringResource = "Stop Most Recently Started Activity"
	static var description = IntentDescription("Stop the most recently started activity")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@MainActor func perform() async throws -> some IntentResult & ReturnsValue<ActivityIntentInfoEntity> & ProvidesDialog {
		do {
			let activity = try injected(ActivityDAO.self).stopMostRecentlyStartedIncompleteActivity()
			await refreshActivityReminders()
			return .result(value: ActivityIntentInfoEntity(activity), dialog: "Stopped \(activity.definition.name)")
		} catch { throw MigratedIntentError(error) }
	}
}

struct StartActivityAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "StartActivityIntent"
	static var title: LocalizedStringResource = "Start Activity"
	static var description = IntentDescription("Start an instance of the specified activity")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Activity Name", optionsProvider: ActivityNameOptionsProvider())
	var activityName: String

	@Parameter(title: "Start Date", requestValueDialog: "When did you start the activity?")
	var startDate: DateComponents?

	@Parameter(title: "Extra Tags", requestValueDialog: "Would you like to add any additional tags?")
	var extraTags: [String]?

	@Parameter(title: "Note", requestValueDialog: "What would you like the note to say?")
	var note: String?

	@MainActor func perform() async throws -> some IntentResult & ReturnsValue<ActivityIntentInfoEntity> & ProvidesDialog {
		do {
			let definition = try activityDefinition(named: activityName)
			let now = Date()
			let tags = try (extraTags ?? []).map { try injected(TagDAO.self).getOrCreateTag(named: $0) }
			let activity = try injected(ActivityDAO.self).createActivity(
				definition: definition,
				startDate: startDate?.date ?? now,
				startDateSetAt: now,
				note: note,
				extraTags: tags
			)
			await refreshActivityReminders()
			let started = injected(CalendarUtil.self).string(for: activity.start, dateStyle: .short, timeStyle: .short)
			return .result(value: ActivityIntentInfoEntity(activity), dialog: "Started \(activity.definition.name) on \(started)")
		} catch let error as MigratedIntentError { throw error } catch { throw MigratedIntentError(error) }
	}
}

struct StartActivityFromEndOfLastAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "StartActivityFromEndOfLastIntent"
	static var title: LocalizedStringResource = "Start Activity From End Of Last"
	static var description = IntentDescription("Start a specific activity at the end of the most recently stopped activity.")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Activity Name", optionsProvider: ActivityNameOptionsProvider())
	var activityName: String

	@MainActor func perform() async throws -> some IntentResult & ReturnsValue<ActivityIntentInfoEntity> & ProvidesDialog {
		do {
			let definition = try activityDefinition(named: activityName)
			let now = Date()
			let start = try injected(ActivityDAO.self).getMostRecentActivityEndDate() ?? now
			let activity = try injected(ActivityDAO.self).createActivity(
				definition: definition,
				startDate: start,
				startDateSetAt: now
			)
			await refreshActivityReminders()
			let started = injected(CalendarUtil.self).string(for: activity.start, dateStyle: .short, timeStyle: .short)
			return .result(value: ActivityIntentInfoEntity(activity), dialog: "Started \"\(activity.definition.name)\" at \(started)")
		} catch let error as MigratedIntentError { throw error } catch { throw MigratedIntentError(error) }
	}
}

struct StartActivityXAgoAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "StartActivityXAgoIntent"
	static var title: LocalizedStringResource = "Start Activity ___ Ago"
	static var description = IntentDescription("Start a specific activity x time units (hours, minutes, seconds, etc.) ago.")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Activity Name", optionsProvider: ActivityNameOptionsProvider())
	var activityName: String

	@Parameter(title: "Number", requestValueDialog: "How many time units ago did you start?")
	var numTimeUnits: Int

	@Parameter(title: "Time Unit", optionsProvider: TimeUnitOptionsProvider())
	var timeUnit: String

	@MainActor func perform() async throws -> some IntentResult & ReturnsValue<ActivityIntentInfoEntity> & ProvidesDialog {
		guard numTimeUnits >= 0 else { throw MigratedIntentError("Use a whole, nonnegative number of time units.") }
		do {
			let definition = try activityDefinition(named: activityName)
			let now = Date()
			let start = try ActivityBackdate.date(value: numTimeUnits, unit: ActivityBackdate.unit(named: timeUnit), now: now)
			let activity = try injected(ActivityDAO.self).createActivity(
				definition: definition,
				startDate: start,
				startDateSetAt: now
			)
			await refreshActivityReminders()
			return .result(
				value: ActivityIntentInfoEntity(activity),
				dialog: "Started \(activity.definition.name) \(numTimeUnits) \(timeUnit) ago"
			)
		} catch let error as MigratedIntentError { throw error } catch { throw MigratedIntentError(error) }
	}
}

// MARK: - Medications

struct TakeMedicationAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "TakeMedicationIntent"
	static var title: LocalizedStringResource = "Take Medications"
	static var description = IntentDescription("Take a medication using the default dosage.")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Medications", optionsProvider: MedicationNameOptionsProvider())
	var medications: [String]

	@MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
		let names = listText(medications)
		do {
			for name in medications {
				guard let medication = try injected(MedicationDAO.self).medicationNamed(name) else {
					throw MigratedIntentError("Failed to mark \(names) as taken.")
				}
				_ = try injected(MedicationDAO.self).takeMedicationUsingDefaultDosage(medication)
			}
			return .result(dialog: "Marked \(names) as taken.")
		} catch let error as MigratedIntentError { throw error } catch {
			throw MigratedIntentError("Failed to mark \(names) as taken.")
		}
	}
}

struct TakeMedicationWithDosageAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "TakeMedicationWithDosageIntent"
	static var title: LocalizedStringResource = "Take Medication With Dosage"
	static var description = IntentDescription("Take a medication using the specified dosage.")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Medication", optionsProvider: MedicationNameOptionsProvider())
	var medication: String

	@Parameter(title: "Dosage", requestValueDialog: "How much did you take?")
	var dosage: String

	@MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
		let failure = MigratedIntentError("Unable to mark \(dosage) of \(medication) as taken.")
		guard let parsedDosage = Dosage(dosage) else { throw failure }
		do {
			guard let storedMedication = try injected(MedicationDAO.self).medicationNamed(medication) else { throw failure }
			try injected(MedicationDAO.self).createDose(medication: storedMedication, dosage: parsedDosage)
			return .result(dialog: "Marked \(dosage) of \(medication) as taken.")
		} catch let error as MigratedIntentError { throw error } catch { throw failure }
	}
}

// MARK: - Moods

private let moodFailureMessage = "Something went wrong while trying to mark your mood. Sorry for the inconvenience."

@MainActor private func recordMood(rating: Double) throws -> String {
	do {
		let mood = try injected(MoodDAO.self).createMood(rating: rating)
		return injected(MoodUiUtil.self).feedbackMessage(for: mood.rating, min: mood.minRating, max: mood.maxRating)
	} catch let displayable as DisplayableError {
		throw MigratedIntentError(displayable.displayableDescription ?? displayable.displayableTitle)
	} catch {
		throw MigratedIntentError(moodFailureMessage)
	}
}

struct RecordIntegerMoodAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "RecordIntegerMoodIntent"
	static var title: LocalizedStringResource = "Record Mood (integer)"
	static var description = IntentDescription("Record a mood rating")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	@Parameter(title: "Rating")
	var rating: Int

	@MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
		let message = try recordMood(rating: Double(rating))
		await refreshMoodReminders()
		return .result(dialog: "\(message)")
	}
}

struct RecordDecimalMoodAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "RecordDecimalMoodIntent"
	static var title: LocalizedStringResource = "Record Mood (decimal)"
	static var description = IntentDescription("Record a mood rating")
	static var openAppWhenRun = false
	static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

	/// A fraction from 0 to 1 of the way from the minimum to the maximum mood rating.
	@Parameter(title: "Rating", requestValueDialog: "How are you feeling?")
	var rating: Double

	@MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
		let minimumRating = injected(Settings.self).minMood
		let maximumRating = injected(Settings.self).maxMood
		let message = try recordMood(rating: minimumRating + (maximumRating - minimumRating) * rating)
		await refreshMoodReminders()
		return .result(dialog: "\(message)")
	}
}

// MARK: - Misc

struct IsWeekdayAppIntent: AppIntent, CustomIntentMigratedAppIntent {
	static let intentClassName = "IsWeekdayIntent"
	static var title: LocalizedStringResource = "Is __ a weekday?"
	static var description = IntentDescription("Because Calendar doesn't provide this.")
	static var openAppWhenRun = false

	@Parameter(title: "Date", requestValueDialog: "Which date?")
	var date: DateComponents

	func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
		guard let resolvedDate = date.date else { throw MigratedIntentError("Which date?") }
		return .result(value: !resolvedDate.isInWeekend)
	}
}
