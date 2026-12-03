import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class AddCardViewModel {
    enum ImagePurpose: Equatable {
        case importCard, imageOnly, front, back, logo, background

        var readsFields: Bool { self == .importCard || self == .front }
    }

    var draft = CardDraft()
    var isImageOnly = false
    var isBusy = false
    var notice: String?

    func load(_ card: WalletCard) throws {
        draft = CardDraft(card: card, secrets: try WalletStore.secrets(for: card))
    }

    func apply(_ barcode: CapturedBarcode) {
        draft.barcodePayload = barcode.payload
        draft.barcodeFormat = barcode.format
        let membershipCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        if barcode.payload.count <= 40 && barcode.payload.unicodeScalars.allSatisfy({ membershipCharacters.contains($0) }) {
            draft.memberNumber = barcode.payload
        }
    }

    func applyNFCNotes(_ notes: String) {
        draft.notes = notes
        notice = String(localized: "Review the imported NFC tag information in Notes.")
    }

    func importImages(_ photos: [Data], first purpose: ImagePurpose) async throws {
        guard let front = photos.first else { throw CardCaptureError.unreadableImage }
        isBusy = true
        defer { isBusy = false }
        let back = photos.dropFirst().first
        let readsFields = purpose.readsFields
        let result = try await Task.detached(priority: .userInitiated) {
            let frontResult = try CardImageRecognition.inspect(front, readCardFields: readsFields)
            let backResult = try back.map { try CardImageRecognition.inspect($0, readCardFields: true) }
            return (frontResult, backResult)
        }.value
        try Task.checkCancellation()

        let (frontResult, backResult) = result
        notice = nil
        if frontResult.isPaymentImage || backResult?.isPaymentImage == true {
            if purpose == .logo || purpose == .background { throw AddCardError.paymentArtwork }
            draft.type = .payment
            clearForPayment()
            if let last4 = frontResult.paymentLast4 ?? backResult?.paymentLast4 { draft.last4 = last4 }
            if let date = frontResult.expiryDate ?? backResult?.expiryDate { draft.expiryDate = date }
            notice = String(localized: "A payment card was detected. Check its last four digits and finish adding it.")
            return
        }

        switch purpose {
        case .logo: draft.logoImage = frontResult.image
        case .background: draft.backgroundImage = frontResult.image
        case .back: draft.backImage = frontResult.image
        case .imageOnly:
            draft.frontImage = frontResult.image
            draft.barcodePayload = ""
            draft.barcodeFormat = nil
            isImageOnly = true
        case .importCard, .front:
            draft.frontImage = frontResult.image
            if let backResult { draft.backImage = backResult.image }
            if let detected = frontResult.barcode ?? backResult?.barcode { apply(detected) }
            if let name = frontResult.memberName ?? backResult?.memberName, draft.memberName.isEmpty { draft.memberName = name }
            if let number = frontResult.memberNumber ?? backResult?.memberNumber, draft.memberNumber.isEmpty { draft.memberNumber = number }
            if let date = frontResult.expiryDate ?? backResult?.expiryDate, draft.expiryDate == nil { draft.expiryDate = date }
            if frontResult.barcode == nil && backResult?.barcode == nil && purpose == .importCard {
                notice = String(localized: "No barcode was found. Review the extracted fields or enter a barcode manually.")
            }
        }
    }

    func clearForPayment() {
        draft.frontImage = nil
        draft.backImage = nil
        draft.logoImage = nil
        draft.backgroundImage = nil
        draft.memberNumber = ""
        draft.barcodePayload = ""
        draft.barcodeFormat = nil
        draft.displayFields.removeAll { $0 == .memberNumber }
        if !draft.displayFields.contains(.last4) { draft.displayFields.append(.last4) }
        isImageOnly = false
    }

    func save(editing card: WalletCard?, in context: ModelContext) throws -> WalletCard {
        try WalletStore.upsert(draft, editing: card, in: context)
    }
}

enum AddCardError: LocalizedError {
    case paymentArtwork

    var errorDescription: String? {
        String(localized: "Choose artwork without payment card information.")
    }
}
