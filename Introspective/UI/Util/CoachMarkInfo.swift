//
//  CoachMarkInfo.swift
//  Introspective
//
//  Created by Bryan Nova on 2/16/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import UIKit

/// Main-actor isolated because its closures read and change screens.
@MainActor
public final class CoachMarkInfo {
	public final var hintText: String
	public final var nextText: String
	public final var useArrow: Bool
	public final var view: UIView? { viewMethod() }
	public final var setup: (@MainActor () -> Void)?

	private final var viewMethod: @MainActor () -> UIView?

	public init(
		hint: String,
		next: String = "Next",
		useArrow: Bool,
		view: @escaping @MainActor () -> UIView? = { nil },
		setup: (@MainActor () -> Void)? = nil
	) {
		hintText = hint
		nextText = next
		self.useArrow = useArrow
		viewMethod = view
		self.setup = setup
	}
}
