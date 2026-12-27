//
//  RestfulMindfulTags.swift
//  Common
//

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
