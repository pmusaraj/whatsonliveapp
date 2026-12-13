import Foundation
import ImageIO
import UIKit

final class ChannelLogoCache: @unchecked Sendable {
    static let shared = ChannelLogoCache()

    private let memoryCache: NSCache<NSString, UIImage>
    private let session: URLSession
    private let coordinator: Coordinator

    private actor Coordinator {
        private let failureCooldown: Duration = .seconds(300)
        private let maxFailureEntries = 500
        private var inFlight: [String: Task<UIImage?, Never>] = [:]
        private var recentFailures: [String: ContinuousClock.Instant] = [:]

        func load(
            cacheKey: String,
            url: URL,
            maxPixelSize: Int,
            session: URLSession,
            storeInCache: @escaping @Sendable (UIImage, Int) -> Void
        ) async -> UIImage? {
            if let existingTask = inFlight[cacheKey] {
                return await existingTask.value
            }

            if let failedAt = recentFailures[cacheKey] {
                if ContinuousClock.now - failedAt < failureCooldown {
                    return nil
                }
                recentFailures.removeValue(forKey: cacheKey)
            }

            let task = Task<UIImage?, Never> {
                var request = URLRequest(url: url)
                request.timeoutInterval = 10
                guard let (data, response) = try? await session.data(for: request) else {
                    return nil
                }
                if let httpResponse = response as? HTTPURLResponse,
                   !(200 ... 299).contains(httpResponse.statusCode) {
                    return nil
                }
                guard let thumbnail = await Task.detached(priority: .utility, operation: {
                    ChannelLogoCache.downsample(data: data, maxPixelSize: maxPixelSize)
                }).value else {
                    return nil
                }
                let cost = thumbnail.cgImage.map { $0.bytesPerRow * $0.height } ?? 1
                storeInCache(thumbnail, cost)
                return thumbnail
            }

            inFlight[cacheKey] = task
            let image = await task.value
            inFlight.removeValue(forKey: cacheKey)

            if image == nil {
                if recentFailures.count >= maxFailureEntries {
                    recentFailures.removeAll(keepingCapacity: true)
                }
                recentFailures[cacheKey] = ContinuousClock.now
            }

            return image
        }
    }

    init() {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        cache.totalCostLimit = 16 * 1024 * 1024
        self.memoryCache = cache

        let urlCache = URLCache(
            memoryCapacity: 8 * 1024 * 1024,
            diskCapacity: 50 * 1024 * 1024
        )
        let config = URLSessionConfiguration.default
        config.urlCache = urlCache
        config.requestCachePolicy = .useProtocolCachePolicy
        config.timeoutIntervalForRequest = 10
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)
        self.coordinator = Coordinator()
    }

    static func bucketedPixelSize(forPoints size: Double, scale: CGFloat) -> Int {
        let pixels = ceil(size * max(Double(scale), 1.0))
        return pixels <= 120 ? 120 : 240
    }

    func cachedImage(for url: URL, maxPixelSize: Int) -> UIImage? {
        memoryCache.object(forKey: Self.cacheKey(url: url, maxPixelSize: maxPixelSize) as NSString)
    }

    func loadImage(for url: URL, maxPixelSize: Int) async -> UIImage? {
        let key = Self.cacheKey(url: url, maxPixelSize: maxPixelSize)
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached
        }
        return await coordinator.load(
            cacheKey: key,
            url: url,
            maxPixelSize: maxPixelSize,
            session: session,
            storeInCache: { [weak self] image, cost in
                self?.storeImage(image, forKey: key, cost: cost)
            }
        )
    }

    private func storeImage(_ image: UIImage, forKey key: String, cost: Int) {
        memoryCache.setObject(image, forKey: key as NSString, cost: cost)
    }

    private static func cacheKey(url: URL, maxPixelSize: Int) -> String {
        "\(maxPixelSize)|\(url.absoluteString)"
    }

    private nonisolated static func downsample(data: Data, maxPixelSize: Int) -> UIImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
