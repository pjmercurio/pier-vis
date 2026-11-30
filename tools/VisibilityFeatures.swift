// Command-line feature extractor for visibility training.
// Usage: visibility-features <folder>  → JSON lines on stdout, one per image.
// The label is the leading number in the file name ("15 (3).png" → 15 ft).
import AppKit
import Vision

@main
struct VisibilityFeaturesCLI {
    static func main() throws {
        guard CommandLine.arguments.count > 1 else {
            FileHandle.standardError.write("usage: visibility-features <folder>\n".data(using: .utf8)!)
            exit(2)
        }
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for url in files {
            let name = url.lastPathComponent
            guard let label = Double(name.prefix { $0.isNumber || $0 == "." }),
                  let img = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let m = FrameMetrics(img) else {
                FileHandle.standardError.write("skip \(name)\n".data(using: .utf8)!)
                continue
            }
            let fp = VisibilityModel.featurePrint(img) ?? []
            let row: [String: Any] = ["file": name, "label_ft": label, "luma": m.meanLuma, "hue": m.hue,
                                      "saturation": m.saturation, "blueness": m.blueness,
                                      "colour_m": m.colourMeters, "fp": fp]
            let data = try JSONSerialization.data(withJSONObject: row)
            print(String(data: data, encoding: .utf8)!)
        }
    }
}
