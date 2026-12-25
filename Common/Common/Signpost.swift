//
//  Signpost.swift
//  Introspective
//
//  Created by Bryan Nova on 10/24/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import Foundation
import os

public final class Signpost: Sendable {
	private final let log: OSLog

	public init(log: OSLog) {
		self.log = log
	}

	public convenience init(log: Log) {
		self.init(log: log.osLog)
	}

	public final func begin(name: StaticString, dso: UnsafeRawPointer = #dsohandle, idObject: AnyObject? = nil) {
		if #available(iOS 12.0, *) {
			signpost(.begin, dso: dso, name: name, idObject: idObject)
		}
	}

	public final func begin(
		name: StaticString,
		dso: UnsafeRawPointer = #dsohandle,
		idObject: AnyObject? = nil,
		_ format: StaticString,
		_ arguments: CVarArg...
	) {
		if #available(iOS 12.0, *) {
			signpost(.begin, dso: dso, name: name, idObject: idObject, format, arguments)
		}
	}

	public final func event(name: StaticString, dso: UnsafeRawPointer = #dsohandle, idObject: AnyObject? = nil) {
		if #available(iOS 12.0, *) {
			signpost(.event, dso: dso, name: name, idObject: idObject)
		}
	}

	public final func event(
		name: StaticString,
		dso: UnsafeRawPointer = #dsohandle,
		idObject: AnyObject? = nil,
		_ format: StaticString,
		_ arguments: CVarArg...
	) {
		if #available(iOS 12.0, *) {
			signpost(.event, dso: dso, name: name, idObject: idObject, format, arguments)
		}
	}

	public final func end(name: StaticString, dso: UnsafeRawPointer = #dsohandle, idObject: AnyObject? = nil) {
		if #available(iOS 12.0, *) {
			signpost(.end, dso: dso, name: name, idObject: idObject)
		}
	}

	public final func end(
		name: StaticString,
		dso: UnsafeRawPointer = #dsohandle,
		idObject: AnyObject? = nil,
		_ format: StaticString,
		_ arguments: CVarArg...
	) {
		if #available(iOS 12.0, *) {
			signpost(.end, dso: dso, name: name, idObject: idObject, format, arguments)
		}
	}

	@available(iOS 12.0, *)
	private final func signpost(
		_ type: OSSignpostType,
		dso: UnsafeRawPointer = #dsohandle,
		name: StaticString,
		idObject: AnyObject? = nil
	) {
		guard log.signpostsEnabled else { return }
		let signpostID = getSignpostId(forObject: idObject)
		os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID)
	}

	/// Hands the format and its arguments to the public `os_signpost`, one call per argument count, because it
	/// takes a variadic list but not an array. Past eight arguments the message is formatted here and sent as
	/// one private string.
	@available(iOS 12.0, *)
	private final func signpost(
		_ type: OSSignpostType,
		dso: UnsafeRawPointer,
		name: StaticString,
		idObject: AnyObject? = nil,
		_ format: StaticString,
		_ arguments: [CVarArg]
	) {
		guard log.signpostsEnabled else { return }
		let signpostID = getSignpostId(forObject: idObject)
		guard signpostID != .invalid && signpostID != .null else { return }
		let a = arguments
		switch a.count {
		case 0: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format)
		case 1: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0])
		case 2: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0], a[1])
		case 3: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0], a[1], a[2])
		case 4: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0], a[1], a[2], a[3])
		case 5: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0], a[1], a[2], a[3], a[4])
		case 6: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0], a[1], a[2], a[3], a[4], a[5])
		case 7: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0], a[1], a[2], a[3], a[4], a[5], a[6])
		case 8: os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, format, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7])
		default:
			let formattedMessage = String(format: format.description, arguments: arguments)
			os_signpost(type, dso: dso, log: log, name: name, signpostID: signpostID, "%{private}@", formattedMessage)
		}
	}

	@available(iOS 12.0, *)
	private final func getSignpostId(forObject idObject: AnyObject?) -> OSSignpostID {
		if let idObject = idObject {
			return OSSignpostID(log: log, object: idObject)
		}
		return .exclusive
	}
}
