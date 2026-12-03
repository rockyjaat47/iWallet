import SwiftUI

struct WalletDashboard: View {
    let cardCount: Int
    let favoriteCount: Int
    let openSpending: () -> Void
    let openOrders: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            overview

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    spendingButton
                    ordersButton
                }
                VStack(spacing: 10) {
                    spendingButton
                    ordersButton
                }
            }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Your Wallet", systemImage: "wallet.pass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.86))
                .accessibilityAddTraits(.isHeader)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 24) {
                    cardCountLabel
                    Spacer(minLength: 8)
                    favoriteCountLabel
                }
                VStack(alignment: .leading, spacing: 14) {
                    cardCountLabel
                    favoriteCountLabel
                }
            }
        }
        .padding(21)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.07, green: 0.17, blue: 0.21), Color(red: 0.08, green: 0.33, blue: 0.30)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                DashboardPattern()
                LinearGradient(
                    colors: [.black.opacity(0.32), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .strokeBorder(.white.opacity(0.14))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }

    private var cardCountLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(cardCount, format: .number)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text("Saved cards")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.83))
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }

    private var favoriteCountLabel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(favoriteCount, format: .number)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
            Label("Favorites", systemImage: "star")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.83))
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }

    private var spendingButton: some View {
        quickAction("Spending", icon: "chart.bar.xaxis", emphasized: true, action: openSpending)
            .accessibilityIdentifier("wallet.spending")
    }

    private var ordersButton: some View {
        quickAction("Orders", icon: "shippingbox", emphasized: false, action: openOrders)
            .accessibilityIdentifier("wallet.quick.orders")
    }

    private func quickAction(
        _ title: LocalizedStringKey,
        icon: String,
        emphasized: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(emphasized ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .padding(12)
            .frame(minHeight: 50)
            .contentShape(RoundedRectangle(cornerRadius: 15))
            .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 15), interactive: true))
        }
        .buttonStyle(.plain)
    }
}

private struct DashboardPattern: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<6 {
                let offset = CGFloat(index) * 13
                var arc = Path()
                arc.move(to: CGPoint(x: size.width * 0.39 + offset, y: size.height + 11))
                arc.addQuadCurve(
                    to: CGPoint(x: size.width + 22, y: -size.height * 0.22 + offset),
                    control: CGPoint(x: size.width * 0.68 + offset, y: size.height * 0.12 + offset)
                )
                context.stroke(arc, with: .color(.white.opacity(0.12)), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
    }
}
