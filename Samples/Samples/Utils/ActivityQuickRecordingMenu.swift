//
//  ActivityQuickRecordingMenu.swift
//  Samples
//

import Foundation

/// One entry in the backdate menu that the Activities screen shows for an activity.
public enum ActivityQuickRecordingChoice: Equatable {
	/// Start the activity at an earlier time. Offered when it isn't running.
	case startEarlier(definitionID: String)
	/// End one of `running` and start the activity at the same instant. Offered when it isn't running
	/// and something else is.
	case switchFrom(running: [ActivityRecordingItem], toDefinitionID: String)
	/// End one of the activity's running instances at an earlier time.
	case stopEarlier(running: [ActivityRecordingItem])
	/// End one of the activity's running instances and start one of `targets` at the same instant.
	/// `targets` leaves out every activity that is already running.
	case switchTo(running: [ActivityRecordingItem], targets: [ActivityRecordingDefinition])

	public var title: String {
		switch self {
		case .startEarlier: return "Start earlier…"
		case .switchFrom: return "Switch from…"
		case .stopEarlier: return "Stop earlier…"
		case .switchTo: return "Switch to…"
		}
	}
}

/// Works out what the backdate menu offers for one activity definition, from what is running now.
/// It holds no UI, so the Activities screen only has to turn each choice into an action.
public enum ActivityQuickRecordingMenu {
	public static func choices(
		for definitionID: String,
		in snapshot: ActivityRecordingSnapshot
	) -> [ActivityQuickRecordingChoice] {
		let runningInstancesOfDefinition = snapshot.running.filter { $0.definitionID == definitionID }
		guard !runningInstancesOfDefinition.isEmpty else {
			var choices: [ActivityQuickRecordingChoice] = [.startEarlier(definitionID: definitionID)]
			if !snapshot.running.isEmpty {
				choices.append(.switchFrom(running: snapshot.running, toDefinitionID: definitionID))
			}
			return choices
		}
		var choices: [ActivityQuickRecordingChoice] = [.stopEarlier(running: runningInstancesOfDefinition)]
		let runningDefinitionIDs = Set(snapshot.running.map { $0.definitionID })
		let switchTargets = snapshot.definitions.filter { !runningDefinitionIDs.contains($0.id) }
		if !switchTargets.isEmpty {
			choices.append(.switchTo(running: runningInstancesOfDefinition, targets: switchTargets))
		}
		return choices
	}
}
