import CoreLocation
import Foundation

struct Station: Codable, Hashable {
    let id: String
    let name: String
    let state: String?
    let lat: Double
    let lng: Double
    let type: String? // "R" = harmonic reference, "S" = subordinate

    var location: CLLocation { CLLocation(latitude: lat, longitude: lng) }
    var displayName: String {
        if let state, !state.isEmpty { return "\(name), \(state)" }
        return name
    }
}

struct TidePoint: Identifiable, Hashable {
    let date: Date
    let height: Double // feet, MLLW
    var id: Date { date }
}

struct TideExtreme: Identifiable, Hashable {
    let date: Date
    let height: Double // feet, MLLW
    let isHigh: Bool
    var id: Date { date }
}
