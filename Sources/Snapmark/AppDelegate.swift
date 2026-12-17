import AppKit
import Carbon
import ServiceManagement

/// Menu bar app: a status item, a global capture shortcut that the user can change,
/// and the main menu that gives the editor its Undo, Copy, Paste, Save and Zoom shortcuts.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
	private var statusItem: NSStatusItem!
	private var hotKey: HotKey!
	private var shortcut = Shortcut.load()
	private let captureItem = NSMenuItem(title: "Capture Area", action: #selector(captureArea), keyEquivalent: "")
	private let capture = CaptureController()

	func applicationDidFinishLaunching(_ notification: Notification) {
		Log.writeLaunch()
		DragOut.clear()
		NSApp.mainMenu = buildMainMenu()
		NSColorPanel.shared.showsAlpha = true

		statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
		statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Snapmark")

		let menu = NSMenu()
		captureItem.target = self
		menu.addItem(captureItem)
		for (title, action) in [("Capture Window", #selector(captureWindow)), ("Capture Full Screen", #selector(captureFullScreen))] {
			let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
			item.target = self
			menu.addItem(item)
		}
		let changeItem = NSMenuItem(title: "Change Shortcut...", action: #selector(changeShortcut), keyEquivalent: "")
		changeItem.target = self
		menu.addItem(changeItem)
		let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleStartAtLogin), keyEquivalent: "")
		loginItem.target = self
		menu.addItem(loginItem)
		menu.addItem(.separator())
		menu.addItem(withTitle: "Quit Snapmark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
		statusItem.menu = menu

		hotKey = HotKey { [weak self] in
			self?.captureArea()
		}
		if !hotKey.register(shortcut) {
			// A saved shortcut macOS no longer accepts: go back to the standard one.
			shortcut = .standard
			hotKey.register(shortcut)
		}
		showShortcutInMenu()
	}

	func applicationWillTerminate(_ notification: Notification) {
		DragOut.clear()
	}

	@objc func captureArea() {
		capture.start(.area)
	}

	@objc func captureWindow() {
		capture.start(.window)
	}

	@objc func captureFullScreen() {
		capture.start(.fullScreen)
	}

	/// Off until the user turns it on: the App Store does not allow starting at login without consent.
	/// macOS keeps the setting (System Settings > General > Login Items), so it is read each time.
	@objc private func toggleStartAtLogin() {
		let service = SMAppService.mainApp
		do {
			if service.status == .enabled {
				try service.unregister()
			}
			else {
				try service.register()
			}
			Log.write("start at login: \(service.status == .enabled)")
		}
		catch {
			Log.write("start at login not changed: \(error.localizedDescription)")
			let alert = NSAlert()
			alert.messageText = "Start at Login could not be changed"
			alert.informativeText = "\(error.localizedDescription)\n\nYou can also add or remove Snapmark in System Settings > General > Login Items."
			alert.window.level = .floating
			NSApp.activate()
			alert.runModal()
		}
	}

	func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
		if menuItem.action == #selector(toggleStartAtLogin) {
			menuItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
		}
		return true
	}

	private func showShortcutInMenu() {
		captureItem.keyEquivalent = shortcut.key
		captureItem.keyEquivalentModifierMask = shortcut.menuModifiers
	}

	/// Asks for a new capture shortcut. The current one is switched off while the dialog
	/// is open, so pressing it records it instead of starting a capture.
	@objc private func changeShortcut() {
		hotKey.unregister()
		let recorder = ShortcutRecorderView(current: shortcut)
		let alert = NSAlert()
		alert.messageText = "Change the capture shortcut"
		alert.informativeText = "Press the keys you want to use to start a capture. Hold at least two of Control, Option, Shift and Command."
		alert.accessoryView = recorder
		let save = alert.addButton(withTitle: "Save")
		alert.addButton(withTitle: "Cancel")
		alert.addButton(withTitle: "Use Default (\(Shortcut.standard.display))")
		save.isEnabled = false
		recorder.onChange = { [weak recorder] in
			save.isEnabled = recorder?.shortcut != nil
		}
		alert.layout()
		alert.window.initialFirstResponder = recorder
		alert.window.level = .floating
		NSApp.activate()

		var wanted = shortcut
		switch alert.runModal() {
		case .alertFirstButtonReturn: wanted = recorder.shortcut ?? shortcut
		case .alertThirdButtonReturn: wanted = .standard
		default: break
		}

		if hotKey.register(wanted) {
			if wanted != shortcut {
				Log.write("shortcut changed")
			}
			shortcut = wanted
			shortcut.save()
			showShortcutInMenu()
			return
		}
		// macOS refused it (another app may hold it): keep the old one and say so.
		hotKey.register(shortcut)
		let refused = NSAlert()
		refused.messageText = "\(wanted.display) is not available"
		refused.informativeText = "macOS would not register that shortcut, so the capture shortcut is still \(shortcut.display)."
		refused.window.level = .floating
		refused.runModal()
	}

	private func buildMainMenu() -> NSMenu {
		let main = NSMenu()

		let appMenu = NSMenu()
		let captureItem = NSMenuItem(title: "Capture Area", action: #selector(captureArea), keyEquivalent: "")
		captureItem.target = self
		appMenu.addItem(captureItem)
		for (title, action) in [("Capture Window", #selector(captureWindow)), ("Capture Full Screen", #selector(captureFullScreen))] {
			let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
			item.target = self
			appMenu.addItem(item)
		}
		appMenu.addItem(.separator())
		appMenu.addItem(withTitle: "Quit Snapmark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
		main.addItem(submenuItem(appMenu))

		let fileMenu = NSMenu(title: "File")
		fileMenu.addItem(withTitle: "Save...", action: #selector(EditorWindowController.saveImage(_:)), keyEquivalent: "s")
		fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
		main.addItem(submenuItem(fileMenu))

		let editMenu = NSMenu(title: "Edit")
		editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
		let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
		redo.keyEquivalentModifierMask = [.command, .shift]
		editMenu.addItem(.separator())
		editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
		editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
		let copyDelete = editMenu.addItem(withTitle: "Copy & Delete",
			action: #selector(EditorWindowController.copyAndDelete(_:)), keyEquivalent: "c")
		copyDelete.keyEquivalentModifierMask = [.command, .shift]
		let copyText = editMenu.addItem(withTitle: "Copy All Text",
			action: #selector(EditorWindowController.copyAllText(_:)), keyEquivalent: "c")
		copyText.keyEquivalentModifierMask = [.command, .option]
		editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
		editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
		main.addItem(submenuItem(editMenu))

		let viewMenu = NSMenu(title: "View")
		viewMenu.addItem(withTitle: "Zoom In", action: #selector(EditorWindowController.zoomImageIn(_:)), keyEquivalent: "=")
		viewMenu.addItem(withTitle: "Zoom Out", action: #selector(EditorWindowController.zoomImageOut(_:)), keyEquivalent: "-")
		viewMenu.addItem(withTitle: "Actual Size", action: #selector(EditorWindowController.zoomToActualSize(_:)), keyEquivalent: "0")
		viewMenu.addItem(withTitle: "Zoom to Fit", action: #selector(EditorWindowController.zoomToFit(_:)), keyEquivalent: "9")
		main.addItem(submenuItem(viewMenu))

		return main
	}

	private func submenuItem(_ menu: NSMenu) -> NSMenuItem {
		let item = NSMenuItem()
		item.submenu = menu
		return item
	}
}
