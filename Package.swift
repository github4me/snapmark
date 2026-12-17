// swift-tools-version:5.9
import PackageDescription

let package = Package(
	name: "Snapmark",
	platforms: [.macOS(.v14)],
	targets: [
		.executableTarget(name: "Snapmark", path: "Sources/Snapmark")
	]
)
