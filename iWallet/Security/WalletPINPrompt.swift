import SwiftUI
import UIKit

/// Presents above the active app sheet so card, backup, and settings flows share one PIN prompt.
@MainActor
final class WalletPINPrompt {
    private struct Request {
        let id: UUID
        let controller: UIViewController
        let continuation: CheckedContinuation<Bool, Never>
    }

    private var pending: Request?

    func authenticate(
        reason: String,
        isCurrent: @MainActor () -> Bool,
        verify: @escaping @MainActor (String) async throws -> WalletPINVerification
    ) async -> Bool {
        guard let presenter = await availablePresenter(isCurrent: isCurrent) else { return false }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard pending == nil, !Task.isCancelled, isCurrent() else {
                    continuation.resume(returning: false)
                    return
                }
                let view = WalletPINPromptView(reason: reason, verify: verify) { [weak self] verified in
                    self?.finish(id, verified: verified)
                }
                let controller = UIHostingController(rootView: view)
                controller.modalPresentationStyle = .formSheet
                controller.isModalInPresentation = true
                controller.overrideUserInterfaceStyle = presenter.traitCollection.userInterfaceStyle
                pending = Request(id: id, controller: controller, continuation: continuation)
                presenter.present(controller, animated: true)
                if controller.presentingViewController == nil {
                    finish(id, verified: false, animated: false)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(id, verified: false, animated: false) }
        }
    }

    func cancel() {
        guard let id = pending?.id else { return }
        finish(id, verified: false, animated: false)
    }

    private func finish(_ id: UUID, verified: Bool, animated: Bool = true) {
        guard let request = pending, request.id == id else { return }
        pending = nil
        if request.controller.presentingViewController != nil {
            request.controller.dismiss(animated: animated) {
                request.continuation.resume(returning: verified)
            }
        } else {
            request.continuation.resume(returning: false)
        }
    }

    private func availablePresenter(isCurrent: @MainActor () -> Bool) async -> UIViewController? {
        for _ in 0..<10 {
            guard !Task.isCancelled, isCurrent() else { return nil }
            if let presenter = frontmostController, presenter.viewIfLoaded?.window != nil,
               !presenter.isBeingPresented, !presenter.isBeingDismissed, presenter.presentedViewController == nil {
                return presenter
            }
            try? await Task.sleep(for: .milliseconds(55))
        }
        return nil
    }

    private var frontmostController: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let candidates = scenes
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
            .sorted { $0.activationState == .foregroundActive && $1.activationState != .foregroundActive }
        guard let root = candidates.lazy.compactMap({ $0.keyWindow?.rootViewController }).first else { return nil }
        var presenter = root
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        return presenter
    }
}

private struct WalletPINPromptView: View {
    let reason: String
    let verify: @MainActor (String) async throws -> WalletPINVerification
    let finish: @MainActor (Bool) -> Void

    @State private var pin = ""
    @State private var submitting = false
    @State private var message: String?
    @State private var retryUntil: Date?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(reason)
                        .foregroundStyle(.secondary)
                    SecureField("Six-digit PIN", text: $pin)
                        .keyboardType(.numberPad)
                        .textContentType(nil)
                        .focused($focused)
                        .privacySensitive()
                        .padding(12)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("wallet.pin.entry")
                        .onChange(of: pin) { _, input in
                            pin = WalletPINStore.normalizedInput(input)
                            message = nil
                        }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        verificationControls(at: context.date)
                    }
                }
                .frame(maxWidth: 380)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Enter App PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { finish(false) }
                }
            }
            .background { WalletBackdrop() }
            .task { focused = true }
        }
    }

    private func verificationControls(at date: Date) -> some View {
        let seconds = max(0, Int(ceil(retryUntil?.timeIntervalSince(date) ?? 0)))
        return VStack(alignment: .leading, spacing: 16) {
            if seconds > 0 {
                Text("Try again in \(seconds) seconds.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("wallet.pin.retry")
            } else if let message {
                Text(message).foregroundStyle(.red)
            }
            Button(action: submit) {
                if submitting {
                    ProgressView()
                } else {
                    Text("Continue")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(submitting || seconds > 0 || !WalletPINStore.isValid(pin))
            .accessibilityIdentifier("wallet.pin.confirm")
        }
    }

    private func submit() {
        guard !submitting else { return }
        submitting = true
        let candidate = pin
        pin = ""
        Task {
            defer { submitting = false }
            do {
                switch try await verify(candidate) {
                case .verified:
                    focused = false
                    finish(true)
                case .incorrect(let retryAfter):
                    message = String(localized: "Incorrect PIN. Try again.")
                    if retryAfter > 0 { retryUntil = .now.addingTimeInterval(retryAfter) }
                case .throttled(let retryAfter):
                    retryUntil = .now.addingTimeInterval(retryAfter)
                }
            } catch {
                message = WalletPINError.unavailable.localizedDescription
            }
        }
    }
}
