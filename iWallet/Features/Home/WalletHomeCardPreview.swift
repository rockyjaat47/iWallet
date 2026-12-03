import ImageIO
import SwiftUI
import UIKit

struct WalletHomeCardPreview: View {
    let card: WalletCard
    let showPrivateImages: Bool

    @State private var artwork = Artwork()

    var body: some View {
        let request = ArtworkRequest(card: card, showPrivateImages: showPrivateImages)
        let ready = artwork.request == request
        WalletCardFace(
            title: card.title,
            issuer: card.displayFields.contains(.issuer) ? card.issuer : "",
            type: card.type,
            theme: card.theme,
            logo: ready ? artwork.logo : nil,
            image: ready ? artwork.front : nil,
            last4: card.displayFields.contains(.last4) ? card.last4 : nil,
            isFavorite: card.isFavorite,
            categoryTitle: card.categoryName,
            design: card.design,
            backgroundImage: ready ? artwork.background : nil
        )
        .task(id: request, priority: .utility) {
            artwork = Artwork()
            if request.isEmpty { return }
            let cache = WalletThumbnailCache.shared
            let background = await cache.thumbnail(named: request.background, maxPixels: 640, cacheResult: true)
            guard !Task.isCancelled else { return }
            let frontName = background == nil ? request.front : nil
            let front = await cache.thumbnail(named: frontName, maxPixels: 640, cacheResult: false)
            guard !Task.isCancelled else { return }
            let logo = await cache.thumbnail(named: request.logo, maxPixels: 160, cacheResult: false)
            guard !Task.isCancelled else { return }
            artwork = Artwork(
                request: request,
                logo: logo.map { UIImage(cgImage: $0) },
                front: front.map { UIImage(cgImage: $0) },
                background: background.map { UIImage(cgImage: $0) }
            )
        }
        .onDisappear { artwork = Artwork() }
    }

    private struct Artwork {
        var request: ArtworkRequest?
        var logo: UIImage?
        var front: UIImage?
        var background: UIImage?
    }

    private struct ArtworkRequest: Equatable {
        let logo: String?
        let front: String?
        let background: String?

        init(card: WalletCard, showPrivateImages: Bool) {
            let allowsImages = card.type != .payment
            background = allowsImages ? card.backgroundImage : nil
            logo = allowsImages && showPrivateImages ? card.logoImage : nil
            front = allowsImages && showPrivateImages ? card.frontImage : nil
        }

        var isEmpty: Bool { logo == nil && front == nil && background == nil }
    }
}

private actor WalletThumbnailCache {
    static let shared = WalletThumbnailCache()

    private let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 24
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    func thumbnail(named file: String?, maxPixels: Int, cacheResult: Bool) -> CGImage? {
        guard !Task.isCancelled, let file else { return nil }
        let key = "\(file):\(maxPixels)" as NSString
        if cacheResult, let cached = cache.object(forKey: key) { return cached }

        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true
        ] as [CFString: Any]

        guard let data = ImageStore.load(file),
              let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
        else {
            return nil
        }
        if cacheResult {
            cache.setObject(thumbnail, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
        }
        return thumbnail
    }
}
