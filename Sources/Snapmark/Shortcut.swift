import AppKit
import Carbon

/// The global capture shortcut: a key plus modifiers, saved in the user's preferences.
struct Shortcut: Equatable {
	var keyCode: UInt32
	/// Carbon modifier flags (cmdKey, shiftKey, optionKey, controlKey).
	var modifiers: UInt32
	/// The key as a menu key equivalent: a lower-case character, or a function-key character.
	var key: String

	static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_2), modifiers: UInt32(cmdKey | shiftKey), key: "2")

	/// Keys that have a name instead of a printed character.
	private static let named: [UInt32: (name: String, key: String)] = {
		var keys: [UInt32: (String, String)] = [
			UInt32(kVK_Space): ("Space", " "),
			UInt32(kVK_Return): ("Return", "\r"),
			UInt32(kVK_Tab): ("Tab", "\t"),
			UInt32(kVK_Delete): ("Delete", "\u{8}"),
			UInt32(kVK_Escape): ("Esc", "\u{1B}"),
			UInt32(kVK_LeftArrow): ("←", String(UnicodeScalar(NSLeftArrowFunctionKey)!)),
			UInt32(kVK_RightArrow): ("→", String(UnicodeScalar(NSRightArrowFunctionKey)!)),
			UInt32(kVK_UpArrow): ("↑", String(UnicodeScalar(NSUpArrowFunctionKey)!)),
			UInt32(kVK_DownArrow): ("↓", String(UnicodeScalar(NSDownArrowFunctionKey)!)),
		]
		let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
		for (i, code) in functionKeys.enumerated() {
			keys[UInt32(code)] = ("F\(i + 1)", String(UnicodeScalar(NSF1FunctionKey + i)!))
		}
		return keys
	}()

	/// Reads the shortcut from a key press. Nil unless it holds at least two modifier keys,
	/// so a shortcut cannot take over plain typing or a common command such as Cmd+C.
	init?(event: NSEvent) {
		let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
		var carbon = 0
		var count = 0
		for (flag, value) in [(NSEvent.ModifierFlags.command, cmdKey), (.shift, shiftKey), (.option, optionKey), (.control, controlKey)]
		where flags.contains(flag) {
			carbon |= value
			count += 1
		}
		guard count >= 2 else { return nil }
		let code = UInt32(event.keyCode)
		if let named = Self.named[code] {
			self.init(keyCode: code, modifiers: UInt32(carbon), key: named.key)
			return
		}
		guard let base = event.characters(byApplyingModifiers: [])?.lowercased(), base.count == 1,
			base.unicodeScalars.allSatisfy({ $0.value > 0x20 && $0.value < 0xF700 }) else {
			return nil
		}
		self.init(keyCode: code, modifiers: UInt32(carbon), key: base)
	}

	init(keyCode: UInt32, modifiers: UInt32, key: String) {
		self.keyCode = keyCode
		self.modifiers = modifiers
		self.key = key
	}

	/// For example "⇧⌘2", in the order macOS menus use.
	var display: String {
		var text = ""
		if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
		if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
		if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
		if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
		return text + (Self.named[keyCode]?.name ?? key.uppercased())
	}

	var menuModifiers: NSEvent.ModifierFlags {
		var flags: NSEvent.ModifierFlags = []
		if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
		if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
		if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
		if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
		return flags
	}

	// MARK: Saved value

	static func load(from defaults: UserDefaults = .standard) -> Shortcut {
		guard let key = defaults.string(forKey: "shortcutKey"), !key.isEmpty,
			defaults.object(forKey: "shortcutKeyCode") != nil else {
			return .standard
		}
		return Shortcut(keyCode: UInt32(defaults.integer(forKey: "shortcutKeyCode")),
			modifiers: UInt32(defaults.integer(forKey: "shortcutModifiers")), key: key)
	}

	func save(to defaults: UserDefaults = .standard) {
		defaults.set(Int(keyCode), forKey: "shortcutKeyCode")
		defaults.set(Int(modifiers), forKey: "shortcutModifiers")
		defaults.set(key, forKey: "shortcutKey")
	}
}

/// System-wide hot key through Carbon, which needs no Accessibility permission.
final class HotKey {
	private static var action: (() -> Void)?
	private var ref: EventHotKeyRef?

	init(action: @escaping () -> Void) {
		HotKey.action = action
		var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
		InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
			DispatchQueue.main.async { HotKey.action?() }
			return noErr
		}, 1, &spec, nil, nil)
	}

	/// Replaces the registered shortcut. False when macOS refuses it.
	@discardableResult
	func register(_ shortcut: Shortcut) -> Bool {
		unregister()
		let id = EventHotKeyID(signature: OSType(0x534E_4150), id: 1)
		let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &ref)
		if status != noErr {
			ref = nil
			Log.write("hot key not registered: status \(status)")
		}
		return status == noErr
	}

	func unregister() {
		if let ref {
			UnregisterEventHotKey(ref)
		}
		ref = nil
	}
}

/// A field that shows the shortcut being recorded: click it (or just type) and press the keys.
final class ShortcutRecorderView: NSView {
	private(set) var shortcut: Shortcut?
	var onChange: (() -> Void)?
	private var hint: String

	init(current: Shortcut) {
		hint = "Now: \(current.display). Press the new shortcut."
		super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 44))
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	override var acceptsFirstResponder: Bool { true }

	override func mouseDown(with event: NSEvent) {
		window?.makeFirstResponder(self)
	}

	/// Combinations with Command or Control arrive here.
	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		guard event.type == .keyDown, window?.firstResponder === self else { return false }
		return record(event)
	}

	/// Other combinations (Option with Shift, for example) arrive here.
	override func keyDown(with event: NSEvent) {
		if !record(event) {
			super.keyDown(with: event)
		}
	}

	private func record(_ event: NSEvent) -> Bool {
		let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
		if let recorded = Shortcut(event: event) {
			shortcut = recorded
		}
		else if held.isEmpty {
			// A plain key (Return, Esc, Tab) keeps its normal meaning in the dialog.
			return false
		}
		else {
			shortcut = nil
			hint = "Hold at least two of ⌃ ⌥ ⇧ ⌘ with the key."
		}
		needsDisplay = true
		onChange?()
		return true
	}

	override func draw(_ dirtyRect: NSRect) {
		let field = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
		NSColor.textBackgroundColor.setFill()
		field.fill()
		(window?.firstResponder === self ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
		field.lineWidth = 2
		field.stroke()

		let text = shortcut?.display ?? hint
		let attributes: [NSAttributedString.Key: Any] = [
			.font: shortcut == nil ? NSFont.systemFont(ofSize: 13) : NSFont.systemFont(ofSize: 20, weight: .medium),
			.foregroundColor: shortcut == nil ? NSColor.secondaryLabelColor : NSColor.labelColor,
		]
		let size = (text as NSString).size(withAttributes: attributes)
		(text as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
	}
}
