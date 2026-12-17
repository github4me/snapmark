import AppKit
import Vision

enum FileName {
	/// "Screenshot 2026-12-09 at 14.03.27.png"
	static func screenshot() -> String {
		let formatter = DateFormatter()
		formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
		return "Screenshot \(formatter.string(from: Date())).png"
	}
}

/// Temporary PNG files behind drags of the image out of the editor. Other apps take a
/// dropped file far more widely than dropped image data, so each drag writes one.
/// The folder is emptied when Snapmark starts and when it quits.
enum DragOut {
	static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Snapmark-drag", isDirectory: true)

	/// Each drag gets its own subfolder, so a later drag never overwrites a file an app is still reading.
	static func write(_ png: Data) -> URL? {
		let directory = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
		let url = directory.appendingPathComponent(FileName.screenshot())
		do {
			try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
			try png.write(to: url)
			return url
		}
		catch {
			Log.write("drag file not written: \(error.localizedDescription)")
			return nil
		}
	}

	static func clear() {
		try? FileManager.default.removeItem(at: folder)
	}
}

/// Reads the text in an image on this Mac, with the Vision framework. Nothing leaves the machine.
enum TextReader {
	/// Calls back on the main queue with the lines found, top to bottom, or nil when reading failed.
	static func read(_ image: CGImage, completion: @escaping ([String]?) -> Void) {
		DispatchQueue.global(qos: .userInitiated).async {
			let request = VNRecognizeTextRequest()
			request.recognitionLevel = .accurate
			request.usesLanguageCorrection = true
			request.automaticallyDetectsLanguage = true
			var lines: [String]?
			do {
				try VNImageRequestHandler(cgImage: image).perform([request])
				lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
			}
			catch {
				Log.write("text reading failed: \(error.localizedDescription)")
			}
			DispatchQueue.main.async {
				completion(lines)
			}
		}
	}
}
