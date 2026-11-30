import AppKit
import CoreLocation
import MapKit
import SwiftUI

/// One radar frame as map tiles. Above RainViewer's max zoom (7) it serves the
/// matching part of the zoom-7 tile, scaled up.
final class RadarTileOverlay: MKTileOverlay, @unchecked Sendable {
    static let sourceMaxZ = 7
    let frame: RadarStore.Frame
    private static let cache = NSCache<NSString, NSData>()

    init(frame: RadarStore.Frame) {
        self.frame = frame
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 1
        maximumZ = 14
    }

    private func sourceTile(x: Int, y: Int, z: Int) async -> Data? {
        let key = "\(frame.path)/\(z)/\(x)/\(y)" as NSString
        if let d = Self.cache.object(forKey: key) { return d as Data }
        guard let url = URL(string: "\(frame.host)\(frame.path)/256/\(z)/\(x)/\(y)/2/1_1.png"),
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        Self.cache.setObject(data as NSData, forKey: key)
        return data
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let (x, y, z) = (path.x, path.y, path.z)
        Task {
            // Always hand back an image: a nil tile makes MapKit blank the whole map.
            guard z > Self.sourceMaxZ else {
                result(await sourceTile(x: x, y: y, z: z) ?? Self.emptyTile, nil)
                return
            }
            let dz = z - Self.sourceMaxZ
            let n = 1 << dz
            guard let data = await sourceTile(x: x >> dz, y: y >> dz, z: Self.sourceMaxZ),
                  let src = NSBitmapImageRep(data: data)?.cgImage else { result(Self.emptyTile, nil); return }
            let sub = Double(src.width) / Double(n)
            let crop = CGRect(x: Double(x % n) * sub, y: Double(y % n) * sub, width: sub, height: sub)
            result(Self.upscale(src, crop: crop) ?? Self.emptyTile, nil)
        }
    }

    private static let emptyTile: Data = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.setColor(.clear, atX: 0, y: 0)
        return rep.representation(using: .png, properties: [:])!
    }()

    private static func upscale(_ src: CGImage, crop: CGRect) -> Data? {
        guard let part = src.cropping(to: crop.integral),
              let ctx = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: 256, height: 256))
        guard let out = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])
    }
}
