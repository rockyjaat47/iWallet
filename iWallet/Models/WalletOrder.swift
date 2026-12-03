import Foundation
import SwiftData

enum OrderStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case placed, processing, shipped, delivered, cancelled

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .placed: "Placed"
        case .processing: "Processing"
        case .shipped: "Shipped"
        case .delivered: "Delivered"
        case .cancelled: "Cancelled"
        }
    }
}

@Model
final class WalletOrder {
    var id: UUID = UUID()
    var merchant: String = ""
    var date: Date = Date()
    var amountStorage: String = "0"
    var currencyCode: String = "USD"
    var statusStorage: String = "placed"
    var trackingNote: String = ""

    var amount: Decimal {
        get { Decimal(string: amountStorage, locale: Locale(identifier: "en_US_POSIX")) ?? .zero }
        set { amountStorage = NSDecimalNumber(decimal: newValue).stringValue }
    }

    var status: OrderStatus {
        get { OrderStatus(rawValue: statusStorage) ?? .placed }
        set { statusStorage = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        merchant: String = "",
        date: Date = .now,
        amount: Decimal = .zero,
        currencyCode: String = Locale.current.currency?.identifier ?? "USD",
        status: OrderStatus = .placed,
        trackingNote: String = ""
    ) {
        self.id = id
        self.merchant = merchant
        self.date = date
        self.amountStorage = NSDecimalNumber(decimal: amount).stringValue
        self.currencyCode = currencyCode
        self.statusStorage = status.rawValue
        self.trackingNote = trackingNote
    }
}
