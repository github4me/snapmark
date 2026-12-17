import AppKit

/// Appends one line per step to Library/Logs/Snapmark.log so a problem on someone
/// else's Mac can be diagnosed. Steps and sizes only: never screen content or text.
/// The app is sandboxed, so that Library is the one inside its container
/// (~/Library/Containers/<bundle id>/Data/Library), where Logs does not exist at first.
enum Log {
	static let url: URL = {
		let folder = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
			.appendingPathComponent("Logs", isDirectory: true)
		try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		return folder.appendingPathComponent("Snapmark.log")
	}()

	static func write(_ message: String) {
		let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
		guard let data = line.data(using: .utf8) else { return }
		if let handle = try? FileHandle(forWritingTo: url) {
			handle.seekToEndOfFile()
			handle.write(data)
			try? handle.close()
		}
		else {
			try? data.write(to: url)
		}
	}

	static func writeLaunch() {
		#if arch(arm64)
		let cpu = "arm64"
		#else
		let cpu = "x86_64"
		#endif
		let version = ProcessInfo.processInfo.operatingSystemVersionString
		let translocated = Bundle.main.bundlePath.contains("AppTranslocation")
		write("launch: macOS \(version), \(cpu), translocated=\(translocated), screenRecording=\(CGPreflightScreenCaptureAccess())")
	}
}
