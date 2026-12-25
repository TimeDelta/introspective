//
//  NotificationUtil.swift
//  Introspective
//
//  Created by Bryan Nova on 3/20/19.
//  Copyright © 2019 Bryan Nova. All rights reserved.
//

import Foundation

public protocol NotificationUtil {
	/// Creates a notification with a given name and sender and posts it to the notification center.
	/// - Parameter name: The name of the notification.
	/// - Parameter object: The object posting the notification.
	/// - Parameter userInfo: Optional information about the the notification.
	/// - Parameter qos: The type of background thread to use to post the notification.
	///                  If specified, post will happen asynchronously.
	///                  Otherwise post will happen synchronously.
	func post(_ name: NotificationName, object: Any?, userInfo: [UserInfoKey: Any]?, qos: DispatchQoS.QoSClass?)

	/// Creates a notification with a given name and sender and posts it to the notification center.
	/// - Parameter name: The name of the notification.
	/// - Parameter object: The object posting the notification.
	/// - Parameter userInfo: Optional information about the the notification.
	/// - Parameter qos: The type of background thread to use to post the notification.
	///                  If specified, post will happen asynchronously.
	///                  Otherwise post will happen synchronously.
	func post(_ name: Notification.Name, object: Any?, userInfo: [UserInfoKey: Any]?, qos: DispatchQoS.QoSClass?)
}

public extension NotificationUtil {
	/// Creates a notification with a given name and sender and posts it to the notification center.
	/// - Parameter name: The name of the notification.
	/// - Parameter object: The object posting the notification.
	/// - Parameter userInfo: Optional information about the the notification.
	/// - Parameter qos: The type of background thread to use to post the notification.
	///                  If specified, post will happen asynchronously.
	///                  Otherwise post will happen synchronously.
	func post(
		_ name: NotificationName,
		object: Any?,
		userInfo: [UserInfoKey: Any]? = nil,
		qos: DispatchQoS.QoSClass? = nil
	) {
		post(name, object: object, userInfo: userInfo, qos: qos)
	}

	/// Creates a notification with a given name and sender and posts it to the notification center.
	/// - Parameter name: The name of the notification.
	/// - Parameter object: The object posting the notification.
	/// - Parameter userInfo: Optional information about the the notification.
	/// - Parameter qos: The type of background thread to use to post the notification.
	///                  If specified, post will happen asynchronously.
	///                  Otherwise post will happen synchronously.
	func post(
		_ name: Notification.Name,
		object: Any?,
		userInfo: [UserInfoKey: Any]? = nil,
		qos: DispatchQoS.QoSClass? = nil
	) {
		post(name, object: object, userInfo: userInfo, qos: qos)
	}
}

public final class NotificationUtilImpl: NotificationUtil, Sendable {
	public final func post(
		_ name: NotificationName,
		object: Any?,
		userInfo: [UserInfoKey: Any]?,
		qos: DispatchQoS.QoSClass?
	) {
		post(name.toName(), object: object, userInfo: userInfo, qos: qos)
	}

	public final func post(
		_ name: Notification.Name,
		object: Any?,
		userInfo: [UserInfoKey: Any]?,
		qos: DispatchQoS.QoSClass?
	) {
		if let qos = qos {
			// The object and user info go to the posting queue as they always have, so callers must not change
			// them after posting. Notification payloads are not Sendable, which the compiler can't check here.
			nonisolated(unsafe) let object = object
			nonisolated(unsafe) let userInfo = userInfo
			DispatchQueue.global(qos: qos).async {
				NotificationCenter.default.post(name: name, object: object, userInfo: userInfo)
			}
		} else {
			NotificationCenter.default.post(name: name, object: object, userInfo: userInfo)
		}
	}
}
