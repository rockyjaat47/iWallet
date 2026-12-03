import Foundation

enum CardValidationError: LocalizedError, Equatable {
    case missingTitle
    case invalidLast4
    case missingBarcodeFormat
    case missingBarcodePayload
    case paymentSecrets
    case oversizedField
    case invalidPaymentText

    var errorDescription: String? {
        switch self {
        case .missingTitle: String(localized: "Enter a title for this card.")
        case .invalidLast4: String(localized: "Enter exactly four digits or leave the last four digits blank.")
        case .missingBarcodeFormat: String(localized: "Choose a barcode format.")
        case .missingBarcodePayload: String(localized: "Enter a value for the barcode.")
        case .paymentSecrets: String(localized: "Payment cards support the last four digits and text details only.")
        case .oversizedField: String(localized: "Shorten the card details or choose a smaller photo.")
        case .invalidPaymentText: String(localized: "Remove the card number or security code from the payment card details.")
        }
    }
}

@MainActor
enum CardValidation {
    static func validate(_ draft: CardDraft) throws {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CardValidationError.missingTitle
        }
        let last4 = draft.last4.trimmingCharacters(in: .whitespacesAndNewlines)
        guard last4.isEmpty || (last4.utf8.count == 4 && last4.utf8.allSatisfy({ (48...57).contains($0) })) else {
            throw CardValidationError.invalidLast4
        }

        let textFields = [draft.title, draft.issuer, draft.programName, draft.memberName, draft.status, draft.notes,
                          draft.categoryName ?? ""]
        let artwork = [draft.logoImage, draft.frontImage, draft.backImage, draft.backgroundImage].compactMap { $0 }
        guard textFields.allSatisfy({ $0.utf8.count <= 8_192 }),
              draft.memberNumber.utf8.count <= 4_096,
              artwork.allSatisfy({ !$0.isEmpty && $0.count <= 16 * 1_024 * 1_024 }) else {
            throw CardValidationError.oversizedField
        }

        if draft.type == .payment {
            guard draft.memberNumber.isEmpty, draft.barcodePayload.isEmpty, draft.barcodeFormat == nil,
                  artwork.isEmpty else {
                throw CardValidationError.paymentSecrets
            }
            let cardNumberPattern = #"\d(?:[\p{Zs}.\-–]*\d){11,}"#
            let codePattern = #"(?i)\b(?:cvv2?|cvc2?|cid|security code)\s*[:=\-]?\s*\d{3,4}\b"#
            let standaloneCode = #"^\s*\d{3,4}\s*$"#
            guard textFields.allSatisfy({
                $0.range(of: cardNumberPattern, options: .regularExpression) == nil &&
                $0.range(of: codePattern, options: .regularExpression) == nil
            }), draft.notes.range(of: standaloneCode, options: .regularExpression) == nil else {
                throw CardValidationError.invalidPaymentText
            }
        }

        if let format = draft.barcodeFormat {
            guard !draft.barcodePayload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CardValidationError.missingBarcodePayload
            }
            try BarcodeRenderer.validate(payload: draft.barcodePayload, format: format)
        } else if !draft.barcodePayload.isEmpty {
            throw CardValidationError.missingBarcodeFormat
        }
    }
}
