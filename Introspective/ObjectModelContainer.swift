//
//  ObjectModelContainer.swift
//  Persistence
//
//  Created by Bryan Nova on 10/1/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import CoreData
import Foundation

public final class ObjectModelContainer {
	// avoid issues with loading the managed object model multiple times in a single app
	// caused by tearing down and recreating the persistent container for each functional test
	// Unchecked because the model is never changed after loading, and Core Data allows reading a model from any thread.
	public nonisolated(unsafe) static let objectModel: NSManagedObjectModel = NSManagedObjectModel.mergedModel(from: [Bundle.main])!
}
