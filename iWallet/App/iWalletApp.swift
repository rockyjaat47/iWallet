import CoreSpotlight
import SwiftData
import SwiftUI

@main
@MainActor
struct iWalletApp: App {
    @UIApplicationDelegateAdaptor(WalletPrivacyDelegate.self) private var privacyDelegate
    @AppStorage("wallet.appearance") private var appearance = WalletAppearance.dark
    @State private var security = WalletSecurity(testing: WalletConfiguration.testing)
    @State private var container: ModelContainer?
    @State private var cloudActive = false
    @State private var cloudFallback = false
    @State private var loadFailed = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    WalletRootView(cloudActive: cloudActive, cloudFallback: cloudFallback)
                        .modelContainer(container)
                } else if loadFailed {
                    ContentUnavailableView {
                        Label("Unable to Open iWallet", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("The wallet store could not be opened. Existing files are kept intact.")
                    } actions: {
                        Button("Try Again", action: prepareStore).buttonStyle(.borderedProminent)
                    }
                } else {
                    ProgressView("Opening iWallet")
                }
            }
            .background { WalletBackdrop() }
            .environment(security)
            .preferredColorScheme(colorScheme)
            .task {
                if container == nil && !loadFailed { prepareStore() }
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }

    private func prepareStore() {
        let shouldSync = !WalletConfiguration.testing
            && UserDefaults.standard.bool(forKey: WalletConfiguration.cloudPreferenceKey)
            && WalletConfiguration.cloudContainer != nil
        loadFailed = false
        do {
            container = try WalletConfiguration.makeContainer(cloud: shouldSync, inMemory: WalletConfiguration.testing)
            cloudActive = shouldSync
            cloudFallback = false
        } catch {
            cloudActive = false
            cloudFallback = shouldSync
            if shouldSync {
                container = try? WalletConfiguration.makeContainer(cloud: false)
            }
            loadFailed = container == nil
        }
        WalletConfiguration.activeContainer = container
        WalletStore.synchronizeSecrets = cloudActive
        if cloudActive, let container {
            try? WalletStore.synchronizeExistingSecrets(in: container.mainContext)
        }
    }
}

struct WalletRootView: View {
    let cloudActive: Bool
    let cloudFallback: Bool
    @Environment(WalletSecurity.self) private var security
    @Environment(\.scenePhase) private var scenePhase
    @State private var destination: WalletDestination?
    @State private var requestedCardID: UUID?
    @State private var attemptedInitialUnlock = false
    @State private var showReceiptOnOpen = false
    @AppStorage(ExpenseReminder.openReceiptKey) private var receiptRequested = false

    var body: some View {
        ZStack {
            if security.isLocked {
                lockScreen
            } else {
                WalletHomeView(
                    requestedCardID: requestedCardID,
                    onRequestHandled: { requestedCardID = nil }
                ) { route in
                    showReceiptOnOpen = false
                    destination = route
                }
                .sheet(item: $destination, onDismiss: { showReceiptOnOpen = false }) { sheet in
                    switch sheet {
                    case .orders: OrdersView()
                    case .spending:
                        SpendingView(
                            showReceiptOnOpen: showReceiptOnOpen,
                            onReceiptOpened: { showReceiptOnOpen = false }
                        )
                    case .recurring: PreAuthorisedPaymentsView()
                    case .autofill: AutoFillView()
                    case .notifications: NotificationPreferencesView()
                    case .settings: WalletSettingsView(cloudActive: cloudActive, cloudFallback: cloudFallback)
                    }
                }
            }
        }
        .background {
            if !WalletConfiguration.testing {
                ZStack {
                    ReminderBridge()
                    WalletDiscoveryBridge()
                }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active && !attemptedInitialUnlock {
                attemptedInitialUnlock = true
                Task { await security.unlock() }
            }
            if phase == .background {
                if security.isEnabled { destination = nil }
                security.enteredBackground()
            }
        }
        .onChange(of: receiptRequested, initial: true) { _, _ in presentRequestedReceipt() }
        .onChange(of: security.isLocked) { _, isLocked in
            if !isLocked { presentRequestedReceipt() }
        }
        .onOpenURL { url in
            guard url.scheme == "iwallet" else { return }
            if url.host == nil || url.host?.isEmpty == true {
                destination = .settings
            } else if url.host == "spending" {
                if url.lastPathComponent == "receipt" {
                    receiptRequested = true
                } else {
                    destination = .spending
                }
            } else if url.host == "card", let id = UUID(uuidString: url.lastPathComponent) {
                destination = nil
                requestedCardID = id
            }
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                  let id = UUID(uuidString: identifier) else { return }
            destination = nil
            requestedCardID = id
        }
        .alert("iWallet Lock", isPresented: Binding(
            get: { security.errorMessage != nil && destination != .settings },
            set: { if !$0 { security.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { security.errorMessage = nil }
        } message: {
            Text(security.errorMessage ?? "")
        }
    }

    private func presentRequestedReceipt() {
        guard receiptRequested && !security.isLocked else { return }
        showReceiptOnOpen = true
        destination = .spending
        receiptRequested = false
    }

    private var lockScreen: some View {
        ScrollView {
            lockPanel
                .frame(maxWidth: 460)
                .padding(.horizontal, 24)
                .padding(.vertical, 36)
                .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .background { WalletBackdrop() }
    }

    private var lockPanel: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.shield")
                .font(.system(size: 46, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .frame(width: 88, height: 88)
                .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 28)))
                .accessibilityHidden(true)
            Text("iWallet Is Locked")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Authenticate to open your wallet.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if security.canUseDeviceAuthentication || !security.hasPIN {
                Button {
                    Task { await security.unlockWithDeviceAuthentication() }
                } label: {
                    Label("Unlock with Device", systemImage: "lock.open")
                }
                .buttonStyle(WalletGlassButtonStyle())
                .disabled(security.authenticating)
            }
            if security.hasPIN {
                Button {
                    Task { await security.unlockWithPIN() }
                } label: {
                    Label("Enter App PIN", systemImage: "number")
                }
                .buttonStyle(WalletGlassButtonStyle())
                .disabled(security.authenticating)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}
