import SwiftUI

struct WalletPINSettings: View {
    @Environment(WalletSecurity.self) private var security
    @State private var editingPIN = false
    @State private var confirmRemoval = false

    var body: some View {
        Section {
            Button {
                editingPIN = true
            } label: {
                Label(security.hasPIN ? "Change App PIN" : "Set App PIN", systemImage: "number")
            }
            .accessibilityIdentifier("settings.pin.configure")

            if security.hasPIN {
                Button("Remove App PIN", role: .destructive) { confirmRemoval = true }
                    .accessibilityIdentifier("settings.pin.remove")
            }
        } header: {
            Text("App PIN")
        } footer: {
            Text("Use a six-digit PIN to unlock iWallet and view protected card details.")
        }
        .disabled(security.authenticating)
        .sheet(isPresented: $editingPIN) {
            WalletPINEditor(changing: security.hasPIN)
        }
        .confirmationDialog("Remove App PIN?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Remove App PIN", role: .destructive) {
                Task {
                    do {
                        try await security.removePIN()
                    } catch {
                        if !Task.isCancelled { security.errorMessage = error.localizedDescription }
                    }
                }
            }
        }
    }
}

private struct WalletPINEditor: View {
    let changing: Bool
    @Environment(WalletSecurity.self) private var security
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("New six-digit PIN", text: $pin)
                        .walletPINInput()
                        .onChange(of: pin) { _, value in pin = WalletPINStore.normalizedInput(value) }
                        .accessibilityIdentifier("settings.pin.new")
                    SecureField("Confirm PIN", text: $confirmation)
                        .walletPINInput()
                        .onChange(of: confirmation) { _, value in confirmation = WalletPINStore.normalizedInput(value) }
                        .accessibilityIdentifier("settings.pin.confirm")
                } footer: {
                    if !confirmation.isEmpty && confirmation != pin {
                        Text("Your PINs must match.").foregroundStyle(.secondary)
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(changing ? "Change App PIN" : "Set App PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(saving || !WalletPINStore.isValid(pin) || pin != confirmation)
                        .accessibilityIdentifier("settings.pin.save")
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        error = nil
        let candidate = pin
        Task {
            defer { saving = false }
            do {
                try await security.setPIN(candidate)
                pin = ""
                confirmation = ""
                dismiss()
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

private extension View {
    func walletPINInput() -> some View {
        keyboardType(.numberPad)
            .textContentType(nil)
            .privacySensitive()
    }
}
