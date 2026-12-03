import Foundation
import SwiftData

enum PaymentCadence: String, CaseIterable, Codable, Identifiable {
    case weekly, monthly, quarterly, yearly

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .quarterly: "Quarterly"
        case .yearly: "Yearly"
        }
    }

    func nextDate(after date: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .weekly: calendar.date(byAdding: .weekOfYear, value: 1, to: date)
        case .monthly: calendar.date(byAdding: .month, value: 1, to: date)
        case .quarterly: calendar.date(byAdding: .month, value: 3, to: date)
        case .yearly: calendar.date(byAdding: .year, value: 1, to: date)
        }
    }
}

@Model
final class RecurringPayment {
    var id: UUID = UUID()
    var merchant: String = ""
    var amountStorage: String = "0"
    var currencyCode: String = "USD"
    var nextDate: Date = Date()
    var linkedCardID: UUID?
    var cadenceStorage: String = "monthly"

    var amount: Decimal {
        get { Decimal(string: amountStorage, locale: Locale(identifier: "en_US_POSIX")) ?? .zero }
        set { amountStorage = NSDecimalNumber(decimal: newValue).stringValue }
    }

    var cadence: PaymentCadence {
        get { PaymentCadence(rawValue: cadenceStorage) ?? .monthly }
        set { cadenceStorage = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        merchant: String = "",
        amount: Decimal = .zero,
        currencyCode: String = Locale.current.currency?.identifier ?? "USD",
        nextDate: Date = .now,
        linkedCardID: UUID? = nil,
        cadence: PaymentCadence = .monthly
    ) {
        self.id = id
        self.merchant = merchant
        self.amountStorage = NSDecimalNumber(decimal: amount).stringValue
        self.currencyCode = currencyCode
        self.nextDate = nextDate
        self.linkedCardID = linkedCardID
        self.cadenceStorage = cadence.rawValue
    }
}
