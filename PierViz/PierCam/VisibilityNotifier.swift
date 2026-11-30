import Foundation
import UserNotifications

/// Sends a system notification when a background visibility reading reaches the
/// threshold chosen in the gear menu (Visibility Notification ▸ 20 / 25 / 30+ ft).
/// At most one notification per day, so a run of clear readings doesn't repeat it.
@MainActor
enum VisibilityNotifier {
    /// UserDefaults key: threshold in feet, 0 = off.
    static let thresholdKey = "visibilityAlertFeet"
    static let options: [(feet: Int, label: String)] = [(20, "20 feet"), (25, "25 feet"), (30, "30+ feet"), (0, "Off")]
    static let openCamAction = "openPierCam"

    private static let lastSentKey = "visibilityAlertLastSent"

    static var threshold: Int { UserDefaults.standard.integer(forKey: thresholdKey) }

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Called after every reading; only background readings can notify.
    static func check(_ e: VisibilityEstimator.Estimate) {
        let threshold = threshold
        guard threshold > 0, e.background, e.status == .ok else { return }
        let feet = Int((e.meters * 3.28084).rounded())   // same rounding as the menubar
        guard feet >= threshold else { return }

        let defaults = UserDefaults.standard
        if let last = defaults.object(forKey: lastSentKey) as? Date, Calendar.current.isDateInToday(last) { return }
        defaults.set(Date(), forKey: lastSentKey)

        let content = UNMutableNotificationContent()
        content.title = "Pier visibility ~\(feet) ft"
        content.body = "\(e.rating) at Scripps Pier · \(e.waterColor.capitalized) water. Click to open the Pier Cam."
        content.sound = .default
        content.userInfo = ["action": openCamAction]
        let request = UNNotificationRequest(identifier: "visibility-\(Int(e.date.timeIntervalSince1970))",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
