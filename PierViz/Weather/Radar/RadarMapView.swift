import AppKit
import CoreLocation
import MapKit
import SwiftUI

/// Interactive dark map with every radar frame added as an overlay; only the
/// selected frame is visible, so scrubbing and playback don't reload tiles.
struct RadarMapView: NSViewRepresentable {
    let center: CLLocationCoordinate2D
    let frames: [RadarStore.Frame]
    let index: Int
    let command: Command

    /// Map moves requested by the buttons over the map; `id` changes per press.
    struct Command: Equatable {
        enum Kind { case none, zoomIn, zoomOut, recenter }
        var id = 0
        var kind = Kind.none
        mutating func send(_ k: Kind) { id += 1; kind = k }
    }

    static let widthMeters: CLLocationDistance = 200_000

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.appearance = NSAppearance(named: .darkAqua)
        // The legacy properties, not MKStandardMapConfiguration: with that, adding
        // tile overlays leaves the base map blank.
        map.mapType = .mutedStandard
        map.pointOfInterestFilter = .excludingAll
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.showsZoomControls = false
        map.showsScale = false
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 8_000,
                                                        maxCenterCoordinateDistance: 3_000_000)
        let pin = MKPointAnnotation()
        pin.coordinate = center
        map.addAnnotation(pin)
        context.coordinator.pin = pin
        setRegion(map, animated: false)
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        if c.pin?.coordinate.latitude != center.latitude || c.pin?.coordinate.longitude != center.longitude {
            c.pin?.coordinate = center
            setRegion(map, animated: false)
        }
        if c.commandID != command.id {
            c.commandID = command.id
            switch command.kind {
            case .recenter: setRegion(map, animated: true)
            case .zoomIn, .zoomOut:
                var r = map.region
                let f = command.kind == .zoomIn ? 0.5 : 2.0
                r.span.latitudeDelta = min(r.span.latitudeDelta * f, 80)
                r.span.longitudeDelta = min(r.span.longitudeDelta * f, 160)
                map.setRegion(r, animated: true)
            case .none: break
            }
        }
        if c.overlays.map(\.frame) != frames {
            map.removeOverlays(c.overlays)
            c.renderers.removeAll()
            c.overlays = frames.map(RadarTileOverlay.init)
            map.addOverlays(c.overlays, level: .aboveRoads)
        }
        c.select(index)
    }

    private func setRegion(_ map: MKMapView, animated: Bool) {
        let size = map.bounds.size == .zero ? CGSize(width: 420, height: 222) : map.bounds.size
        let region = MKCoordinateRegion(center: center,
                                        latitudinalMeters: Self.widthMeters * size.height / size.width,
                                        longitudinalMeters: Self.widthMeters)
        map.setRegion(region, animated: animated)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var overlays: [RadarTileOverlay] = []
        var renderers: [String: MKTileOverlayRenderer] = [:]
        var pin: MKPointAnnotation?
        var commandID = 0
        private var selected: String?

        func select(_ index: Int) {
            selected = overlays.indices.contains(index) ? overlays[index].frame.id : nil
            for (id, r) in renderers {
                let a: CGFloat = id == selected ? 0.85 : 0
                if r.alpha != a { r.alpha = a; r.setNeedsDisplay() }
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let tiles = overlay as? RadarTileOverlay else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKTileOverlayRenderer(tileOverlay: tiles)
            r.alpha = tiles.frame.id == selected ? 0.85 : 0
            renderers[tiles.frame.id] = r
            return r
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let id = "here"
            let v = mapView.dequeueReusableAnnotationView(withIdentifier: id) ?? MKAnnotationView(annotation: annotation, reuseIdentifier: id)
            v.annotation = annotation
            v.image = Self.dot
            return v
        }

        /// You-are-here dot (the map starts centred on the weather location).
        private static let dot: NSImage = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            NSColor.systemBlue.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: rect).fill()
            let inner = NSBezierPath(ovalIn: NSRect(x: 5, y: 5, width: 12, height: 12))
            NSColor.white.setFill(); inner.fill()
            NSColor(red: 0.04, green: 0.52, blue: 1, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 7, y: 7, width: 8, height: 8)).fill()
            return true
        }
    }
}
