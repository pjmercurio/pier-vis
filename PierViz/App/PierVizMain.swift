import AppKit
import Combine
import SwiftUI

@main
@MainActor
enum PierVizMain {
    static func main() {
        migrateSupportFolder()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // menubar only, no Dock icon
        app.run()
    }

    /// The app was renamed from PierViz to PierVis: carry the old
    /// Application Support folder (station caches, visibility log) over once.
    private static func migrateSupportFolder() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent("PierViz", isDirectory: true)
        let new = base.appendingPathComponent("PierVis", isDirectory: true)
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        try? fm.moveItem(at: old, to: new)
    }
}
