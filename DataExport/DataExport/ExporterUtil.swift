//
//  ExporterUtil.swift
//  DataExport
//
//  Created by Bryan Nova on 9/30/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Common
import DependencyInjection
import Foundation

public protocol ExporterUtil {
	func urlOfExportFile(for sampleType: Exportable.Type, in directory: URL) -> URL
}

public final class ExporterUtilImpl: ExporterUtil, Sendable {
	public init() {}

	public final func urlOfExportFile(for type: Exportable.Type, in directory: URL) -> URL {
		urlOfExportFile(for: type, in: directory, at: Date())
	}

	/// The time in the name is written with ASCII digits in the Gregorian calendar and with no colon, whatever the
	/// device's calendar and locale, because Finder shows a colon as a slash and Windows doesn't allow one in a name.
	public final func urlOfExportFile(for type: Exportable.Type, in directory: URL, at date: Date,
		timeZone: TimeZone = .autoupdatingCurrent) -> URL {
		let now = Self.fileNameDate(date, timeZone: timeZone)
		let fileName = "\(type.exportFileDescription.localizedCapitalized) " + now + " " + UUID().uuidString + ".csv"
		return URL(fileURLWithPath: fileName, relativeTo: directory)
	}

	static func fileNameDate(_ date: Date, timeZone: TimeZone) -> String {
		let formatter = DateFormatter()
		formatter.calendar = Calendar(identifier: .gregorian)
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.timeZone = timeZone
		formatter.dateFormat = "yyyy-MM-dd_HH-mm"
		return formatter.string(from: date)
	}
}
