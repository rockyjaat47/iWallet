import Foundation
import UserNotifications

@MainActor
enum ExpenseReminder {
    static let preferenceKey = "wallet.spending.dailyReminder"
    static let openReceiptKey = "wallet.spending.openReceipt"
    static let identifier = "wallet.spending.dailyReceipt"

    static func setEnabled(_ enabled: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        if !enabled {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
            return false
        }

        do {
            let status = await center.notificationSettings().authorizationStatus
            switch status {
            case .notDetermined:
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
            case .authorized, .provisional, .ephemeral:
                break
            default:
                return false
            }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "Daily spending receipt")
            content.body = String(localized: "Open iWallet to review today’s expenses.")
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: 21, minute: 0), repeats: true
            )
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }
}
