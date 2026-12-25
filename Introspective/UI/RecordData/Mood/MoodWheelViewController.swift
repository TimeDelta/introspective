import UIKit

import Common
import Samples
import UIExtensions

final class MoodWheelViewController: UIViewController {
	private let entry: MoodWheelEntry?
	private var selected: [MoodWheelEmotion: Int] = [:]
	private var active: MoodWheelEmotion?
	private var writing = false

	private let scroll = UIScrollView()
	private lazy var heading = label(entry == nil ? "How do you feel right now?" : "How did you feel?", style: .largeTitle)
	private let stage = MoodWheelStage(frame: .zero)
	private let largeLabelList = UIStackView()
	private let selectedList = UIStackView()
	private let emptySelection = UILabel()
	private let intensityTitle = UILabel()
	private let levelRow = UIStackView()
	private let timeMode = UISegmentedControl(items: ["Now", "Earlier"])
	private let earlierTime = UIDatePicker()
	private let note = UITextView()
	private let saveButton = UIButton(type: .system)
	private var largeLabels: [MoodWheelEmotion: UIButton] = [:]
	private var chips: [MoodWheelEmotion: MoodWheelChip] = [:]
	private var levelButtons: [UIButton] = []

	private static let background = UIColor { traits in
		traits.userInterfaceStyle == .dark ? UIColor.systemGroupedBackground.resolvedColor(with: traits) :
			UIColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1)
	}
	private static let card = UIColor { traits in
		traits.userInterfaceStyle == .dark ? UIColor.secondarySystemGroupedBackground.resolvedColor(with: traits) :
			UIColor(red: 1, green: 0.99, blue: 0.97, alpha: 1)
	}
	private static let action = UIColor { traits in
		traits.userInterfaceStyle == .dark ? UIColor(red: 0.72, green: 0.85, blue: 0.77, alpha: 1) :
			UIColor(red: 0.13, green: 0.29, blue: 0.25, alpha: 1)
	}
	private static let levelNames = ["Neutral", "Faint", "Mild", "Noticeable", "Strong", "Intense"]

	init(entry: MoodWheelEntry? = nil) {
		self.entry = entry
		super.init(nibName: nil, bundle: nil)
		for feeling in entry?.draft.feelings ?? [] { selected[feeling.emotion] = feeling.level }
		active = MoodWheelEmotion.allCases.first { selected[$0] != nil }
	}
	required init?(coder: NSCoder) { fatalError("Use init(entry:)") }

	override func viewDidLoad() {
		super.viewDidLoad()
		title = entry == nil ? "Mood Wheel" : "Edit Mood Check-in"
		view.backgroundColor = Self.background
		view.accessibilityIdentifier = "moodWheelEditor"
		scroll.accessibilityIdentifier = "moodWheelScroll"
		scroll.keyboardDismissMode = .interactive
		if entry != nil {
			let delete = UIBarButtonItem(barButtonSystemItem: .trash, target: self, action: #selector(confirmDelete))
			delete.accessibilityLabel = "Delete mood wheel check-in"
			navigationItem.rightBarButtonItem = delete
		}
		build()
		updateSelectionLayout()
		refresh()
	}

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		guard stage.bounds.width > 0 else { return }
		let useList = traitCollection.preferredContentSizeCategory.isAccessibilityCategory || stage.bounds.width < 300
		if largeLabelList.isHidden == useList {
			largeLabelList.isHidden = !useList
			stage.showsLabels = !useList
			updateSelectionLayout()
		}
	}

	private func build() {
		let titleFont = UIFont.systemFont(ofSize: 43)
		if let serif = titleFont.fontDescriptor.withDesign(.serif) {
			heading.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: UIFont(descriptor: serif, size: 43))
		}
		heading.accessibilityTraits.insert(.header)
		let instruction = label("Choose all the emotions you feel. An outer ring means a stronger feeling.", style: .subheadline)
		instruction.textColor = .secondaryLabel

		stage.onSelect = { [weak self] emotion, level in self?.select(emotion, level: level) }
		stage.onToggle = { [weak self] emotion in self?.toggle(emotion) }
		let legend = label("1 · Faint     5 · Intense", style: .footnote)
		legend.textColor = .secondaryLabel
		legend.textAlignment = .center
		legend.accessibilityLabel = "Ring 1, faint. Ring 5, intense."
		largeLabelList.axis = .vertical
		largeLabelList.spacing = 4
		largeLabelList.isHidden = true
		for emotion in MoodWheelEmotion.wheelOrder {
			let button = MoodWheelStage.emotionButton(emotion, overlay: false)
			button.addAction(UIAction { [weak self] _ in self?.toggle(emotion) }, for: .touchUpInside)
			largeLabelList.addArrangedSubview(button)
			largeLabels[emotion] = button
		}
		stage.heightAnchor.constraint(equalTo: stage.widthAnchor).isActive = true
		let wheelPanel = panel([stage, legend, largeLabelList], inset: 10)

		emptySelection.text = "Your selected emotions will appear here."
		emptySelection.font = .preferredFont(forTextStyle: .subheadline)
		emptySelection.adjustsFontForContentSizeCategory = true
		emptySelection.textColor = .secondaryLabel
		emptySelection.numberOfLines = 0
		selectedList.axis = .vertical
		selectedList.spacing = 8
		for emotion in MoodWheelEmotion.allCases {
			let chip = MoodWheelChip(emotion: emotion)
			chip.edit.addAction(UIAction { [weak self] _ in
				self?.active = emotion
				self?.refresh()
			}, for: .touchUpInside)
			chip.remove.addAction(UIAction { [weak self] _ in self?.remove(emotion, moveFocus: true) }, for: .touchUpInside)
			chips[emotion] = chip
		}

		intensityTitle.font = .preferredFont(forTextStyle: .headline)
		intensityTitle.adjustsFontForContentSizeCategory = true
		intensityTitle.numberOfLines = 0
		levelRow.axis = .horizontal
		levelRow.distribution = .fillEqually
		levelRow.spacing = 6
		for level in 1...5 {
			var configuration = UIButton.Configuration.tinted()
			configuration.title = String(level)
			configuration.cornerStyle = .medium
			let button = UIButton(configuration: configuration)
			button.accessibilityIdentifier = "moodWheelLevel.\(level)"
			button.accessibilityLabel = "\(level), \(Self.levelNames[level])"
			button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
			button.addAction(UIAction { [weak self] _ in
				guard let self = self, let emotion = self.active, emotion != .neutral else { return }
				self.select(emotion, level: level)
			}, for: .touchUpInside)
			levelButtons.append(button)
			levelRow.addArrangedSubview(button)
		}

		note.text = entry?.draft.note ?? ""
		note.font = .preferredFont(forTextStyle: .body)
		note.adjustsFontForContentSizeCategory = true
		note.backgroundColor = .tertiarySystemFill
		note.layer.cornerRadius = 10
		note.textContainerInset = UIEdgeInsets(top: 10, left: 9, bottom: 10, right: 9)
		note.accessibilityLabel = "Optional note"
		note.accessibilityIdentifier = "moodWheelNote"
		note.heightAnchor.constraint(greaterThanOrEqualToConstant: 92).isActive = true
		UITestFixtureLoader.configureLiteralInputForUITesting(note)
		var checkInFields: [UIView] = [label("Your check-in", style: .headline), emptySelection,
			selectedList, intensityTitle, levelRow]
		if entry == nil {
			timeMode.selectedSegmentIndex = 0
			timeMode.accessibilityLabel = "Check-in time"
			timeMode.accessibilityIdentifier = "moodWheelTime"
			timeMode.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
			timeMode.addTarget(self, action: #selector(changeTimeMode), for: .valueChanged)
			earlierTime.datePickerMode = .dateAndTime
			earlierTime.preferredDatePickerStyle = .wheels
			earlierTime.calendar = .autoupdatingCurrent
			earlierTime.accessibilityIdentifier = "moodWheelEarlierTime"
			earlierTime.isHidden = true
			checkInFields += [label("Check-in time", style: .headline), timeMode, earlierTime]
		}
		checkInFields += [label("Optional note", style: .subheadline), note]
		let selectionPanel = panel(checkInFields, inset: 16)

		let column = UIStackView(arrangedSubviews: [heading, instruction, wheelPanel, selectionPanel])
		column.axis = .vertical
		column.spacing = 16
		column.setCustomSpacing(8, after: heading)
		scroll.addSubview(column)

		var configuration = UIButton.Configuration.filled()
		configuration.title = "Save check-in"
		configuration.cornerStyle = .medium
		configuration.baseBackgroundColor = Self.action
		configuration.baseForegroundColor = UIColor { traits in traits.userInterfaceStyle == .dark ? .black : .white }
		saveButton.configuration = configuration
		saveButton.accessibilityIdentifier = "saveMoodWheel"
		saveButton.addTarget(self, action: #selector(save), for: .touchUpInside)
		let footer = UIView()
		footer.backgroundColor = Self.background
		footer.addSubview(saveButton)
		view.addSubview(scroll)
		view.addSubview(footer)
		for item in [scroll, column, footer, saveButton] { item.translatesAutoresizingMaskIntoConstraints = false }
		let guide = view.safeAreaLayoutGuide
		let content = scroll.contentLayoutGuide
		let frame = scroll.frameLayoutGuide
		let columnWidth = column.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -32)
		columnWidth.priority = .defaultHigh
		NSLayoutConstraint.activate([
			scroll.topAnchor.constraint(equalTo: guide.topAnchor), scroll.bottomAnchor.constraint(equalTo: footer.topAnchor),
			scroll.leadingAnchor.constraint(equalTo: guide.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
			content.widthAnchor.constraint(equalTo: frame.widthAnchor),
			column.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
			column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
			column.centerXAnchor.constraint(equalTo: content.centerXAnchor),
			column.widthAnchor.constraint(lessThanOrEqualToConstant: 560), columnWidth,
			footer.leadingAnchor.constraint(equalTo: guide.leadingAnchor), footer.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
			footer.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
			saveButton.topAnchor.constraint(equalTo: footer.topAnchor, constant: 8),
			saveButton.bottomAnchor.constraint(equalTo: footer.bottomAnchor, constant: -8),
			saveButton.centerXAnchor.constraint(equalTo: footer.centerXAnchor),
			saveButton.widthAnchor.constraint(equalTo: column.widthAnchor),
			saveButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
		])
		NotificationCenter.default.addObserver(self, selector: #selector(revealNote),
			name: UIResponder.keyboardDidShowNotification, object: nil)
	}

	private func label(_ text: String, style: UIFont.TextStyle) -> UILabel {
		let view = UILabel()
		view.text = text
		view.numberOfLines = 0
		view.font = .preferredFont(forTextStyle: style)
		view.adjustsFontForContentSizeCategory = true
		return view
	}

	private func panel(_ content: [UIView], inset: CGFloat) -> UIStackView {
		let panel = UIStackView(arrangedSubviews: content)
		panel.axis = .vertical
		panel.spacing = 8
		panel.backgroundColor = Self.card
		panel.layer.cornerRadius = 20
		panel.isLayoutMarginsRelativeArrangement = true
		panel.directionalLayoutMargins = NSDirectionalEdgeInsets(top: inset, leading: inset, bottom: inset, trailing: inset)
		return panel
	}

	private func toggle(_ emotion: MoodWheelEmotion) {
		if selected[emotion] != nil { remove(emotion) }
		else { select(emotion, level: emotion == .neutral ? 0 : 3) }
	}

	private func select(_ emotion: MoodWheelEmotion, level: Int) {
		let previous = Set(selected.keys)
		if emotion == .neutral { selected.removeAll() }
		else { selected.removeValue(forKey: .neutral) }
		selected[emotion] = level
		active = emotion
		if Set(selected.keys) != previous { updateSelectionLayout() }
		refresh()
	}

	private func remove(_ emotion: MoodWheelEmotion, moveFocus: Bool = false) {
		selected.removeValue(forKey: emotion)
		if active == emotion { active = MoodWheelEmotion.allCases.first { selected[$0] != nil } }
		updateSelectionLayout()
		refresh()
		if moveFocus {
			let next = active.flatMap { chips[$0]?.edit } ?? (largeLabelList.isHidden ? stage.buttons[emotion] : largeLabels[emotion])
			UIAccessibility.post(notification: .layoutChanged, argument: next)
		}
	}

	private func updateSelectionLayout() {
		for row in selectedList.arrangedSubviews { row.removeFromSuperview() }
		let columns = largeLabelList.isHidden ? 2 : 1
		let visible = MoodWheelEmotion.allCases.compactMap { selected[$0] == nil ? nil : chips[$0] }
		for start in stride(from: 0, to: visible.count, by: columns) {
			let row = UIStackView(arrangedSubviews: Array(visible[start..<min(start + columns, visible.count)]))
			row.axis = .horizontal
			row.spacing = 8
			row.distribution = .fillEqually
			if row.arrangedSubviews.count < columns { row.addArrangedSubview(UIView()) }
			selectedList.addArrangedSubview(row)
		}
		selectedList.isHidden = selected.isEmpty
		emptySelection.isHidden = !selected.isEmpty
	}

	private func refresh() {
		stage.chart.levels = selected
		stage.chart.activeEmotion = active
		for (emotion, button) in stage.buttons {
			MoodWheelStage.update(button, emotion: emotion, level: selected[emotion],
				neutralOnly: !selected.isEmpty && selected[.neutral] == nil)
		}
		for (emotion, button) in largeLabels {
			MoodWheelStage.update(button, emotion: emotion, level: selected[emotion], neutralOnly: false)
		}
		stage.setNeedsLayout()
		for (emotion, chip) in chips {
			if let level = selected[emotion] { chip.update(level: level, editing: active == emotion) }
		}
		let level = active.flatMap { selected[$0] }
		intensityTitle.text = active.flatMap { $0 == .neutral ? nil : "\($0.title) intensity" } ?? "Intensity"
		intensityTitle.accessibilityValue = level.flatMap { $0 > 0 ? Self.levelNames[$0] : nil }
		for (index, button) in levelButtons.enumerated() {
			let isCurrent = level == index + 1
			button.configuration?.baseBackgroundColor = isCurrent ? Self.action : .tertiarySystemFill
			button.configuration?.baseForegroundColor = isCurrent ? Self.action : .label
			button.configuration?.background.strokeColor = isCurrent ? Self.action : .clear
			button.configuration?.background.strokeWidth = isCurrent ? 1.5 : 0
			button.isEnabled = (level ?? 0) > 0
			button.accessibilityTraits = isCurrent ? [.button, .selected] : [.button]
		}
		saveButton.isEnabled = !selected.isEmpty && !writing
	}

	@objc private func revealNote() {
		guard note.isFirstResponder else { return }
		scroll.scrollRectToVisible(note.convert(note.bounds, to: scroll).insetBy(dx: 0, dy: -8), animated: true)
	}

	@objc private func changeTimeMode() {
		view.endEditing(true)
		let earlier = timeMode.selectedSegmentIndex == 1
		earlierTime.maximumDate = Date()
		earlierTime.isHidden = !earlier
		heading.text = earlier ? "How did you feel?" : "How do you feel right now?"
	}

	@objc private func save() {
		guard !writing, !selected.isEmpty else { return }
		view.endEditing(true)
		let feelings = MoodWheelEmotion.allCases.compactMap { emotion in
			selected[emotion].map { MoodWheelFeeling(emotion: emotion, level: $0) }
		}
		writing = true
		refresh()
		do {
			let now = Date()
			let timestamp: Date
			if timeMode.selectedSegmentIndex == 1 {
				guard earlierTime.date <= now else { throw MoodTrackingError("Choose a check-in time at or before now.") }
				timestamp = try ActivityBackdate.date(value: 0, unit: .minute, now: earlierTime.date)
			} else {
				timestamp = now
			}
			_ = try MoodWheelStore.save(MoodWheelDraft(feelings: feelings, note: note.text ?? ""), editing: entry, at: timestamp)
			navigationController?.popViewController(animated: true)
			UIAccessibility.post(notification: .announcement, argument: "Mood check-in saved.")
		} catch {
			writing = false
			refresh()
			showError(title: String(localized: "Could not save mood check-in"), message: error.localizedDescription)
		}
	}

	@objc private func confirmDelete() {
		guard let entry = entry else { return }
		let alert = UIAlertController(title: String(localized: "Delete this mood check-in?"), message: nil, preferredStyle: .alert)
		alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		alert.addAction(UIAlertAction(title: String(localized: "Delete"), style: .destructive) { [weak self] _ in
			guard let self = self else { return }
			do {
				try MoodWheelStore.delete(entry)
				self.navigationController?.popViewController(animated: true)
			} catch {
				self.showError(title: String(localized: "Could not delete mood check-in"), message: error.localizedDescription)
			}
		})
		present(alert, animated: true)
	}
}

private final class MoodWheelStage: UIView {
	let chart = MoodWheelView(frame: .zero)
	private(set) var buttons: [MoodWheelEmotion: UIButton] = [:]
	var onSelect: ((MoodWheelEmotion, Int) -> Void)?
	var onToggle: ((MoodWheelEmotion) -> Void)?
	var showsLabels = true { didSet { setNeedsLayout() } }

	override init(frame: CGRect) {
		super.init(frame: frame)
		addSubview(chart)
		chart.onSelect = { [weak self] emotion, level in self?.onSelect?(emotion, level) }
		for emotion in MoodWheelEmotion.allCases {
			let button = Self.emotionButton(emotion, overlay: true)
			button.addAction(UIAction { [weak self] _ in self?.onToggle?(emotion) }, for: .touchUpInside)
			addSubview(button)
			buttons[emotion] = button
		}
	}
	required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

	override func layoutSubviews() {
		super.layoutSubviews()
		let side = min(bounds.width, bounds.height)
		let chartSide = side * (showsLabels ? 0.68 : 0.94)
		let center = CGPoint(x: bounds.midX, y: bounds.midY)
		chart.frame = CGRect(x: center.x - chartSide / 2, y: center.y - chartSide / 2, width: chartSide, height: chartSide)
		let order = MoodWheelEmotion.wheelOrder
		let sector = 2 * CGFloat.pi / CGFloat(order.count)
		for (index, emotion) in (order + [.neutral]).enumerated() {
			guard let button = buttons[emotion] else { continue }
			button.isHidden = emotion != .neutral && !showsLabels
			let size = button.sizeThatFits(bounds.size)
			let width = emotion == .neutral ? 46 : max(44, size.width)
			let angle = CGFloat(index) * sector - .pi / 2
			let orbit = emotion == .neutral ? 0 : side * 0.45
			let x = center.x + cos(angle) * orbit - width / 2
			let y = center.y + sin(angle) * orbit - 22
			button.frame = CGRect(x: min(max(bounds.minX, x), bounds.maxX - width),
				y: min(max(bounds.minY, y), bounds.maxY - 44), width: width, height: 44)
		}
	}

	static func emotionButton(_ emotion: MoodWheelEmotion, overlay: Bool) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		configuration.title = emotion.title
		configuration.cornerStyle = .capsule
		configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: overlay ? 4 : 12,
			bottom: 4, trailing: overlay ? 4 : 12)
		configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
			var attributes = incoming
			attributes.font = overlay ? .systemFont(ofSize: emotion == .neutral ? 9 : 12, weight: .semibold) :
				.preferredFont(forTextStyle: .body)
			return attributes
		}
		let button = emotion == .neutral ? MoodWheelNeutralButton(type: .system) : UIButton(type: .system)
		button.configuration = configuration
		if emotion == .neutral { button.titleLabel?.numberOfLines = 2 }
		button.accessibilityIdentifier = "moodWheelEmotion.\(emotion.rawValue)"
		button.accessibilityLabel = emotion.title
		button.accessibilityHint = emotion.opposite.map { "Opposite \($0.title) on the wheel" }
		if !overlay { button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true }
		return button
	}

	static func update(_ button: UIButton, emotion: MoodWheelEmotion, level: Int?, neutralOnly: Bool) {
		let color = MoodWheelView.color(for: emotion)
		if emotion == .neutral {
			button.configuration?.title = neutralOnly ? "0\nNeutral only" : "0\nNeutral"
			button.configuration?.background.backgroundColor = level == nil ? .secondarySystemGroupedBackground : color.withAlphaComponent(0.38)
			button.accessibilityLabel = neutralOnly ? "Neutral only, replaces selected emotions" : "Neutral"
		} else {
			button.configuration?.background.backgroundColor = level == nil ? .clear : color.withAlphaComponent(0.24)
		}
		button.configuration?.background.strokeColor = level == nil ? .clear : color
		button.configuration?.background.strokeWidth = level == nil ? 0 : 1
		button.configuration?.baseForegroundColor = .label
		button.accessibilityValue = level.map { emotion == .neutral ? "Level 0" : "Level \($0) of 5" }
		button.accessibilityTraits = level == nil ? [.button] : [.button, .selected]
	}
}

private final class MoodWheelNeutralButton: UIButton {
	override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
		guard bounds.width > 0, bounds.height > 0 else { return false }
		let x = (point.x - bounds.midX) / (bounds.width / 2)
		let y = (point.y - bounds.midY) / (bounds.height / 2)
		return x * x + y * y <= 1
	}
}

private final class MoodWheelChip: UIStackView {
	let edit = UIButton(type: .system)
	let remove = UIButton(type: .system)
	private let emotion: MoodWheelEmotion

	init(emotion: MoodWheelEmotion) {
		self.emotion = emotion
		super.init(frame: .zero)
		axis = .horizontal
		spacing = 0
		layer.cornerRadius = 12
		edit.accessibilityIdentifier = "moodWheelSelected.\(emotion.rawValue)"
		remove.accessibilityIdentifier = "removeMoodWheel.\(emotion.rawValue)"
		remove.accessibilityLabel = "Remove \(emotion.title)"
		var removeConfig = UIButton.Configuration.plain()
		removeConfig.image = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
		removeConfig.contentInsets = .zero
		removeConfig.baseForegroundColor = .secondaryLabel
		remove.configuration = removeConfig
		remove.widthAnchor.constraint(equalToConstant: 44).isActive = true
		edit.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
		addArrangedSubview(edit)
		addArrangedSubview(remove)
	}
	required init(coder: NSCoder) { fatalError("Use init(emotion:)") }

	func update(level: Int, editing: Bool) {
		let color = MoodWheelView.color(for: emotion)
		backgroundColor = color.withAlphaComponent(editing ? 0.29 : 0.13)
		var configuration = UIButton.Configuration.plain()
		configuration.title = "\(emotion.title) \(level)"
		configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 0)
		configuration.baseForegroundColor = .label
		configuration.titleAlignment = .leading
		edit.configuration = configuration
		edit.contentHorizontalAlignment = .leading
		edit.accessibilityLabel = emotion.title
		edit.accessibilityValue = emotion == .neutral ? "Level 0" : "Level \(level) of 5"
		edit.accessibilityHint = emotion == .neutral ? nil : "Adjust this emotion’s intensity"
		edit.accessibilityTraits = editing ? [.button, .selected] : [.button]
	}
}
