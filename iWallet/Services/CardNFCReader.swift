import CoreNFC
import Foundation
import UIKit

enum NFCImportAvailability {
    case available, unsupportedDevice, signingRequired

    @MainActor
    static var current: Self {
        #if targetEnvironment(simulator)
        return .unsupportedDevice
        #else
        guard UIDevice.current.userInterfaceIdiom == .phone, NFCNDEFReaderSession.readingAvailable else {
            return .unsupportedDevice
        }
        let bundle = Bundle.main
        let flag = bundle.object(forInfoDictionaryKey: "iWalletNFCEnabled")
        let isEnabled = (flag as? Bool == true) || (flag as? String)?.uppercased() == "YES"
        let purpose = bundle.object(forInfoDictionaryKey: "NFCReaderUsageDescription") as? String
        guard isEnabled, let purpose, !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .signingRequired
        }
        return .available
        #endif
    }

    var detail: LocalizedStringResource {
        switch self {
        case .available: "Read text and website links from a tag"
        case .unsupportedDevice: "Requires an iPhone with NFC tag reading"
        case .signingRequired: "Requires the NFC Tag Reading capability"
        }
    }
}

struct NFCImportContent: Hashable, Identifiable {
    enum Kind: Hashable { case text, website }

    let kind: Kind
    let value: String
    var id: Self { self }

    var label: LocalizedStringResource {
        switch kind {
        case .text: "Text"
        case .website: "Website"
        }
    }

    var symbol: String {
        switch kind {
        case .text: "text.alignleft"
        case .website: "link"
        }
    }
}

enum NFCImportPolicy {
    static let maximumNoteBytes = 8_192
    private static let textRecord = Data([0x54])
    private static let uriRecord = Data([0x55])

    static func content(from messages: [NFCNDEFMessage]) -> [NFCImportContent] {
        var records = [NFCImportContent]()
        var seen = Set<NFCImportContent>()
        for message in messages {
            for payload in message.records {
                if records.count == 16 { return records }
                guard let content = content(from: payload), seen.insert(content).inserted else { continue }
                records.append(content)
            }
        }
        return records
    }

    static func content(from payload: NFCNDEFPayload) -> NFCImportContent? {
        guard payload.typeNameFormat == .nfcWellKnown, payload.payload.count <= maximumNoteBytes else { return nil }
        switch payload.type {
        case textRecord:
            let (text, _) = payload.wellKnownTypeTextPayload()
            guard let text = text.flatMap(cleanText) else { return nil }
            if text.contains("://"), text.split(whereSeparator: \.isWhitespace).count == 1 {
                return URL(string: text).flatMap(webContent)
            }
            return NFCImportContent(kind: .text, value: text)
        case uriRecord:
            return payload.wellKnownTypeURIPayload().flatMap(webContent)
        default:
            return nil
        }
    }

    private static func webContent(_ url: URL) -> NFCImportContent? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil,
              let value = cleanText(url.absoluteString),
              cleanText(value.removingPercentEncoding ?? value) != nil else { return nil }
        return NFCImportContent(kind: .website, value: value)
    }

    private static func cleanText(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= maximumNoteBytes,
              value.unicodeScalars.allSatisfy({ scalar in
                  if [9, 10, 13].contains(scalar.value) { return true }
                  if (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value) { return false }
                  return !CharacterSet.controlCharacters.contains(scalar)
              }),
              value.range(of: #"(?i)\b(?:cvv2?|cvc2?|security code)\s*[:=\-]?\s*\d{3,4}\b"#, options: .regularExpression) == nil,
              value.range(of: #"(?i)\b(?:password|access[_-]?token|auth[_-]?token|client[_-]?secret|secret|credential)\s*[:=]"#, options: .regularExpression) == nil,
              CardImageRecognition.paymentLast4(in: value) == nil else { return nil }
        return value
    }
}

@MainActor
final class CardNFCReader: NSObject, NFCNDEFReaderSessionDelegate {
    typealias Completion = (Result<[NFCImportContent], NFCImportError>?) -> Void

    private var session: NFCNDEFReaderSession?
    private var records = [NFCImportContent]()
    private var completion: Completion?

    func scan(completion: @escaping Completion) {
        guard session == nil else { return }
        switch NFCImportAvailability.current {
        case .unsupportedDevice: completion(.failure(.unsupportedDevice))
        case .signingRequired: completion(.failure(.signingRequired))
        case .available:
            let newSession = NFCNDEFReaderSession(delegate: self, queue: .main, invalidateAfterFirstRead: true)
            newSession.alertMessage = String(localized: "Hold your iPhone near an NFC tag to import text or a website.")
            self.completion = completion
            session = newSession
            newSession.begin()
        }
    }

    func cancel() {
        let previousSession = session
        session = nil
        records.removeAll()
        completion = nil
        previousSession?.invalidate()
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        let detected = NFCImportPolicy.content(from: messages)
        DispatchQueue.main.async { [weak self] in
            guard self?.session === session else { return }
            self?.records = detected
        }
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        let code = (error as? NFCReaderError)?.code
        DispatchQueue.main.async { [weak self] in
            guard let self, self.session === session else { return }
            let result: Result<[NFCImportContent], NFCImportError>?
            if code == .readerSessionInvalidationErrorUserCanceled {
                result = nil
            } else if !records.isEmpty {
                result = .success(records)
            } else if code == .readerSessionInvalidationErrorFirstNDEFTagRead || code == .ndefReaderSessionErrorZeroLengthMessage {
                result = .failure(.unsupportedContent)
            } else if code == .readerSessionInvalidationErrorSessionTimeout {
                result = .failure(.timedOut)
            } else if code == .readerErrorSecurityViolation {
                result = .failure(.signingRequired)
            } else if code == .readerSessionInvalidationErrorSystemIsBusy {
                result = .failure(.readerBusy)
            } else {
                result = .failure(.readFailed)
            }
            let callback = completion
            self.session = nil
            records.removeAll()
            completion = nil
            callback?(result)
        }
    }
}

enum NFCImportError: LocalizedError {
    case unsupportedDevice, signingRequired, unsupportedContent, timedOut, readerBusy, readFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedDevice: String(localized: "NFC tag reading is available on compatible iPhones. You can still scan a barcode, choose a photo, or enter details manually.")
        case .signingRequired: String(localized: "To read NFC tags, install a build signed with Near Field Communication Tag Reading enabled.")
        case .unsupportedContent: String(localized: "This tag has no supported records. Try a tag that contains plain text or a website address.")
        case .timedOut: String(localized: "No tag was detected. Try holding the top of your iPhone closer to the tag.")
        case .readerBusy: String(localized: "The NFC reader is busy. Wait for the other scan to finish and try again.")
        case .readFailed: String(localized: "The NFC scan couldn’t be completed. Try again or add your card another way.")
        }
    }
}
