import AppKit
import WebKit

/// Everything lives in ~/Library/Application Support/PierVis/visibility/:
///   readings.jsonl      one line per automatic reading
///   observations.jsonl  one line per manual observation, with the frame it refers to
///   frames/             JPEGs of the frames that were labelled
enum VisibilityLog {
    static var directory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PierVis/visibility", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("frames"), withIntermediateDirectories: true)
        return dir
    }
    private static var readings: URL { directory.appendingPathComponent("readings.jsonl") }
    private static var observations: URL { directory.appendingPathComponent("observations.jsonl") }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static func appendLine<T: Encodable>(_ value: T, to url: URL) {
        guard var data = try? encoder.encode(value) else { return }
        data.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func append(reading e: VisibilityEstimator.Estimate) {
        appendLine(e, to: readings)
    }

    struct Observation: Codable {
        var date: Date
        var observedMeters: Double
        var estimatedMeters: Double?
        var hue: Double
        var saturation: Double
        var luma: Double
        var blueness: Double
        var frame: String
    }

    static func append(observation meters: Double, frame: CGImage, metrics m: FrameMetrics,
                       estimate: VisibilityEstimator.Estimate?) {
        let now = Date()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let name = "frames/\(f.string(from: now)).jpg"
        if let jpg = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) {
            try? jpg.write(to: directory.appendingPathComponent(name))
        }
        appendLine(Observation(date: now, observedMeters: meters,
                               estimatedMeters: estimate?.status == .ok ? estimate?.meters : nil,
                               hue: m.hue, saturation: m.saturation, luma: m.meanLuma, blueness: m.blueness,
                               frame: name), to: observations)
    }

    static func observationCount() -> Int {
        guard let s = try? String(contentsOf: observations, encoding: .utf8) else { return 0 }
        return s.split(separator: "\n").count
    }

    static func lastEstimate() -> VisibilityEstimator.Estimate? {
        guard let s = try? String(contentsOf: readings, encoding: .utf8),
              let line = s.split(separator: "\n").last else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(VisibilityEstimator.Estimate.self, from: Data(line.utf8))
    }
}
