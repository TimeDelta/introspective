//
//  FakeUiUtil.swift
//  IntrospectiveTests
//
//  Hand-written fake for UiUtil. It records every call, does nothing visible on screen and builds
//  real alerts, actions and presenters unless a test stubs what to return.
//

import Foundation
import Presentr
import UIKit
import UserNotifications
import XCTest

@testable import Common

/// Values taken from recorded calls, in the order the calls were made.
final class CapturedValues<Value> {
	private(set) var allValues = [Value]()

	/// The most recently captured value.
	var value: Value? { allValues.last }

	func record(_ newValues: [Value]) {
		allValues.append(contentsOf: newValues)
	}

	func record(_ newValues: [Value?]) {
		allValues.append(contentsOf: newValues.compactMap { $0 })
	}
}

/// How many matching calls a test expects.
enum ExpectedCallCount {
	case atLeastOnce
	case once
	case never
	case exactly(Int)

	func isSatisfied(by count: Int) -> Bool {
		switch self {
		case .atLeastOnce: return count >= 1
		case .once: return count == 1
		case .never: return count == 0
		case let .exactly(expected): return count == expected
		}
	}
}

/// Fails the test unless `matchingCalls` has the expected number of calls, then returns them.
@discardableResult
func assertCalls<Call>(
	_ matchingCalls: [Call],
	_ expectedCount: ExpectedCallCount = .atLeastOnce,
	file: StaticString = #filePath,
	line: UInt = #line
) -> [Call] {
	if !expectedCount.isSatisfied(by: matchingCalls.count) {
		XCTFail("Expected \(expectedCount) matching call(s) but found \(matchingCalls.count)", file: file, line: line)
	}
	return matchingCalls
}

/// Marks optional types so that `unwrappedType(of:)` can see through them.
private protocol OptionalTypeMarker {
	static var wrappedType: Any.Type { get }
}

extension Optional: OptionalTypeMarker {
	fileprivate static var wrappedType: Any.Type { Wrapped.self }
}

/// A stubbed answer as the return value of a method that returns `Type?`: an optional answer gives up one level,
/// so `nil as Attribute??` answers "no value" for `Attribute?` the way a mock's `willReturn:` did,
/// instead of a present value that is nil.
func unwrappedAnswer<Value>(_ value: Value) -> Any? {
	guard Value.self is OptionalTypeMarker.Type else { return value }
	return Mirror(reflecting: value).children.first?.value
}

/// The type itself, or the wrapped type for an optional, the way a mock infers `Type` from `Type?` answers.
func unwrappedType(of type: Any.Type) -> Any.Type {
	(type as? OptionalTypeMarker.Type)?.wrappedType ?? type
}

/// True when both are the same object, or both are nil.
func isSameObject(_ first: Any?, _ second: Any?) -> Bool {
	switch (first, second) {
	case (nil, nil): return true
	case let (first?, second?): return (first as AnyObject) === (second as AnyObject)
	default: return false
	}
}

final class FakeUiUtil: UiUtil {
	struct SetViewCall {
		let view: UIView
		let enabled: Bool?
		let hidden: Bool?
	}

	struct SetButtonCall {
		let button: UIButton
		let enabled: Bool?
		let hidden: Bool?
	}

	struct SetBackButtonCall {
		let viewController: UIViewController
		let title: String
		let action: Selector
	}

	struct ValueCall {
		let key: UserInfoKey
		let notification: Notification
		let keyIsOptional: Bool
	}

	struct ControllerCall {
		let name: String
		let storyboardName: String?
	}

	struct AlertCall {
		let title: String?
		let message: String?
		let preferredStyle: UIAlertController.Style
	}

	struct AlertActionCall {
		let title: String?
		let style: UIAlertAction.Style
		let handler: ((UIAlertAction) -> Void)?
	}

	struct TableViewRowActionCall {
		let style: UITableViewRowAction.Style
		let title: String?
		let handler: (UITableViewRowAction, IndexPath) -> Void
	}

	struct ContextualActionCall {
		let style: UIContextualAction.Style
		let title: String?
		let handler: UIContextualAction.Handler
	}

	struct StopObservingCall {
		let observer: Any
		let name: NotificationName?
		let object: Any?
	}

	struct PostCall {
		/// Set when the app posted one of its own `NotificationName`s.
		let notificationName: NotificationName?
		let name: Notification.Name
		let object: Any?
		let userInfo: [AnyHashable: Any]?

		func hasName(_ expectedName: NotificationName) -> Bool {
			name == expectedName.toName()
		}

		func hasName(_ expectedName: Notification.Name) -> Bool {
			name == expectedName
		}
	}

	struct PresentCall {
		let presentingController: UIViewController
		let controllerBeingPresented: UIViewController
		let animated: Bool
		let completion: (() -> Void)?
	}

	struct PresentWithPresenterCall {
		let viewController: UIViewController
		let presentingController: UIViewController
		let presenter: Presentr
		let animated: Bool
		let completion: (() -> Void)?
	}

	struct PushCall {
		let controller: UIViewController
		let navigationController: UINavigationController?
		let animated: Bool
	}

	struct PopCall {
		let navigationController: UINavigationController?
		let animated: Bool
	}

	struct SendUserNotificationCall {
		let content: UNMutableNotificationContent
		let id: String
		let repeats: Bool
		let interval: TimeInterval
	}

	private let realUiUtil = UiUtilImpl()

	// MARK: - Stubs

	var defaultPresenterToReturn: Presentr?
	var customPresenterToReturn: Presentr?
	var hasTopNotchToReturn = false
	var backButtonToReturn: UIBarButtonItem?
	var documentPickerToReturn: UIDocumentPickerViewController?
	private var valueAnswers = [(key: UserInfoKey?, valueType: Any.Type, answers: StubAnswers<Any?>)]()
	private var controllerAnswers = [(name: String, storyboardName: String?, answers: StubAnswers<UIViewController>)]()
	private var tableViewCellAnswers = [(identifier: String?, answers: StubAnswers<UITableViewCell>)]()
	private var alertAnswers = StubAnswers<UIAlertController>()
	private var alertActionAnswers = [(title: String?, answers: StubAnswers<UIAlertAction>)]()
	private var tableViewRowActionAnswers = StubAnswers<UITableViewRowAction>()
	private var contextualActionAnswers = StubAnswers<UIContextualAction>()

	// MARK: - Hooks run when the matching method is called

	var onSetBackButton: ((UIViewController, String, Selector) -> Void)?
	var onAlertAction: ((String?, UIAlertAction.Style, ((UIAlertAction) -> Void)?) -> Void)?
	var onContextualAction: ((UIContextualAction.Style, String?, @escaping UIContextualAction.Handler) -> Void)?
	var onPost: ((PostCall) -> Void)?

	// MARK: - Recorded calls

	private(set) var setViewCalls = [SetViewCall]()
	private(set) var setButtonCalls = [SetButtonCall]()
	private(set) var setBackButtonCalls = [SetBackButtonCall]()
	private(set) var valueCalls = [ValueCall]()
	private(set) var controllerCalls = [ControllerCall]()
	private(set) var alertCalls = [AlertCall]()
	private(set) var alertActionCalls = [AlertActionCall]()
	private(set) var tableViewRowActionCalls = [TableViewRowActionCall]()
	private(set) var contextualActionCalls = [ContextualActionCall]()
	private(set) var stopObservingCalls = [StopObservingCall]()
	private(set) var postCalls = [PostCall]()
	private(set) var presentCalls = [PresentCall]()
	private(set) var presentWithPresenterCalls = [PresentWithPresenterCall]()
	private(set) var pushCalls = [PushCall]()
	private(set) var popCalls = [PopCall]()
	private(set) var sendUserNotificationCalls = [SendUserNotificationCall]()

	/// Forgets recorded calls but keeps stubs and hooks.
	func clearCalls() {
		setViewCalls.removeAll()
		setButtonCalls.removeAll()
		setBackButtonCalls.removeAll()
		valueCalls.removeAll()
		controllerCalls.removeAll()
		alertCalls.removeAll()
		alertActionCalls.removeAll()
		tableViewRowActionCalls.removeAll()
		contextualActionCalls.removeAll()
		stopObservingCalls.removeAll()
		postCalls.removeAll()
		presentCalls.removeAll()
		presentWithPresenterCalls.removeAll()
		pushCalls.removeAll()
		popCalls.removeAll()
		sendUserNotificationCalls.removeAll()
	}

	/// Forgets recorded calls, stubs and hooks.
	func reset() {
		clearCalls()
		defaultPresenterToReturn = nil
		customPresenterToReturn = nil
		hasTopNotchToReturn = false
		backButtonToReturn = nil
		documentPickerToReturn = nil
		valueAnswers.removeAll()
		controllerAnswers.removeAll()
		tableViewCellAnswers.removeAll()
		alertAnswers.set([])
		alertActionAnswers.removeAll()
		tableViewRowActionAnswers.set([])
		contextualActionAnswers.set([])
		onSetBackButton = nil
		onAlertAction = nil
		onContextualAction = nil
		onPost = nil
	}

	// MARK: - Stubbing

	/// Makes `value(for:from:keyIsOptional:)` give these answers in order for `key`, or for any key when nil.
	/// Like the generated mock, a stub answers only when the code asks for the stub's own type, so stubs for
	/// one key but different types do not replace each other. Pass `nil as Type?` to answer nil for `Type`.
	func stubValue<Value>(_ answers: Value..., for key: UserInfoKey?) {
		var stubAnswers = StubAnswers<Any?>()
		stubAnswers.set(answers.map { unwrappedAnswer($0) })
		valueAnswers.append((key: key, valueType: unwrappedType(of: Value.self), answers: stubAnswers))
	}

	/// Makes `controller(named:from:as:)` give these controllers in order. A nil storyboard name matches any storyboard.
	func stubController(_ controllers: UIViewController..., named name: String, from storyboardName: String? = nil) {
		var stubAnswers = StubAnswers<UIViewController>()
		stubAnswers.set(controllers)
		controllerAnswers.append((name: name, storyboardName: storyboardName, answers: stubAnswers))
	}

	/// Makes `tableViewCell(from:withIdentifier:for:as:)` give these cells in order for `identifier`, or for any when nil.
	func stubTableViewCell(_ cells: UITableViewCell..., withIdentifier identifier: String? = nil) {
		var stubAnswers = StubAnswers<UITableViewCell>()
		stubAnswers.set(cells)
		tableViewCellAnswers.append((identifier: identifier, answers: stubAnswers))
	}

	func stubAlert(_ alerts: UIAlertController...) {
		alertAnswers.set(alerts)
	}

	/// Makes `alertAction(title:style:handler:)` give these actions in order for `title`, or for any title when nil.
	func stubAlertAction(_ actions: UIAlertAction..., title: String? = nil) {
		var stubAnswers = StubAnswers<UIAlertAction>()
		stubAnswers.set(actions)
		alertActionAnswers.append((title: title, answers: stubAnswers))
	}

	func stubTableViewRowAction(_ actions: UITableViewRowAction...) {
		tableViewRowActionAnswers.set(actions)
	}

	func stubContextualAction(_ actions: UIContextualAction...) {
		contextualActionAnswers.set(actions)
	}

	// MARK: - UiUtil

	var defaultPresenter: Presentr {
		defaultPresenterToReturn ?? realUiUtil.defaultPresenter
	}

	var hasTopNotch: Bool {
		hasTopNotchToReturn
	}

	func customPresenter(width: ModalSize, height: ModalSize, center: ModalCenterPosition) -> Presentr {
		customPresenterToReturn ?? realUiUtil.customPresenter(width: width, height: height, center: center)
	}

	func setView(_ view: UIView, enabled: Bool?, hidden: Bool?) {
		setViewCalls.append(SetViewCall(view: view, enabled: enabled, hidden: hidden))
	}

	func setButton(_ button: UIButton, enabled: Bool?, hidden: Bool?) {
		setButtonCalls.append(SetButtonCall(button: button, enabled: enabled, hidden: hidden))
	}

	@discardableResult
	func setBackButton(for viewController: UIViewController, title: String, action selector: Selector) -> UIBarButtonItem {
		setBackButtonCalls.append(SetBackButtonCall(viewController: viewController, title: title, action: selector))
		onSetBackButton?(viewController, title, selector)
		return backButtonToReturn ?? UIBarButtonItem()
	}

	func addSaveButtonToKeyboardFor(_: UITextView, target _: Any?, action _: Selector?) {}

	func addSaveButtonToKeyboardFor(_: UITextField, target _: Any?, action _: Selector?) {}

	func value<Type>(for key: UserInfoKey, from notification: Notification, keyIsOptional: Bool) -> Type? {
		valueCalls.append(ValueCall(key: key, notification: notification, keyIsOptional: keyIsOptional))
		let matchingKey = valueAnswers.indices.reversed().filter { valueAnswers[$0].key == nil || valueAnswers[$0].key == key }
		let matchingType = matchingKey.filter { valueAnswers[$0].valueType == Type.self }
		for index in matchingType {
			if let answer = valueAnswers[index].answers.next() {
				return answer.flatMap { $0 as? Type }
			}
		}
		// A stub of a more specific type, such as a concrete class for a protocol, still answers when it fits.
		for index in matchingKey where !matchingType.contains(index) {
			var answers = valueAnswers[index].answers
			if let answer = answers.next(), let value = answer as? Type {
				valueAnswers[index].answers = answers
				return value
			}
		}
		return realUiUtil.value(for: key, from: notification, keyIsOptional: keyIsOptional)
	}

	func info(_ info: [UserInfoKey: Any]) -> [AnyHashable: Any] {
		info
	}

	func controller<Type: UIViewController>(named controllerName: String, from storyboardName: String, as _: Type.Type) -> Type {
		controllerCalls.append(ControllerCall(name: controllerName, storyboardName: storyboardName))
		return stubbedController(named: controllerName, storyboardName: storyboardName)
	}

	func controller<Type: UIViewController>(named controllerName: String, from _: UIStoryboard, as _: Type.Type) -> Type {
		controllerCalls.append(ControllerCall(name: controllerName, storyboardName: nil))
		return stubbedController(named: controllerName, storyboardName: nil)
	}

	func tableViewCell<Type: UITableViewCell>(
		from tableView: UITableView,
		withIdentifier identifier: String,
		for indexPath: IndexPath,
		as type: Type.Type
	) -> Type {
		for index in tableViewCellAnswers.indices.reversed()
			where tableViewCellAnswers[index].identifier == nil || tableViewCellAnswers[index].identifier == identifier {
			if let cell = tableViewCellAnswers[index].answers.next() as? Type {
				return cell
			}
		}
		return realUiUtil.tableViewCell(from: tableView, withIdentifier: identifier, for: indexPath, as: type)
	}

	func documentPicker(docTypes: [String], in pickerMode: UIDocumentPickerMode) -> UIDocumentPickerViewController {
		documentPickerToReturn ?? realUiUtil.documentPicker(docTypes: docTypes, in: pickerMode)
	}

	func alert(title: String?, message: String?, preferredStyle: UIAlertController.Style) -> UIAlertController {
		alertCalls.append(AlertCall(title: title, message: message, preferredStyle: preferredStyle))
		return alertAnswers.next() ?? realUiUtil.alert(title: title, message: message, preferredStyle: preferredStyle)
	}

	func tableViewRowAction(
		style: UITableViewRowAction.Style,
		title: String?,
		handler: @escaping (UITableViewRowAction, IndexPath) -> Void
	) -> UITableViewRowAction {
		tableViewRowActionCalls.append(TableViewRowActionCall(style: style, title: title, handler: handler))
		return tableViewRowActionAnswers.next() ?? realUiUtil.tableViewRowAction(style: style, title: title, handler: handler)
	}

	func alertAction(title: String?, style: UIAlertAction.Style, handler: ((UIAlertAction) -> Void)?) -> UIAlertAction {
		alertActionCalls.append(AlertActionCall(title: title, style: style, handler: handler))
		onAlertAction?(title, style, handler)
		for index in alertActionAnswers.indices.reversed()
			where alertActionAnswers[index].title == nil || alertActionAnswers[index].title == title {
			if let action = alertActionAnswers[index].answers.next() {
				return action
			}
		}
		return realUiUtil.alertAction(title: title, style: style, handler: handler)
	}

	func cancelAlertAction(handler: ((UIAlertAction) -> Void)?) -> UIAlertAction {
		alertAction(title: "Cancel", style: .cancel, handler: handler)
	}

	func contextualAction(
		style: UIContextualAction.Style,
		title: String?,
		handler: @escaping UIContextualAction.Handler
	) -> UIContextualAction {
		contextualActionCalls.append(ContextualActionCall(style: style, title: title, handler: handler))
		onContextualAction?(style, title, handler)
		return contextualActionAnswers.next() ?? realUiUtil.contextualAction(style: style, title: title, handler: handler)
	}

	func stopObserving(_ observer: Any, name: NotificationName?, object: Any?) {
		stopObservingCalls.append(StopObservingCall(observer: observer, name: name, object: object))
	}

	func post(name: Notification.Name, object: Any?, userInfo: [AnyHashable: Any]?) {
		record(PostCall(notificationName: nil, name: name, object: object, userInfo: userInfo))
	}

	func post(name: NotificationName, object: Any?, userInfo: [AnyHashable: Any]?) {
		record(PostCall(notificationName: name, name: name.toName(), object: object, userInfo: userInfo))
	}

	/// Recorded posts with the given name.
	func posts(named name: NotificationName) -> [PostCall] {
		postCalls.filter { $0.hasName(name) }
	}

	func present(
		_ presentingController: UIViewController,
		_ controllerBeingPresented: UIViewController,
		animated: Bool,
		completion: (() -> Void)?
	) {
		presentCalls.append(PresentCall(
			presentingController: presentingController,
			controllerBeingPresented: controllerBeingPresented,
			animated: animated,
			completion: completion
		))
	}

	func present(
		_ viewController: UIViewController,
		on presentingController: UIViewController,
		using presenter: Presentr,
		animated: Bool,
		completion: (() -> Void)?
	) {
		presentWithPresenterCalls.append(PresentWithPresenterCall(
			viewController: viewController,
			presentingController: presentingController,
			presenter: presenter,
			animated: animated,
			completion: completion
		))
	}

	func push(controller: UIViewController, toNavigationController navigationController: UINavigationController?, animated: Bool) {
		pushCalls.append(PushCall(controller: controller, navigationController: navigationController, animated: animated))
	}

	func popFrom(_ navigationController: UINavigationController?, animated: Bool) {
		popCalls.append(PopCall(navigationController: navigationController, animated: animated))
	}

	func sendUserNotification(withContent content: UNMutableNotificationContent, id: String, repeats: Bool, interval: TimeInterval) {
		sendUserNotificationCalls.append(SendUserNotificationCall(content: content, id: id, repeats: repeats, interval: interval))
	}

	// MARK: - Private

	private func record(_ post: PostCall) {
		postCalls.append(post)
		onPost?(post)
	}

	private func stubbedController<Type: UIViewController>(named controllerName: String, storyboardName: String?) -> Type {
		for index in controllerAnswers.indices.reversed() where controllerAnswers[index].name == controllerName {
			let stubbedStoryboardName = controllerAnswers[index].storyboardName
			guard stubbedStoryboardName == nil || storyboardName == nil || stubbedStoryboardName == storyboardName else {
				continue
			}
			if let controller = controllerAnswers[index].answers.next() as? Type {
				return controller
			}
		}
		fatalError("FakeUiUtil: no controller stubbed for '\(controllerName)' as \(Type.self)")
	}
}
