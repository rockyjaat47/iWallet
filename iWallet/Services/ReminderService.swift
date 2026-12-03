import Foundation
import OSLog
import SwiftData
import SwiftUI
import UserNotifications

enum ReminderPreferences {
    static let orders = "wallet.notifications.orders"
    static let spending = "wallet.notifications.spending"
    static let payments = "wallet.notifications.preAuthorisedPayments"
    static let updates = "wallet.notifications.updates"
    static let offers = "wallet.notifications.offers"
    static let expiry = "wallet.notifications.expiry"
}

struct WalletReminder: Hashable {
    enum Kind: Hashable {
        case expiry(days: Int)
        case payment

        var title: String {
            switch self {
            case .expiry: String(localized: "Card Expiry")
            case .payment: String(localized: "Scheduled Payment")
            }
        }

        var message: String {
            switch self {
            case let .expiry(days): String(localized: "A saved iWallet card expires in \(days) days.")
            case .payment: String(localized: "A scheduled payment is due tomorrow.")
            }
        }
    }

    let id: String
    let date: Date
    let kind: Kind
}

@MainActor
final class ReminderService {
    static let shared = ReminderService()
    private static let identifierPrefix = "iWallet.localReminder."
    private let center = UNUserNotificationCenter.current()
    private let logger = Logger(subsystem: "iWallet", category: "Reminders")

    private var latestPlans = [WalletReminder]()
    private var queuedPlans: [WalletReminder]?
    private var applying = false
    private var requesting = false

    private init() {}

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    @discardableResult
    func requestAuthorizationIfNeeded() async -> UNAuthorizationStatus {
        let initial = await authorizationStatus()
        guard initial == .notDetermined, !requesting else { return initial }
        requesting = true
        defer { requesting = false }
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("Notification permission request failed.")
        }
        let status = await authorizationStatus()
        await refresh(latestPlans)
        return status
    }

    func refresh(_ plans: [WalletReminder]) async {
        latestPlans = plans
        queuedPlans = plans
        guard !applying else { return }
        applying = true
        defer { applying = false }
        while let plansToApply = queuedPlans {
            queuedPlans = nil
            await apply(plansToApply)
        }
    }

    private func apply(_ plans: [WalletReminder]) async {
        let authorization = await authorizationStatus()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.filter { $0.identifier.hasPrefix(Self.identifierPrefix) }
        let available = max(0, 64 - (pending.count - ours.count))
        let allowed = authorization == .authorized || authorization == .provisional || authorization == .ephemeral
        let wanted = allowed ? Array(plans.filter { $0.date > .now }.prefix(available)) : []
        let wantedIDs = Set(wanted.map(\.id))
        let obsolete = ours.map(\.identifier).filter { !wantedIDs.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }

        let existing = Dictionary(ours.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for plan in wanted {
            let dateComponents = Calendar.current.dateComponents([.calendar, .era, .year, .month, .day, .hour, .minute],
                                                                 from: plan.date)
            let old = existing[plan.id]
            let oldDate = (old?.trigger as? UNCalendarNotificationTrigger)?.dateComponents
            guard oldDate != dateComponents || old?.content.body != plan.kind.message else { continue }
            let content = UNMutableNotificationContent()
            content.title = plan.kind.title
            content.body = plan.kind.message
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: plan.id, content: content, trigger: trigger))
            } catch {
                logger.error("Couldn’t schedule a local reminder.")
            }
        }
    }

    static func plans(cards: [WalletCard], payments: [RecurringPayment], expiryEnabled: Bool,
                      paymentsEnabled: Bool, now: Date = .now, calendar: Calendar = .current) -> [WalletReminder] {
        var reminders: [WalletReminder] = []
        if expiryEnabled {
            for card in cards {
                guard let expiry = card.expiryDate else { continue }
                for days in [30, 7] {
                    guard let day = calendar.date(byAdding: .day, value: -days, to: expiry),
                          let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day),
                          date > now else { continue }
                    reminders.append(WalletReminder(id: "\(identifierPrefix)expiry.\(card.id).\(days)",
                                                    date: date, kind: .expiry(days: days)))
                }
            }
        }
        if paymentsEnabled {
            for payment in payments {
                let occurrences = upcoming(for: payment, count: 5, now: now, calendar: calendar)
                for due in occurrences {
                    guard let priorDay = calendar.date(byAdding: .day, value: -1, to: due),
                          let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: priorDay),
                          date > now else { continue }
                    let dateID = Int(due.timeIntervalSince1970)
                    reminders.append(WalletReminder(id: "\(identifierPrefix)payment.\(payment.id).\(dateID)",
                                                    date: date, kind: .payment))
                }
            }
        }
        return reminders.sorted {
            if $0.date == $1.date { return $0.id < $1.id }
            return $0.date < $1.date
        }
    }

    static func nextDueDate(for payment: RecurringPayment, now: Date = .now) -> Date? {
        upcoming(for: payment, count: 1, now: now, calendar: .current).first
    }

    private static func upcoming(for payment: RecurringPayment, count: Int, now: Date, calendar: Calendar) -> [Date] {
        let anchor = calendar.startOfDay(for: payment.nextDate)
        let today = calendar.startOfDay(for: now)
        let interval: (component: Calendar.Component, step: Int)
        switch payment.cadence {
        case .weekly: interval = (.day, 7)
        case .monthly: interval = (.month, 1)
        case .quarterly: interval = (.month, 3)
        case .yearly: interval = (.year, 1)
        }
        let elapsed = calendar.dateComponents([interval.component], from: anchor, to: today)
            .value(for: interval.component) ?? 0
        let firstIndex = max(0, elapsed / interval.step)

        // Each occurrence uses the original date so months with fewer days do not shift the series.
        return (firstIndex...(firstIndex + count)).compactMap { index in
            calendar.date(byAdding: interval.component, value: index * interval.step, to: anchor)
        }.filter { $0 >= today }.prefix(count).map { $0 }
    }
}

@MainActor
struct ReminderBridge: View {
    @Environment(\.scenePhase) private var scenePhase
    @Query private var cards: [WalletCard]
    @Query private var payments: [RecurringPayment]
    @AppStorage(ReminderPreferences.expiry) private var expiryEnabled = true
    @AppStorage(ReminderPreferences.payments) private var paymentsEnabled = true

    var body: some View {
        let reminders = ReminderService.plans(cards: cards, payments: payments,
                                              expiryEnabled: expiryEnabled, paymentsEnabled: paymentsEnabled)
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: reminders) { await ReminderService.shared.refresh(reminders) }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                let current = ReminderService.plans(cards: cards, payments: payments,
                                                    expiryEnabled: expiryEnabled, paymentsEnabled: paymentsEnabled)
                Task { await ReminderService.shared.refresh(current) }
            }
    }
}
