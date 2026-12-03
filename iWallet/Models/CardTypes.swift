import Foundation
import SwiftUI

enum CardType: String, CaseIterable, Codable, Identifiable {
    case membership, loyalty, giftCard, payment, idPass, ticket, custom

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .membership: "Membership"
        case .loyalty: "Loyalty"
        case .giftCard: "Gift Card"
        case .payment: "Bank / Payment"
        case .idPass: "ID / Pass"
        case .ticket: "Ticket"
        case .custom: "Custom"
        }
    }

    var icon: String {
        switch self {
        case .membership: "person.crop.rectangle"
        case .loyalty: "seal"
        case .giftCard: "giftcard"
        case .payment: "creditcard"
        case .idPass: "person.text.rectangle"
        case .ticket: "ticket"
        case .custom: "square.stack"
        }
    }
}

enum CardTheme: String, CaseIterable, Codable, Identifiable {
    case ocean, citrus, violet, ember, forest, slate

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .ocean: "Ocean"
        case .citrus: "Citrus"
        case .violet: "Violet"
        case .ember: "Ember"
        case .forest: "Forest"
        case .slate: "Slate"
        }
    }

    var colors: [Color] {
        let palette: (UInt32, UInt32, UInt32)
        switch self {
        case .ocean: palette = (0x192C74, 0x175EA2, 0x143F6F)
        case .citrus: palette = (0x554311, 0x80600B, 0x604520)
        case .violet: palette = (0x362255, 0x643C91, 0x2C2456)
        case .ember: palette = (0x53223A, 0x932843, 0x5E2934)
        case .forest: palette = (0x143D37, 0x236845, 0x234329)
        case .slate: palette = (0x243047, 0x405372, 0x303145)
        }
        let values: [UInt32] = [palette.0, palette.1, palette.2]
        let mask: UInt32 = 0xFF
        return values.map { value in
            let red = Double((value >> 16) & mask) / 255.0
            let green = Double((value >> 8) & mask) / 255.0
            let blue = Double(value & mask) / 255.0
            return Color(red: red, green: green, blue: blue)
        }
    }
}

enum CardDesign: String, CaseIterable, Codable, Identifiable {
    case classic, satin, contour, minimal

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .classic: "Classic"
        case .satin: "Satin"
        case .contour: "Contour"
        case .minimal: "Minimal"
        }
    }
}

enum BarcodeFormat: String, CaseIterable, Codable, Identifiable {
    case qr, code128, code39, ean13, ean8, upce, pdf417, aztec, dataMatrix

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .qr: "QR"
        case .code128: "Code 128"
        case .code39: "Code 39"
        case .ean13: "EAN-13"
        case .ean8: "EAN-8"
        case .upce: "UPC-E"
        case .pdf417: "PDF417"
        case .aztec: "Aztec"
        case .dataMatrix: "Data Matrix"
        }
    }
}

enum CardField: String, CaseIterable, Codable, Identifiable {
    case issuer, programName, memberName, memberNumber, status, expiryDate, last4

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .issuer: "Issuer"
        case .programName: "Program"
        case .memberName: "Member Name"
        case .memberNumber: "Member Number"
        case .status: "Status"
        case .expiryDate: "Expiry Date"
        case .last4: "Last Four Digits"
        }
    }
}
