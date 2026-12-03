import Foundation
import SwiftUI

struct WalletMenuClose: View {
    let action: () -> Void

    var body: some View {
        WalletMenuToolbarButton(icon: "xmark", label: "Close", action: action)
    }
}

struct WalletMenuToolbarButton: View {
    let icon: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            button
        } else {
            button.buttonStyle(WalletGlassButtonStyle())
        }
    }

    private var button: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
        }
        .accessibilityLabel(label)
    }
}

struct WalletMenuCanvas: ViewModifier {
    var maxWidth: CGFloat = 650

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                WalletBackdrop()
            }
    }
}

struct WalletMenuRecordSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 24)))
            .contentShape(RoundedRectangle(cornerRadius: 24))
    }
}

struct WalletMenuValues<Leading: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        if dynamicType.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    leading().fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    trailing().fixedSize(horizontal: true, vertical: false)
                }
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 5) {
            leading()
            trailing()
        }
    }
}

struct WalletMenuSymbol: View {
    let icon: String
    var tint: Color = .accentColor

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 37, height: 37)
            .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

struct WalletMenuEmpty: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 72, height: 72)
                .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 25)))
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .frame(maxWidth: 440)
    }
}

struct WalletMoneyFields: View {
    @Binding var amount: String
    @Binding var currencyCode: String

    private var currencyCodes: [String] {
        Set(Locale.commonISOCurrencyCodes + [currencyCode]).sorted()
    }

    var body: some View {
        TextField("Amount", text: $amount)
            .keyboardType(.decimalPad)
            .accessibilityIdentifier("amountField")
        Picker("Currency", selection: $currencyCode) {
            ForEach(currencyCodes, id: \.self) { code in
                Text(code).tag(code)
            }
        }
        .pickerStyle(.navigationLink)
    }

    static func display(_ amount: Decimal) -> String {
        amount.formatted(.number.grouping(.never).precision(.fractionLength(0...18)))
    }

    static func parse(_ amount: String, locale: Locale) -> Decimal? {
        let trimmed = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = locale.decimalSeparator ?? "."
        let parts = trimmed.components(separatedBy: separator)
        guard (1...2).contains(parts.count),
              parts.joined().count <= 18,
              parts.joined().count > 0 else { return nil }

        let decimalParts = parts.map { part -> String? in
            var digits = ""
            for character in part {
                guard let digit = character.wholeNumberValue, (0...9).contains(digit) else { return nil }
                digits.append(String(digit))
            }
            return digits
        }
        let digits = decimalParts.compactMap { $0 }
        guard digits.count == parts.count else { return nil }
        let whole = digits[0].isEmpty ? "0" : digits[0]
        let fractional = digits.count > 1 ? digits[1] : ""
        let canonical = fractional.isEmpty ? whole : "\(whole).\(fractional)"
        return Decimal(string: canonical, locale: Locale(identifier: "en_US_POSIX"))
    }
}

struct WalletMenuError: LocalizedError {
    var errorDescription: String? {
        String(localized: "iWallet couldn’t save this change. Try again.")
    }
}
