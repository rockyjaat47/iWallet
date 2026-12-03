import SwiftData
import SwiftUI
import UIKit

enum WalletCardFilter: Hashable, Identifiable {
    case all
    case favorites
    case category(String)

    var id: Self { self }

    var accessibilityID: String {
        switch self {
        case .all: "wallet.filter.all"
        case .favorites: "wallet.filter.favorites"
        case .category(let category): "wallet.filter.category.\(category)"
        }
    }
}

@MainActor
@Observable
final class WalletHomeViewModel {
    var selectedID: UUID?
    var searchText = ""
    var filter: WalletCardFilter = .all
    var error: String?
    private var shareDirectory: URL?

    func filters(from cards: [WalletCard]) -> [WalletCardFilter] {
        var names = [String: String]()
        for card in cards {
            if let name = card.categoryName {
                let key = categoryKey(for: name)
                if names[key] == nil { names[key] = name }
            }
        }
        let categories = names.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let favorites: [WalletCardFilter] = cards.contains(where: \.isFavorite) ? [.favorites] : []
        return [.all] + favorites + categories.map(WalletCardFilter.category)
    }

    func filtered(from cards: [WalletCard], filter: WalletCardFilter) -> [WalletCard] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return cards.filter { card in
            guard matches(card, filter: filter) else { return false }
            return query.isEmpty ||
                card.title.localizedStandardContains(query) ||
                card.issuer.localizedStandardContains(query) ||
                card.categoryName?.localizedStandardContains(query) == true ||
                String(localized: card.type.label).localizedStandardContains(query)
        }
    }

    private func matches(_ card: WalletCard, filter: WalletCardFilter) -> Bool {
        switch filter {
        case .all: true
        case .favorites: card.isFavorite
        case .category(let name): card.categoryName.map(categoryKey(for:)) == categoryKey(for: name)
        }
    }

    private func categoryKey(for name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    func duplicate(_ card: WalletCard, in context: ModelContext) {
        do {
            _ = try WalletStore.duplicate(card, in: context)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func delete(_ card: WalletCard, in context: ModelContext) {
        do {
            let identifier = card.id
            try WalletStore.delete(card, in: context)
            if selectedID == identifier {
                selectedID = nil
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func setFavorite(_ isFavorite: Bool, for card: WalletCard, in context: ModelContext) {
        do {
            try WalletStore.setFavorite(isFavorite, for: card, in: context)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func reorder(_ cards: [WalletCard], in context: ModelContext) {
        do {
            try WalletStore.reorder(cards, in: context)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func prepareShare(for card: WalletCard) -> WalletShareItem? {
        removeShareFiles()

        let face = WalletCardFace(
            title: card.title, issuer: card.displayFields.contains(.issuer) ? card.issuer : "",
            type: card.type, theme: card.theme,
            logo: thumbnail(for: card.logoImage),
            image: thumbnail(for: card.frontImage),
            last4: card.displayFields.contains(.last4) ? card.last4 : nil,
            isFavorite: card.isFavorite, categoryTitle: card.categoryName, design: card.design,
            backgroundImage: card.type == .payment ? nil : thumbnail(for: card.backgroundImage)
        )

        var barcode: UIImage?
        if let format = card.barcodeFormat,
           let secrets = try? WalletStore.secrets(for: card),
           !secrets.barcodePayload.isEmpty {
            barcode = try? BarcodeRenderer.image(payload: secrets.barcodePayload, format: format)
        }

        let renderer = ImageRenderer(content: VStack(spacing: 12) {
            face.frame(width: 380, height: 230)
            if let barcode {
                Image(uiImage: barcode)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(maxWidth: 330, maxHeight: 220)
                    .padding(16)
                    .background(.white)
            }
        }
        .frame(width: 396)
        .padding(.vertical, 8)
        .background(Color(red: 0.07, green: 0.08, blue: 0.12)))
        renderer.scale = 3

        guard let image = renderer.uiImage, let png = image.pngData() else {
            error = String(localized: "iWallet could not render this card as an image.")
            return nil
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iWallet-Share-\(UUID().uuidString)", isDirectory: true)
        let file = directory.appendingPathComponent("iWallet Card.png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            shareDirectory = directory
            try png.write(to: file, options: [.atomic, .completeFileProtection])
            return WalletShareItem(title: card.title, image: image, file: file)
        } catch {
            removeShareFiles()
            self.error = error.localizedDescription
            return nil
        }
    }

    func removeShareFiles() {
        guard let shareDirectory else { return }
        try? FileManager.default.removeItem(at: shareDirectory)
        self.shareDirectory = nil
    }
}

struct WalletShareItem: Identifiable {
    var id: URL { file }
    let title: String
    let image: UIImage
    let file: URL
}

struct WalletSharePreview: View {
    let item: WalletShareItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image(uiImage: item.image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 420)
                        .clipShape(.rect(cornerRadius: 18))
                        .accessibilityLabel(item.title)

                    ShareLink(item: item.file, preview: SharePreview(item.title, image: Image(uiImage: item.image))) {
                        Label("Share Image", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Share Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", action: { dismiss() })
                }
            }
        }
    }
}
