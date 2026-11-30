import AppKit
import Vision

/// Image features used by the learned visibility model.
enum VisibilityModel {
    /// The region analysed, defined on the camera's full 16:9 frame so live player
    /// snapshots (full frame, logos along the bottom) and screenshots that were
    /// already cut short at the bottom cover the same part of the scene: from 3%
    /// to 80% of the frame's height (below that are sponsor logos and controls).
    static func crop(_ image: CGImage) -> CGImage {
        let w = Double(image.width), h = Double(image.height)
        let frameH = w * 9 / 16
        let top = 0.03 * frameH
        let bottom = min(0.80 * frameH, h)
        guard bottom - top > 20 else { return image }
        // CGImage cropping uses top-left origin rows.
        return image.cropping(to: CGRect(x: 0, y: top, width: w, height: bottom - top)) ?? image
    }

    /// Apple Vision's general-purpose image embedding (768 floats on macOS 14+).
    static func featurePrint(_ image: CGImage) -> [Float]? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: crop(image), options: [:])
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.first as? VNFeaturePrintObservation,
              obs.elementType == .float else { return nil }
        return obs.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// Visibility in feet predicted by the trained ridge model, or nil when no model
    /// has been trained (see tools/train_visibility.sh).
    static func predictFeet(_ image: CGImage) -> Double? {
        let w = VisibilityModelWeights.self
        guard !w.weights.isEmpty, let fp = featurePrint(image), fp.count == w.weights.count else { return nil }
        var sum = w.bias
        for i in fp.indices { sum += (fp[i] - w.mean[i]) / w.scale[i] * w.weights[i] }
        return Double(min(max(sum, 0), 45))
    }
}
