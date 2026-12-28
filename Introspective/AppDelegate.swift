//
//  AppDelegate.swift
//  Data Integration
//
//  Created by Bryan Nova on 6/11/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import BackgroundTasks
import CoreData
import UIKit
import UserNotifications

import AttributeRestrictions
import BooleanAlgebra
import Common
import DataExport
import DataImport
import DependencyInjection
import Globals
import Notifications
import Persistence
import Queries
import SampleFetchers
import SampleGroupers
import SampleGroupInformation
import Samples
import Settings

final class AppDelegate: UIResponder, UIApplicationDelegate {
	private typealias Me = AppDelegate

	private static var wasInBackground = false
	private nonisolated static let log = Log()

	final var window: UIWindow?

	private final var userNotificationDelegate: UserNotificationDelegate!
	private let moodTracking = MoodTrackingCoordinator()
	private var activityNoteObserver: NSObjectProtocol?
	private var activityCatchUpObserver: NSObjectProtocol?
	private var openingActivityCatchUp = false
	private var presentedStoreLoadFailure = false
	private let appLock = AppLockController()
	private let mindfulExport = MindfulSessionHealthExport()
	private var appLockIsActive: Bool { !Globals.testing && !Globals.uiTesting }

	override init() {
		super.init()
		#if DEBUG
		UILaunchProfileRecorder.current?.record(.delegateInitialized)
		#endif
	}

	final func application(
		_: UIApplication,
		willFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		// Settings and persistence resolve dependencies during launch. Set test mode first.
		// Test modes can destroy the persistent store, so Release builds never read them.
		#if DEBUG
		Globals.testing = CommandLine.arguments.contains("--testing")
		Globals.functionalTesting = CommandLine.arguments.contains("--functional-testing")
		Globals.uiTesting = CommandLine.arguments.contains("--ui-testing")
		#endif
		#if DEBUG
		UILaunchProfileRecorder.current?.record(.willFinishBegin)
		#endif

		Me.registerDependencies()
		#if DEBUG
		UILaunchProfileRecorder.current?.record(.dependenciesReady)
		#endif
		if Globals.uiTesting {
			let dashboardSuite = "com.bnova.Introspective.dashboard-ui-tests"
			UserDefaults(suiteName: dashboardSuite)?.removePersistentDomain(forName: dashboardSuite)
			try? MoodTrackingPreferences.shared.save(presets: [])
			try? MoodTrackingPreferences.shared.save(reminders: MoodReminderSettings())
			try? StressReminderPreferences.shared.save(reminders: StressReminderSettings())
			try? MedicationReminderPreferences.shared.save(settings: MedicationReminderSettings())
			try? ActivityReminderPreferences.shared.save(settings: ActivityReminderSettings())
			_ = ActivityCatchUpRouting.shared.takePending()
		}

		#if DEBUG
		UILaunchProfileRecorder.current?.record(.preferencesReady)
		// Seed only the UI runner's fresh database, before storyboard controllers fetch.
		do {
			try UITestFixtureLoader.load(environment: ProcessInfo.processInfo.environment, isUITesting: Globals.uiTesting)
		} catch {
			fatalError("Failed to prepare UI test fixtures: \(error)")
		}
		UILaunchProfileRecorder.current?.record(.fixturesReady)
		#endif

		userNotificationDelegate = UserNotificationDelegate(window)

		let center = UNUserNotificationCenter.current()
		center.setNotificationCategories(UserNotificationDelegate.categories)
		center.delegate = userNotificationDelegate
		#if DEBUG
		UILaunchProfileRecorder.current?.record(.willFinishEnd)
		#endif

		return true
	}

	final func application(
		_: UIApplication,
		didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		#if DEBUG
		UILaunchProfileRecorder.current?.record(.didFinishBegin)
		defer { UILaunchProfileRecorder.current?.record(.didFinishEnd) }
		#endif
		// The storyboard window is available here, including on notification launches.
		userNotificationDelegate = UserNotificationDelegate(window)
		UNUserNotificationCenter.current().delegate = userNotificationDelegate
		guard !Globals.testing && !Globals.uiTesting else { return true }
		appLock.appWindow = window
		appLock.applicationDidFinishLaunching()
		moodTracking.start()
		MedicationReminderService.observeDoseChanges()
		ReminderBackgroundRefresh.register()
		activityNoteObserver = NotificationCenter.default.addObserver(
			forName: ActivityNoteRouting.notification, object: nil, queue: .main
		) { [weak self] _ in MainActor.assumeIsolated { self?.openPendingActivityNote() } }
		activityCatchUpObserver = NotificationCenter.default.addObserver(
			forName: ActivityCatchUpRouting.notification, object: nil, queue: .main
		) { [weak self] _ in MainActor.assumeIsolated { self?.openPendingActivityCatchUp() } }

		let options: UNAuthorizationOptions = [.alert, .sound, .badge]
		UNUserNotificationCenter.current().requestAuthorization(options: options) { granted, error in
			if let error = error {
				Me.log.error("Failed to request authorization for notifications: %@", errorInfo(error))
			}
			if !granted {
				Me.log.info("Notifications not authorized")
			}
		}

		return true
	}

	final func application(_ application: UIApplication, open url: URL,
		options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
		guard url.scheme == "introspective", ["mood-check-in", "activities"].contains(url.host ?? ""),
			let tabs = window?.rootViewController as? UITabBarController,
			let navigation = tabs.viewControllers?.first as? UINavigationController else { return false }
		tabs.selectedIndex = 0
		if url.host == "activities" {
			if !(navigation.topViewController is RecordActivityTableViewController) {
				let storyboard = UIStoryboard(name: "RecordData", bundle: nil)
				navigation.pushViewController(storyboard.instantiateViewController(withIdentifier: "activitiesTable"), animated: false)
			}
			return true
		}
		if !(navigation.topViewController is MoodPresetsViewController) {
			navigation.pushViewController(MoodPresetsViewController(style: .grouped), animated: false)
		}
		return true
	}

	final func applicationWillResignActive(_: UIApplication) {
		if appLockIsActive { appLock.applicationWillResignActive() }
		// Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
		// Use this method to pause ongoing tasks, disable timers, and invalidate graphics rendering callbacks. Games should use this method to pause the game.
	}

	final func applicationDidEnterBackground(_: UIApplication) {
		// Use this method to release shared resources, save user data, invalidate timers, and store enough application state information to restore your application to its current state in case it is terminated later.
		// If your application supports background execution, this method is called instead of applicationWillTerminate: when the user quits.
		Me.wasInBackground = true
		if appLockIsActive { appLock.applicationDidEnterBackground() }
		if !Globals.testing && !Globals.uiTesting { ReminderBackgroundRefresh.schedule() }
		if !Globals.testing && !Globals.uiTesting { saveMindfulTimeToHealthIfChanged() }
		if !Globals.testing && !Globals.uiTesting && MoodHealthExportPreferences.shared.isAutomatic { exportNewMoodsToHealth() }
	}

	/// Saves mindful time to Apple Health when automatic saving is on and something changed, with a little background
	/// time so the save can finish after the app leaves the screen.
	private func saveMindfulTimeToHealthIfChanged() {
		let task = BackgroundTask()
		task.begin(named: "Save mindful time to Health")
		mindfulExport.saveIfChanged { result in
			MainActor.assumeIsolated {
				if case let .failure(error) = result {
					Me.log.error("Failed to save mindful time to Health: %@", errorInfo(error))
				}
				task.end()
			}
		}
	}

	/// Exports moods recorded since the last export, with a little background time so the save can finish after the
	/// app leaves the screen. Never asks for permission here.
	private func exportNewMoodsToHealth() {
		let task = BackgroundTask()
		task.begin(named: "Export new moods to Health")
		MoodHealthExchange().exportNewMoodsWithoutAsking { result in
			MainActor.assumeIsolated {
				if case let .failure(error) = result {
					Me.log.error("Failed to export new moods to Health: %@", errorInfo(error))
				}
				task.end()
			}
		}
	}

	final func applicationWillEnterForeground(_: UIApplication) {
		// Called as part of the transition from the background to the active state; here you can undo many of the changes made on entering the background.
	}

	final func applicationDidBecomeActive(_: UIApplication) {
		#if DEBUG
		UILaunchProfileRecorder.current?.record(.appActive)
		#endif
		// Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.
		if Me.wasInBackground {
			// not necessary on startup because context is always pulled fresh on app start. this allows faster startup
			// essentially this is needed in case persisted objects were modified by app extension (SiriIntent / widget)
			injected(AsyncUtil.self).run(qos: .userInteractive) {
				injected(Database.self).refreshContext()
			}
		}
		Me.wasInBackground = false
		if appLockIsActive { appLock.applicationDidBecomeActive() }
		presentStoreLoadFailureIfNeeded()
		if !Globals.testing && !Globals.uiTesting {
			openPendingActivityNote()
			openPendingActivityCatchUp()
			ActivityReminderService.refresh()
			// Puts back the repeating reminder for a time skipped earlier today once that time has passed.
			MedicationReminderService.refresh()
		}
	}

	/// A store that fails to open leaves the app running without saved data. Explain that the data
	/// is still on the device, so the user does not delete the app, and offer the files for support.
	private func presentStoreLoadFailureIfNeeded() {
		guard !presentedStoreLoadFailure, PersistentStoreLoadStatus.failure != nil,
			var presenter = window?.rootViewController else { return }
		while let presented = presenter.presentedViewController { presenter = presented }
		presentedStoreLoadFailure = true
		let alert = UIAlertController(
			title: String(localized: "Saved data couldn't be opened"),
			message: "Your records are still on this device, so please don't delete the app. "
				+ "Changes you make now may not be saved. You can share the data files with the developer to get help.",
			preferredStyle: .alert
		)
		let supportFileURLs = PersistentStoreLoadStatus.supportFileURLs
		if !supportFileURLs.isEmpty {
			alert.addAction(UIAlertAction(title: String(localized: "Share Data Files"), style: .default) { _ in
				let share = UIActivityViewController(activityItems: supportFileURLs, applicationActivities: nil)
				share.popoverPresentationController?.sourceView = presenter.view
				share.popoverPresentationController?.sourceRect = CGRect(
					x: presenter.view.bounds.midX,
					y: presenter.view.bounds.midY,
					width: 0,
					height: 0
				)
				presenter.present(share, animated: true)
			})
		}
		alert.addAction(UIAlertAction(title: String(localized: "Not Now"), style: .cancel))
		presenter.present(alert, animated: true)
	}

	private func openPendingActivityCatchUp() {
		guard !openingActivityCatchUp,
			let tabs = window?.rootViewController as? UITabBarController,
			let navigation = tabs.viewControllers?.first as? UINavigationController,
			let route = ActivityCatchUpRouting.shared.takePending() else { return }
		openingActivityCatchUp = true
		let open = { [weak self] in
			defer { self?.openingActivityCatchUp = false }
			tabs.selectedIndex = 0
			if route.openNote {
				do { try ActivityNoteRouting.request(route.activityID) }
				catch { Me.log.error("Could not open activity note: %@", errorInfo(error)) }
			} else {
				let controller = ActivityDayReviewViewController(day: Date(), activityID: route.editEndTime ? route.activityID : nil)
				navigation.pushViewController(controller, animated: false)
			}
		}
		if navigation.presentedViewController != nil { navigation.dismiss(animated: false, completion: open) }
		else { open() }
	}

	private func openPendingActivityNote() {
		guard let tabs = window?.rootViewController as? UITabBarController,
			let navigation = tabs.viewControllers?.first as? UINavigationController,
			let identifier = ActivityNoteRouting.takePending() else { return }
		// The intent may have stopped the activity in a separate process.
		injected(Database.self).refreshContext()
		let context = injected(Database.self).fetchedResultsController(type: Activity.self,
			sortDescriptors: [NSSortDescriptor(key: "startDate", ascending: false)]).managedObjectContext
		guard let url = URL(string: identifier), url.scheme == "x-coredata", url.host?.isEmpty == false,
			url.path.split(separator: "/").count == 2, url.path.split(separator: "/").first == Substring(Activity.entityName),
			url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
			let objectID = context.persistentStoreCoordinator?.managedObjectID(forURIRepresentation: url),
			objectID.entity.name == Activity.entityName, !objectID.isTemporaryID,
			objectID.uriRepresentation().absoluteString == identifier,
			let activity = try? context.existingObject(with: objectID) as? Activity,
			!activity.isDeleted else { return }
		let storyboard = UIStoryboard(name: "RecordData", bundle: nil)
		guard let editor = storyboard.instantiateViewController(withIdentifier: "editActivity") as? EditActivityTableViewController else { return }
		tabs.selectedIndex = 0
		editor.activity = activity
		editor.autoFocusNote = true
		navigation.pushViewController(editor, animated: false)
	}

	final func applicationWillTerminate(_: UIApplication) {
		// Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
	}

	static func registerDependencies() {
		DependencyInjector.register([
			AttributeRestrictionsInjectionProvider(),
			BooleanAlgebraInjectionProvider(),
			CommonInjectionProvider(),
			DataExportInjectionProvider(),
			DataImportInjectionProvider(),
			IntrospectiveInjectionProvider(),
			PersistenceInjectionProvider(ObjectModelContainer.objectModel),
			QueriesInjectionProvider(),
			SamplesInjectionProvider(),
			SampleFetchersInjectionProvider(),
			SampleGroupersInjectionProvider(),
			SampleGroupInformationInjectionProvider(),
			SettingsInjectionProvider(),
		])
	}
}

/// Re-plans activity and medication reminders now and then while the app stays closed.
///
/// Both plans cover only the next few days, and they're otherwise re-planned when the app becomes active, so without
/// this a person who doesn't open the app for a while stops getting those reminders. iOS decides when, and whether,
/// a background refresh runs, so this makes the gap rarer rather than impossible.
enum ReminderBackgroundRefresh {
	/// Also listed under BGTaskSchedulerPermittedIdentifiers in Info.plist.
	static let taskIdentifier = "com.bnova.Introspective.reminder-refresh"
	/// The soonest a refresh may run after the app leaves the screen.
	static let minimumInterval: TimeInterval = 6 * 60 * 60

	private static let log = Log()

	/// Must run before the app finishes launching.
	static func register() {
		let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
			guard let refreshTask = task as? BGAppRefreshTask else {
				task.setTaskCompleted(success: false)
				return
			}
			run(refreshTask)
		}
		if !registered { log.error("Couldn't register the background reminder refresh") }
	}

	static func schedule() {
		let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
		request.earliestBeginDate = Date(timeIntervalSinceNow: minimumInterval)
		do {
			try BGTaskScheduler.shared.submit(request)
		} catch {
			log.error("Couldn't schedule the background reminder refresh: %@", errorInfo(error))
		}
	}

	private static func run(_ task: BGAppRefreshTask) {
		// Ask for the next refresh first, so one that runs out of time still leaves another queued.
		schedule()
		let completion = TaskCompletion(task)
		task.expirationHandler = { completion.finish(success: false) }
		let group = DispatchGroup()
		group.enter()
		ActivityReminderService.refresh { error in
			if let error = error { log.error("Background activity reminder refresh failed: %@", errorInfo(error)) }
			group.leave()
		}
		group.enter()
		MedicationReminderService.refresh { error in
			if let error = error { log.error("Background medication reminder refresh failed: %@", errorInfo(error)) }
			group.leave()
		}
		group.notify(queue: .main) { completion.finish(success: true) }
	}

	/// Tells iOS a task is done exactly once, whether the work finishes or time runs out first.
	private final class TaskCompletion: @unchecked Sendable {
		// Unchecked because `task` is used only through `finish`, which `lock` guards.
		private let lock = NSLock()
		private let task: BGTask
		private var finished = false

		init(_ task: BGTask) { self.task = task }

		func finish(success: Bool) {
			lock.lock(); defer { lock.unlock() }
			guard !finished else { return }
			finished = true
			task.setTaskCompleted(success: success)
		}
	}
}

/// Background time asked of the system for one piece of work, ended once, whether the work finishes or time runs out.
@MainActor
private final class BackgroundTask {
	private var identifier = UIBackgroundTaskIdentifier.invalid

	func begin(named name: String) {
		identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
			MainActor.assumeIsolated { self?.end() }
		}
	}

	func end() {
		guard identifier != .invalid else { return }
		UIApplication.shared.endBackgroundTask(identifier)
		identifier = .invalid
	}
}
