import XCTest
import Foundation
import Samples

final class ActivityQuickRecordingMenuTests: XCTestCase {
	private let work = ActivityRecordingDefinition(id: "work", name: "Work")
	private let music = ActivityRecordingDefinition(id: "music", name: "Music")
	private let lunch = ActivityRecordingDefinition(id: "lunch", name: "Lunch")
	private let began = Date(timeIntervalSince1970: 1_800_000_000)

	private func running(_ definition: ActivityRecordingDefinition, id: String, offsetSeconds: TimeInterval = 0) -> ActivityRecordingItem {
		ActivityRecordingItem(id: id, definitionID: definition.id, name: definition.name, start: began.addingTimeInterval(offsetSeconds))
	}

	func testNothingRunning_offersOnlyStartEarlier() {
		let snapshot = ActivityRecordingSnapshot(definitions: [work, music], running: [])

		let choices = ActivityQuickRecordingMenu.choices(for: work.id, in: snapshot)

		XCTAssertEqual(choices, [.startEarlier(definitionID: work.id)])
		XCTAssertEqual(choices.map(\.title), ["Start earlier…"])
	}

	func testAnotherActivityRunning_offersStartEarlierAndSwitchFromEveryRunningActivity() {
		let runningWork = running(work, id: "w1")
		let runningMusic = running(music, id: "m1", offsetSeconds: 60)
		let snapshot = ActivityRecordingSnapshot(definitions: [work, music, lunch], running: [runningWork, runningMusic])

		let choices = ActivityQuickRecordingMenu.choices(for: lunch.id, in: snapshot)

		XCTAssertEqual(choices, [
			.startEarlier(definitionID: lunch.id),
			.switchFrom(running: [runningWork, runningMusic], toDefinitionID: lunch.id),
		])
		XCTAssertEqual(choices.map(\.title), ["Start earlier…", "Switch from…"])
	}

	func testActivityRunning_offersStopEarlierForItsOwnInstancesOnly() {
		let runningWork = running(work, id: "w1")
		let runningMusic = running(music, id: "m1")
		let snapshot = ActivityRecordingSnapshot(definitions: [work, music], running: [runningWork, runningMusic])

		let choices = ActivityQuickRecordingMenu.choices(for: work.id, in: snapshot)

		XCTAssertEqual(choices, [.stopEarlier(running: [runningWork])])
	}

	func testActivityRunning_switchToLeavesOutEveryRunningActivity() {
		let runningWork = running(work, id: "w1")
		let runningMusic = running(music, id: "m1")
		let snapshot = ActivityRecordingSnapshot(definitions: [work, music, lunch], running: [runningWork, runningMusic])

		let choices = ActivityQuickRecordingMenu.choices(for: work.id, in: snapshot)

		XCTAssertEqual(choices, [
			.stopEarlier(running: [runningWork]),
			.switchTo(running: [runningWork], targets: [lunch]),
		])
		XCTAssertEqual(choices.map(\.title), ["Stop earlier…", "Switch to…"])
	}

	func testTwoInstancesOfTheSameActivityRunning_offersBothForStopAndSwitch() {
		let firstWork = running(work, id: "w1")
		let secondWork = running(work, id: "w2", offsetSeconds: 120)
		let snapshot = ActivityRecordingSnapshot(definitions: [work, lunch], running: [firstWork, secondWork])

		let choices = ActivityQuickRecordingMenu.choices(for: work.id, in: snapshot)

		XCTAssertEqual(choices, [
			.stopEarlier(running: [firstWork, secondWork]),
			.switchTo(running: [firstWork, secondWork], targets: [lunch]),
		])
	}

	func testEveryActivityRunning_offersNoSwitchTo() {
		let runningWork = running(work, id: "w1")
		let runningMusic = running(music, id: "m1")
		let snapshot = ActivityRecordingSnapshot(definitions: [work, music], running: [runningWork, runningMusic])

		XCTAssertEqual(ActivityQuickRecordingMenu.choices(for: music.id, in: snapshot), [.stopEarlier(running: [runningMusic])])
	}
}
