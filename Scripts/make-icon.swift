// Draws the Snapmark icon and writes Resources/AppIcon.icns.
// Run from the project folder: swift Scripts/make-icon.swift
import AppKit

func drawIcon(size: Int) -> Data {
	let s = CGFloat(size) / 1024
	let space = CGColorSpace(name: CGColorSpace.sRGB)!
	let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
		space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
	ctx.scaleBy(x: s, y: s)

	// Rounded square with a soft shadow, on the standard macOS icon grid.
	let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
	let platePath = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
	ctx.saveGState()
	ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35))
	ctx.addPath(platePath)
	ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.30, blue: 0.80, alpha: 1))
	ctx.fillPath()
	ctx.restoreGState()

	ctx.saveGState()
	ctx.addPath(platePath)
	ctx.clip()
	let colors = [CGColor(srgbRed: 0.24, green: 0.62, blue: 1.00, alpha: 1), CGColor(srgbRed: 0.14, green: 0.24, blue: 0.72, alpha: 1)] as CFArray
	let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
	ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
	ctx.restoreGState()

	// The capture frame: four white corner brackets.
	let frame = CGRect(x: 262, y: 262, width: 500, height: 500)
	let arm: CGFloat = 130
	ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
	ctx.setLineWidth(46)
	ctx.setLineCap(.round)
	ctx.setLineJoin(.round)
	for (x, dx) in [(frame.minX, arm), (frame.maxX, -arm)] {
		for (y, dy) in [(frame.minY, arm), (frame.maxY, -arm)] {
			ctx.move(to: CGPoint(x: x + dx, y: y))
			ctx.addLine(to: CGPoint(x: x, y: y))
			ctx.addLine(to: CGPoint(x: x, y: y + dy))
		}
	}
	ctx.strokePath()

	// The marker: one yellow freehand stroke across the frame.
	ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.80, blue: 0.10, alpha: 1))
	ctx.setLineWidth(64)
	ctx.move(to: CGPoint(x: 352, y: 430))
	ctx.addCurve(to: CGPoint(x: 512, y: 520), control1: CGPoint(x: 400, y: 560), control2: CGPoint(x: 470, y: 420))
	ctx.addCurve(to: CGPoint(x: 672, y: 590), control1: CGPoint(x: 560, y: 630), control2: CGPoint(x: 620, y: 470))
	ctx.strokePath()

	return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Snapmark.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
	try drawIcon(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
	try drawIcon(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
try drawIcon(size: 512).write(to: URL(fileURLWithPath: "Resources/AppIcon-preview.png"))
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
