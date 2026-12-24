//
//  Globals.swift
//  Globals
//
//  Created by Bryan Nova on 10/1/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation

public final class Globals {
	private static let flagsLock = NSLock()
	/// Read and written only while holding flagsLock.
	nonisolated(unsafe) private static var testingFlag = false
	/// Read and written only while holding flagsLock.
	nonisolated(unsafe) private static var functionalTestingFlag = false
	/// Read and written only while holding flagsLock.
	nonisolated(unsafe) private static var uiTestingFlag = false

	public static var testing: Bool {
		get { flagsLock.withLock { testingFlag } }
		set { flagsLock.withLock { testingFlag = newValue } }
	}

	public static var functionalTesting: Bool {
		get { flagsLock.withLock { functionalTestingFlag } }
		set { flagsLock.withLock { functionalTestingFlag = newValue } }
	}

	public static var uiTesting: Bool {
		get { flagsLock.withLock { uiTestingFlag } }
		set { flagsLock.withLock { uiTestingFlag = newValue } }
	}
}
