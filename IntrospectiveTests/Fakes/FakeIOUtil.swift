//
//  FakeIOUtil.swift
//  IntrospectiveTests
//
//  Hand-written fakes for file access helpers. Each one answers with the real implementation
//  unless a test stubs an answer for the file in question.
//

import CSV
import Foundation

@testable import Common
@testable import DataExport

final class FakeIOUtil: IOUtil {
	let realIOUtil = IOUtilImpl()
	private var contents = [(url: URL?, text: String)]()
	private var csvReaders = [(url: URL?, hasHeaderRow: Bool?, reader: CSVReader)]()
	private var csvWriters = [(url: URL?, writer: CSVWriter)]()

	/// Makes `contentsOf(_:)` return `text` for `url`, or for any URL when nil.
	func stubContents(_ text: String, of url: URL? = nil) {
		contents.append((url: url, text: text))
	}

	/// Makes `csvReader(url:hasHeaderRow:)` return `reader`. Nil arguments match anything.
	func stubCSVReader(_ reader: CSVReader, for url: URL? = nil, hasHeaderRow: Bool? = nil) {
		csvReaders.append((url: url, hasHeaderRow: hasHeaderRow, reader: reader))
	}

	/// Makes `csvWriter(url:)` return `writer` for `url`, or for any URL when nil.
	func stubCSVWriter(_ writer: CSVWriter, for url: URL? = nil) {
		csvWriters.append((url: url, writer: writer))
	}

	func contentsOf(_ url: URL) throws -> String {
		if let stub = contents.last(where: { $0.url == nil || $0.url == url }) {
			return stub.text
		}
		return try realIOUtil.contentsOf(url)
	}

	func csvReader(url: URL, hasHeaderRow: Bool) throws -> CSVReader {
		if let stub = csvReaders.last(where: {
			($0.url == nil || $0.url == url) && ($0.hasHeaderRow == nil || $0.hasHeaderRow == hasHeaderRow)
		}) {
			return stub.reader
		}
		return try realIOUtil.csvReader(url: url, hasHeaderRow: hasHeaderRow)
	}

	func csvWriter(url: URL) throws -> CSVWriter {
		if let stub = csvWriters.last(where: { $0.url == nil || $0.url == url }) {
			return stub.writer
		}
		return try realIOUtil.csvWriter(url: url)
	}
}

final class FakeExporterUtil: ExporterUtil {
	let realExporterUtil = ExporterUtilImpl()
	private var fileUrls = [(sampleType: Exportable.Type, url: URL)]()

	/// Makes `urlOfExportFile(for:in:)` return `url` for `sampleType` in any directory.
	func stubURLOfExportFile(_ url: URL, for sampleType: Exportable.Type) {
		fileUrls.append((sampleType: sampleType, url: url))
	}

	func urlOfExportFile(for sampleType: Exportable.Type, in directory: URL) -> URL {
		if let stub = fileUrls.last(where: { ObjectIdentifier($0.sampleType) == ObjectIdentifier(sampleType) }) {
			return stub.url
		}
		return realExporterUtil.urlOfExportFile(for: sampleType, in: directory)
	}
}
