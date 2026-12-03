import SwiftUI
import UIKit
import WidgetKit

private struct FavoriteSnapshot: Decodable {
    let id: UUID
    let title: String
    let png: Data

    static func read() -> Self? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "WalletAppGroup") as? String,
              !group.isEmpty,
              let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let data = try? Data(contentsOf: folder.appendingPathComponent("favorite-card.json")) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

private struct FavoriteEntry: TimelineEntry {
    let date: Date
    let card: FavoriteSnapshot?
}

private struct FavoriteProvider: TimelineProvider {
    func placeholder(in context: Context) -> FavoriteEntry {
        FavoriteEntry(date: .now, card: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (FavoriteEntry) -> Void) {
        completion(FavoriteEntry(date: .now, card: context.isPreview ? nil : FavoriteSnapshot.read()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<FavoriteEntry>) -> Void) {
        let entry = FavoriteEntry(date: .now, card: FavoriteSnapshot.read())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3600))))
    }
}

private struct FavoriteWidgetView: View {
    let entry: FavoriteEntry

    var body: some View {
        Group {
            if let card = entry.card, let barcode = UIImage(data: card.png) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(card.title).font(.headline).lineLimit(1)
                    Image(uiImage: barcode)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(4)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Favorite card barcode")
                }
                .privacySensitive()
                .widgetURL(URL(string: "iwallet://card/\(card.id.uuidString)"))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "barcode.viewfinder").font(.title2).accessibilityHidden(true)
                    Text("Favorite Card").font(.headline)
                    Text("Open Settings in iWallet to show a favorite barcode.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL(URL(string: "iwallet://"))
            }
        }
        .containerBackground(for: .widget) { Color(.secondarySystemBackground) }
    }
}

@main
struct FavoriteWalletWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FavoriteWalletCard", provider: FavoriteProvider()) {
            FavoriteWidgetView(entry: $0)
        }
        .configurationDisplayName("Favorite Card")
        .description("Open or scan a favorite iWallet card.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
