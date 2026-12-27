//
//  CoachMarkFactory.swift
//  Introspective
//
//  Created by Bryan Nova on 4/24/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation
import Instructions
import UIKit

public protocol CoachMarkFactory {
	func controller() -> CoachMarksControllerProtocol
}

/// Sendable because it has no stored state.
public final class CoachMarkFactoryImpl: CoachMarkFactory, Sendable {
	public final func controller() -> CoachMarksControllerProtocol {
		CoachMarksController()
	}
}

public protocol CoachMarksControllerProtocol {
	/// Implement the data source protocol and supply
	/// the coach marks to display.
	var dataSource: CoachMarksControllerDataSource? { get set }
	/// Implement the delegate protocol, which methods will
	/// be called at various points.
	var delegate: CoachMarksControllerDelegate? { get set }
	/// Implement the animation delegate protocol, which methods will
	/// be called at various points.
	var animationDelegate: CoachMarksControllerAnimationDelegate? { get set }
	/// Controls the style of the status bar when coach marks are displayed
	var statusBarStyle: UIStatusBarStyle? { get set }
	var rotationStyle: RotationStyle { get set }
	var statusBarVisibility: StatusBarVisibility { get set }
	var interfaceOrientations: InterfaceOrientations { get set }
	var skipView: (UIView & CoachMarkSkipView)? { get set }

	func start(in presentationContext: PresentationContext)
	func stop(immediately: Bool)
	func prepareForChange()
	func restoreAfterChangeDidComplete()
}

extension CoachMarksController: CoachMarksControllerProtocol {
	// Instructions 2 adds an emulatingSkip parameter with a default value,
	// which does not satisfy this requirement by itself.
	public func stop(immediately: Bool) {
		stop(immediately: immediately, emulatingSkip: false)
	}
}
