import AppKit
import UniformTypeIdentifiers

/// Editor window: a toolbar (tools, colour, stroke width, font, size, Undo, Copy, Copy & Delete, Save)
/// above the canvas in a scroll view.
final class EditorWindowController: NSWindowController, NSWindowDelegate, NSComboBoxDelegate {
	let canvas: CanvasView
	var onClose: (() -> Void)?

	private let bar = NSStackView()
	private let scroll = NSScrollView()
	private let toolControl = NSSegmentedControl()
	private let colorWell = NSColorWell(style: .default)
	private let widthSlider = NSSlider(value: 4, minValue: 1, maxValue: 80, target: nil, action: nil)
	private let fontPopup = NSPopUpButton(frame: .zero, pullsDown: false)
	private let sizeBox = NSComboBox()
	/// The Width label and slider, which give way to the Next box while the Step tool is on,
	/// each with the visibility priority it has when it is on show.
	private var widthControls: [(NSView, Float)] = []
	private var stepControls: [(NSView, Float)] = []
	private let nextField = NSTextField()
	private let nextStepper = NSStepper()
	private var nextGroup = NSStackView()
	private static let maxStep = 999
	private static let barHeight: CGFloat = 44
	/// Space kept clear around the screenshot.
	private static let canvasMargin: CGFloat = 16
	/// Narrowest toolbar: the tools and Copy & Delete, which always stay on show.
	private var compactBarWidth: CGFloat = 400

	/// The steps of Zoom In and Zoom Out.
	private static let zoomLevels: [CGFloat] = [0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6, 8]
	/// While true the screenshot shrinks to stay wholly in view as the window changes size
	/// (never above 100%). Zooming by hand turns it off; Zoom to Fit turns it back on.
	private var fitsWindow = true
	/// A short message shown in the title bar for a moment.
	private var flash: String?

	/// Toolbar order follows `Tool`'s raw values.
	private static let tools: [(tool: Tool, name: String, symbol: String, tip: String)] = [
		(.select, "Select", "cursorarrow", "Select: move text, drawings, arrows, boxes and step numbers, or drag the picture out to another app (V)"),
		(.marker, "Marker", "pencil.tip", "Marker: draw freely (M)"),
		(.arrow, "Arrow", "arrow.up.right", "Arrow: drag from the tail to the point (A)"),
		(.rectangle, "Rectangle", "rectangle", "Rectangle: drag to box something in (R)"),
		(.step, "Step", "1.circle", "Step: click to drop the next number (set it in Next); drag a number to move it (N)"),
		(.blur, "Blur", "checkerboard.rectangle", "Blur: paint over an area to blur it out (B)"),
		(.text, "Text", "textformat", "Text: click to add text (T)"),
		(.crop, "Crop", "crop", "Crop: drag over the part to keep (C)"),
		(.copyText, "Copy Text", "text.viewfinder", "Copy Text: drag over words in the picture to copy them (O)"),
	]

	init(image: CGImage, pointSize: CGSize) {
		canvas = CanvasView(image: image, pointSize: pointSize)
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
			styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		// Open on the Space the capture was taken in, including over a full-screen app.
		window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
		super.init(window: window)
		window.delegate = self
		buildContent()
		sizeWindow()
		updateTitle()
		canvas.onSelectionChange = { [weak self] box in self?.syncControls(to: box) }
		canvas.onToolChange = { [weak self] tool in
			self?.toolControl.selectedSegment = tool.rawValue
			self?.syncToolControls()
		}
		canvas.onNextStepChange = { [weak self] in self?.syncNextStep() }
		canvas.onCropChange = { [weak self] in
			self?.fitIfWanted()
			self?.updateTitle()
		}
		canvas.onCopyText = { [weak self] area in self?.copyText(in: area) }
		canvas.onEscape = { [weak self] in self?.discard() }
		canvas.onReturn = { [weak self] in self?.copyAndDelete(nil) }
		canvas.onMagnify = { [weak self] amount in
			guard let self else { return }
			self.zoomByHand(to: self.canvas.zoom * (1 + amount))
		}
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	override func showWindow(_ sender: Any?) {
		super.showWindow(sender)
		window?.makeFirstResponder(canvas)
	}

	func windowWillClose(_ notification: Notification) {
		onClose?()
	}

	// MARK: Layout

	private func buildContent() {
		guard let content = window?.contentView else { return }

		toolControl.segmentCount = Self.tools.count
		for (i, entry) in Self.tools.enumerated() {
			toolControl.setImage(NSImage(systemSymbolName: entry.symbol, accessibilityDescription: entry.name), forSegment: i)
			toolControl.setImageScaling(.scaleProportionallyDown, forSegment: i)
			toolControl.setWidth(34, forSegment: i)
			toolControl.setToolTip(entry.tip, forSegment: i)
		}
		toolControl.trackingMode = .selectOne
		toolControl.selectedSegment = canvas.tool.rawValue
		toolControl.target = self
		toolControl.action = #selector(toolChanged)

		colorWell.color = canvas.color
		colorWell.target = self
		colorWell.action = #selector(colorChanged)
		colorWell.toolTip = "Colour for markups and text"
		colorWell.widthAnchor.constraint(equalToConstant: 44).isActive = true

		widthSlider.target = self
		widthSlider.action = #selector(widthChanged)
		widthSlider.toolTip = "Thickness of the Marker, Arrow, Rectangle or Blur stroke"
		widthSlider.widthAnchor.constraint(equalToConstant: 100).isActive = true

		let nextTip = "The number the next click drops. Set it to 1 to start again; it counts on from there."
		nextField.alignment = .right
		nextField.target = self
		nextField.action = #selector(nextFieldChanged)
		// Typing a number and clicking the picture uses it too, not only Return.
		nextField.cell?.sendsActionOnEndEditing = true
		nextField.toolTip = nextTip
		nextField.widthAnchor.constraint(equalToConstant: 44).isActive = true
		nextStepper.minValue = 1
		nextStepper.maxValue = Double(Self.maxStep)
		nextStepper.valueWraps = false
		nextStepper.target = self
		nextStepper.action = #selector(nextStepperChanged)
		nextStepper.toolTip = nextTip
		let nextLabel = label("Next")
		nextGroup = NSStackView(views: [nextLabel, nextField, nextStepper])
		nextGroup.spacing = 2
		nextGroup.setCustomSpacing(10, after: nextLabel)

		fontPopup.addItems(withTitles: NSFontManager.shared.availableFontFamilies)
		fontPopup.selectItem(withTitle: canvas.font.familyName ?? "Helvetica")
		fontPopup.target = self
		fontPopup.action = #selector(fontChanged)
		fontPopup.toolTip = "Font"
		fontPopup.widthAnchor.constraint(equalToConstant: 170).isActive = true

		sizeBox.addItems(withObjectValues: [10, 12, 14, 18, 24, 32, 40, 48, 64, 72, 96])
		sizeBox.stringValue = "\(Int(canvas.font.pointSize))"
		sizeBox.numberOfVisibleItems = 11
		sizeBox.target = self
		sizeBox.action = #selector(fontChanged)
		sizeBox.delegate = self
		sizeBox.toolTip = "Font size"
		sizeBox.widthAnchor.constraint(equalToConstant: 64).isActive = true

		let undoButton = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Undo")!,
			target: self, action: #selector(undoClicked))
		undoButton.toolTip = "Undo (Cmd+Z)"
		let copyButton = NSButton(title: "Copy", target: self, action: #selector(copy(_:)))
		copyButton.toolTip = "Copy to clipboard (Cmd+C)"
		let copyDeleteButton = NSButton(title: "Copy & Delete", target: self, action: #selector(copyAndDelete(_:)))
		copyDeleteButton.toolTip = "Copy to clipboard, then close this screenshot without saving it (Return, or Cmd+Shift+C)"
		let saveButton = NSButton(title: "Save...", target: self, action: #selector(saveImage(_:)))
		saveButton.toolTip = "Save as PNG (Cmd+S)"
		saveButton.keyEquivalent = ""

		bar.orientation = .horizontal
		bar.spacing = 10
		bar.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
		let widthLabel = label("Width")
		let toolsEnd = separator()
		let fontStart = separator()
		for view in [toolControl, toolsEnd, colorWell, widthLabel, widthSlider, nextGroup, fontStart, fontPopup, sizeBox] {
			bar.addView(view, in: .leading)
		}
		for view in [undoButton, copyButton, copyDeleteButton, saveButton] {
			bar.addView(view, in: .trailing)
		}
		// A window narrower than the full toolbar drops controls, lowest number first, and
		// puts them back as it widens. The tools and Copy & Delete always stay.
		let dropOrder: [(NSView, Float)] = [(toolsEnd, 100), (fontStart, 100), (fontPopup, 200), (sizeBox, 210),
			(undoButton, 500), (copyButton, 600), (saveButton, 700), (colorWell, 800)]
		for (view, priority) in dropOrder {
			bar.setVisibilityPriority(NSStackView.VisibilityPriority(priority), for: view)
		}
		// These also drop out with the tool, so their priority is set in `syncToolControls`.
		widthControls = [(widthLabel, 300), (widthSlider, 310)]
		stepControls = [(nextGroup, 310)]
		syncToolControls()
		compactBarWidth = toolControl.fittingSize.width + copyDeleteButton.fittingSize.width
			+ bar.spacing + bar.edgeInsets.left + bar.edgeInsets.right

		let line = NSBox()
		line.boxType = .separator

		let margin = Self.canvasMargin
		scroll.contentView = CenteringClipView()
		scroll.documentView = canvas
		scroll.hasVerticalScroller = true
		scroll.hasHorizontalScroller = true
		scroll.autohidesScrollers = true
		scroll.automaticallyAdjustsContentInsets = false
		scroll.contentInsets = NSEdgeInsets(top: margin, left: margin, bottom: margin, right: margin)
		scroll.drawsBackground = true
		scroll.backgroundColor = .underPageBackgroundColor
		scroll.postsFrameChangedNotifications = true
		NotificationCenter.default.addObserver(self, selector: #selector(scrollAreaChanged),
			name: NSView.frameDidChangeNotification, object: scroll)

		for view in [bar, line, scroll] {
			view.translatesAutoresizingMaskIntoConstraints = false
			content.addSubview(view)
		}
		NSLayoutConstraint.activate([
			bar.topAnchor.constraint(equalTo: content.topAnchor),
			bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			bar.heightAnchor.constraint(equalToConstant: Self.barHeight),
			line.topAnchor.constraint(equalTo: bar.bottomAnchor),
			line.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			line.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			scroll.topAnchor.constraint(equalTo: line.bottomAnchor),
			scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
		])
	}

	private func sizeWindow() {
		guard let window else { return }
		let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
		// Open wide enough for the whole toolbar, but let the window shrink below that.
		let fullBarWidth = bar.fittingSize.width
		bar.setClippingResistancePriority(.defaultLow, for: .horizontal)
		let margins = Self.canvasMargin * 2
		let wanted = NSSize(width: max(canvas.frame.width + margins, fullBarWidth), height: canvas.frame.height + Self.barHeight + 3 + margins)
		window.contentMinSize = NSSize(width: compactBarWidth, height: 200)
		// A capture too big for the screen opens scaled down to fit (see `fitIfWanted`).
		window.setContentSize(NSSize(width: min(wanted.width, visible.width * 0.95), height: min(wanted.height, visible.height * 0.95)))
		window.center()
	}

	private func separator() -> NSView {
		let box = NSBox()
		box.boxType = .separator
		box.widthAnchor.constraint(equalToConstant: 1).isActive = true
		box.heightAnchor.constraint(equalToConstant: 20).isActive = true
		return box
	}

	private func label(_ text: String) -> NSTextField {
		let field = NSTextField(labelWithString: text)
		field.textColor = .secondaryLabelColor
		return field
	}

	private func updateTitle() {
		let size = canvas.pixelSize
		var title = "Snapmark  \(size.width) × \(size.height)"
		let percent = Int((canvas.zoom * 100).rounded())
		if percent != 100 {
			title += "  \(percent)%"
		}
		if let flash {
			title += "  (\(flash))"
		}
		window?.title = title
	}

	private func flashTitle(_ message: String) {
		flash = message
		updateTitle()
		DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
			guard let self, self.flash == message else { return }
			self.flash = nil
			self.updateTitle()
		}
	}

	// MARK: Zoom

	@objc private func scrollAreaChanged() {
		fitIfWanted()
	}

	/// The largest zoom, up to 100%, at which the whole screenshot and its margins are in view.
	private func fittingZoom() -> CGFloat {
		let insets = scroll.contentInsets
		let room = NSSize(width: scroll.frame.width - insets.left - insets.right,
			height: scroll.frame.height - insets.top - insets.bottom)
		let size = canvas.cropRect.size
		guard room.width > 0, room.height > 0, size.width > 0, size.height > 0 else { return 1 }
		return max(Self.zoomLevels[0], min(1, room.width / size.width, room.height / size.height))
	}

	private func fitIfWanted() {
		guard fitsWindow else { return }
		canvas.zoom = fittingZoom()
		updateTitle()
	}

	/// Sets the zoom the user asked for and keeps the middle of the view where it was.
	private func zoomByHand(to wanted: CGFloat) {
		fitsWindow = false
		let zoom = max(Self.zoomLevels[0], min(Self.zoomLevels[Self.zoomLevels.count - 1], wanted))
		guard zoom != canvas.zoom else { return }
		let seen = canvas.visibleRect
		let middle = NSPoint(x: seen.midX, y: seen.midY)
		canvas.zoom = zoom
		let clip = scroll.contentView
		var target = clip.bounds
		let middleInClip = clip.convert(middle, from: canvas)
		target.origin = NSPoint(x: middleInClip.x - target.width / 2, y: middleInClip.y - target.height / 2)
		clip.scroll(to: clip.constrainBoundsRect(target).origin)
		scroll.reflectScrolledClipView(clip)
		updateTitle()
	}

	@objc func zoomImageIn(_ sender: Any?) {
		let next = Self.zoomLevels.first { $0 > canvas.zoom * 1.01 }
		zoomByHand(to: next ?? canvas.zoom)
	}

	@objc func zoomImageOut(_ sender: Any?) {
		let next = Self.zoomLevels.last { $0 < canvas.zoom * 0.99 }
		zoomByHand(to: next ?? canvas.zoom)
	}

	@objc func zoomToActualSize(_ sender: Any?) {
		zoomByHand(to: 1)
	}

	@objc func zoomToFit(_ sender: Any?) {
		fitsWindow = true
		fitIfWanted()
	}

	// MARK: Toolbar actions

	@objc private func toolChanged() {
		canvas.tool = Tool(rawValue: toolControl.selectedSegment) ?? .marker
		syncToolControls()
		if !canvas.tool.takesCanvas, window?.firstResponder !== canvas.selectedBox?.textView {
			window?.makeFirstResponder(canvas)
		}
	}

	/// The slider shows the thickness of the current tool (Marker and Blur keep their own).
	/// The Step tool has no thickness, so the Next box takes the slider's place.
	private func syncToolControls() {
		let steps = canvas.tool == .step
		for (view, priority) in widthControls {
			bar.setVisibilityPriority(steps ? .notVisible : NSStackView.VisibilityPriority(priority), for: view)
		}
		for (view, priority) in stepControls {
			bar.setVisibilityPriority(steps ? NSStackView.VisibilityPriority(priority) : .notVisible, for: view)
		}
		widthSlider.doubleValue = Double(canvas.lineWidth)
		syncNextStep()
	}

	private func syncNextStep() {
		let next = canvas.nextStepNumber
		nextField.integerValue = next
		nextStepper.integerValue = next
	}

	@objc private func nextStepperChanged() {
		canvas.setNextStepNumber(nextStepper.integerValue)
	}

	/// Return in the Next box. Anything but a whole number from 1 to 999 is put back as it was.
	@objc private func nextFieldChanged() {
		let typed = Int(nextField.stringValue.trimmingCharacters(in: .whitespaces))
		if let typed, (1...Self.maxStep).contains(typed) {
			canvas.setNextStepNumber(typed)
		}
		syncNextStep()
		// Back to the picture, so the tool keys work again, once the box has finished editing.
		DispatchQueue.main.async { [weak self] in
			guard let self, let editor = self.nextField.currentEditor(), self.window?.firstResponder === editor else { return }
			self.window?.makeFirstResponder(self.canvas)
		}
	}

	@objc private func colorChanged() {
		canvas.setColor(colorWell.color)
	}

	@objc private func widthChanged() {
		canvas.lineWidth = CGFloat(widthSlider.doubleValue)
	}

	@objc private func fontChanged() {
		let family = fontPopup.titleOfSelectedItem ?? "Helvetica"
		var size = CGFloat(sizeBox.doubleValue)
		if size < 4 || size > 400 {
			size = canvas.font.pointSize
			sizeBox.stringValue = "\(Int(size))"
		}
		let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
			?? NSFont(name: family, size: size)
			?? .systemFont(ofSize: size)
		canvas.setFont(font)
	}

	func comboBoxSelectionDidChange(_ notification: Notification) {
		if let value = sizeBox.objectValueOfSelectedItem {
			sizeBox.stringValue = "\(value)"
		}
		fontChanged()
	}

	@objc private func undoClicked() {
		canvas.undo(nil)
	}

	private func syncControls(to box: TextBoxView?) {
		guard let box else { return }
		fontPopup.selectItem(withTitle: box.font.familyName ?? "Helvetica")
		sizeBox.stringValue = "\(Int(box.font.pointSize))"
		colorWell.color = box.color
	}

	// MARK: Copy, Save and Discard (also reached through the Edit and File menus)

	@objc func copy(_ sender: Any?) {
		if copyToClipboard() {
			flashTitle("Copied to clipboard")
		}
	}

	/// Copies the finished image, then closes the editor and discards the screenshot.
	/// The window stays open when the copy fails, so nothing is lost.
	@objc func copyAndDelete(_ sender: Any?) {
		if copyToClipboard() {
			window?.close()
		}
	}

	/// Puts the finished image on the clipboard as PNG and TIFF. Beeps and returns false on failure.
	private func copyToClipboard() -> Bool {
		guard let png = canvas.renderPNG(), let image = NSImage(data: png) else {
			NSSound.beep()
			return false
		}
		let item = NSPasteboardItem()
		item.setData(png, forType: .png)
		if let tiff = image.tiffRepresentation {
			item.setData(tiff, forType: .tiff)
		}
		NSPasteboard.general.clearContents()
		guard NSPasteboard.general.writeObjects([item]) else {
			NSSound.beep()
			return false
		}
		return true
	}

	/// Esc: closes the screenshot without copying or saving it. Asks first when there are markups to lose.
	private func discard() {
		guard let window else { return }
		guard canvas.hasMarkups else {
			window.close()
			return
		}
		let alert = NSAlert()
		alert.messageText = "Discard this screenshot?"
		alert.informativeText = "Your markups have not been copied or saved."
		alert.addButton(withTitle: "Discard")
		alert.addButton(withTitle: "Cancel")
		alert.beginSheetModal(for: window) { response in
			if response == .alertFirstButtonReturn {
				window.close()
			}
		}
	}

	@objc func saveImage(_ sender: Any?) {
		guard let window, let png = canvas.renderPNG() else {
			NSSound.beep()
			return
		}
		let panel = NSSavePanel()
		panel.allowedContentTypes = [.png]
		panel.nameFieldStringValue = FileName.screenshot()
		panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
		panel.beginSheetModal(for: window) { [weak self] response in
			guard response == .OK, let url = panel.url else { return }
			do {
				try png.write(to: url)
				self?.flashTitle("Saved \(url.lastPathComponent)")
			}
			catch {
				NSAlert(error: error).beginSheetModal(for: window)
			}
		}
	}

	// MARK: Copy text

	@objc func copyAllText(_ sender: Any?) {
		copyText(in: nil)
	}

	/// Reads the words in `area` of the picture as it looks now (so blurred or covered text
	/// stays hidden) and puts them on the clipboard. Nil reads the whole picture.
	private func copyText(in area: CGRect?) {
		guard let image = canvas.renderImage(of: area) else {
			NSSound.beep()
			return
		}
		flashTitle("Reading text...")
		TextReader.read(image) { [weak self] lines in
			guard let self else { return }
			guard let lines, !lines.isEmpty else {
				NSSound.beep()
				self.flashTitle("No text found")
				return
			}
			NSPasteboard.general.clearContents()
			NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
			Log.write("text copied: \(lines.count) line(s)")
			self.flashTitle(lines.count == 1 ? "Copied 1 line of text" : "Copied \(lines.count) lines of text")
		}
	}
}

/// Keeps a small canvas centred in the window instead of pinned to the top left.
final class CenteringClipView: NSClipView {
	override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
		var rect = super.constrainBoundsRect(proposedBounds)
		guard let document = documentView else { return rect }
		// Centre only when the canvas and its margins fit; otherwise it scrolls, margins included.
		let insets = contentInsets
		if rect.width - insets.left - insets.right > document.frame.width {
			rect.origin.x = (document.frame.width - rect.width) / 2
		}
		if rect.height - insets.top - insets.bottom > document.frame.height {
			rect.origin.y = (document.frame.height - rect.height) / 2
		}
		return rect
	}
}
