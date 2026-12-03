import Foundation

struct CardSecrets: Codable, Equatable {
    var memberNumber = ""
    var barcodePayload = ""

    var isEmpty: Bool { memberNumber.isEmpty && barcodePayload.isEmpty }
}

struct CardDraft: Codable {
    var type: CardType = .custom
    var title = ""
    var categoryName: String?
    var issuer = ""
    var programName = ""
    var memberName = ""
    var memberNumber = ""
    var status = ""
    var expiryDate: Date?
    var last4 = ""
    var theme: CardTheme = .ocean
    private var designStorage: String?
    var backgroundImage: Data?
    var logoImage: Data?
    var notes = ""
    var barcodePayload = ""
    var barcodeFormat: BarcodeFormat?
    var frontImage: Data?
    var backImage: Data?
    var isFavorite = false
    var displayFields = CardField.allCases

    var design: CardDesign {
        get { designStorage.flatMap(CardDesign.init(rawValue:)) ?? .classic }
        set { designStorage = newValue.rawValue }
    }

    init() {}

    init(card: WalletCard, secrets: CardSecrets) {
        type = card.type
        title = card.title
        categoryName = card.categoryName
        issuer = card.issuer
        programName = card.programName
        memberName = card.memberName
        memberNumber = secrets.memberNumber
        status = card.status
        expiryDate = card.expiryDate
        last4 = card.last4
        theme = card.theme
        design = card.design
        backgroundImage = ImageStore.load(card.backgroundImage)
        logoImage = ImageStore.load(card.logoImage)
        notes = card.notes
        barcodePayload = secrets.barcodePayload
        barcodeFormat = card.barcodeFormat
        frontImage = ImageStore.load(card.frontImage)
        backImage = ImageStore.load(card.backImage)
        isFavorite = card.isFavorite
        displayFields = card.displayFields
    }
}
