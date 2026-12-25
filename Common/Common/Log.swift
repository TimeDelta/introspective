//
//  Log.swift
//  Introspective
//
//  Created by Bryan Nova on 1/4/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import os

public final class Log: Sendable {
	// MARK: - Instance Variables

	internal final let osLog: OSLog

	// MARK: - Initializers

	public init() {
		osLog = .default
	}

	public init(subsystem: String = Bundle.main.bundleIdentifier!, category: String) {
		osLog = OSLog(subsystem: subsystem, category: category)
	}

	public init(_ log: OSLog) {
		osLog = log
	}

	// MARK: - Logging Functions

	public final func write(_ message: StaticString, dso: UnsafeRawPointer? = #dsohandle, _ args: CVarArg...) {
		log(message, dso: dso, type: .default, args)
	}

	public final func info(_ message: StaticString, dso: UnsafeRawPointer? = #dsohandle, _ args: CVarArg...) {
		log(message, dso: dso, type: .info, args)
	}

	public final func debug(_ message: StaticString, dso: UnsafeRawPointer? = #dsohandle, _ args: CVarArg...) {
		log(message, dso: dso, type: .debug, args)
	}

	public final func error(_ message: StaticString, dso: UnsafeRawPointer? = #dsohandle, _ args: CVarArg...) {
		log(message, dso: dso, type: .error, args)
	}

	public final func fault(_ message: StaticString, dso: UnsafeRawPointer? = #dsohandle, _ args: CVarArg...) {
		log(message, dso: dso, type: .fault, args)
	}

	// MARK: - Helper Functions

	/// Hands the format and its arguments to the public `os_log`, which takes a variadic list but not an array,
	/// so each argument count gets its own call. Call sites pass at most four arguments today; past eight the
	/// message is formatted here and logged as one private string so nothing is dropped or made public.
	private final func log(
		_ message: StaticString,
		dso: UnsafeRawPointer?,
		type: OSLogType = .default,
		_ arguments: [CVarArg]
	) {
		guard osLog.isEnabled(type: type) else { return }
		let a = arguments
		switch a.count {
		case 0: os_log(message, dso: dso, log: osLog, type: type)
		case 1: os_log(message, dso: dso, log: osLog, type: type, a[0])
		case 2: os_log(message, dso: dso, log: osLog, type: type, a[0], a[1])
		case 3: os_log(message, dso: dso, log: osLog, type: type, a[0], a[1], a[2])
		case 4: os_log(message, dso: dso, log: osLog, type: type, a[0], a[1], a[2], a[3])
		case 5: os_log(message, dso: dso, log: osLog, type: type, a[0], a[1], a[2], a[3], a[4])
		case 6: os_log(message, dso: dso, log: osLog, type: type, a[0], a[1], a[2], a[3], a[4], a[5])
		case 7: os_log(message, dso: dso, log: osLog, type: type, a[0], a[1], a[2], a[3], a[4], a[5], a[6])
		case 8: os_log(message, dso: dso, log: osLog, type: type, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7])
		default:
			let formattedMessage = String(format: message.description, arguments: arguments)
			os_log("%{private}@", dso: dso, log: osLog, type: type, formattedMessage)
		}
	}
}
