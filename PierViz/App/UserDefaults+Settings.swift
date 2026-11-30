import AppKit
import Combine
import SwiftUI

extension UserDefaults {
    @objc dynamic var unitsMetric: Bool { bool(forKey: "unitsMetric") }
    @objc dynamic var selectedTab: String? { string(forKey: "selectedTab") }
}
