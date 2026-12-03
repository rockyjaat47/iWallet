import LocalAuthentication
import Observation
import SwiftUI
import UIKit
import UserNotifications

@MainActor
@Observable
final class WalletSecurity {
    static let preferenceKey = "wallet.security.enabled"
    private static let pinPresenceKey = "wallet.security.appPINPresent"

    private(set) var deviceAuthenticationEnabled: Bool
    private(set) var hasPIN: Bool
    private(set) var isLocked: Bool
    private(set) var privacyGeneration = 0
    var errorMessage: String?

    var isEnabled: Bool { deviceAuthenticationEnabled || hasPIN }
    var authenticating: Bool { activeOperation != nil }
    var canUseDeviceAuthentication: Bool { deviceAuthenticationEnabled && deviceOwnerAuthAvailable }

    @ObservationIgnored private let testing: Bool
    @ObservationIgnored private let pinStore: WalletPINStore
    @ObservationIgnored private let pinPrompt = WalletPINPrompt()
    @ObservationIgnored private var context: LAContext?
    private var activeOperation: UUID?

    private enum Method {
        case preferred, device, pin
    }

    private enum DeviceResult {
        case verified, unavailable, denied, cancelled
    }

    private struct Operation: Sendable {
        let id = UUID()
        let generation: Int
    }

    init(testing: Bool = false) {
        let defaults = UserDefaults.standard
        let configured = defaults.object(forKey: Self.preferenceKey) as? Bool
        let available = !testing && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        let deviceEnabled = !testing && (configured ?? available)
        let store = WalletPINStore(service: testing ? "app.iwallet.security.ui-testing" : "app.iwallet.security")
        let pinExists: Bool
        if testing {
            pinExists = false
        } else if let keychainPresence = try? store.exists() {
            pinExists = keychainPresence
            defaults.set(keychainPresence, forKey: Self.pinPresenceKey)
        } else {
            pinExists = defaults.bool(forKey: Self.pinPresenceKey)
        }
        self.testing = testing
        pinStore = store
        deviceAuthenticationEnabled = deviceEnabled
        hasPIN = pinExists
        isLocked = deviceEnabled || pinExists
        if !testing && configured == nil && available {
            defaults.set(true, forKey: Self.preferenceKey)
        }
    }

    func unlock() async {
        await unlock(using: .preferred)
    }

    func unlockWithDeviceAuthentication() async {
        guard deviceAuthenticationEnabled else { return }
        await unlock(using: .device)
    }

    func unlockWithPIN() async {
        await unlock(using: .pin)
    }

    func authorizeReveal() async -> Bool {
        guard !isLocked, !Task.isCancelled else { return false }
        guard isEnabled else { return true }
        guard let operation = begin() else { return false }
        defer { end(operation) }
        return await authenticate(using: .preferred, reason: String(localized: "Reveal protected information in iWallet."),
                                  operation: operation)
    }

    func setEnabled(_ enabled: Bool) async {
        guard enabled != deviceAuthenticationEnabled, !isLocked, let operation = begin() else { return }
        defer { end(operation) }

        if enabled && !deviceOwnerAuthAvailable {
            errorMessage = String(localized: "Set up a device passcode in Settings to use device authentication.")
            return
        }
        let method: Method = enabled ? (hasPIN ? .pin : .device) : .preferred
        let reason = enabled
            ? String(localized: "Turn on device authentication for iWallet.")
            : String(localized: "Turn off device authentication for iWallet.")
        guard await authenticate(using: method, reason: reason, operation: operation) else { return }

        deviceAuthenticationEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.preferenceKey)
        if enabled { protectWidget() }
    }

    func setPIN(_ pin: String) async throws {
        guard WalletPINStore.isValid(pin) else { throw WalletPINError.invalidLength }
        guard !isLocked, let operation = begin() else { throw WalletPINError.authorizationRequired }
        defer { end(operation) }

        let reason = hasPIN
            ? String(localized: "Authenticate to change your iWallet PIN.")
            : String(localized: "Authenticate to set your iWallet PIN.")
        guard await authorizePINManagement(reason: reason, operation: operation) else {
            throw WalletPINError.authorizationRequired
        }
        let store = pinStore
        let credential = try await Task.detached(priority: .userInitiated) {
            try store.makeCredential(for: pin)
        }.value
        guard isCurrent(operation), !isLocked else { throw CancellationError() }

        try store.install(credential)
        hasPIN = true
        if !testing { UserDefaults.standard.set(true, forKey: Self.pinPresenceKey) }
        protectWidget()
    }

    func removePIN() async throws {
        guard hasPIN, !isLocked, let operation = begin() else { throw WalletPINError.authorizationRequired }
        defer { end(operation) }
        if deviceAuthenticationEnabled && !deviceOwnerAuthAvailable {
            throw WalletPINError.deviceLockUnavailable
        }

        let reason = String(localized: "Authenticate to remove your iWallet PIN.")
        guard await authorizePINManagement(reason: reason, operation: operation), isCurrent(operation), !isLocked else {
            throw WalletPINError.authorizationRequired
        }
        try pinStore.remove()
        hasPIN = false
        if !testing { UserDefaults.standard.removeObject(forKey: Self.pinPresenceKey) }
    }

    func enteredBackground() {
        privacyGeneration += 1
        context?.invalidate()
        pinPrompt.cancel()
        if isEnabled { isLocked = true }
    }

    private var deviceOwnerAuthAvailable: Bool {
        !testing && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    private func begin() -> Operation? {
        guard activeOperation == nil, !Task.isCancelled else { return nil }
        let operation = Operation(generation: privacyGeneration)
        activeOperation = operation.id
        return operation
    }

    private func end(_ operation: Operation) {
        guard activeOperation == operation.id else { return }
        activeOperation = nil
        context = nil
    }

    private func isCurrent(_ operation: Operation) -> Bool {
        activeOperation == operation.id && operation.generation == privacyGeneration && !Task.isCancelled
    }

    private func unlock(using method: Method) async {
        guard isLocked, let operation = begin() else { return }
        defer { end(operation) }
        let reason = String(localized: "Unlock your iWallet.")
        if await authenticate(using: method, reason: reason, operation: operation) {
            isLocked = false
        }
    }

    private func authorizePINManagement(reason: String, operation: Operation) async -> Bool {
        if isEnabled {
            return await authenticate(using: .preferred, reason: reason, operation: operation)
        }
        if deviceOwnerAuthAvailable {
            return await authenticate(using: .device, reason: reason, operation: operation)
        }
        // First setup on a device with no preexisting credential.
        return isCurrent(operation)
    }

    private func authenticate(using method: Method, reason: String, operation: Operation) async -> Bool {
        await withTaskCancellationHandler {
            guard isCurrent(operation) else { return false }
            switch method {
            case .pin:
                return await authenticatePIN(reason: reason, operation: operation)
            case .preferred where !deviceAuthenticationEnabled && hasPIN:
                return await authenticatePIN(reason: reason, operation: operation)
            case .device, .preferred:
                let result = await authenticateDevice(reason: reason, allowPINFallback: method == .preferred && hasPIN)
                guard isCurrent(operation) else { return false }
                switch result {
                case .verified: return true
                case .cancelled: return false
                case .unavailable, .denied:
                    if method == .preferred && hasPIN {
                        return await authenticatePIN(reason: reason, operation: operation)
                    }
                    errorMessage = result == .unavailable
                        ? String(localized: "Set up a device passcode in Settings to use device authentication.")
                        : String(localized: "Authentication couldn’t be completed. Try again.")
                    return false
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.activeOperation == operation.id else { return }
                self.context?.invalidate()
                self.pinPrompt.cancel()
            }
        }
    }

    private func authenticateDevice(reason: String, allowPINFallback: Bool) async -> DeviceResult {
        guard !testing else { return .unavailable }
        let request = LAContext()
        context = request
        defer { context = nil }
        let policy: LAPolicy = allowPINFallback ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        guard request.canEvaluatePolicy(policy, error: nil) else { return .unavailable }
        if allowPINFallback { request.localizedFallbackTitle = String(localized: "Use App PIN") }
        do {
            return try await request.evaluatePolicy(policy, localizedReason: reason) ? .verified : .denied
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .systemCancel, .appCancel: return .cancelled
            case .passcodeNotSet, .biometryNotAvailable, .biometryNotEnrolled, .biometryLockout: return .unavailable
            default: return .denied
            }
        } catch {
            return .denied
        }
    }

    private func authenticatePIN(reason: String, operation: Operation) async -> Bool {
        guard hasPIN else { return false }
        let store = pinStore
        let accepted = await pinPrompt.authenticate(reason: reason, isCurrent: { isCurrent(operation) }) { [weak self] pin in
            guard self?.isCurrent(operation) == true else { throw CancellationError() }
            let result = try await Task.detached(priority: .userInitiated) {
                try store.verify(pin)
            }.value
            guard self?.isCurrent(operation) == true else { throw CancellationError() }
            return result
        }
        return accepted && isCurrent(operation)
    }

    private func protectWidget() {
        UserDefaults.standard.set(false, forKey: FavoriteWidgetPublisher.preferenceKey)
        FavoriteWidgetPublisher.clear()
    }
}

// Covers the hosting window itself so presented sheets are also hidden in app snapshots.
@MainActor
final class WalletPrivacyDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private var covers: [UIView] = []

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationCenter.default.addObserver(
            self, selector: #selector(coverWindow(_:)), name: UIScene.willDeactivateNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(uncoverWindow(_:)), name: UIScene.didActivateNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(uncoverWindow(_:)), name: UIScene.didDisconnectNotification, object: nil
        )
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.notification.request.identifier == "wallet.spending.dailyReceipt" else { return }
        await MainActor.run {
            UserDefaults.standard.set(true, forKey: "wallet.spending.openReceipt")
        }
    }

    @objc private func coverWindow(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene else { return }
        for window in scene.windows where window.isKeyWindow || !window.isHidden {
            guard !covers.contains(where: { $0.superview === window }) else { continue }
            let cover = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
            cover.frame = window.bounds
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cover.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.88)
            cover.isAccessibilityElement = true
            cover.accessibilityViewIsModal = true
            cover.accessibilityLabel = String(localized: "iWallet content hidden")
            window.addSubview(cover)
            covers.append(cover)
        }
    }

    @objc private func uncoverWindow(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene else { return }
        covers.removeAll { cover in
            guard let window = cover.superview as? UIWindow else { return true }
            guard window.windowScene === scene else { return false }
            cover.removeFromSuperview()
            return true
        }
    }
}
