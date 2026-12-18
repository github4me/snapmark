// Draws the Mac App Store screenshots into AppStore/screenshots (2880 x 1800, no transparency).
//
// Each one is the real editor window, built by the app's own code and holding markups made
// through the app's own model, over a made-up sample picture. Only the sample picture, the
// background and the caption are drawn here. Run from the project folder:
//
//   swiftc -O -o /tmp/make-screenshots $(ls Sources/Snapmark/*.swift | grep -v main.swift) Scripts/make-screenshots.swift
//   /tmp/make-screenshots AppStore/screenshots

import AppKit

// MARK: Drawing helpers (top-left origin, in points)

func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
	NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
		blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
}

let ink = hex(0x1D2330)
let grey = hex(0x6B7385)
let line = hex(0xE3E6EC)
let panel = hex(0xF5F6F8)
let blue = hex(0x2F6FED)
let green = hex(0x1E9E61)

func fill(_ rect: CGRect, _ color: NSColor, radius: CGFloat = 0) {
	color.setFill()
	NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}

func outline(_ rect: CGRect, _ color: NSColor = line, radius: CGFloat = 0) {
	color.setStroke()
	let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
	path.lineWidth = 1
	path.stroke()
}

func card(_ rect: CGRect) {
	fill(rect, .white, radius: 10)
	outline(rect, line, radius: 10)
}

enum Align { case left, right, centre }

func label(_ string: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13, weight: NSFont.Weight = .regular,
	color: NSColor = ink, align: Align = .left) {
	let text = NSAttributedString(string: string, attributes: [
		.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
	let width = text.size().width
	let left = align == .left ? x : align == .right ? x - width : x - width / 2
	text.draw(at: CGPoint(x: left, y: y))
}

/// A picture `size` points across, at two pixels a point, drawn with a top-left origin.
func picture(_ size: CGSize, draw: () -> Void) -> CGImage {
	let scale: CGFloat = 2
	let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
		bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
		bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
	context.scaleBy(x: scale, y: scale)
	context.translateBy(x: 0, y: size.height)
	context.scaleBy(x: 1, y: -1)
	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
	draw()
	NSGraphicsContext.restoreGraphicsState()
	return context.makeImage()!
}

// MARK: The made-up sample pictures

let sampleSize = CGSize(width: 1120, height: 560)

func topBar(_ name: String, selected: String) {
	fill(CGRect(x: 0, y: 0, width: sampleSize.width, height: 52), .white)
	fill(CGRect(x: 0, y: 52, width: sampleSize.width, height: 1), line)
	fill(CGRect(x: 28, y: 16, width: 20, height: 20), blue, radius: 6)
	label(name, 58, 16, size: 15, weight: .semibold)
	var x: CGFloat = 250
	for item in ["Overview", "Sales", "Products", "Customers"] {
		label(item, x, 18, size: 13, weight: item == selected ? .semibold : .regular, color: item == selected ? ink : grey)
		x += 96
	}
	fill(CGRect(x: 1062, y: 12, width: 28, height: 28), hex(0xD9DEE8), radius: 14)
}

func salesPicture() -> CGImage {
	picture(sampleSize) {
		fill(CGRect(origin: .zero, size: sampleSize), panel)
		topBar("Sample Cafe", selected: "Sales")
		label("Weekly sales", 32, 70, size: 22, weight: .bold)
		label("7 to 13 December", 32, 100, size: 13, color: grey)

		let figures = [("Revenue", "$48,210", "▲ 12.4% on last week"), ("Orders", "1,284", "▲ 6.1% on last week"),
			("Average order", "$37.55", "▲ 5.9% on last week"), ("New customers", "196", "▲ 3.2% on last week")]
		for (index, figure) in figures.enumerated() {
			let rect = CGRect(x: 32 + CGFloat(index) * 268, y: 134, width: 250, height: 92)
			card(rect)
			label(figure.0, rect.minX + 18, rect.minY + 14, size: 12, color: grey)
			label(figure.1, rect.minX + 18, rect.minY + 32, size: 26, weight: .bold)
			label(figure.2, rect.minX + 18, rect.minY + 66, size: 11, weight: .medium, color: green)
		}

		let chart = CGRect(x: 32, y: 246, width: 690, height: 284)
		card(chart)
		label("Revenue by day", chart.minX + 20, chart.minY + 16, size: 14, weight: .semibold)
		let base = chart.maxY - 40
		for step in 0...3 {
			fill(CGRect(x: chart.minX + 20, y: base - CGFloat(step) * 56, width: chart.width - 40, height: 1), line)
		}
		let days = [("Mon", 0.52), ("Tue", 0.47), ("Wed", 0.58), ("Thu", 0.63), ("Fri", 0.78), ("Sat", 1.0), ("Sun", 0.71)]
		for (index, day) in days.enumerated() {
			let x = chart.minX + 34 + CGFloat(index) * 92
			let height = CGFloat(day.1) * 168
			fill(CGRect(x: x, y: base - height, width: 52, height: height), day.0 == "Sat" ? blue : hex(0xB9CFFA), radius: 5)
			label(day.0, x + 26, base + 10, size: 12, color: grey, align: .centre)
		}

		let list = CGRect(x: 740, y: 246, width: 346, height: 284)
		card(list)
		label("Top products", list.minX + 20, list.minY + 16, size: 14, weight: .semibold)
		let products = [("Flat white", "412"), ("Cold brew", "356"), ("Almond croissant", "298"), ("Oat latte", "271"), ("Banana bread", "204")]
		for (index, product) in products.enumerated() {
			let y = list.minY + 56 + CGFloat(index) * 44
			fill(CGRect(x: list.minX + 20, y: y - 10, width: list.width - 40, height: 1), line)
			label(product.0, list.minX + 20, y + 4, size: 13)
			label(product.1, list.maxX - 20, y + 4, size: 13, weight: .semibold, align: .right)
		}
	}
}

func sidebar(_ items: [String], selected: String) {
	fill(CGRect(x: 0, y: 0, width: 220, height: sampleSize.height), panel)
	fill(CGRect(x: 220, y: 0, width: 1, height: sampleSize.height), line)
	fill(CGRect(x: 24, y: 26, width: 20, height: 20), blue, radius: 6)
	label("Example Co", 54, 26, size: 15, weight: .semibold)
	for (index, item) in items.enumerated() {
		let y = 84 + CGFloat(index) * 40
		if item == selected {
			fill(CGRect(x: 12, y: y - 8, width: 196, height: 34), hex(0xE2E8F5), radius: 8)
		}
		label(item, 28, y, size: 13, weight: item == selected ? .semibold : .regular, color: item == selected ? ink : grey)
	}
}

/// Where each value of the profile form starts, and how long it is, for the blur to cover.
let profileRows: [(name: String, value: String, y: CGFloat, hide: CGFloat?)] = [
	("Full name", "Alex Morgan", 92, nil),
	("Email", "alex.morgan@example.com", 168, 196),
	("Mobile", "0491 570 156", 244, 112),
	("Customer number", "4820 1173 06", 320, nil),
	("API key", "demo_8f2c41d09ab7e35c", 396, 190),
]

func profilePicture() -> CGImage {
	picture(sampleSize) {
		fill(CGRect(origin: .zero, size: sampleSize), .white)
		sidebar(["Profile", "Security", "Billing", "Notifications", "Team"], selected: "Profile")
		label("Profile", 252, 32, size: 22, weight: .bold)
		label("How you appear to your team.", 252, 62, size: 13, color: grey)
		for row in profileRows {
			label(row.name, 252, row.y, size: 12, weight: .medium, color: grey)
			let box = CGRect(x: 252, y: row.y + 20, width: 440, height: 38)
			fill(box, .white, radius: 8)
			outline(box, hex(0xCDD3DE), radius: 8)
			label(row.value, box.minX + 12, box.minY + 9, size: 15)
		}
		fill(CGRect(x: 252, y: 482, width: 132, height: 38), blue, radius: 8)
		label("Save changes", 318, 492, size: 13, weight: .semibold, color: .white, align: .centre)

		let note = CGRect(x: 760, y: 320, width: 320, height: 118)
		fill(note, panel, radius: 10)
		label("Plan", note.minX + 18, note.minY + 16, size: 12, color: grey)
		label("Team, 12 seats", note.minX + 18, note.minY + 36, size: 17, weight: .semibold)
		label("Renews on 3 February", note.minX + 18, note.minY + 66, size: 12, color: grey)
	}
}

func reportsPicture() -> CGImage {
	picture(sampleSize) {
		fill(CGRect(origin: .zero, size: sampleSize), .white)
		sidebar(["Home", "Orders", "Reports", "Customers", "Settings"], selected: "Reports")
		label("Reports", 252, 32, size: 22, weight: .bold)

		for (title, x, width) in [("Last 30 days", CGFloat(252), CGFloat(170)), ("Format: CSV", CGFloat(436), CGFloat(150))] {
			let box = CGRect(x: x, y: 86, width: width, height: 36)
			outline(box, hex(0xCDD3DE), radius: 8)
			label(title, box.minX + 12, box.minY + 9, size: 13)
			label("▾", box.maxX - 14, box.minY + 9, size: 12, color: grey, align: .right)
		}
		fill(CGRect(x: 972, y: 86, width: 116, height: 36), blue, radius: 8)
		label("Export", 1030, 95, size: 13, weight: .semibold, color: .white, align: .centre)

		let table = CGRect(x: 252, y: 150, width: 836, height: 378)
		card(table)
		let columns: [(String, CGFloat, Align)] = [("Report", 20, .left), ("Period", 330, .left), ("Rows", 600, .right), ("Updated", 816, .right)]
		for column in columns {
			label(column.0, table.minX + column.1, table.minY + 16, size: 12, weight: .medium, color: grey, align: column.2)
		}
		let rows = [("Sales by product", "November", "1,842", "Today"), ("Sales by region", "November", "96", "Today"),
			("Refunds", "November", "37", "Yesterday"), ("New customers", "Last 30 days", "412", "Yesterday"),
			("Stock levels", "This week", "268", "2 days ago"), ("Staff hours", "This week", "54", "3 days ago")]
		for (index, row) in rows.enumerated() {
			let y = table.minY + 48 + CGFloat(index) * 54
			fill(CGRect(x: table.minX, y: y, width: table.width, height: 1), line)
			label(row.0, table.minX + 20, y + 18, size: 14, weight: .medium)
			label(row.1, table.minX + 330, y + 18, size: 13, color: grey)
			label(row.2, table.minX + 600, y + 18, size: 13, align: .right)
			label(row.3, table.minX + 816, y + 18, size: 13, color: grey, align: .right)
		}
	}
}

// MARK: The real editor, marked up through the app's own model

@MainActor func addText(_ canvas: CanvasView, _ string: String, at point: CGPoint, width: CGFloat) {
	canvas.addTextBox(at: point)
	guard let box = canvas.subviews.compactMap({ $0 as? TextBoxView }).last else { return }
	box.setFrameSize(NSSize(width: width, height: box.frame.height))
	box.textView.string = string
	box.textDidChange(Notification(name: NSText.didChangeNotification, object: box.textView))
	canvas.endEditing()
}

@MainActor func editor(_ image: CGImage, tool: Tool, markUp: (CanvasView) -> Void) -> EditorWindowController {
	let controller = EditorWindowController(image: image, pointSize: sampleSize)
	markUp(controller.canvas)
	controller.canvas.setTool(tool)
	return controller
}

/// The whole window, title bar included, at two pixels a point.
@MainActor func snapshot(_ window: NSWindow) -> CGImage? {
	guard let frame = window.contentView?.superview else { return nil }
	window.layoutIfNeeded()
	window.displayIfNeeded()
	let bounds = frame.bounds
	guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
		bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
		bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
	rep.size = bounds.size
	frame.cacheDisplay(in: bounds, to: rep)
	return rep.cgImage
}

// MARK: The finished screenshot

func compose(window: CGImage, title: String, subtitle: String) -> CGImage {
	let size = CGSize(width: 2880, height: 1800)
	let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
		space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
	let colors = [hex(0x3D9EFF).cgColor, hex(0x243DB8).cgColor] as CFArray
	let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
	context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])

	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
	func centred(_ string: String, y: CGFloat, size fontSize: CGFloat, weight: NSFont.Weight, alpha: CGFloat) {
		let text = NSAttributedString(string: string, attributes: [
			.font: NSFont.systemFont(ofSize: fontSize, weight: weight), .foregroundColor: NSColor.white.withAlphaComponent(alpha)])
		text.draw(at: CGPoint(x: (size.width - text.size().width) / 2, y: y))
	}
	centred(title, y: size.height - 220, size: 104, weight: .bold, alpha: 1)
	centred(subtitle, y: size.height - 318, size: 48, weight: .regular, alpha: 0.9)
	NSGraphicsContext.restoreGraphicsState()

	// The window, as large as fits under the caption, with a soft shadow.
	let room = CGRect(x: 200, y: 96, width: size.width - 400, height: size.height - 96 - 400)
	let scale = min(room.width / CGFloat(window.width), room.height / CGFloat(window.height), 1)
	let drawn = CGSize(width: CGFloat(window.width) * scale, height: CGFloat(window.height) * scale)
	let rect = CGRect(x: (size.width - drawn.width) / 2, y: room.minY + (room.height - drawn.height) / 2, width: drawn.width, height: drawn.height)
	let shape = CGPath(roundedRect: rect, cornerWidth: 24 * scale, cornerHeight: 24 * scale, transform: nil)
	context.saveGState()
	context.setShadow(offset: CGSize(width: 0, height: -28), blur: 90, color: NSColor.black.withAlphaComponent(0.38).cgColor)
	context.addPath(shape)
	context.setFillColor(NSColor.white.cgColor)
	context.fillPath()
	context.restoreGState()
	context.saveGState()
	context.addPath(shape)
	context.clip()
	context.interpolationQuality = .high
	context.draw(window, in: rect)
	context.restoreGState()
	return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
	guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
	CGImageDestinationAddImage(destination, image, nil)
	CGImageDestinationFinalize(destination)
}

@main
@MainActor
enum Screenshots {
	static func main() {
		let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppStore/screenshots", isDirectory: true)
		try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let app = NSApplication.shared
		app.setActivationPolicy(.accessory)
		app.appearance = NSAppearance(named: .aqua)
		let red = NSColor.systemRed

		let shots: [(name: String, title: String, subtitle: String, controller: EditorWindowController)] = [
			("1-mark-up", "Mark up any screenshot", "Arrows, boxes, text and a marker, right after you capture.",
				editor(salesPicture(), tool: .arrow) { canvas in
					canvas.addStroke(Stroke(kind: .rectangle, points: [CGPoint(x: 24, y: 126), CGPoint(x: 290, y: 234)], color: red, width: 4))
					canvas.addStroke(Stroke(kind: .arrow, points: [CGPoint(x: 356, y: 322), CGPoint(x: 530, y: 336)], color: red, width: 4))
					canvas.addStroke(Stroke(kind: .freehand, points: stride(from: CGFloat(760), through: 880, by: 8).map {
						CGPoint(x: $0, y: 318 + sin($0 / 9) * 1.5) }, color: NSColor.systemYellow.withAlphaComponent(0.55), width: 16))
					addText(canvas, "Best day so far", at: CGPoint(x: 176, y: 322), width: 190)
				}),
			("2-blur", "Blur what should stay private", "Paint over names, numbers and keys before you share.",
				editor(profilePicture(), tool: .blur) { canvas in
					for row in profileRows {
						guard let hide = row.hide else { continue }
						let y = row.y + 39
						canvas.addStroke(Stroke(kind: .blur, points: stride(from: CGFloat(266), through: 266 + hide, by: 6).map {
							CGPoint(x: $0, y: y) }, color: red, width: 24))
					}
					canvas.addStroke(Stroke(kind: .arrow, points: [CGPoint(x: 800, y: 206), CGPoint(x: 704, y: 206)], color: red, width: 4))
					addText(canvas, "Hidden before sharing", at: CGPoint(x: 812, y: 206), width: 270)
				}),
			("3-steps", "Number the steps", "Drop 1, 2 and 3 to show exactly what to click.",
				editor(reportsPicture(), tool: .step) { canvas in
					for (number, point) in [CGPoint(x: 196, y: 172), CGPoint(x: 250, y: 84), CGPoint(x: 970, y: 84)].enumerated() {
						canvas.addStroke(Stroke(kind: .step(number + 1), points: [point], color: red, width: 4))
					}
					canvas.addStroke(Stroke(kind: .rectangle, points: [CGPoint(x: 964, y: 78), CGPoint(x: 1096, y: 130)], color: red, width: 4))
					addText(canvas, "Export in three clicks", at: CGPoint(x: 640, y: 104), width: 270)
				}),
		]

		// The windows are never put on screen, so they draw as background windows
		// (grey title bar buttons) and nothing shows while this runs.
		RunLoop.current.run(until: Date().addingTimeInterval(0.3))
		for shot in shots {
			guard let window = shot.controller.window, let image = snapshot(window) else {
				print("could not draw \(shot.name)")
				continue
			}
			let url = folder.appendingPathComponent("\(shot.name).png")
			write(compose(window: image, title: shot.title, subtitle: shot.subtitle), to: url)
			print("\(url.path): window \(image.width)x\(image.height)")
		}
	}
}
