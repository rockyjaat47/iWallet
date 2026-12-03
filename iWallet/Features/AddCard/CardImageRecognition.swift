import ImageIO
import UIKit
import Vision

extension BarcodeFormat {
    var visionSymbology: VNBarcodeSymbology {
        switch self {
        case .qr: .qr
        case .code128: .code128
        case .code39: .code39
        case .ean13: .ean13
        case .ean8: .ean8
        case .upce: .upce
        case .pdf417: .pdf417
        case .aztec: .aztec
        case .dataMatrix: .dataMatrix
        }
    }
}

struct CapturedBarcode: Sendable {
    let payload: String
    let format: BarcodeFormat
}

struct CardImageRecognition: Sendable {
    struct Result: Sendable {
        let image: Data
        let barcode: CapturedBarcode?
        let memberName: String?
        let memberNumber: String?
        let expiryDate: Date?
        let paymentLast4: String?
        let hasSecurityCode: Bool

        var isPaymentImage: Bool { paymentLast4 != nil || hasSecurityCode }
    }

    static func inspect(_ data: Data, readCardFields: Bool = true) throws -> Result {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 2_000
              ] as CFDictionary) else { throw CardCaptureError.unreadableImage }

        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false
        let barcode = VNDetectBarcodesRequest()
        barcode.symbologies = BarcodeFormat.allCases.map(\.visionSymbology)
        let handler = VNImageRequestHandler(cgImage: image)
        if readCardFields {
            try handler.perform([text, barcode])
        } else {
            try handler.perform([text])
        }

        let readBarcode = barcode.results?.sorted { $0.confidence > $1.confidence }.lazy.compactMap { observation -> CapturedBarcode? in
            guard let payload = observation.payloadStringValue, !payload.isEmpty,
                  let format = BarcodeFormat.allCases.first(where: { $0.visionSymbology == observation.symbology }) else { return nil }
            return CapturedBarcode(payload: payload, format: format)
        }.first
        let lines = text.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
        let combined = lines.joined(separator: "\n")
        let last4 = paymentLast4(in: combined)
        let securityCode = combined.range(of: #"(?i)\b(?:CVV2?|CVC2?|CSC|security\s+code|card\s+verification)\b"#, options: .regularExpression) != nil
        var number = match(#"(?im)^\s*(?:member(?:ship)?\s*(?:number|no\.?|id)|account\s*(?:number|no\.?|id)|pass\s*(?:number|no\.?|id)|card\s*(?:number|no\.?|id)|id)\s*[:#\-]?\s*([A-Z0-9][A-Z0-9 -]{3,25})\s*$"#, in: combined)
        if number == nil { number = readBarcode?.payload }
        if number == nil {
            number = lines.first { $0.range(of: #"^[0-9]{6,16}$"#, options: .regularExpression) != nil }
        }
        let name = match(#"(?im)^\s*(?:member\s*name|cardholder(?:\s+name)?|name)\s*[:\-]?\s*([^\d\n:]{2,60})\s*$"#, in: combined)
        let expiry = expiration(in: combined)
        let safeImage: Data
        if last4 != nil || securityCode {
            safeImage = Data()
        } else {
            guard let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.9) else {
                throw CardCaptureError.unreadableImage
            }
            safeImage = jpeg
        }
        return Result(image: safeImage, barcode: readBarcode, memberName: name, memberNumber: number,
                      expiryDate: expiry, paymentLast4: last4, hasSecurityCode: securityCode)
    }

    private static func match(_ pattern: String, in value: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              let range = Range(result.range(at: 1), in: value) else { return nil }
        return value[range].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func expiration(in value: String) -> Date? {
        let labeled = match(#"(?im)\b(?:exp(?:iry|ires|iration)?(?:\s+date)?|valid\s+(?:until|thru|through))\s*[:\-]?\s*([0-9]{1,4}[\/.-][0-9]{1,2}(?:[\/.-][0-9]{2,4})?)"#, in: value)
        let date = labeled ?? match(#"(?m)^\s*([0-9]{1,2}/[0-9]{2,4})\s*$"#, in: value)
        guard let date else { return nil }
        let parts = date.split { "/.-".contains($0) }.compactMap { Int($0) }
        let year: Int
        let month: Int
        let day: Int?
        switch parts.count {
        case 2: (month, year, day) = (parts[0], parts[1], nil)
        case 3 where parts[0] > 31: (year, month, day) = (parts[0], parts[1], parts[2])
        case 3: (day, month, year) = (parts[0], parts[1], parts[2])
        default: return nil
        }
        guard (1...12).contains(month), (day.map { (1...31).contains($0) } ?? true) else { return nil }
        let fullYear = year < 100 ? 2000 + year : year
        guard (2000...2199).contains(fullYear) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        guard let validDate = calendar.date(from: DateComponents(year: fullYear, month: month, day: day ?? 1)),
              calendar.component(.month, from: validDate) == month else { return nil }
        guard day == nil else { return validDate }
        return calendar.date(byAdding: DateComponents(month: 1, day: -1), to: validDate)
    }

    static func paymentLast4(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?<![0-9])(?:[0-9][\s-]?){12,18}[0-9](?![0-9])"#) else { return nil }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let digits = text[range].compactMap(\.wholeNumberValue)
            guard (13...19).contains(digits.count), Set(digits).count > 1 else { continue }
            let check = digits.reversed().enumerated().reduce(0) { sum, pair in
                let value = pair.offset.isMultiple(of: 2) ? pair.element : pair.element * 2
                return sum + (value > 9 ? value - 9 : value)
            }
            if check.isMultiple(of: 10) { return digits.suffix(4).map(String.init).joined() }
        }
        return nil
    }
}

enum CardCaptureError: LocalizedError {
    case cameraPermission, cameraUnavailable, scannerUnavailable, unreadableImage, tooManySides

    var errorDescription: String? {
        switch self {
        case .cameraPermission: String(localized: "Allow camera access in Settings, or choose a photo from your library.")
        case .cameraUnavailable: String(localized: "A camera is unavailable. You can import a photo or enter the card manually.")
        case .scannerUnavailable: String(localized: "Document scanning is unavailable on this device. You can take or import photos of both sides instead.")
        case .unreadableImage: String(localized: "This image could not be read. Choose a different photo or enter the card manually.")
        case .tooManySides: String(localized: "Scan one page for the front and one page for the back.")
        }
    }
}
