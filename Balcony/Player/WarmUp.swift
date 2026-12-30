import AVFoundation
import Network

/// Reads a film's index while its page is still open, so Watch starts right away instead of after ten seconds.
/// Only on Wi-Fi: nobody should pay for a film they just looked at. The last one stays ready for the next time.
@MainActor
final class WarmUp {
    private let network = NWPathMonitor()
    private var film: (url: URL, asset: AVURLAsset)?

    init() { network.start(queue: .global(qos: .utility)) }

    func prepare(_ s: StreamItem?) {
        guard let s, let url = s.playURL, film?.url != url, network.currentPath.status == .satisfied, !network.currentPath.isExpensive else { return }
        Task { _ = try? await open(url, s.headers).load(.isPlayable, .duration, .tracks) }
    }

    /// The film that was read in advance, if it is this one.
    func ready(_ url: URL) -> AVURLAsset? { film?.url == url ? film?.asset : nil }

    /// A film from the quickest server that has it.
    func open(_ url: URL, _ headers: [String: String]) async -> AVURLAsset {
        let place = await Mirrors.shared.quickest(url)
        if let same = ready(url) { return same }
        let asset = AVURLAsset(url: place, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        if !url.isFileURL { film = (url, asset) }
        return asset
    }
    /// After a failure the next try has to start from nothing.
    func drop() { if let film { Mirrors.shared.forget(film.url) }; film = nil }
}
