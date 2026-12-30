import SwiftUI
import ImageIO
import Vision
import os

/// Loads pictures once, shrinks them to the size they are shown at, and keeps them on the phone.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()
    private let memory = NSCache<NSString, UIImage>()
    private let disk = URLCache(memoryCapacity: 8_000_000, diskCapacity: 500_000_000, directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appending(path: "Pictures"))
    private let session: URLSession
    /// One picture at a time and never on Swift's own threads: reading blocks its thread, and a few at once would lock up the app.
    private let reader = DispatchQueue(label: "com.yezirworks.balcony.reader", qos: .userInitiated)
    private let titled = OSAllocatedUnfairLock(initialState: UserDefaults.standard.dictionary(forKey: "titled") as? [String: Bool] ?? [:])

    private init() {
        memory.totalCostLimit = 180_000_000
        let c = URLSessionConfiguration.default
        c.urlCache = disk
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 20
        c.httpMaximumConnectionsPerHost = 8
        session = URLSession(configuration: c)
    }

    private func key(_ url: String, _ pixels: Int) -> NSString { "\(pixels)|\(url)" as NSString }
    func ready(_ url: String?, pixels: Int) -> UIImage? { url.flatMap { memory.object(forKey: key($0, pixels)) } }

    func load(_ url: String, pixels: Int) async -> UIImage? {
        if let hit = memory.object(forKey: key(url, pixels)) { return hit }
        guard let link = URL(string: url) else { return nil }
        let data: Data
        if link.isFileURL {
            guard let d = try? Data(contentsOf: link) else { return nil }
            data = d
        } else {
            guard let (d, r) = try? await session.data(from: link), (r as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true else { return nil }
            data = d
        }
        let image = await Task.detached(priority: .userInitiated) { Self.shrink(data, to: pixels) }.value
        if let image { memory.setObject(image, forKey: key(url, pixels), cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)) }
        return image
    }

    private static func shrink(_ data: Data, to pixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    /// Whether a picture has a big title printed on it. The phone reads the picture itself and remembers the answer.
    func hasTitle(_ url: String) async -> Bool {
        if let known = titled.withLock({ $0[url] }) { return known }
        guard let picture = await load(url, pixels: 900)?.cgImage else { return false }
        let found: Bool? = await withCheckedContinuation { done in
            reader.async {
                let r = VNRecognizeTextRequest()
                r.usesLanguageCorrection = false
                r.minimumTextHeight = 0.06
                guard (try? VNImageRequestHandler(cgImage: picture).perform([r])) != nil else { done.resume(returning: nil); return }
                done.resume(returning: (r.results ?? []).contains { $0.boundingBox.width > 0.25 && $0.boundingBox.height > 0.08 && $0.confidence >= 0.5 })
            }
        }
        guard let found else { return false }
        UserDefaults.standard.set(titled.withLock { $0[url] = found; return $0 }, forKey: "titled")
        return found
    }

    func size() -> Int { disk.currentDiskUsage }
    func empty() { memory.removeAllObjects(); disk.removeAllCachedResponses() }
}

struct RemoteImage<Fallback: View>: View {
    let url: String?
    var pixels: Int = 600
    var fit: ContentMode = .fill
    var onLoad: ((UIImage) -> Void)? = nil
    @ViewBuilder var fallback: () -> Fallback

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image = image ?? ImageStore.shared.ready(url, pixels: pixels) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fit).transition(.opacity)
            } else if failed || url == nil {
                fallback()
            } else if fit == .fill {
                Rectangle().fill(.white.opacity(0.07))
            }
        }
        .task(id: url) {
            image = nil
            failed = false
            guard let url else { return }
            if let hit = ImageStore.shared.ready(url, pixels: pixels) { image = hit; onLoad?(hit); return }
            let got = await ImageStore.shared.load(url, pixels: pixels)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { image = got; failed = got == nil }
            if let got { onLoad?(got) }
        }
    }
}

extension RemoteImage where Fallback == Color {
    init(url: String?, pixels: Int = 600, fit: ContentMode = .fill, onLoad: ((UIImage) -> Void)? = nil) {
        self.init(url: url, pixels: pixels, fit: fit, onLoad: onLoad) { Color.white.opacity(0.07) }
    }
}

extension UIImage {
    /// One colour that stands for the whole picture, calmed down so it can light a page without taking it over.
    var light: Color? {
        guard let cg = cgImage else { return nil }
        let n = 12
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .medium
        c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, sum = 0.0
        for i in stride(from: 0, to: n * n * 4, by: 4) {
            let (x, y, z) = (Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255)
            let hi = max(x, y, z), lo = min(x, y, z)
            let weight = 0.04 + (hi - lo) * (0.3 + hi)
            r += x * weight; g += y * weight; b += z * weight; sum += weight
        }
        guard sum > 0 else { return nil }
        r /= sum; g /= sum; b /= sum
        let grey = 0.3 * r + 0.59 * g + 0.11 * b, keep = 0.6
        let lift = 0.68 / max(0.2, max(r, g, b))
        func calm(_ v: Double) -> Double { min(1, (grey + (v - grey) * keep) * lift) }
        return Color(red: calm(r), green: calm(g), blue: calm(b))
    }
}
