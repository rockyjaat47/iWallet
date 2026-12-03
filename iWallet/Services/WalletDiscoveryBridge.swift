import CoreSpotlight
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

struct WalletDiscoveryBridge: View {
    static let spotlightPreferenceKey = "wallet.spotlight.enabled"

    @Query(sort: \WalletCard.sortOrder) private var cards: [WalletCard]
    @AppStorage(WalletDiscoveryBridge.spotlightPreferenceKey) private var spotlightEnabled = true
    @AppStorage(FavoriteWidgetPublisher.preferenceKey) private var widgetEnabled = false
    @Environment(WalletSecurity.self) private var security
    @Environment(\.scenePhase) private var scenePhase

    private struct IndexItem: Hashable {
        let id: UUID
        let title: String
    }

    private struct WidgetInput: Equatable {
        let id: UUID
        let title: String
        let format: BarcodeFormat
        let payload: String
    }

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .task(id: spotlightInput) {
                updateSpotlight(spotlightInput)
            }
            .onChange(of: widgetInput, initial: true) { _, input in
                if let input {
                    FavoriteWidgetPublisher.publish(
                        id: input.id, title: input.title, payload: input.payload, format: input.format
                    )
                } else if scenePhase == .active || security.isEnabled || !widgetEnabled {
                    FavoriteWidgetPublisher.clear()
                }
            }
    }

    private var spotlightInput: [IndexItem] {
        spotlightEnabled ? cards.map { IndexItem(id: $0.id, title: $0.title) } : []
    }

    private var widgetInput: WidgetInput? {
        guard scenePhase == .active, widgetEnabled, !security.isEnabled,
              WalletConfiguration.appGroup != nil else { return nil }
        for card in cards where card.isFavorite {
            guard let format = card.barcodeFormat, let secrets = try? WalletStore.secrets(for: card),
                  !secrets.barcodePayload.isEmpty else { continue }
            return WidgetInput(id: card.id, title: card.title, format: format, payload: secrets.barcodePayload)
        }
        return nil
    }

    private func updateSpotlight(_ input: [IndexItem]) {
        guard !Task.isCancelled else { return }
        let items = input.map { card in
            let attributes = CSSearchableItemAttributeSet(contentType: .item)
            attributes.title = card.title
            let item = CSSearchableItem(
                uniqueIdentifier: card.id.uuidString,
                domainIdentifier: WalletSpotlightIndex.domain,
                attributeSet: attributes
            )
            item.expirationDate = .distantFuture
            return item
        }
        WalletSpotlightIndex.replace(with: items)
    }
}

@MainActor
private enum WalletSpotlightIndex {
    static let domain = "iwallet.cards"
    private static var pendingUpdate: Task<Void, Never>?

    static func replace(with items: [CSSearchableItem]) {
        let previous = pendingUpdate
        pendingUpdate = Task {
            await previous?.value
            let index = CSSearchableIndex.default()
            do {
                try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
                if !items.isEmpty { try await index.indexSearchableItems(items) }
            } catch {
                // Spotlight availability doesn’t affect access to the wallet.
            }
        }
    }
}

@MainActor
enum FavoriteWidgetPublisher {
    static let preferenceKey = "wallet.widget.enabled"

    private static var file: URL? {
        guard let name = WalletConfiguration.appGroup,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) else { return nil }
        return root.appendingPathComponent("favorite-card.json")
    }

    static func publish(id: UUID, title: String, payload: String, format: BarcodeFormat) {
        guard let file else { return }
        do {
            let image = try BarcodeRenderer.image(payload: payload, format: format)
            guard let png = image.pngData() else { clear(); return }
            let snapshot = Snapshot(id: id, title: title, png: png)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let output = try encoder.encode(snapshot)
            if let previous = try? Data(contentsOf: file), previous == output { return }
            try output.write(to: file, options: [.atomic, .completeFileProtection])
            WidgetCenter.shared.reloadTimelines(ofKind: "FavoriteWalletCard")
        } catch {
            clear()
        }
    }

    static func clear() {
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        try? FileManager.default.removeItem(at: file)
        WidgetCenter.shared.reloadTimelines(ofKind: "FavoriteWalletCard")
    }

    private struct Snapshot: Codable {
        let id: UUID
        let title: String
        let png: Data
    }
}
