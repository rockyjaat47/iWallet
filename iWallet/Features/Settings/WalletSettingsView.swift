import CloudKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct WalletSettingsView: View {
    let cloudActive: Bool
    let cloudFallback: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(WalletSecurity.self) private var security

    @AppStorage("wallet.appearance") private var appearance = WalletAppearance.dark
    @AppStorage(WalletConfiguration.cloudPreferenceKey) private var syncEnabled = false
    @AppStorage(FavoriteWidgetPublisher.preferenceKey) private var widgetEnabled = false
    @AppStorage(WalletDiscoveryBridge.spotlightPreferenceKey) private var spotlightEnabled = true

    @State private var checkingCloud = false
    @State private var showingImporter = false
    @State private var backupAction: BackupAction?
    @State private var backupURL: URL?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        ForEach(WalletAppearance.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                }
                Section {
                    Toggle("Require Face ID, Touch ID or Passcode", isOn: Binding(
                        get: { security.deviceAuthenticationEnabled },
                        set: { enabled in Task { await security.setEnabled(enabled) } }
                    ))
                    .disabled(security.authenticating)
                } header: {
                    Text("Security")
                } footer: {
                    Text("Use Face ID, Touch ID or your device passcode to open iWallet and protected card details.")
                }
                WalletPINSettings()
                Section("Notifications") {
                    NavigationLink("Notification Preferences") {
                        NotificationPreferencesView(showClose: false)
                    }
                }
                Section {
                    Toggle("iCloud Sync", isOn: Binding(get: { syncEnabled }, set: changeSync))
                        .disabled(WalletConfiguration.cloudContainer == nil || checkingCloud)
                    Toggle("Show Favorite Barcode in Widget", isOn: $widgetEnabled)
                        .disabled(security.isEnabled || WalletConfiguration.appGroup == nil)
                    Toggle("Find Card Titles in Spotlight", isOn: $spotlightEnabled)
                } header: {
                    Text("iCloud & System Features")
                } footer: {
                    systemStatus
                }
                Section {
                    Button("Create Encrypted Backup") { backupAction = .export }
                    if let backupURL {
                        ShareLink(item: backupURL) {
                            Label("Share Encrypted Backup", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("Import Encrypted Backup") { showingImporter = true }
                } header: {
                    Text("Backups")
                } footer: {
                    Text("Backups use a password and include your cards, expenses, images, orders, and recurring payments. Keep the password somewhere safe.")
                }
                Section("About") {
                    LabeledContent {
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0")
                    } label: {
                        Label("iWallet Version", systemImage: "wallet.pass")
                    }
                }
                developerSection
            }
            .scrollContentBackground(.hidden)
            .background { WalletBackdrop() }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .buttonStyle(WalletGlassButtonStyle())
                }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.walletBackup]) { result in
                switch result {
                case .success(let url): backupAction = .importFile(url)
                case .failure(let error): message = error.localizedDescription
                }
            }
            .sheet(item: $backupAction) { action in
                BackupPasswordView(action: action) { password in
                    try await performBackup(action, password: password)
                }
            }
            .alert("Settings", isPresented: Binding(
                get: { message != nil || security.errorMessage != nil },
                set: { if !$0 { clearMessage() } }
            )) {
                Button("OK", role: .cancel, action: clearMessage)
            } message: {
                Text(message ?? security.errorMessage ?? "")
            }
        }
    }

    private var developerSection: some View {
        Section("Developer") {
            LabeledContent {
                Text(WalletDeveloper.name)
            } label: {
                Label("Made By", systemImage: "person.crop.circle")
            }
            if let number = WalletDeveloper.whatsAppNumber,
               let url = WalletDeveloper.whatsAppURL {
                Link(destination: url) {
                    LabeledContent {
                        Text(number)
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("WhatsApp Support", systemImage: "message")
                    }
                }
                .accessibilityIdentifier("settings.developer.whatsapp")
            }
            if let url = WalletDeveloper.instagramURL {
                Link(destination: url) {
                    LabeledContent {
                        Text("@\(WalletDeveloper.instagramHandle)")
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("Instagram", systemImage: "camera")
                    }
                }
                .accessibilityIdentifier("settings.developer.instagram")
            }
        }
    }

    @ViewBuilder private var systemStatus: some View {
        if WalletConfiguration.cloudContainer == nil {
            Text("This build needs the iCloud capability to enable sync.")
        } else if cloudFallback && syncEnabled {
            Text("iCloud sync could not start. The local wallet is available.")
        } else if syncEnabled != cloudActive {
            Text("Quit and reopen iWallet to apply the sync change.")
        } else if cloudActive {
            Text("iCloud sync is enabled. Original card photos stay on this device and are included in encrypted backups.")
        }
        if WalletConfiguration.appGroup == nil {
            Text("This build needs the App Groups capability to share a favorite barcode with the widget.")
        } else if security.isEnabled {
            Text("The widget can display a barcode when iWallet lock is off.")
        } else {
            Text("Anyone who can see your widget can use its barcode. Mark a barcode card as a favorite to display it.")
        }
    }

    private func clearMessage() {
        message = nil
        security.errorMessage = nil
    }

    private func changeSync(_ enabled: Bool) {
        guard enabled else {
            syncEnabled = false
            return
        }
        guard let identifier = WalletConfiguration.cloudContainer else { return }
        checkingCloud = true
        Task {
            defer { checkingCloud = false }
            do {
                if try await CKContainer(identifier: identifier).accountStatus() == .available {
                    syncEnabled = true
                } else {
                    message = String(localized: "Sign in to iCloud in Settings to enable sync.")
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func performBackup(_ action: BackupAction, password: String) async throws {
        guard await security.authorizeReveal() else { throw BackupUIError.authenticationRequired }
        switch action {
        case .export:
            let data = try BackupService.export(from: modelContext, password: password)
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("iWalletExports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("iWallet-\(UUID().uuidString).iwalletbackup")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            if let backupURL { try? FileManager.default.removeItem(at: backupURL) }
            backupURL = url
        case .importFile(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= BackupService.maximumSize else { throw BackupUIError.fileTooLarge }
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let restored = try BackupService.importBackup(data, password: password, into: modelContext)
            message = restored == 0
                ? String(localized: "Your wallet already contains the records in this backup.")
                : String(localized: "Restored \(restored) wallet records.")
        }
    }
}

private enum WalletDeveloper {
    static let name = "Prabal Jat"
    static let instagramHandle = "rockyjaat111_"

    static var whatsAppNumber: String? {
        guard let configured = Bundle.main.object(forInfoDictionaryKey: "iWalletSupportWhatsApp") as? String else {
            return nil
        }
        let digits = configured.filter { $0.isASCII && $0.isNumber }
        guard (8...15).contains(digits.count) else { return nil }
        return "+\(digits)"
    }

    static var whatsAppURL: URL? {
        guard let whatsAppNumber else { return nil }
        return URL(string: "https://wa.me/\(whatsAppNumber.dropFirst())")
    }

    static var instagramURL: URL? {
        URL(string: "https://www.instagram.com/\(instagramHandle)/")
    }
}

private extension UTType {
    static let walletBackup = UTType(exportedAs: "com.iwallet.backup", conformingTo: .data)
}

private enum BackupAction: Identifiable {
    case export
    case importFile(URL)

    var id: String {
        switch self {
        case .export: "export"
        case .importFile(let url): url.absoluteString
        }
    }

    var exporting: Bool {
        if case .export = self { return true }
        return false
    }
}

private enum BackupUIError: LocalizedError {
    case authenticationRequired
    case fileTooLarge

    var errorDescription: String? {
        switch self {
        case .authenticationRequired: String(localized: "Authenticate to continue.")
        case .fileTooLarge: String(localized: "This iWallet backup file is larger than 128 MB.")
        }
    }
}

private struct BackupPasswordView: View {
    let action: BackupAction
    let perform: (String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""
    @State private var busy = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Backup Password", text: $password)
                        .textContentType(action.exporting ? .newPassword : .password)
                    if action.exporting {
                        SecureField("Confirm Password", text: $confirmation)
                            .textContentType(.newPassword)
                    }
                } header: {
                    EmptyView()
                } footer: {
                    if action.exporting {
                        Text("Use at least 12 characters. You’ll need this password to restore the backup.")
                    } else {
                        Text("Cards, orders, and payments are merged by their original IDs.")
                    }
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
                if busy { ProgressView() }
            }
            .scrollContentBackground(.hidden)
            .background { WalletBackdrop() }
            .navigationTitle(action.exporting ? Text("Create Backup") : Text("Import Backup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { submit() } label: {
                        Text(action.exporting ? "Create" : "Import")
                    }
                        .disabled(busy || password.isEmpty || (action.exporting && (password.count < BackupService.minimumPasswordLength || password != confirmation)))
                }
            }
            .interactiveDismissDisabled(busy)
        }
    }

    private func submit() {
        busy = true
        errorMessage = nil
        Task {
            defer { busy = false }
            do {
                try await perform(password)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
