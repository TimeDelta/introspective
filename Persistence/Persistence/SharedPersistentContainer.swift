//
//  SharedPersistentContainer.swift
//  Persistence
//
//  Created by Bryan Nova on 10/3/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import CoreData
import Foundation

public class SharedPersistentContainer: NSPersistentContainer, @unchecked Sendable {
	open class override func defaultDirectoryURL() -> URL {
		// Existing installs keep their store under this path, so it must not change without a migration.
		guard let appGroupURL = FileManager.default
			.containerURL(forSecurityApplicationGroupIdentifier: "group.Introspective")
		else {
			fatalError("The group.Introspective app group is unavailable. Check this target's App Groups entitlement.")
		}
		return appGroupURL.appendingPathComponent("Introspective.sqlite")
	}
}
