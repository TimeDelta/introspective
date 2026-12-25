//
//  AsyncUtil.swift
//  Introspective
//
//  Created by Bryan Nova on 8/16/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation

public protocol AsyncUtil {
	func run(qos: DispatchQoS.QoSClass, code: @escaping @Sendable () -> Void)
}

public final class AsyncUtilImpl: AsyncUtil, Sendable {
	public final func run(qos: DispatchQoS.QoSClass, code: @escaping @Sendable () -> Void) {
		DispatchQueue.global(qos: qos).async { code() }
	}
}
