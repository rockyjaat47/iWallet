import SwiftUI
import UIKit

@MainActor
struct ExpenseReminderSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(ExpenseReminder.preferenceKey) private var reminderEnabled = false
    @AppStorage(ExpenseAutomation.preferenceKey) private var automationEnabled = false
    @State private var updatingReminder = false
    @State private var reminderDenied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Evening Receipt Reminder", isOn: Binding(
                        get: { reminderEnabled },
                        set: updateReminder
                    ))
                    .disabled(updatingReminder)
                } footer: {
                    Text("Get a local reminder at 9:00 PM to review today’s expenses and share a receipt.")
                }

                Section {
                    Toggle("Allow Shortcuts to Record Expenses", isOn: $automationEnabled)
                    Text("Add \"Record iWallet Expense\" in Shortcuts and provide the merchant, amount, and currency. Turn it off here to stop new records from this action.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Shortcuts")
                } footer: {
                    Text("You can also paste a transaction alert in Spending and review its details before you save it.")
                }
            }
            .scrollContentBackground(.hidden)
            .background { WalletBackdrop() }
            .navigationTitle("Spending Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { WalletMenuClose { dismiss() } }
            }
            .alert("Couldn’t Enable Reminder", isPresented: $reminderDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check that notifications are allowed for iWallet in Settings, then try again.")
            }
        }
    }

    private func updateReminder(_ enabled: Bool) {
        updatingReminder = true
        Task {
            let active = await ExpenseReminder.setEnabled(enabled)
            reminderEnabled = active
            updatingReminder = false
            reminderDenied = enabled && !active
        }
    }
}
