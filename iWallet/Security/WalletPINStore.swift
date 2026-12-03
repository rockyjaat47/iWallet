import CommonCrypto
import Foundation
import Security

enum WalletPINError: LocalizedError {
    case invalidLength
    case unavailable
    case authorizationRequired
    case deviceLockUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidLength: String(localized: "Enter a six-digit PIN.")
        case .unavailable: String(localized: "iWallet couldn’t access its secure PIN storage. Try again.")
        case .authorizationRequired: String(localized: "Authenticate before changing your app PIN.")
        case .deviceLockUnavailable: String(localized: "Set up a device passcode or turn off device authentication before removing your app PIN.")
        }
    }
}

enum WalletPINVerification: Equatable, Sendable {
    case verified
    case incorrect(retryAfter: TimeInterval)
    case throttled(retryAfter: TimeInterval)
}

/// Local-only storage for the PIN verifier and its rate limit.
struct WalletPINStore: Sendable {
    struct Credential: Codable, Sendable {
        let salt: Data
        let verifier: Data
        var attempts = 0
        var lastAttemptAt: Date?
        var lastAttemptUptime: TimeInterval?
        var delay: TimeInterval = 0

        func retryRemaining(now: Date, uptime: TimeInterval) -> TimeInterval {
            guard delay > 0, let lastAttemptAt, let lastAttemptUptime else { return 0 }

            // Preserve the interval through app relaunches and in-session clock changes.
            if uptime >= lastAttemptUptime {
                return max(0, delay - (uptime - lastAttemptUptime))
            }
            return min(delay, max(0, delay - now.timeIntervalSince(lastAttemptAt)))
        }
    }

    static let digitCount = 6
    private static let key = "app-pin-v1"
    private static let recordLock = NSLock()
    private let service: String

    init(service: String = "app.iwallet.security") {
        self.service = service
    }

    private var keychain: KeychainStore {
        KeychainStore(service: service, synchronizable: false)
    }

    func exists() throws -> Bool {
        try Self.recordLock.withLock { try keychain.data(for: Self.key) != nil }
    }

    func makeCredential(for pin: String) throws -> Credential {
        guard Self.isValid(pin) else { throw WalletPINError.invalidLength }
        var salt = Data(count: 16)
        let randomStatus = salt.withUnsafeMutableBytes { output in
            SecRandomCopyBytes(kSecRandomDefault, output.count, output.baseAddress!)
        }
        guard randomStatus == errSecSuccess else { throw WalletPINError.unavailable }
        return Credential(salt: salt, verifier: try Self.derive(pin, salt: salt))
    }

    func install(_ credential: Credential) throws {
        try Self.recordLock.withLock { try write(credential) }
    }

    func remove() throws {
        try Self.recordLock.withLock { try keychain.remove(Self.key) }
    }

    func verify(_ pin: String, now: Date = .now,
                uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) throws -> WalletPINVerification {
        try Self.recordLock.withLock { try verifyAndUpdate(pin, now: now, uptime: uptime) }
    }

    private func verifyAndUpdate(_ pin: String, now: Date, uptime: TimeInterval) throws -> WalletPINVerification {
        guard Self.isValid(pin) else { throw WalletPINError.invalidLength }
        guard let data = try keychain.data(for: Self.key) else { throw WalletPINError.unavailable }
        var credential = try JSONDecoder().decode(Credential.self, from: data)
        guard credential.salt.count == 16, credential.verifier.count == 32 else {
            throw WalletPINError.unavailable
        }
        let remaining = credential.retryRemaining(now: now, uptime: uptime)
        guard remaining == 0 else { return .throttled(retryAfter: remaining) }

        credential.attempts = min(19, max(0, credential.attempts)) + 1
        credential.lastAttemptAt = now
        credential.lastAttemptUptime = uptime
        if credential.attempts >= 5 {
            let exponent = min(credential.attempts - 5, 7)
            credential.delay = TimeInterval(min(3600, 30 << exponent))
        }
        // Persist the attempt before the expensive verification so quitting cannot discard it.
        try write(credential)

        let candidate = try Self.derive(pin, salt: credential.salt)
        guard Self.constantTimeEqual(candidate, credential.verifier) else {
            return .incorrect(retryAfter: credential.delay)
        }

        credential.attempts = 0
        credential.lastAttemptAt = nil
        credential.lastAttemptUptime = nil
        credential.delay = 0
        try write(credential)
        return .verified
    }

    private func write(_ credential: Credential) throws {
        try keychain.set(JSONEncoder().encode(credential), for: Self.key)
    }

    static func isValid(_ value: String) -> Bool {
        value.utf8.count == digitCount && value.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func normalizedInput(_ value: String) -> String {
        let digits = value.compactMap { character -> Int? in
            guard let digit = character.wholeNumberValue, (0...9).contains(digit),
                  character.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains) else { return nil }
            return digit
        }
        return digits.prefix(digitCount).map { String($0) }.joined()
    }

    private static func derive(_ pin: String, salt: Data) throws -> Data {
        let encoded = pin.utf8CString
        var result = Data(count: 32)
        let status = result.withUnsafeMutableBytes { output in
            salt.withUnsafeBytes { saltBytes in
                encoded.withUnsafeBufferPointer { input in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), input.baseAddress!, input.count - 1,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress!, saltBytes.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000,
                        output.bindMemory(to: UInt8.self).baseAddress!, output.count
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw WalletPINError.unavailable }
        return result
    }

    private static func constantTimeEqual(_ candidate: Data, _ verifier: Data) -> Bool {
        guard candidate.count == verifier.count else { return false }
        var difference: UInt8 = 0
        candidate.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
            verifier.withUnsafeBytes { (stored: UnsafeRawBufferPointer) in
                for index in 0..<input.count {
                    difference |= input[index] ^ stored[index]
                }
            }
        }
        return difference == 0
    }
}
