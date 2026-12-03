import SwiftData
import SwiftUI

struct AutoFillView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicType
    @AppStorage("wallet.autofill.introAccepted") private var introAccepted = false
    @Query(sort: \WalletCard.sortOrder) private var cards: [WalletCard]

    private var paymentCards: [WalletCard] { cards.filter { $0.type == .payment } }

    var body: some View {
        NavigationStack {
            Group {
                if introAccepted {
                    savedCards
                } else {
                    introduction
                }
            }
            .modifier(WalletMenuCanvas(maxWidth: 700))
            .navigationTitle("AutoFill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WalletMenuClose { dismiss() } }
            }
        }
    }

    private var savedCards: some View {
        Group {
            if paymentCards.isEmpty {
                ScrollView {
                    WalletMenuEmpty(icon: "creditcard", title: "No Saved Payment Cards",
                                    message: "Add a Bank/Payment card to iWallet to see its last four digits here.")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .containerRelativeFrame(.vertical)
                }
            } else {
                List(paymentCards) { card in
                    WalletMenuValues {
                        HStack(spacing: 12) {
                            MiniPaymentCard(tint: card.theme.colors.first ?? .indigo)
                                .frame(width: 40, height: 27)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(card.title).font(.headline)
                                if !card.issuer.isEmpty {
                                    Text(card.issuer)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } trailing: {
                        if !card.last4.isEmpty {
                            Text("•••• \(card.last4)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Last four digits \(card.last4)")
                        }
                    }
                    .modifier(WalletMenuRecordSurface())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    .accessibilityElement(children: .combine)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private var introduction: some View {
        ScrollView {
            Group {
                if dynamicType.isAccessibilitySize {
                    compactIntroduction
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 28) {
                            illustration.frame(width: 270)
                            introductionText.frame(minWidth: 264, maxWidth: 360)
                        }
                        compactIntroduction
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
    }

    private var compactIntroduction: some View {
        VStack(alignment: .leading, spacing: 24) {
            illustration
            introductionText
        }
        .frame(maxWidth: 500)
    }

    private var introductionText: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Use AutoFill Cards")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Keep a reference to your saved payment cards. See the card name, issuer and last four digits in one place.")
                    .foregroundStyle(.secondary)
            }

            continueButton

            Button {
                dismiss()
            } label: {
                Text("Not Now").frame(maxWidth: .infinity)
            }
            .buttonStyle(WalletGlassButtonStyle())
        }
    }

    private var continueButton: some View {
        let button = Button {
            introAccepted = true
        } label: {
            Text("Continue").frame(maxWidth: .infinity)
        }
        return Group {
            if #available(iOS 26.0, *) {
                button.buttonStyle(.glassProminent)
            } else {
                button.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
    }

    private var illustration: some View {
        ZStack {
            MiniPaymentCard(tint: Color(red: 0.31, green: 0.27, blue: 0.69))
                .frame(width: 126, height: 80)
                .rotationEffect(.degrees(-16))
                .offset(x: -42, y: 5)
            MiniPaymentCard(tint: Color(red: 0.19, green: 0.56, blue: 0.62))
                .frame(width: 126, height: 80)
                .rotationEffect(.degrees(15))
                .offset(x: 41, y: -13)
            MiniPaymentCard(tint: Color(red: 0.38, green: 0.34, blue: 0.78))
                .frame(width: 126, height: 80)
                .rotationEffect(.degrees(3))
                .offset(x: 8, y: 26)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 32)))
        .accessibilityHidden(true)
    }
}

private struct MiniPaymentCard: View {
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            RoundedRectangle(cornerRadius: width * 0.115)
                .fill(tint.gradient)
                .overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: width * 0.025)
                        .fill(.white.opacity(0.48))
                        .frame(width: width * 0.23, height: height * 0.20)
                        .padding(width * 0.13)
                }
                .overlay(alignment: .bottomTrailing) {
                    Capsule()
                        .fill(.white.opacity(0.58))
                        .frame(width: width * 0.31, height: max(height * 0.07, 2))
                        .padding(width * 0.13)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: width * 0.115)
                        .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                }
        }
    }
}
