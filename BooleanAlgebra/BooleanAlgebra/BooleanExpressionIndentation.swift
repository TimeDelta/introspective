//
//  BooleanExpressionIndentation.swift
//  BooleanAlgebra
//

import Foundation

/// How far the query editor indents each part of a boolean expression, so parts inside a group
/// sit one level deeper than the group's start and end.
public enum BooleanExpressionIndentation {
	/// The indentation level of the part at `partIndex`, counting from 1 for parts outside any group.
	/// A group's end sits at the same level as its start.
	public static func level(ofPartAt partIndex: Int, in partTypes: [BooleanExpressionType]) -> Int {
		var indentation = 1
		for partType in partTypes[0 ..< partIndex] {
			switch partType {
			case .groupStart: indentation += 1
			case .groupEnd: indentation -= 1
			default: break
			}
		}
		if partIndex > 1 && partTypes[partIndex] == .groupEnd {
			indentation -= 1
		}
		return max(indentation, 1)
	}
}
