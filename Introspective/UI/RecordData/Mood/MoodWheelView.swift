import UIKit
import Samples

/// The radial drawing and pointer interaction only. The containing screen supplies
/// the emotion, intensity and removal buttons used by VoiceOver and keyboards.
final class MoodWheelView: UIView, UIGestureRecognizerDelegate {
	var levels: [MoodWheelEmotion: Int] = [:] {
		didSet { setNeedsDisplay() }
	}
	var activeEmotion: MoodWheelEmotion? {
		didSet { setNeedsDisplay() }
	}
	var onSelect: ((MoodWheelEmotion, Int) -> Void)?

	private static let emotions = MoodWheelEmotion.wheelOrder
	private static let outerRadii: [CGFloat] = [0.33, 0.50, 0.67, 0.835, 1]
	private static let neutralRadius: CGFloat = 0.15
	private static let fullTurn = CGFloat.pi * 2
	private static let sectorAngle = fullTurn / CGFloat(emotions.count)

	override init(frame: CGRect) {
		super.init(frame: frame)
		configure()
	}
	required init?(coder: NSCoder) {
		super.init(coder: coder)
		configure()
	}

	private func configure() {
		backgroundColor = .clear
		isOpaque = false
		isAccessibilityElement = false
		contentMode = .redraw
		let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
		tap.cancelsTouchesInView = false
		tap.delegate = self
		addGestureRecognizer(tap)
	}

	/// Always use an inscribed circle, including when the caller gives us a
/// rectangular frame. Drawing and hit testing share this exact geometry.
	private var geometry: (center: CGPoint, radius: CGFloat) {
		(CGPoint(x: bounds.midX, y: bounds.midY), max(0, min(bounds.width, bounds.height) / 2 - 3))
	}

	override func draw(_ rect: CGRect) {
		guard let context = UIGraphicsGetCurrentContext() else { return }
		context.saveGState()
		defer { context.restoreGState() }
		let (center, radius) = geometry
		guard radius > 0 else { return }
		let background = traitCollection.userInterfaceStyle == .dark ?
			UIColor(red: 0.08, green: 0.105, blue: 0.09, alpha: 1) :
			UIColor(red: 1, green: 0.992, blue: 0.973, alpha: 1)

		for (index, emotion) in Self.emotions.enumerated() {
			let angle = CGFloat(index) * Self.sectorAngle - .pi / 2
			let color = Self.color(for: emotion).resolvedColor(with: traitCollection)
			for (band, scale) in Self.outerRadii.enumerated() {
				let level = band + 1
				let inner = radius * (band == 0 ? Self.neutralRadius : Self.outerRadii[band - 1]) + 1.8
				let outer = radius * scale - 1.8
				guard outer > inner else { continue }
				let middle = (inner + outer) / 2
				let gap = min(Self.sectorAngle / 4, 2.5 / middle)
				let start = angle - Self.sectorAngle / 2 + gap
				let end = angle + Self.sectorAngle / 2 - gap
				let path = UIBezierPath(arcCenter: center, radius: outer,
					startAngle: start, endAngle: end, clockwise: true)
				path.addArc(withCenter: center, radius: inner,
					startAngle: end, endAngle: start, clockwise: false)
				path.close()
				let selected = levels[emotion] == level
				let fill = selected ? color : Self.mix(color, with: background, amount: 0.34 + CGFloat(band) * 0.145)
				fill.setFill()
				path.fill()
				if selected {
					UIColor.label.resolvedColor(with: traitCollection).setStroke()
					path.lineWidth = 2.4
					path.lineJoinStyle = .round
					path.stroke()
				}
				if selected || activeEmotion == emotion {
					let point = CGPoint(x: center.x + cos(angle) * middle, y: center.y + sin(angle) * middle)
					let font = UIFont.monospacedDigitSystemFont(ofSize: max(12, radius * 2 * (selected ? 0.044 : 0.037)),
						weight: selected ? .bold : .medium)
					Self.draw(String(level), centeredAt: point, font: font, color: Self.textColor(on: fill))
				}
			}
		}

		let centerRadius = radius * Self.neutralRadius
		let disk = UIBezierPath(ovalIn: CGRect(x: center.x - centerRadius, y: center.y - centerRadius,
			width: centerRadius * 2, height: centerRadius * 2))
		let selected = levels[.neutral] == 0
		let centerColor = Self.color(for: .neutral).resolvedColor(with: traitCollection)
		let fill = Self.mix(centerColor, with: background, amount: selected ? 0.6 : 0.25)
		fill.setFill()
		disk.fill()
		(selected ? UIColor.label : UIColor.separator).resolvedColor(with: traitCollection).setStroke()
		disk.lineWidth = selected ? 2.4 : 1
		disk.stroke()
		Self.draw("0", centeredAt: center, font: .monospacedDigitSystemFont(ofSize: min(18, centerRadius), weight: .semibold),
			color: Self.textColor(on: fill))
	}

	/// Gaps are deliberately forgiving: the neighboring sector/ring owns its
/// allocated area. The tiny visible separators do not become dead tap targets.
	func selection(at point: CGPoint) -> (emotion: MoodWheelEmotion, level: Int)? {
		guard point.x.isFinite, point.y.isFinite else { return nil }
		let (center, outerRadius) = geometry
		guard outerRadius > 0 else { return nil }
		let dx = point.x - center.x
		let dy = point.y - center.y
		let radius = hypot(dx, dy) / outerRadius
		guard radius <= 1 else { return nil }
		if radius < Self.neutralRadius { return (.neutral, 0) }
		var angle = (atan2(dy, dx) + .pi / 2 + Self.sectorAngle / 2)
			.truncatingRemainder(dividingBy: Self.fullTurn)
		if angle < 0 { angle += Self.fullTurn }
		let index = min(Self.emotions.count - 1, Int(angle / Self.sectorAngle))
		guard let band = Self.outerRadii.firstIndex(where: { radius <= $0 }) else { return nil }
		return (Self.emotions[index], band + 1)
	}

	@objc private func tapped(_ gesture: UITapGestureRecognizer) {
		guard gesture.state == .ended, let selected = selection(at: gesture.location(in: self)) else { return }
		onSelect?(selected.emotion, selected.level)
	}

	func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
		// Permit callers to overlay a real Neutral button without firing a second
		// selection from the drawing's gesture recognizer.
		var target = touch.view
		while let view = target, view !== self {
			if view is UIControl { return false }
			target = view.superview
		}
		return true
	}

	override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
		super.traitCollectionDidChange(previousTraitCollection)
		if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) { setNeedsDisplay() }
	}

	static func color(for emotion: MoodWheelEmotion) -> UIColor {
		let light: UInt32
		let dark: UInt32
		switch emotion {
		case .joy: light = 0xEFB64A; dark = 0xEFBE63
		case .interest: light = 0xE9965F; dark = 0xF1A773
		case .confidence: light = 0x69B2C8; dark = 0x8CC9DC
		case .calm: light = 0x6EAF98; dark = 0x8DC9B1
		case .anticipation: light = 0xC2A35A; dark = 0xDCC47E
		case .attraction: light = 0xD880A0; dark = 0xEEA1BD
		case .sadness: light = 0x8EA1D7; dark = 0xA5B5EC
		case .boredom: light = 0x8B9E98; dark = 0xA7BAB4
		case .fear: light = 0xB193CA; dark = 0xC5AADD
		case .anger: light = 0xE88479; dark = 0xF09C91
		case .disgust: light = 0x9AA967; dark = 0xB7C27F
		case .surprise: light = 0xDB8DAE; dark = 0xE8A4BD
		case .neutral: light = 0xAAA997; dark = 0xB2B4A6
		}
		return UIColor { traits in
			let hex = traits.userInterfaceStyle == .dark ? dark : light
			return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
				green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
		}
	}

	private static func mix(_ color: UIColor, with background: UIColor, amount: CGFloat) -> UIColor {
		var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
		var backgroundRed: CGFloat = 0, backgroundGreen: CGFloat = 0, backgroundBlue: CGFloat = 0
		color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
		background.getRed(&backgroundRed, green: &backgroundGreen, blue: &backgroundBlue, alpha: &alpha)
		return UIColor(red: backgroundRed + (red - backgroundRed) * amount,
			green: backgroundGreen + (green - backgroundGreen) * amount,
			blue: backgroundBlue + (blue - backgroundBlue) * amount, alpha: 1)
	}

	private static func textColor(on color: UIColor) -> UIColor {
		var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
		color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
		return 0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.55 ?
			UIColor(red: 0.102, green: 0.176, blue: 0.137, alpha: 1) :
			UIColor(red: 0.94, green: 0.96, blue: 0.94, alpha: 1)
	}

	private static func draw(_ text: String, centeredAt center: CGPoint, font: UIFont, color: UIColor) {
		let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
		let size = (text as NSString).size(withAttributes: attributes)
		(text as NSString).draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: attributes)
	}
}
