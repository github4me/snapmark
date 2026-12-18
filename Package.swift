// swift-tools-version:5.9
import PackageDescription

let package = Package(
	name: "Inkshot",
	platforms: [.macOS(.v14)],
	targets: [
		.executableTarget(name: "Inkshot", path: "Sources/Inkshot")
	]
)
