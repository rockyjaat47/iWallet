import Foundation
import SwiftData

@Model
final class WalletCard {
    var id: UUID = UUID()
    var typeStorage: String = "custom"
    var title: String = ""
    var categoryName: String?
    var issuer: String = ""
    var programName: String = ""
    var memberName: String = ""
    var status: String = ""
    var expiryDate: Date?
    var last4: String = ""
    var themeStorage: String = "ocean"
    var designStorage: String?
    var backgroundImage: String?
    var logoImage: String?
    var notes: String = ""
    var barcodeFormatStorage: String?
    var frontImage: String?
    var backImage: String?
    var createdAt: Date = Date()
    var sortOrder: Int = 0
    var isFavorite: Bool = false
    var hasMemberNumber: Bool = false
    var secretRevision: UUID?
    var displayFieldsStorage: String?

    var type: CardType {
        get { CardType(rawValue: typeStorage) ?? .custom }
        set { typeStorage = newValue.rawValue }
    }

    var theme: CardTheme {
        get { CardTheme(rawValue: themeStorage) ?? .ocean }
        set { themeStorage = newValue.rawValue }
    }

    var design: CardDesign {
        get { designStorage.flatMap(CardDesign.init(rawValue:)) ?? .classic }
        set { designStorage = newValue.rawValue }
    }

    var barcodeFormat: BarcodeFormat? {
        get { barcodeFormatStorage.flatMap(BarcodeFormat.init(rawValue:)) }
        set { barcodeFormatStorage = newValue?.rawValue }
    }

    var displayFields: [CardField] {
        get {
            guard let displayFieldsStorage else { return CardField.allCases }
            return displayFieldsStorage.split(separator: ",").compactMap { CardField(rawValue: String($0)) }
        }
        set { displayFieldsStorage = newValue.map(\.rawValue).joined(separator: ",") }
    }

    init(id: UUID = UUID(), title: String = "", type: CardType = .custom, createdAt: Date = .now) {
        self.id = id
        self.title = title
        self.typeStorage = type.rawValue
        self.createdAt = createdAt
    }
}
