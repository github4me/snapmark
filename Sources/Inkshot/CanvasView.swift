import AppKit
import CoreImage

enum Tool: Int, CaseIterable {
	case select = 0
	case marker
	case arrow
	case rectangle
	case step
	case blur
	case text
	case crop
	case copyText

	/// Tools that put a markup on the screenshot with the mouse.
	var draws: Bool { [.marker, .arrow, .rectangle, .step, .blur].contains(self) }
	/// Tools that drag out an area: to crop to it, or to read the text in it.
	var marksArea: Bool { self == .crop || self == .copyText }
	/// While one of these is active the mouse works on the canvas, not on the text boxes.
	var takesCanvas: Bool { draws || marksArea }
}

/// One markup drawn on the screenshot.
struct Stroke {
	enum Kind: Equatable {
		/// A freehand marker line through `points`.
		case freehand
		/// A freehand line that shows the obscured screenshot where it passes, not a colour.
		case blur
		/// An arrow from `points[0]` to its head at `points[1]`.
		case arrow
		/// A box with `points[0]` and `points[1]` as opposite corners.
		case rectangle
		/// A numbered circle centred on `points[0]`.
		case step(Int)
	}

	let id = UUID()
	var kind: Kind = .freehand
	var points: [CGPoint]
	var color: NSColor
	var width: CGFloat

	var actionName: String {
		switch kind {
		case .freehand: return "Draw"
		case .blur: return "Blur"
		case .arrow: return "Arrow"
		case .rectangle: return "Rectangle"
		case .step: return "Step"
		}
	}

	/// What Undo calls it once it is moved or deleted.
	var noun: String {
		switch kind {
		case .freehand: return "Drawing"
		case .blur: return "Blur"
		case .arrow: return "Arrow"
		case .rectangle: return "Rectangle"
		case .step: return "Step"
		}
	}

	var isStep: Bool {
		if case .step = kind { return true }
		return false
	}

	/// An arrow or box too small to be meant: a click, not a drag.
	var isTooSmall: Bool {
		guard kind == .arrow || kind == .rectangle, points.count == 2 else { return false }
		return max(abs(points[1].x - points[0].x), abs(points[1].y - points[0].y)) < 4
	}

	/// How long the head of an arrow `length` long is.
	func arrowHead(_ length: CGFloat) -> CGFloat {
		min(max(12, width * 4), length)
	}

	/// The box round the points, without the thickness of the line.
	var frame: CGRect {
		guard let first = points.first else { return .null }
		var low = first
		var high = first
		for point in points {
			low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
			high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
		}
		return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
	}

	/// True when `point` is on the markup, give or take `slop`. A box is hit on its outline
	/// only, so a click inside it still reaches what it boxes in. A blur is never hit: moving
	/// one would uncover what it hides.
	func hits(_ point: CGPoint, slop: CGFloat) -> Bool {
		let reach = width / 2 + slop
		switch kind {
		case .blur:
			return false
		case .step:
			guard let centre = points.first else { return false }
			return hypot(point.x - centre.x, point.y - centre.y) <= CanvasView.stepRadius + 2
		case .freehand:
			guard let first = points.first else { return false }
			if points.count == 1 {
				return hypot(point.x - first.x, point.y - first.y) <= reach
			}
			return zip(points, points.dropFirst()).contains { Self.distance(from: point, toLine: $0, $1) <= reach }
		case .arrow:
			guard points.count == 2 else { return false }
			let tail = points[0]
			let tip = points[1]
			if Self.distance(from: point, toLine: tail, tip) <= reach {
				return true
			}
			// The head is wider than the shaft.
			let length = hypot(tip.x - tail.x, tip.y - tail.y)
			guard length > 0.5 else { return false }
			let head = arrowHead(length)
			let base = CGPoint(x: tip.x - (tip.x - tail.x) / length * head, y: tip.y - (tip.y - tail.y) / length * head)
			return Self.distance(from: point, toLine: base, tip) <= head * 0.45 + slop
		case .rectangle:
			guard points.count == 2 else { return false }
			return frame.insetBy(dx: -reach, dy: -reach).contains(point) && !frame.insetBy(dx: reach, dy: reach).contains(point)
		}
	}

	/// How far `point` is from the straight line between `a` and `b`.
	private static func distance(from point: CGPoint, toLine a: CGPoint, _ b: CGPoint) -> CGFloat {
		let dx = b.x - a.x
		let dy = b.y - a.y
		let lengthSquared = dx * dx + dy * dy
		let t = lengthSquared == 0 ? 0 : min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
		return hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
	}
}

/// The screenshot with markups drawn on it and text boxes as subviews.
///
/// The view's bounds are the visible part of the capture (`cropRect`), in the capture's own
/// point coordinates, so markups and text boxes keep their coordinates when the image is
/// cropped or zoomed. The frame is that part scaled by `zoom`.
final class CanvasView: NSView, NSMenuItemValidation, NSDraggingSource {
	static let stepRadius: CGFloat = 14

	let image: NSImage
	let cgImage: CGImage
	/// Point size of the whole capture.
	private let fullSize: CGSize
	private var fullRect: CGRect { CGRect(origin: .zero, size: fullSize) }
	/// The part of the capture that is shown and exported, on pixel boundaries.
	private(set) var cropRect: CGRect

	var zoom: CGFloat = 1 {
		didSet {
			if zoom != oldValue {
				applyGeometry()
			}
		}
	}

	var tool: Tool = .marker {
		didSet {
			if tool.marksArea && !oldValue.marksArea {
				toolBeforeArea = oldValue
			}
			current = nil
			areaStart = nil
			areaRect = nil
			strokeDrag = nil
			selectStroke(nil)
			if tool.takesCanvas {
				selectBox(nil)
				window?.makeFirstResponder(self)
			}
			needsDisplay = true
			window?.invalidateCursorRects(for: self)
			boxes.forEach { window?.invalidateCursorRects(for: $0) }
		}
	}
	private var toolBeforeArea: Tool = .marker
	private(set) var color: NSColor = .systemRed
	/// Marker and Blur each remember their own thickness. Arrows and boxes use the Marker's.
	private var widths: [Tool: CGFloat] = [.marker: 4, .blur: 24]
	var lineWidth: CGFloat {
		get { widths[tool == .blur ? .blur : .marker] ?? 4 }
		set { widths[tool == .blur ? .blur : .marker] = newValue }
	}
	private(set) var font: NSFont = NSFont(name: "Helvetica", size: 24) ?? .systemFont(ofSize: 24)

	var onSelectionChange: ((TextBoxView?) -> Void)?
	var onToolChange: ((Tool) -> Void)?
	/// The crop changed, so the exported size did too.
	var onCropChange: (() -> Void)?
	/// The Copy Text tool marked this area (in canvas coordinates).
	var onCopyText: ((CGRect) -> Void)?
	/// Esc with nothing left to cancel on the canvas.
	var onEscape: (() -> Void)?
	/// Return while not typing in a text box.
	var onReturn: (() -> Void)?
	/// A pinch on the trackpad: the amount to add to the zoom, as a fraction of it.
	var onMagnify: ((CGFloat) -> Void)?
	/// The number the Step tool drops next may have changed.
	var onNextStepChange: (() -> Void)?

	private var strokes: [Stroke] = []
	private var current: Stroke?
	private var areaStart: CGPoint?
	private var areaRect: CGRect?
	/// Where a possible drag of the image out of the window began, in window coordinates.
	private var dragOutStart: NSPoint?
	private(set) weak var selectedBox: TextBoxView?
	/// The markup picked with Select (or a step number with Step): Delete removes it, a new
	/// colour applies to it.
	private(set) var selectedStrokeID: UUID?
	/// A markup being dragged: where the mouse went down, and its points and their middle then.
	private var strokeDrag: (id: UUID, start: CGPoint, points: [CGPoint], middle: CGPoint)?
	/// Keeps removed boxes alive so Undo and Redo can bring them back.
	private var boxStore: [TextBoxView] = []

	private var boxes: [TextBoxView] { subviews.compactMap { $0 as? TextBoxView } }

	init(image: CGImage, pointSize: CGSize) {
		self.image = NSImage(cgImage: image, size: pointSize)
		self.cgImage = image
		fullSize = pointSize
		cropRect = CGRect(origin: .zero, size: pointSize)
		super.init(frame: NSRect(origin: .zero, size: pointSize))
		// The whole capture is drawn; only the cropped part may show.
		clipsToBounds = true
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	override var isFlipped: Bool { true }
	override var acceptsFirstResponder: Bool { true }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func resetCursorRects() {
		switch tool {
		case .select: addCursorRect(bounds, cursor: .arrow)
		case .text: addCursorRect(bounds, cursor: .iBeam)
		default: addCursorRect(bounds, cursor: .crosshair)
		}
	}

	// MARK: Size, crop and zoom

	/// Pixels of the capture per point, across and down.
	private var pixelScale: CGSize {
		CGSize(width: CGFloat(cgImage.width) / fullSize.width, height: CGFloat(cgImage.height) / fullSize.height)
	}

	/// The cropped part in the capture's pixels, measured from the top left.
	private var cropPixels: CGRect {
		let scale = pixelScale
		return CGRect(x: (cropRect.minX * scale.width).rounded(), y: (cropRect.minY * scale.height).rounded(),
			width: max(1, (cropRect.width * scale.width).rounded()), height: max(1, (cropRect.height * scale.height).rounded()))
	}

	/// Size of the exported image in pixels.
	var pixelSize: (width: Int, height: Int) {
		let pixels = cropPixels
		return (Int(pixels.width), Int(pixels.height))
	}

	/// True once there is something to lose: a markup, a text box or a crop.
	var hasMarkups: Bool {
		!strokes.isEmpty || !boxes.isEmpty || cropRect != fullRect
	}

	private func applyGeometry() {
		// Whole screen pixels, so the picture's edges stay sharp.
		let unit = window?.backingScaleFactor ?? 1
		setFrameSize(NSSize(width: max(1, (cropRect.width * zoom * unit).rounded() / unit),
			height: max(1, (cropRect.height * zoom * unit).rounded() / unit)))
		setBoundsSize(cropRect.size)
		setBoundsOrigin(cropRect.origin)
		needsDisplay = true
		window?.invalidateCursorRects(for: self)
		boxes.forEach { window?.invalidateCursorRects(for: $0) }
	}

	/// Crops to `rect` (canvas coordinates), moved out to whole pixels. Undo restores the rest.
	func crop(to rect: CGRect) {
		let scale = pixelScale
		let pixels = CGRect(x: rect.minX * scale.width, y: rect.minY * scale.height,
			width: rect.width * scale.width, height: rect.height * scale.height)
			.integral.intersection(cropPixels)
		guard pixels.width >= 1, pixels.height >= 1 else { return }
		setCrop(CGRect(x: pixels.minX / scale.width, y: pixels.minY / scale.height,
			width: pixels.width / scale.width, height: pixels.height / scale.height))
	}

	private func setCrop(_ rect: CGRect) {
		let old = cropRect
		cropRect = rect
		applyGeometry()
		undoManager?.registerUndo(withTarget: self) { $0.setCrop(old) }
		undoManager?.setActionName("Crop")
		onCropChange?()
	}

	override func magnify(with event: NSEvent) {
		onMagnify?(event.magnification)
	}

	// MARK: Drawing

	override func draw(_ dirtyRect: NSRect) {
		// Zoomed well in, show the pixels as they are instead of smoothing them.
		NSGraphicsContext.current?.imageInterpolation = zoom >= 2 ? .none : .high
		image.draw(in: fullRect, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
		for stroke in strokes {
			draw(stroke)
		}
		if let current {
			draw(current)
		}
		if let id = selectedStrokeID, let stroke = strokes.first(where: { $0.id == id }) {
			drawSelection(stroke)
		}
		if let area = areaRect {
			drawArea(area)
		}
	}

	private func draw(_ stroke: Stroke) {
		switch stroke.kind {
		case .freehand, .blur: drawLine(stroke)
		case .arrow: drawArrow(stroke)
		case .rectangle: drawRectangle(stroke)
		case .step(let number): drawStep(stroke, number: number)
		}
	}

	private func drawLine(_ stroke: Stroke) {
		let points = stroke.points
		guard let first = points.first else { return }
		let path: NSBezierPath
		let isDot = points.count == 1
		if isDot {
			let r = stroke.width / 2
			path = NSBezierPath(ovalIn: NSRect(x: first.x - r, y: first.y - r, width: stroke.width, height: stroke.width))
		}
		else {
			// Smooth the line through the midpoints of the sampled points.
			path = NSBezierPath()
			path.lineWidth = stroke.width
			path.lineCapStyle = .round
			path.lineJoinStyle = .round
			path.move(to: first)
			for i in 1..<points.count {
				let a = points[i - 1]
				let b = points[i]
				path.curve(to: NSPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), controlPoint: a)
			}
			path.line(to: points[points.count - 1])
		}

		guard stroke.kind == .blur else {
			stroke.color.set()
			if isDot { path.fill() } else { path.stroke() }
			return
		}
		// Blur: clip to the area the stroke covers and show the obscured screenshot there.
		guard let ctx = NSGraphicsContext.current?.cgContext else { return }
		let covered = isDot ? path.cgPath
			: path.cgPath.copy(strokingWithWidth: stroke.width, lineCap: .round, lineJoin: .round, miterLimit: 10)
		ctx.saveGState()
		ctx.addPath(covered)
		ctx.clip()
		if let obscured {
			obscured.draw(in: fullRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
		}
		else {
			// Never fall back to the readable image: cover with solid grey.
			NSColor.gray.setFill()
			fullRect.fill()
		}
		ctx.restoreGState()
	}

	private func drawArrow(_ stroke: Stroke) {
		guard stroke.points.count == 2 else { return }
		let tail = stroke.points[0]
		let tip = stroke.points[1]
		let length = hypot(tip.x - tail.x, tip.y - tail.y)
		guard length > 0.5 else { return }
		let ux = (tip.x - tail.x) / length
		let uy = (tip.y - tail.y) / length
		let head = stroke.arrowHead(length)
		let half = head * 0.45
		let base = CGPoint(x: tip.x - ux * head, y: tip.y - uy * head)

		stroke.color.set()
		if length > head {
			let shaft = NSBezierPath()
			shaft.lineWidth = stroke.width
			shaft.lineCapStyle = .round
			shaft.move(to: tail)
			shaft.line(to: base)
			shaft.stroke()
		}
		let point = NSBezierPath()
		point.move(to: tip)
		point.line(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
		point.line(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
		point.close()
		point.fill()
	}

	private func drawRectangle(_ stroke: Stroke) {
		guard stroke.points.count == 2 else { return }
		let a = stroke.points[0]
		let b = stroke.points[1]
		let box = NSBezierPath(rect: NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)))
		box.lineWidth = stroke.width
		box.lineJoinStyle = .round
		stroke.color.set()
		box.stroke()
	}

	private func drawStep(_ stroke: Stroke, number: Int) {
		guard let centre = stroke.points.first else { return }
		let r = Self.stepRadius
		let circle = NSBezierPath(ovalIn: NSRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
		stroke.color.setFill()
		circle.fill()
		// A light rim keeps the circle visible on a background of its own colour.
		NSColor.white.withAlphaComponent(0.9).setStroke()
		circle.lineWidth = 1.5
		circle.stroke()

		let rgb = stroke.color.usingColorSpace(.sRGB)
		let light = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent > 0.6 } ?? false
		let text = "\(number)" as NSString
		let attributes: [NSAttributedString.Key: Any] = [
			.font: NSFont.systemFont(ofSize: number > 99 ? 11 : 15, weight: .bold),
			.foregroundColor: light ? NSColor.black : NSColor.white,
		]
		let size = text.size(withAttributes: attributes)
		text.draw(at: NSPoint(x: centre.x - size.width / 2, y: centre.y - size.height / 2), withAttributes: attributes)
	}

	/// A dashed outline round the selected markup, on screen only (exports leave it out):
	/// a ring for a step number, a box for the rest.
	private func drawSelection(_ stroke: Stroke) {
		let outline: NSBezierPath
		if stroke.isStep, let centre = stroke.points.first {
			let r = Self.stepRadius + 3
			outline = NSBezierPath(ovalIn: NSRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
		}
		else {
			// Clear of the line's thickness, and of an arrow's head.
			let half = stroke.kind == .arrow ? max(stroke.width / 2, stroke.arrowHead(.infinity) * 0.45) : stroke.width / 2
			outline = NSBezierPath(rect: stroke.frame.insetBy(dx: -half - 3, dy: -half - 3))
		}
		outline.lineWidth = 1.5 / zoom
		outline.setLineDash([4 / zoom, 3 / zoom], count: 2, phase: 0)
		NSColor.controlAccentColor.setStroke()
		outline.stroke()
	}

	/// The area being dragged out with the Crop or Copy Text tool.
	private func drawArea(_ area: CGRect) {
		let border = NSBezierPath(rect: area)
		border.lineWidth = 1 / zoom
		if tool == .crop {
			let dim = NSBezierPath(rect: bounds)
			dim.append(NSBezierPath(rect: area))
			dim.windingRule = .evenOdd
			NSColor.black.withAlphaComponent(0.45).setFill()
			dim.fill()
			NSColor.white.setStroke()
		}
		else {
			NSColor.controlAccentColor.withAlphaComponent(0.15).setFill()
			area.fill(using: .sourceOver)
			border.setLineDash([4 / zoom, 3 / zoom], count: 2, phase: 0)
			NSColor.controlAccentColor.setStroke()
		}
		border.stroke()
	}

	/// The whole screenshot made unreadable: coarse mosaic blocks, then blurred so the
	/// blocks do not show. Built once, the first time a blur stroke is drawn.
	private lazy var obscured: NSImage? = {
		guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
		let scale = pixelScale.width
		let input = CIImage(cgImage: cgImage)
		let output = input.clampedToExtent()
			.applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 12 * scale, kCIInputCenterKey: CIVector(x: 0, y: 0)])
			.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 6 * scale])
			.cropped(to: input.extent)
		guard let result = CIContext().createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: space) else {
			return nil
		}
		return NSImage(cgImage: result, size: fullSize)
	}()

	// MARK: Mouse and keys

	override func mouseDown(with event: NSEvent) {
		let point = convert(event.locationInWindow, from: nil)
		switch tool {
		case .marker, .blur:
			window?.makeFirstResponder(self)
			current = Stroke(kind: tool == .blur ? .blur : .freehand, points: [point], color: color, width: lineWidth)
		case .arrow, .rectangle:
			window?.makeFirstResponder(self)
			current = Stroke(kind: tool == .arrow ? .arrow : .rectangle, points: [point, point], color: color, width: lineWidth)
		case .step:
			window?.makeFirstResponder(self)
			// Pressing on a number picks it up instead of dropping another on top of it.
			if let id = stroke(at: point, stepsOnly: true) {
				beginStrokeDrag(id, at: point)
			}
			else {
				selectStroke(nil)
				current = Stroke(kind: .step(nextStepNumber), points: [point], color: color, width: lineWidth)
			}
		case .crop, .copyText:
			window?.makeFirstResponder(self)
			areaStart = point
			areaRect = nil
		case .text:
			if selectedBox != nil {
				selectBox(nil)
				window?.makeFirstResponder(self)
			}
			else {
				addTextBox(at: point)
			}
		case .select:
			selectBox(nil)
			window?.makeFirstResponder(self)
			if let id = stroke(at: point) {
				beginStrokeDrag(id, at: point)
			}
			else {
				selectStroke(nil)
				dragOutStart = event.locationInWindow
			}
		}
		needsDisplay = true
	}

	override func mouseDragged(with event: NSEvent) {
		let point = convert(event.locationInWindow, from: nil)
		if let drag = strokeDrag {
			if let index = strokes.firstIndex(where: { $0.id == drag.id }) {
				// Its middle stays on the visible picture, so a markup cannot be lost off the edge.
				let dx = min(max(drag.middle.x + point.x - drag.start.x, bounds.minX), bounds.maxX) - drag.middle.x
				let dy = min(max(drag.middle.y + point.y - drag.start.y, bounds.minY), bounds.maxY) - drag.middle.y
				strokes[index].points = drag.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
				needsDisplay = true
			}
			return
		}
		if let start = areaStart {
			areaRect = NSRect(x: min(start.x, point.x), y: min(start.y, point.y),
				width: abs(point.x - start.x), height: abs(point.y - start.y)).intersection(bounds)
			needsDisplay = true
			return
		}
		if let start = dragOutStart {
			let now = event.locationInWindow
			if hypot(now.x - start.x, now.y - start.y) >= 5 {
				dragOutStart = nil
				beginDragOut(with: event)
			}
			return
		}
		guard var stroke = current else { return }
		switch stroke.kind {
		case .freehand, .blur:
			if let last = stroke.points.last, hypot(point.x - last.x, point.y - last.y) < 1 {
				return
			}
			stroke.points.append(point)
		case .arrow, .rectangle:
			stroke.points[1] = point
		case .step:
			stroke.points[0] = point
		}
		current = stroke
		needsDisplay = true
	}

	override func mouseUp(with event: NSEvent) {
		dragOutStart = nil
		if let drag = strokeDrag {
			strokeDrag = nil
			if let moved = strokes.first(where: { $0.id == drag.id }), moved.points != drag.points {
				registerStrokeMove(id: drag.id, from: drag.points)
			}
			return
		}
		if areaStart != nil {
			let area = areaRect
			areaStart = nil
			areaRect = nil
			needsDisplay = true
			guard let area, area.width >= 4, area.height >= 4 else { return }
			if tool == .crop {
				crop(to: area)
				setTool(toolBeforeArea)
			}
			else {
				onCopyText?(area)
			}
			return
		}
		guard let stroke = current else { return }
		current = nil
		needsDisplay = true
		if !stroke.isTooSmall {
			if case .step = stroke.kind {
				dropStep(stroke)
			}
			else {
				addStroke(stroke)
			}
		}
	}

	override func keyDown(with event: NSEvent) {
		switch event.keyCode {
		case 51, 117:
			if let box = selectedBox {
				removeBox(box)
				return
			}
			if let id = selectedStrokeID, let stroke = strokes.first(where: { $0.id == id }) {
				removeStroke(id: id)
				undoManager?.setActionName("Delete \(stroke.noun)")
				return
			}
		case 53:
			// Esc cancels what is in hand first; with nothing in hand it is passed on.
			if current != nil || areaStart != nil {
				current = nil
				areaStart = nil
				areaRect = nil
				needsDisplay = true
			}
			else if selectedBox != nil {
				selectBox(nil)
			}
			else if selectedStrokeID != nil {
				selectStroke(nil)
			}
			else {
				onEscape?()
			}
			return
		case 36, 76:
			onReturn?()
			return
		default:
			if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
				switch event.charactersIgnoringModifiers?.lowercased() {
				case "v": setTool(.select); return
				case "m": setTool(.marker); return
				case "a": setTool(.arrow); return
				case "r": setTool(.rectangle); return
				case "n": setTool(.step); return
				case "b": setTool(.blur); return
				case "t": setTool(.text); return
				case "c": setTool(.crop); return
				case "o": setTool(.copyText); return
				default: break
				}
			}
		}
		super.keyDown(with: event)
	}

	func setTool(_ newTool: Tool) {
		tool = newTool
		onToolChange?(newTool)
	}

	/// Ends typing in a text box and deselects it (Esc in a text box).
	func endEditing() {
		window?.makeFirstResponder(self)
		selectBox(nil)
	}

	// MARK: Style

	func setColor(_ newColor: NSColor) {
		color = newColor
		selectedBox?.apply(color: newColor)
		// Like a text box's colour, a markup's colour change has no undo step of its own.
		if let id = selectedStrokeID, let index = strokes.firstIndex(where: { $0.id == id }) {
			strokes[index].color = newColor
			needsDisplay = true
		}
	}

	func setFont(_ newFont: NSFont) {
		font = newFont
		selectedBox?.apply(font: newFont)
	}

	// MARK: Strokes, with undo

	/// A number set in the toolbar's Next box, used by the next drop instead of counting on.
	private var stepOverride: Int? {
		didSet { onNextStepChange?() }
	}

	/// One more than the last number dropped, so an undone number is used again and a run
	/// restarted at 1 goes on 2, 3 (not on from the highest number on the picture).
	private var countedNextStep: Int {
		for stroke in strokes.reversed() {
			if case .step(let number) = stroke.kind { return number + 1 }
		}
		return 1
	}

	/// The number the Step tool drops next.
	var nextStepNumber: Int { stepOverride ?? countedNextStep }

	/// From the toolbar's Next box. Not an undo step: nothing on the picture changes.
	func setNextStepNumber(_ number: Int) {
		stepOverride = number == countedNextStep ? nil : number
	}

	/// Adds a dropped number. A number set in the Next box is used up; Undo gives it back.
	private func dropStep(_ stroke: Stroke) {
		let setInToolbar = stepOverride != nil
		addStroke(stroke)
		if setInToolbar {
			setStepOverride(nil)
		}
	}

	private func setStepOverride(_ value: Int?) {
		let old = stepOverride
		stepOverride = value
		undoManager?.registerUndo(withTarget: self) { $0.setStepOverride(old) }
	}

	/// Adds `stroke` on top, or back at `index` when Undo restores a deleted one, so it sits
	/// under the same later strokes (a blur over it keeps covering it).
	func addStroke(_ stroke: Stroke, at index: Int? = nil) {
		strokes.insert(stroke, at: min(index ?? strokes.count, strokes.count))
		needsDisplay = true
		onNextStepChange?()
		undoManager?.registerUndo(withTarget: self) { $0.removeStroke(id: stroke.id) }
		undoManager?.setActionName(stroke.actionName)
	}

	private func removeStroke(id: UUID) {
		guard let index = strokes.firstIndex(where: { $0.id == id }) else { return }
		let stroke = strokes.remove(at: index)
		if selectedStrokeID == id {
			selectStroke(nil)
		}
		needsDisplay = true
		onNextStepChange?()
		undoManager?.registerUndo(withTarget: self) { $0.addStroke(stroke, at: index) }
	}

	// MARK: Markups: select, move and delete

	/// The topmost markup under `point` that can be picked up. The Step tool picks up step
	/// numbers only, so it can still drop a number on a line or an arrow.
	private func stroke(at point: CGPoint, stepsOnly: Bool = false) -> UUID? {
		// The same few screen points of leeway at any zoom.
		strokes.last { (!stepsOnly || $0.isStep) && $0.hits(point, slop: 4 / zoom) }?.id
	}

	private func selectStroke(_ id: UUID?) {
		guard selectedStrokeID != id else { return }
		selectedStrokeID = id
		needsDisplay = true
	}

	/// Selects the markup and gets ready to move it with the mouse.
	private func beginStrokeDrag(_ id: UUID, at point: CGPoint) {
		guard let stroke = strokes.first(where: { $0.id == id }), !stroke.points.isEmpty else { return }
		selectStroke(id)
		strokeDrag = (id, point, stroke.points, CGPoint(x: stroke.frame.midX, y: stroke.frame.midY))
	}

	/// Undo puts the markup back at `old`; Redo moves it again.
	private func registerStrokeMove(id: UUID, from old: [CGPoint]) {
		guard let noun = strokes.first(where: { $0.id == id })?.noun else { return }
		undoManager?.registerUndo(withTarget: self) { canvas in
			guard let index = canvas.strokes.firstIndex(where: { $0.id == id }) else { return }
			let now = canvas.strokes[index].points
			canvas.strokes[index].points = old
			canvas.needsDisplay = true
			canvas.registerStrokeMove(id: id, from: now)
		}
		undoManager?.setActionName("Move \(noun)")
	}

	// MARK: Text boxes, with undo

	func addTextBox(at point: NSPoint) {
		let box = TextBoxView(canvas: self, at: point, font: font, color: color)
		boxStore.append(box)
		insertBox(box)
		box.beginEditing()
	}

	func insertBox(_ box: TextBoxView) {
		addSubview(box)
		undoManager?.registerUndo(withTarget: box) { [weak self] in self?.removeBox($0) }
		undoManager?.setActionName("Add Text")
	}

	func removeBox(_ box: TextBoxView) {
		if selectedBox === box {
			if window?.firstResponder === box.textView {
				window?.makeFirstResponder(self)
			}
			selectedBox = nil
			onSelectionChange?(nil)
		}
		box.isSelected = false
		box.removeFromSuperview()
		undoManager?.registerUndo(withTarget: box) { [weak self] in self?.insertBox($0) }
		undoManager?.setActionName("Delete Text")
	}

	func registerFrameChange(_ box: TextBoxView, from old: NSRect) {
		undoManager?.registerUndo(withTarget: box) { [weak self] box in
			let now = box.frame
			box.frame = old
			self?.registerFrameChange(box, from: now)
		}
		undoManager?.setActionName("Move Text")
	}

	func selectBox(_ box: TextBoxView?) {
		guard selectedBox !== box else { return }
		if box != nil {
			selectStroke(nil)
		}
		if let old = selectedBox {
			old.isSelected = false
			if old.isEmpty {
				// An empty box is dropped without an undo step.
				undoManager?.removeAllActions(withTarget: old)
				old.removeFromSuperview()
			}
		}
		selectedBox = box
		box?.isSelected = true
		onSelectionChange?(box)
	}

	// MARK: Undo and Redo menu items

	/// While a text box is being edited, Undo works on its typing; otherwise on the drawing.
	private var activeUndoManager: UndoManager? {
		if let textView = window?.firstResponder as? NSTextView {
			return textView.undoManager
		}
		return undoManager
	}

	@objc func undo(_ sender: Any?) {
		activeUndoManager?.undo()
	}

	@objc func redo(_ sender: Any?) {
		activeUndoManager?.redo()
	}

	func validateMenuItem(_ item: NSMenuItem) -> Bool {
		switch item.action {
		case #selector(undo(_:)): return activeUndoManager?.canUndo ?? false
		case #selector(redo(_:)): return activeUndoManager?.canRedo ?? false
		default: return true
		}
	}

	// MARK: Export

	/// Renders the cropped part at the captured pixel size: the original screenshot pixels
	/// untouched, then the markups and the text on top. With `area` (canvas coordinates),
	/// only that part of the result is returned.
	func renderImage(of area: CGRect? = nil) -> CGImage? {
		window?.makeFirstResponder(self)
		selectBox(nil)
		let pixels = cropPixels
		let scale = pixelScale
		guard let base = cgImage.cropping(to: pixels),
			let space = CGColorSpace(name: CGColorSpace.sRGB),
			let ctx = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8,
				bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
			return nil
		}
		ctx.interpolationQuality = .none
		ctx.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
		ctx.translateBy(x: 0, y: CGFloat(base.height))
		ctx.scaleBy(x: scale.width, y: -scale.height)
		ctx.translateBy(x: -cropRect.minX, y: -cropRect.minY)

		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
		strokes.forEach(draw)
		boxes.forEach { $0.drawTextForExport() }
		NSGraphicsContext.restoreGraphicsState()

		guard let output = ctx.makeImage() else { return nil }
		guard let area else { return output }
		let part = CGRect(x: (area.minX - cropRect.minX) * scale.width, y: (area.minY - cropRect.minY) * scale.height,
			width: area.width * scale.width, height: area.height * scale.height)
			.integral.intersection(CGRect(x: 0, y: 0, width: output.width, height: output.height))
		guard part.width >= 1, part.height >= 1 else { return nil }
		return output.cropping(to: part)
	}

	func renderPNG() -> Data? {
		guard let output = renderImage() else { return nil }
		return NSBitmapImageRep(cgImage: output).representation(using: .png, properties: [:])
	}

	// MARK: Dragging the image out to another app

	/// Starts a drag of the finished image as a PNG file, which other apps take as a file drop.
	private func beginDragOut(with event: NSEvent) {
		guard let png = renderPNG(), let url = DragOut.write(png), let preview = NSImage(data: png) else {
			NSSound.beep()
			return
		}
		let item = NSDraggingItem(pasteboardWriter: url as NSURL)
		// A thumbnail under the pointer, about 180 points on screen at most.
		let shrink = min(1, 180 / (max(cropRect.width, cropRect.height) * zoom))
		let size = NSSize(width: cropRect.width * shrink, height: cropRect.height * shrink)
		let point = convert(event.locationInWindow, from: nil)
		item.setDraggingFrame(NSRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
			contents: preview)
		beginDraggingSession(with: [item], event: event, source: self)
		Log.write("image dragged out")
	}

	func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
		// Copy only: a move would let the receiving app take the temporary file away.
		context == .outsideApplication ? .copy : []
	}
}
