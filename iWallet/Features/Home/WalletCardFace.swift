import SwiftUI
import UIKit

struct WalletCardFace: View {
    let title: String
    let issuer: String
    let type: CardType
    let theme: CardTheme
    var symbol: String? = nil
    var logo: UIImage? = nil
    var image: UIImage? = nil
    var last4: String? = nil
    var isFavorite = false
    var categoryTitle: String? = nil
    var design: CardDesign = .classic
    var backgroundImage: UIImage? = nil

    var body: some View {
        ZStack {
            if let image = artwork {
                Color.black
                GeometryReader { geometry in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                }
                LinearGradient(
                    colors: [.black.opacity(0.79), .black.opacity(0.2), .black.opacity(0.04), .black.opacity(0.64)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                CardDesignArtwork(theme: theme, design: design)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 11) {
                    if design != .satin { emblem }

                    VStack(alignment: .leading, spacing: 2) {
                        if title.isEmpty {
                            Text("Untitled Card").font(titleFont)
                        } else {
                            Text(title).font(titleFont)
                        }
                        if !issuer.isEmpty {
                            Text(issuer)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.92))
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if design == .satin { emblem }

                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.subheadline)
                            .foregroundStyle(.yellow)
                            .accessibilityLabel("Favorite")
                    }
                }

                Spacer(minLength: 0)

                if design == .minimal, artwork == nil {
                    Rectangle()
                        .fill(.white.opacity(0.18))
                        .frame(height: 1)
                        .accessibilityHidden(true)
                }

                HStack(spacing: 8) {
                    cardBadge
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if type == .payment, let last4, !last4.isEmpty {
                        Text("•••• \(last4)")
                            .font(.callout.monospacedDigit().weight(.medium))
                            .lineLimit(1)
                    }
                }
                .minimumScaleFactor(0.6)
            }
            .fontDesign(.rounded)
            .foregroundStyle(.white)
            .padding(16)
        }
        .clipShape(.rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
    }

    private var artwork: UIImage? {
        type == .payment ? nil : (backgroundImage ?? image)
    }

    private var titleFont: Font {
        design == .minimal ? .title3.weight(.medium) : .title3.weight(.bold)
    }

    @ViewBuilder
    private var cardBadge: some View {
        if let categoryTitle, !categoryTitle.isEmpty {
            Text(categoryTitle)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.black.opacity(0.28), in: Capsule())
                .overlay { Capsule().strokeBorder(.white.opacity(0.2)) }
        } else {
            Text(type.label)
                .foregroundStyle(.white.opacity(0.88))
        }
    }

    private var emblem: some View {
        ZStack {
            RoundedRectangle(cornerRadius: design == .minimal ? 7 : 11)
                .fill(.white.opacity(design == .minimal ? 0.09 : 0.16))
            if type != .payment, let logo {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            } else {
                Image(systemName: symbol ?? type.icon)
                    .font(.system(size: 17, weight: .semibold))
            }
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

private struct CardDesignArtwork: View {
    let theme: CardTheme
    let design: CardDesign

    private var base: Color { theme.colors.first ?? .blue }
    private var accent: Color { theme.colors.dropFirst().first ?? base }

    var body: some View {
        ZStack {
            switch design {
            case .classic:
                LinearGradient(colors: theme.colors, startPoint: .bottomLeading, endPoint: .topTrailing)
                GeometryReader { geometry in
                    let width = geometry.size.width
                    Circle()
                        .fill(.white.opacity(0.11))
                        .frame(width: width * 0.72, height: width * 0.72)
                        .position(x: width * 0.94, y: geometry.size.height * 1.15)
                    Circle()
                        .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                        .frame(width: width * 0.54, height: width * 0.54)
                        .position(x: width * 0.89, y: geometry.size.height * 1.12)
                }
            case .satin:
                LinearGradient(colors: [base, accent, base], startPoint: .bottomTrailing, endPoint: .topLeading)
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.35),
                        .init(color: .white.opacity(0.05), location: 0.44),
                        .init(color: .white.opacity(0.26), location: 0.6),
                        .init(color: .white.opacity(0.04), location: 0.78),
                        .init(color: .clear, location: 0.85)
                    ],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
            case .contour:
                RadialGradient(colors: [accent, base, .black], center: .bottomTrailing, startRadius: 20, endRadius: 460)
                CardPattern()
            case .minimal:
                LinearGradient(colors: [.black, base, base.opacity(0.92)], startPoint: .bottomLeading, endPoint: .topTrailing)
                Rectangle()
                    .fill(accent)
                    .frame(width: 5)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            LinearGradient(
                colors: [.black.opacity(0.34), .clear, .black.opacity(0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .accessibilityHidden(true)
    }
}

private struct CardPattern: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .trailing) {
                ForEach(0..<6) { index in
                    Capsule()
                        .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                        .frame(
                            width: geometry.size.width * (0.46 + CGFloat(index) * 0.095),
                            height: geometry.size.height * (0.44 + CGFloat(index) * 0.19)
                        )
                }
            }
            .rotationEffect(.degrees(-32))
            .position(x: geometry.size.width * 0.98, y: geometry.size.height * 0.84)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct StarterCardView: View {
    let add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StarterCardArtwork()
                .frame(height: 185)

            VStack(alignment: .leading, spacing: 12) {
                Text("Get Started")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Keep memberships, tickets, and the cards you use together.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: add) {
                    Label("Add", systemImage: "plus")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("wallet.start.add")
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(WalletGlassSurface(shape: UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26)))
        }
        .clipShape(.rect(cornerRadius: 26))
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(.primary.opacity(0.09), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

private struct StarterCardArtwork: View {
    private let palette: [Color] = [
        Color(red: 0.36, green: 0.30, blue: 0.83),
        Color(red: 0.95, green: 0.39, blue: 0.25),
        Color(red: 0.27, green: 0.68, blue: 0.58),
        Color(red: 0.20, green: 0.42, blue: 0.83)
    ]

    var body: some View {
        GeometryReader { geometry in
            let cardWidth = min(geometry.size.width * 0.32, 118)
            ZStack {
                Color(red: 0.13, green: 0.14, blue: 0.24)
                Circle()
                    .fill(.white.opacity(0.05))
                    .frame(width: 232)
                Circle()
                    .strokeBorder(.white.opacity(0.12))
                    .frame(width: 190)

                ForEach(palette.indices, id: \.self) { index in
                    let slot = CGFloat(index) - 1.5
                    miniCard(color: palette[index])
                        .frame(width: cardWidth, height: cardWidth * 0.68)
                        .rotationEffect(.degrees(Double(slot * 18)))
                        .offset(x: slot * cardWidth * 0.42, y: abs(slot) * 9 - 3)
                        .zIndex(Double(index))
                }
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }

    private func miniCard(color: Color) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white.opacity(0.28))
            VStack(alignment: .leading, spacing: 5) {
                Circle()
                    .fill(.white.opacity(0.82))
                    .frame(width: 13, height: 13)
                Spacer()
                Capsule()
                    .fill(.white.opacity(0.65))
                    .frame(width: 25, height: 3)
                Capsule()
                    .fill(.white.opacity(0.32))
                    .frame(width: 15, height: 3)
            }
            .padding(10)
        }
        .shadow(color: .black.opacity(0.32), radius: 11, x: 0, y: 8)
    }
}
