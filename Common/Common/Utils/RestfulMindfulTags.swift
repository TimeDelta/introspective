//
//  RestfulMindfulTags.swift
//  Common
//

import CryptoKit
import Foundation

/// Which activity tags make an activity's time count as restful or as mindful.
///
/// An activity counts when it, or its activity type, has any of the tags. Tags match without regard to case or to
/// spaces around them, so "Relaxing" and " relaxing " are the same tag.
public struct RestfulMindfulTags: Codable, Equatable, Sendable {
	public static let defaultRestfulTags: Set<String> = ["restful", "relaxing"]
	public static let defaultMindfulTags: Set<String> = ["mindful", "meditation"]

	/// Normalized: trimmed, lowercased and without empty names.
	public private(set) var restfulTags: Set<String>
	/// Normalized: trimmed, lowercased and without empty names.
	public private(set) var mindfulTags: Set<String>

	public init(restfulTags: Set<String> = Self.defaultRestfulTags, mindfulTags: Set<String> = Self.defaultMindfulTags) {
		self.restfulTags = Self.normalized(restfulTags)
		self.mindfulTags = Self.normalized(mindfulTags)
	}

	public func isRestful(tagNames: Set<String>) -> Bool {
		!restfulTags.isDisjoint(with: Self.normalized(tagNames))
	}

	public func isMindful(tagNames: Set<String>) -> Bool {
		!mindfulTags.isDisjoint(with: Self.normalized(tagNames))
	}

	/// Tag names from a comma-separated list typed by a person, such as "restful, nap,  reading".
	public static func tags(fromList list: String) -> Set<String> {
		normalized(Set(list.split(separator: ",").map(String.init)))
	}

	/// The tags as a comma-separated list in alphabetical order, for showing and editing.
	public static func list(of tags: Set<String>) -> String {
		tags.sorted().joined(separator: ", ")
	}

	static func normalized(_ tags: Set<String>) -> Set<String> {
		Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
	}

	public init(from decoder: Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		self.init(restfulTags: try container.decode(Set<String>.self, forKey: .restfulTags),
			mindfulTags: try container.decode(Set<String>.self, forKey: .mindfulTags))
	}

	private enum CodingKeys: String, CodingKey {
		case restfulTags, mindfulTags
	}
}

/// Saves which tags count as restful and mindful. Kept in the app's own defaults, since only the app reads them.
///
/// Unchecked because UserDefaults, documented as thread-safe, isn't marked Sendable in this SDK; its only
/// stored property is a constant.
public final class RestfulMindfulTagPreferences: @unchecked Sendable {
	public static let shared = RestfulMindfulTagPreferences(defaults: .standard)
	private static let key = "restfulMindfulTags.v1"
	private let defaults: UserDefaults

	public init(defaults: UserDefaults) { self.defaults = defaults }

	/// The saved tags, or the default ones when nothing was saved or what was saved can't be read.
	public var tags: RestfulMindfulTags {
		get {
			guard let data = defaults.data(forKey: Self.key),
				let tags = try? JSONDecoder().decode(RestfulMindfulTags.self, from: data) else { return RestfulMindfulTags() }
			return tags
		}
		set {
			if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: Self.key) }
		}
	}
}

/// One mindful session to save to Apple Health, from one activity.
public struct MindfulSession: Equatable, Sendable {
	/// Stays the same for the activity across saves, so a later save replaces the earlier one.
	public let activityID: String
	public let start: Date
	public let end: Date

	public init(activityID: String, start: Date, end: Date) {
		self.activityID = activityID; self.start = start; self.end = end
	}

	/// Sessions for finished activities, in start order, with each one starting where the one before it ended if
	/// they overlap, so that no minute is saved twice. An activity covered entirely by an earlier one is left out,
	/// as is one with no length or with dates that aren't finite.
	public static func sessions(from activities: [MindfulSession]) -> [MindfulSession] {
		var sessions = [MindfulSession]()
		var coveredUntil = Date.distantPast
		let finite = activities.filter {
			$0.start.timeIntervalSinceReferenceDate.isFinite && $0.end.timeIntervalSinceReferenceDate.isFinite
		}
		for activity in finite.sorted(by: { ($0.start, $0.activityID) < ($1.start, $1.activityID) }) {
			let start = max(activity.start, coveredUntil)
			guard activity.end > start else { continue }
			sessions.append(MindfulSession(activityID: activity.activityID, start: start, end: activity.end))
			coveredUntil = activity.end
		}
		return sessions
	}
}

extension MindfulSession {
	/// Changes whenever any session is added, removed or moved, so an unchanged set needn't be saved again.
	public static func fingerprint(of sessions: [MindfulSession]) -> String {
		let text = sessions.map {
			"\($0.activityID)|\($0.start.timeIntervalSinceReferenceDate)|\($0.end.timeIntervalSinceReferenceDate)"
		}.joined(separator: "\n")
		return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
	}
}

/// Whether mindful time goes to Apple Health by itself, and what was last saved there.
///
/// Unchecked because UserDefaults, documented as thread-safe, isn't marked Sendable in this SDK; its only
/// stored property is a constant.
public final class MindfulHealthSyncPreferences: @unchecked Sendable {
	public static let shared = MindfulHealthSyncPreferences(defaults: .standard)
	private static let automaticKey = "mindfulHealthSync.automatic.v1"
	private static let fingerprintKey = "mindfulHealthSync.lastSavedFingerprint.v1"
	private let defaults: UserDefaults

	public init(defaults: UserDefaults) { self.defaults = defaults }

	/// Off until the person turns it on.
	public var isAutomatic: Bool {
		get { defaults.bool(forKey: Self.automaticKey) }
		set { defaults.set(newValue, forKey: Self.automaticKey) }
	}

	/// The fingerprint of the sessions last saved to Apple Health, if any.
	public var lastSavedFingerprint: String? {
		get { defaults.string(forKey: Self.fingerprintKey) }
		set { defaults.set(newValue, forKey: Self.fingerprintKey) }
	}

	/// Whether these sessions differ from the ones last saved.
	public func needsSaving(_ sessions: [MindfulSession]) -> Bool {
		lastSavedFingerprint != MindfulSession.fingerprint(of: sessions)
	}
}
