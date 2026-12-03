import CryptoKit
import Foundation

enum ExpenseAlertError: LocalizedError, Equatable {
    case unsupportedAlert
    case missingAmount
    case ambiguousAmount
    case invalidAmount

    var errorDescription: String? {
        switch self {
        case .unsupportedAlert: String(localized: "This text does not describe a completed outgoing payment.")
        case .missingAmount: String(localized: "Include the amount and currency from the bank alert.")
        case .ambiguousAmount: String(localized: "This alert has more than one amount. Enter the expense manually.")
        case .invalidAmount: String(localized: "The alert does not contain a valid expense amount.")
        }
    }
}

enum ExpenseAlertParser {
    private struct Amount: Equatable {
        let value: Decimal
        let currency: String
    }

    private static let locale = Locale(identifier: "en_US_POSIX")

    static func parse(_ input: String, receivedAt: Date = .now) throws -> ExpenseDraft {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let completed = #"(?i)\b(?:spent|paid|debited|withdrawn|purchase(?:d)?|debit\s+(?:alert|transaction|txn))\b"#
        let excluded = #"(?i)\b(?:otp|verification code|one.time password|credited|credit(?:\s+alert|\s+received)|received (?:a |your )?payment|paid to you|refund(?:ed)?|reversal|reversed|chargeback|declined|failed|cancelled|canceled|pending|processing|payment request|payment due|minimum due|would be debited|will be debited|not debited|not paid)\b"#
        guard !input.isEmpty, input.utf8.count <= 8_192,
              input.range(of: completed, options: .regularExpression) != nil,
              input.range(of: excluded, options: .regularExpression) == nil else {
            throw ExpenseAlertError.unsupportedAlert
        }

        let balance = #"(?i)\b(?:(?:avl\.?\s*(?:bal(?:ance)?|limit)|available\s+(?:balance|limit)|(?:account|closing|current|remaining)\s+balance|balance\s+is)\b|balance\s*:)"#
        let primary = input.range(of: balance, options: .regularExpression)
            .map { String(input[..<$0.lowerBound]) } ?? input
        let amount = try extractAmount(from: primary)
        let method = paymentMethod(for: primary)

        var draft = ExpenseDraft()
        draft.title = merchant(in: primary) ?? String(localized: "Bank payment")
        draft.amount = amount.value
        draft.currencyCode = amount.currency
        draft.occurredAt = transactionDate(in: primary, currency: amount.currency) ?? receivedAt
        draft.paymentMethod = method
        draft.source = .alert
        draft.sourceReference = fingerprint(for: input, amount: amount)
        return draft
    }

    private static func extractAmount(from input: String) throws -> Amount {
        let prefix = #"(?i)(?<![\p{L}\p{Nd}])(US\$|CA\$|AU\$|USD|CAD|AUD|EUR|GBP|INR|RS\.?|[₹$€£])\s*([0-9]+(?:,[0-9]+)*(?:\.[0-9]+)?)(?![0-9]|[.,][0-9])"#
        let suffix = #"(?i)(?<![\p{L}\p{Nd}.,+\-])([0-9]+(?:,[0-9]+)*(?:\.[0-9]+)?)\s+(USD|CAD|AUD|EUR|GBP|INR|RS\.?)(?![\p{L}\p{Nd}])"#
        let candidates = captures(prefix, in: input).map { (currency: $0[0], number: $0[1]) }
            + captures(suffix, in: input).map { (currency: $0[1], number: $0[0]) }
        guard !candidates.isEmpty else { throw ExpenseAlertError.missingAmount }

        var amounts: [Amount] = []
        for candidate in candidates {
            guard let amount = normalizedAmount(candidate.number) else { throw ExpenseAlertError.invalidAmount }
            let parsed = Amount(value: amount, currency: currencyCode(for: candidate.currency))
            if !amounts.contains(parsed) { amounts.append(parsed) }
        }
        guard amounts.count == 1, let amount = amounts.first else { throw ExpenseAlertError.ambiguousAmount }
        return amount
    }

    private static func normalizedAmount(_ value: String) -> Decimal? {
        let number = #"^(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+|[0-9]{1,2}(?:,[0-9]{2})+,[0-9]{3})(?:\.[0-9]{1,2})?$"#
        guard value.range(of: number, options: .regularExpression) != nil,
              let amount = Decimal(string: value.replacingOccurrences(of: ",", with: ""), locale: locale),
              !amount.isNaN, amount > .zero else { return nil }
        return amount
    }

    private static func currencyCode(for marker: String) -> String {
        switch marker.uppercased() {
        case "₹", "RS", "RS.": "INR"
        case "$", "US$": "USD"
        case "CA$": "CAD"
        case "AU$": "AUD"
        case "€": "EUR"
        case "£": "GBP"
        default: marker.uppercased()
        }
    }

    private static func merchant(in input: String) -> String? {
        let pattern = #"(?i)\b(?:at|towards|to)\s+(\p{L}[^\n\r]{0,119}?)(?=\s+(?:(?:on|via|using|from|with|ref(?:erence)?|utr|txn)\b|upi\s+ref\b|trans(?:action)?\s+id\b)|[.;](?=\s|$)|$)"#
        let captured = captures(pattern, in: input).first?.first ?? ""
        let merchant = captured.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:-")))
        let mask = #"(?i)^(?:you\b|your\b|a/c\b|account\b|vpa\b|card\b|ending\b)|\p{Nd}(?:[\p{Zs}.\-–]*\p{Nd}){5,}"#
        guard !merchant.isEmpty, !merchant.contains("@"),
              merchant.range(of: mask, options: .regularExpression) == nil,
              !ExpenseText.containsSensitiveFinancialData(merchant) else { return nil }
        return merchant
    }

    private static func paymentMethod(for input: String) -> String {
        let methods: [(pattern: String, label: LocalizedStringResource)] = [
            (#"(?i)\bupi\b"#, "UPI"),
            (#"(?i)\batm\b"#, "ATM"),
            (#"(?i)\bcredit\s+card\b"#, "Credit Card"),
            (#"(?i)\bdebit\s+card\b"#, "Debit Card"),
            (#"(?i)\bcard\b"#, "Card"),
            (#"(?i)\b(?:neft|imps|rtgs|bank transfer)\b"#, "Bank Transfer")
        ]
        return methods.first { input.range(of: $0.pattern, options: .regularExpression) != nil }
            .map { String(localized: $0.label) } ?? String(localized: "Bank")
    }

    private static func transactionDate(in input: String, currency: String) -> Date? {
        let candidates: [(pattern: String, format: String)] = [
            (#"\b([0-9]{4}-[0-9]{2}-[0-9]{2})\b"#, "yyyy-MM-dd"),
            (#"(?i)\b([0-9]{1,2}-[a-z]{3}-[0-9]{4})\b"#, "d-MMM-yyyy"),
            (#"(?i)\b([0-9]{1,2} [a-z]{3} [0-9]{4})\b"#, "d MMM yyyy"),
            (#"(?i)\b([0-9]{1,2}-[a-z]{3}-[0-9]{2})\b"#, "d-MMM-yy"),
            (#"(?i)\b([0-9]{1,2} [a-z]{3} [0-9]{2})\b"#, "d MMM yy")
        ]
        let indiaDates: [(pattern: String, format: String)] = [
            (#"\b([0-9]{1,2}/[0-9]{1,2}/[0-9]{4})\b"#, "d/M/yyyy"),
            (#"\b([0-9]{1,2}/[0-9]{1,2}/[0-9]{2})\b"#, "d/M/yy"),
            (#"\b([0-9]{1,2}-[0-9]{1,2}-[0-9]{4})\b"#, "d-M-yyyy"),
            (#"\b([0-9]{1,2}-[0-9]{1,2}-[0-9]{2})\b"#, "d-M-yy")
        ]
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.isLenient = false
        for candidate in candidates + (currency == "INR" ? indiaDates : []) {
            guard let date = captures(candidate.pattern, in: input).first?.first else { continue }
            formatter.dateFormat = candidate.format
            if let date = formatter.date(from: date) { return date }
        }
        return nil
    }

    private static func fingerprint(for input: String, amount: Amount) -> String {
        let pattern = #"(?i)\b(?:upi\s+ref(?:erence)?(?:\s*(?:no\.?|id))?|ref(?:erence)?(?:\s*(?:no\.?|id|number))?|utr|rrn|(?:txn|transaction)\s+(?:id|ref(?:erence)?))\s*[:#=.-]?\s*([a-z0-9][a-z0-9-]{5,35})\b"#
        let reference = captures(pattern, in: input).lazy.compactMap(\.first)
            .first { $0.filter(\.isNumber).count >= 4 }
        let normalizedInput = input.precomposedStringWithCanonicalMapping.lowercased(with: locale)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let fingerprintMaterial = reference.map {
            ["reference", $0.uppercased(), amount.currency, NSDecimalNumber(decimal: amount.value).stringValue]
                .joined(separator: "|")
        } ?? "message|" + normalizedInput
        return SHA256.hash(data: Data(fingerprintMaterial.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func captures(_ pattern: String, in input: String) -> [[String]] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return expression.matches(in: input, range: range).map { match in
            (1..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: input).map { String(input[$0]) } ?? ""
            }
        }
    }
}
