import SwiftUI
import UIKit
import UserNotifications

@MainActor
struct NotificationPreferencesView: View {
    let showClose: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ReminderPreferences.orders) private var orderAlerts = true
    @AppStorage(ReminderPreferences.spending) private var spendingAlerts = true
    @AppStorage(ReminderPreferences.payments) private var paymentAlerts = true
    @AppStorage(ReminderPreferences.updates) private var updateAlerts = true
    @AppStorage(ReminderPreferences.offers) private var offerAlerts = false
    @AppStorage(ReminderPreferences.expiry) private var expiryAlerts = true
    @State private var authorization = UNAuthorizationStatus.notDetermined

    init(showClose: Bool = true) {
        self.showClose = showClose
    }

    var body: some View {
        if showClose {
            NavigationStack {
                preferences
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) { WalletMenuClose { dismiss() } }
                    }
            }
        } else {
            preferences
        }
    }

    private var preferences: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if authorization == .notDetermined {
                    permissionAction(
                        "Enable Notifications",
                        explanation: "Allow iWallet to send reminders for cards and scheduled payments."
                    ) {
                        Task { await requestAuthorization() }
                    }
                } else if authorization == .denied {
                    permissionAction(
                        "Open System Settings",
                        explanation: "Notifications for iWallet are turned off in system settings."
                    ) {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Preferences")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .accessibilityAddTraits(.isHeader)

                    VStack(spacing: 0) {
                        preference("Orders", icon: "shippingbox", isOn: $orderAlerts)
                        preferenceDivider
                        preference("Spending Insights", icon: "chart.bar", isOn: $spendingAlerts)
                        preferenceDivider
                        preference("Pre-Authorised Payments", icon: "calendar.badge.clock", isOn: $paymentAlerts)
                        preferenceDivider
                        preference("New Features & Updates", icon: "sparkles", isOn: $updateAlerts)
                        preferenceDivider
                        preference("Offers & Promotions", icon: "tag", isOn: $offerAlerts)
                    }
                    .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 25)))
                }

                VStack(alignment: .leading, spacing: 9) {
                    preference("Card Expiry", icon: "calendar", isOn: $expiryAlerts)
                        .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 25)))
                    Text("Receive an expiry reminder 30 days and 7 days before a saved card expires.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 24)
        }
        .modifier(WalletMenuCanvas(maxWidth: 580))
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            authorization = await ReminderService.shared.authorizationStatus()
        }
    }

    private var preferenceDivider: some View {
        Divider()
            .padding(.leading, dynamicType.isAccessibilitySize ? 15 : 65)
            .padding(.trailing, 14)
            .accessibilityHidden(true)
    }

    private func preference(_ title: LocalizedStringKey, icon: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: requestingPermission(isOn)) {
            HStack(spacing: 11) {
                if !dynamicType.isAccessibilitySize {
                    WalletMenuSymbol(icon: icon)
                }
                Text(title)
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .frame(minHeight: 60)
    }

    private func permissionAction(
        _ title: LocalizedStringKey,
        explanation: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Button(action: action) {
                Label(title, systemImage: "bell")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(WalletGlassButtonStyle())
            Text(explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 5)
    }

    private func requestingPermission(_ preference: Binding<Bool>) -> Binding<Bool> {
        Binding {
            preference.wrappedValue
        } set: { enabled in
            preference.wrappedValue = enabled
            if enabled { Task { await requestAuthorization() } }
        }
    }

    private func requestAuthorization() async {
        authorization = await ReminderService.shared.requestAuthorizationIfNeeded()
    }
}
