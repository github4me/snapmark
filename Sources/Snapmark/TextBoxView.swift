import AppKit

/// A text view that reports when it gains focus, so the canvas can select its box.
final class BoxTextView: NSTextView {
	var onFocus: (() -> Void)?

	override func becomeFirstResponder() -> Bool {
		let accepted = super.becomeFirstResponder()
		if accepted {
			onFocus?()
		}
		return accepted
	}
}

/// A movable, resizable text area on the canvas. Drag its border to move it, drag the
/// corner handle to resize it; the text wraps to the width and the box grows to fit.
final class TextBoxView: NSView, NSTextViewDelegate {
	static let margin: CGFloat = 6
	static let handleSize: CGFloat = 10
	static let minWidth: CGFloat = 40

	let textView = BoxTextView(usingTextLayoutManager: false)
	private weak var canvas: CanvasView?
	private let typingUndo = UndoManager()
	private var dragStart: NSPoint?
	private var frameAtDragStart: NSRect = .zero
	private var resizing = false

	var isSelected = false {
		didSet {
			needsDisplay = true
			window?.invalidateCursorRects(for: self)
		}
	}

	var font: NSFont { textView.font ?? .systemFont(ofSize: 24) }
	var color: NSColor { textView.textColor ?? .black }
	var isEmpty: Bool { textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
	private var isEditing: Bool { window?.firstResponder === textView }

	private var handleRect: NSRect {
		NSRect(x: bounds.maxX - Self.handleSize, y: bounds.maxY - Self.handleSize, width: Self.handleSize, height: Self.handleSize)
	}

	init(canvas: CanvasView, at point: NSPoint, font: NSFont, color: NSColor) {
		self.canvas = canvas
		let m = Self.margin
		let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
		// The canvas bounds are the part of the capture on show, which a crop can start anywhere.
		let x = max(canvas.bounds.minX, point.x - m)
		let width = min(240, max(120, canvas.bounds.maxX - x))
		let y = max(canvas.bounds.minY, point.y - m - lineHeight / 2)
		super.init(frame: NSRect(x: x, y: y, width: width, height: lineHeight + 2 * m))

		textView.isRichText = false
		textView.drawsBackground = false
		textView.textContainerInset = .zero
		textView.textContainer?.lineFragmentPadding = 0
		textView.textContainer?.widthTracksTextView = true
		textView.isVerticallyResizable = false
		textView.isHorizontallyResizable = false
		textView.allowsUndo = true
		textView.isContinuousSpellCheckingEnabled = false
		textView.isGrammarCheckingEnabled = false
		textView.isAutomaticSpellingCorrectionEnabled = false
		textView.isAutomaticQuoteSubstitutionEnabled = false
		textView.isAutomaticDashSubstitutionEnabled = false
		textView.isAutomaticTextReplacementEnabled = false
		textView.delegate = self
		textView.onFocus = { [weak self] in
			guard let self else { return }
			self.canvas?.selectBox(self)
		}
		addSubview(textView)
		layoutText()
		apply(font: font)
		apply(color: color)
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	override var isFlipped: Bool { true }

	override func setFrameSize(_ newSize: NSSize) {
		super.setFrameSize(newSize)
		layoutText()
	}

	private func layoutText() {
		textView.frame = bounds.insetBy(dx: Self.margin, dy: Self.margin)
		textView.textContainer?.containerSize = NSSize(width: textView.frame.width, height: .greatestFiniteMagnitude)
	}

	func beginEditing() {
		window?.makeFirstResponder(textView)
	}

	func apply(font: NSFont) {
		textView.font = font
		textView.typingAttributes[.font] = font
		growToFit()
	}

	func apply(color: NSColor) {
		textView.textColor = color
		textView.insertionPointColor = color
		textView.typingAttributes[.foregroundColor] = color
	}

	/// Draws the text where it sits on the canvas, into the current (flipped) context.
	func drawTextForExport() {
		guard let layout = textView.layoutManager, let container = textView.textContainer else { return }
		let origin = NSPoint(x: frame.minX + textView.frame.minX + textView.textContainerOrigin.x,
			y: frame.minY + textView.frame.minY + textView.textContainerOrigin.y)
		layout.drawGlyphs(forGlyphRange: layout.glyphRange(for: container), at: origin)
	}

	// MARK: Size

	private func neededHeight() -> CGFloat {
		guard let layout = textView.layoutManager, let container = textView.textContainer else { return frame.height }
		layout.ensureLayout(for: container)
		let used = layout.usedRect(for: container).height
		let line = layout.defaultLineHeight(for: font)
		return ceil(max(used, line)) + 2 * Self.margin
	}

	private func growToFit() {
		let needed = neededHeight()
		if needed > frame.height {
			setFrameSize(NSSize(width: frame.width, height: needed))
		}
	}

	func textDidChange(_ notification: Notification) {
		growToFit()
	}

	/// Esc ends typing instead of opening the completion list.
	func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
		guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
		canvas?.endEditing()
		return true
	}

	/// Typing has its own undo history, separate from the canvas's.
	func undoManager(for view: NSTextView) -> UndoManager? {
		typingUndo
	}

	// MARK: Drawing and hit testing

	override func draw(_ dirtyRect: NSRect) {
		guard isSelected else { return }
		let border = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
		border.lineWidth = 1
		border.setLineDash([4, 3], count: 2, phase: 0)
		NSColor.controlAccentColor.setStroke()
		border.stroke()
		NSColor.controlAccentColor.setFill()
		NSBezierPath(rect: handleRect).fill()
	}

	override func hitTest(_ point: NSPoint) -> NSView? {
		guard let canvas, !canvas.tool.takesCanvas, frame.contains(point) else { return nil }
		let local = convert(point, from: superview)
		if isSelected && handleRect.contains(local) {
			return self
		}
		if canvas.tool == .select && !isEditing {
			return self
		}
		return super.hitTest(point)
	}

	override func resetCursorRects() {
		if canvas?.tool == .select {
			addCursorRect(bounds, cursor: .openHand)
		}
		if isSelected {
			addCursorRect(handleRect, cursor: Self.resizeCursor)
		}
	}

	private static var resizeCursor: NSCursor {
		if #available(macOS 15.0, *) {
			return .frameResize(position: .bottomRight, directions: .all)
		}
		return .crosshair
	}

	// MARK: Move and resize

	override func mouseDown(with event: NSEvent) {
		guard let canvas else { return }
		canvas.selectBox(self)
		if event.clickCount == 2 {
			beginEditing()
			return
		}
		if !isEditing {
			window?.makeFirstResponder(canvas)
		}
		resizing = handleRect.contains(convert(event.locationInWindow, from: nil))
		dragStart = canvas.convert(event.locationInWindow, from: nil)
		frameAtDragStart = frame
	}

	override func mouseDragged(with event: NSEvent) {
		guard let canvas, let start = dragStart else { return }
		let point = canvas.convert(event.locationInWindow, from: nil)
		let dx = point.x - start.x
		let dy = point.y - start.y
		if resizing {
			let width = max(Self.minWidth, frameAtDragStart.width + dx)
			setFrameSize(NSSize(width: width, height: frameAtDragStart.height))
			setFrameSize(NSSize(width: width, height: max(neededHeight(), frameAtDragStart.height + dy)))
		}
		else {
			setFrameOrigin(NSPoint(x: frameAtDragStart.minX + dx, y: frameAtDragStart.minY + dy))
		}
		window?.invalidateCursorRects(for: self)
	}

	override func mouseUp(with event: NSEvent) {
		if dragStart != nil, frame != frameAtDragStart {
			canvas?.registerFrameChange(self, from: frameAtDragStart)
		}
		dragStart = nil
		resizing = false
	}
}
