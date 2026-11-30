import CoreLocation
import Foundation

enum Units {
    case feet, meters
    static var current: Units { UserDefaults.standard.bool(forKey: "unitsMetric") ? .meters : .feet }

    func convert(_ feet: Double) -> Double { self == .feet ? feet : feet * 0.3048 }
    var suffix: String { self == .feet ? "ft" : "m" }
    func format(_ feet: Double, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f %@", convert(feet), suffix)
    }
}

extension Units {
    var isMetric: Bool { self == .meters }
    func temp(_ c: Double) -> String { "\(Int((isMetric ? c : c * 9 / 5 + 32).rounded()))°" }
    func speed(_ kmh: Double) -> String { isMetric ? "\(Int(kmh.rounded())) km/h" : "\(Int((kmh / 1.609344).rounded())) mph" }
    func pressure(_ hPa: Double) -> String { isMetric ? "\(Int(hPa.rounded())) hPa" : String(format: "%.2f inHg", hPa * 0.0295300) }
    func distance(_ m: Double) -> String {
        isMetric ? "\(Int((m / 1000).rounded())) km" : "\(Int((m / 1609.344).rounded())) mi"
    }
}
