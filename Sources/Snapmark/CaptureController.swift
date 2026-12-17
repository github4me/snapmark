import AppKit
import ScreenCaptureKit

/// What a capture takes: a dragged area, one window, or the whole screen under the pointer.
enum CaptureMode {
	case area
	case window
	case fullScreen
}

/// Freezes every screen into an image, shows a full-screen overlay on each to drag
/// a selection or pick a window, then opens the chosen part in an editor window.
final class CaptureController {
	private var overlays: [OverlayWindow] = []
	private var editors: [EditorWindowController] = []
	private var busy = false
	private var showingAlert = false

	func start(_ mode: CaptureMode = .area) {
		guard !busy, overlays.isEmpty, !showingAlert else {
			Log.write("capture ignored: busy=\(busy), overlays=\(overlays.count), alert=\(showingAlert)")
			return
		}
		guard CGPreflightScreenCaptureAccess() else {
			Log.write("capture refused: no Screen Recording permission")
			CGRequestScreenCaptureAccess()
			showPermissionAlert()
			return
		}
		Log.write("capture started: \(mode)")
		busy = true
		// Give the status menu a moment to close so it is not in the shot.
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
			Task { @MainActor in await self?.captureScreens(mode) }
		}
	}

	@MainActor
	private func captureScreens(_ mode: CaptureMode) async {
		defer { busy = false }
		do {
			// Read where the windows are now, so they match the frozen screens.
			let windows = Self.windowFrames()
			let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
			let ownApp = content.applications.filter { $0.processID == getpid() }
			var shots: [(NSScreen, CGImage)] = []
			for screen in NSScreen.screens {
				guard let id = screen.displayID, let display = content.displays.first(where: { $0.displayID == id }) else {
					Log.write("screen skipped: no matching display")
					continue
				}
				let filter = SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])
				let config = SCStreamConfiguration()
				let scale = screen.backingScaleFactor
				config.width = Int(CGFloat(display.width) * scale)
				config.height = Int(CGFloat(display.height) * scale)
				config.showsCursor = false
				config.captureResolution = .best
				config.colorSpaceName = CGColorSpace.sRGB
				let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
				Log.write("screen captured: \(image.width)x\(image.height) px, scale \(scale)")
				shots.append((screen, image))
			}
			guard !shots.isEmpty else {
				Log.write("capture failed: no screen could be captured")
				showAlert("Snapmark could not capture the screen", "No display could be captured. The log is at \(Log.url.path).")
				return
			}
			if mode == .fullScreen {
				let mouse = NSEvent.mouseLocation
				let shot = shots.first { $0.0.frame.contains(mouse) } ?? shots[0]
				Log.write("full screen taken")
				openEditor(image: shot.1, pointSize: shot.0.frame.size)
				return
			}
			present(shots, windows: windows, pickWindow: mode == .window)
		}
		catch {
			Log.write("capture failed: \(error)")
			showAlert("Snapmark could not capture the screen", "\(error.localizedDescription)\n\nThe log is at \(Log.url.path).")
		}
	}

	/// Frames of the normal windows on screen, frontmost first, in global display coordinates
	/// (points, measured from the top left of the main screen). Snapmark's own are left out,
	/// as they are left out of the capture.
	static func windowFrames() -> [CGRect] {
		let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
		guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
		return list.compactMap { info in
			guard (info[kCGWindowLayer as String] as? Int) == 0,
				(info[kCGWindowOwnerPID as String] as? Int32) != getpid(),
				(info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
				let bounds = info[kCGWindowBounds as String] as? NSDictionary,
				let frame = CGRect(dictionaryRepresentation: bounds),
				frame.width >= 40, frame.height >= 40 else {
				return nil
			}
			return frame
		}
	}

	private func present(_ shots: [(NSScreen, CGImage)], windows: [CGRect], pickWindow: Bool) {
		NSApp.activate()
		let mainHeight = NSScreen.screens.first?.frame.height ?? 0
		for (screen, image) in shots {
			let window = OverlayWindow(screen: screen)
			let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size), image: image)
			// The overlay view is measured from this screen's top left, like the window frames.
			let screenLeft = screen.frame.minX
			let screenTop = mainHeight - screen.frame.maxY
			view.windowFrames = windows.map { $0.offsetBy(dx: -screenLeft, dy: -screenTop) }
			view.picksWindow = pickWindow
			view.onToggleMode = { [weak self] in
				guard let self else { return }
				for case let other as SelectionView in self.overlays.compactMap(\.contentView) {
					other.picksWindow.toggle()
				}
			}
			view.onDone = { [weak self] rect in
				// Finish on the next run loop turn: closing the overlay here would free the
				// window while AppKit is still delivering this mouse or key event to it.
				DispatchQueue.main.async {
					self?.finish(selection: rect, image: image, viewSize: screen.frame.size)
				}
			}
			window.contentView = view
			window.orderFrontRegardless()
			overlays.append(window)
		}
		let mouse = NSEvent.mouseLocation
		if let active = overlays.first(where: { $0.frame.contains(mouse) }) ?? overlays.first {
			active.makeKeyAndOrderFront(nil)
			active.makeFirstResponder(active.contentView)
		}
		for case let view as SelectionView in overlays.compactMap(\.contentView) {
			view.refreshHover()
		}
		Log.write("overlay shown on \(overlays.count) screen(s)")
	}

	private func finish(selection: CGRect?, image: CGImage, viewSize: CGSize) {
		guard !overlays.isEmpty else { return }
		overlays.forEach { $0.orderOut(nil) }
		overlays.removeAll()
		guard let selection else {
			Log.write("selection cancelled")
			return
		}
		Log.write("selection made: \(Int(selection.width))x\(Int(selection.height)) pt")

		let sx = CGFloat(image.width) / viewSize.width
		let sy = CGFloat(image.height) / viewSize.height
		let pixels = CGRect(x: selection.minX * sx, y: selection.minY * sy,
			width: selection.width * sx, height: selection.height * sy).integral
		guard let cropped = image.cropping(to: pixels) else {
			Log.write("crop failed: \(pixels) of \(image.width)x\(image.height)")
			showAlert("Snapmark could not crop the selection", "The log is at \(Log.url.path).")
			return
		}
		openEditor(image: cropped, pointSize: CGSize(width: CGFloat(cropped.width) / sx, height: CGFloat(cropped.height) / sy))
	}

	private func openEditor(image cropped: CGImage, pointSize: CGSize) {
		let editor = EditorWindowController(image: cropped, pointSize: pointSize)
		editor.onClose = { [weak self, weak editor] in
			guard let self else { return }
			self.editors.removeAll { $0 === editor }
			if self.editors.isEmpty {
				NSApp.setActivationPolicy(.accessory)
			}
		}
		editors.append(editor)
		NSApp.setActivationPolicy(.regular)
		editor.showWindow(nil)
		// Show the editor even when macOS declines to activate the app.
		editor.window?.orderFrontRegardless()
		NSApp.activate()
		Log.write("editor opened: \(cropped.width)x\(cropped.height) px")
	}

	/// Alerts float above other apps: a menu bar app is often not the active one.
	private func showAlert(_ title: String, _ text: String) {
		let alert = NSAlert()
		alert.messageText = title
		alert.informativeText = text
		runFloating(alert)
	}

	@discardableResult
	private func runFloating(_ alert: NSAlert) -> NSApplication.ModalResponse {
		showingAlert = true
		defer { showingAlert = false }
		alert.window.level = .floating
		NSApp.activate()
		return alert.runModal()
	}

	private func showPermissionAlert() {
		let alert = NSAlert()
		alert.messageText = "Snapmark needs Screen Recording permission"
		alert.informativeText = "Turn on Snapmark in System Settings > Privacy & Security > Screen & System Audio Recording, then quit and reopen Snapmark."
		alert.addButton(withTitle: "Open System Settings")
		alert.addButton(withTitle: "Cancel")
		if runFloating(alert) == .alertFirstButtonReturn,
			let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
			NSWorkspace.shared.open(url)
		}
	}
}

extension NSScreen {
	var displayID: CGDirectDisplayID? {
		(deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
	}
}

/// Borderless window above everything, covering one screen.
final class OverlayWindow: NSWindow {
	init(screen: NSScreen) {
		super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
		setFrame(screen.frame, display: false)
		level = .screenSaver
		isOpaque = true
		hasShadow = false
		isReleasedWhenClosed = false
		collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
	}

	override var canBecomeKey: Bool { true }
	override var canBecomeMain: Bool { true }
}

/// Shows the frozen screen dimmed, with the dragged rectangle (or the window under the
/// pointer) clear and its pixel size.
final class SelectionView: NSView {
	var onDone: ((CGRect?) -> Void)?
	/// Space was pressed: switch every screen between dragging an area and picking a window.
	var onToggleMode: (() -> Void)?
	/// Frames of the windows in the frozen picture, frontmost first, in this view's coordinates.
	var windowFrames: [NSRect] = []
	/// True while a click picks the window under the pointer instead of starting a drag.
	var picksWindow = false {
		didSet {
			start = nil
			selection = .zero
			refreshHover()
			needsDisplay = true
		}
	}
	private let image: CGImage
	private var start: NSPoint?
	private var selection: NSRect = .zero
	private var tracking: NSTrackingArea?

	init(frame: NSRect, image: CGImage) {
		self.image = image
		super.init(frame: frame)
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	override var isFlipped: Bool { true }
	override var acceptsFirstResponder: Bool { true }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func resetCursorRects() {
		addCursorRect(bounds, cursor: .crosshair)
	}

	override func draw(_ dirtyRect: NSRect) {
		guard let ctx = NSGraphicsContext.current?.cgContext else { return }
		ctx.saveGState()
		ctx.translateBy(x: 0, y: bounds.height)
		ctx.scaleBy(x: 1, y: -1)
		ctx.draw(image, in: CGRect(origin: .zero, size: bounds.size))
		ctx.restoreGState()

		let dim = NSBezierPath(rect: bounds)
		if !selection.isEmpty {
			dim.append(NSBezierPath(rect: selection))
			dim.windingRule = .evenOdd
		}
		NSColor.black.withAlphaComponent(0.4).setFill()
		dim.fill()

		if picksWindow {
			drawLabel("Click a window to capture it. Space: drag an area instead. Return: whole screen. Esc: cancel.",
				centredAt: NSPoint(x: bounds.midX, y: 60))
		}
		if selection.isEmpty {
			if !picksWindow {
				drawLabel("Drag to capture an area. Space: pick a window. Return: whole screen. Esc: cancel.",
					centredAt: NSPoint(x: bounds.midX, y: 60))
			}
			return
		}
		NSColor.white.setStroke()
		let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
		border.lineWidth = 1
		border.stroke()

		let scale = CGFloat(image.width) / bounds.width
		let text = "\(Int((selection.width * scale).rounded())) × \(Int((selection.height * scale).rounded()))"
		var y = selection.minY - 26
		if y < 4 { y = selection.minY + 6 }
		drawLabel(text, at: NSPoint(x: selection.minX, y: y))
	}

	private func drawLabel(_ text: String, centredAt centre: NSPoint) {
		let size = (text as NSString).size(withAttributes: Self.labelAttributes)
		drawLabel(text, at: NSPoint(x: centre.x - size.width / 2 - 6, y: centre.y))
	}

	private func drawLabel(_ text: String, at origin: NSPoint) {
		let size = (text as NSString).size(withAttributes: Self.labelAttributes)
		let background = NSRect(x: origin.x, y: origin.y, width: size.width + 12, height: size.height + 6)
		NSColor.black.withAlphaComponent(0.75).setFill()
		NSBezierPath(roundedRect: background, xRadius: 5, yRadius: 5).fill()
		(text as NSString).draw(at: NSPoint(x: background.minX + 6, y: background.minY + 3), withAttributes: Self.labelAttributes)
	}

	private static let labelAttributes: [NSAttributedString.Key: Any] = [
		.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
		.foregroundColor: NSColor.white,
	]

	// MARK: Picking a window

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		if let tracking {
			removeTrackingArea(tracking)
		}
		let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
			owner: self, userInfo: nil)
		addTrackingArea(area)
		tracking = area
	}

	/// The part of the frontmost window under `point` that is on this screen.
	private func windowFrame(at point: NSPoint) -> NSRect? {
		guard let frame = windowFrames.first(where: { $0.contains(point) }) else { return nil }
		let onScreen = frame.intersection(bounds)
		return onScreen.width >= 4 && onScreen.height >= 4 ? onScreen : nil
	}

	/// Highlights the window under the pointer without waiting for the mouse to move.
	func refreshHover() {
		if let window {
			hover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
		}
	}

	private func hover(at point: NSPoint) {
		guard picksWindow else { return }
		let found = bounds.contains(point) ? windowFrame(at: point) ?? .zero : .zero
		if found != selection {
			selection = found
			needsDisplay = true
		}
	}

	override func mouseMoved(with event: NSEvent) {
		hover(at: convert(event.locationInWindow, from: nil))
	}

	override func mouseExited(with event: NSEvent) {
		hover(at: NSPoint(x: -1, y: -1))
	}

	// MARK: Mouse and keys

	override func mouseDown(with event: NSEvent) {
		window?.makeKey()
		let point = convert(event.locationInWindow, from: nil)
		if picksWindow {
			if let frame = windowFrame(at: point) {
				done(frame)
			}
			return
		}
		start = point
		selection = .zero
		needsDisplay = true
	}

	override func mouseDragged(with event: NSEvent) {
		guard let start else { return }
		let point = convert(event.locationInWindow, from: nil)
		let rect = NSRect(x: min(start.x, point.x), y: min(start.y, point.y),
			width: abs(point.x - start.x), height: abs(point.y - start.y))
		selection = rect.intersection(bounds)
		needsDisplay = true
	}

	override func mouseUp(with event: NSEvent) {
		guard !picksWindow else { return }
		start = nil
		if selection.width >= 4 && selection.height >= 4 {
			done(selection)
		}
		else {
			selection = .zero
			needsDisplay = true
		}
	}

	/// Right-click cancels too: Esc only arrives when Snapmark is the active app.
	override func rightMouseDown(with event: NSEvent) {
		done(nil)
	}

	private func done(_ rect: CGRect?) {
		let callback = onDone
		onDone = nil
		callback?(rect)
	}

	override func keyDown(with event: NSEvent) {
		switch event.keyCode {
		case 53: done(nil)
		case 49: onToggleMode?()
		// Return or Enter: the whole of this screen.
		case 36, 76: done(bounds)
		default: super.keyDown(with: event)
		}
	}
}
