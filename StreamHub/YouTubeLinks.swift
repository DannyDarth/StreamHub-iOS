import Foundation

/// YouTube links from outside StreamHub: "Open in StreamHub" in the share sheet, or
/// streamhub://open?url=<link> (Shortcuts, other apps). The video opens in StreamHub's player.
@MainActor
final class YouTubeLinks: ObservableObject {
    static let shared = YouTubeLinks()

    /// A video waiting for the YouTube tab to open it.
    @Published var pending: YTVideo?

    /// Handle a streamhub:// link (or a YouTube link itself). False if it isn't one.
    @discardableResult
    func open(_ url: URL) async -> Bool {
        var link = url
        if url.scheme?.lowercased() == "streamhub" {
            guard let inner = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value,
                let innerURL = URL(string: inner) else { return false }
            link = innerURL
        }
        guard let id = Self.videoID(link) else { return false }
        pending = await Self.video(id: id, link: link)
        return true
    }

    /// The video in a YouTube link: youtube.com/watch?v=…, youtu.be/…, /shorts/…, /live/…, /embed/….
    nonisolated static func videoID(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              var host = url.host?.lowercased() else { return nil }
        for prefix in ["www.", "m.", "music."] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
        }
        let parts = url.path.split(separator: "/").map(String.init)
        var id: String?
        if host == "youtu.be" {
            id = parts.first
        } else if host == "youtube.com" {
            if url.path == "/watch" {
                id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "v" })?.value
            } else if parts.count >= 2, ["shorts", "live", "embed", "v"].contains(parts[0]) {
                id = parts[1]
            }
        }
        guard let id, id.count == 11,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return nil }
        return id
    }

    /// The video, with its title and channel from YouTube's oEmbed when it answers quickly.
    private static func video(id: String, link: URL) async -> YTVideo {
        var title = ""
        var channel = ""
        var components = URLComponents(string: "https://www.youtube.com/oembed")!
        components.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(id)"),
            URLQueryItem(name: "format", value: "json"),
        ]
        if let url = components.url,
           let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 3)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            title = json["title"] as? String ?? ""
            channel = json["author_name"] as? String ?? ""
        }
        return YTVideo(id: id, title: title, channel: channel, channelId: nil, live: false,
                       duration: "", published: "", views: "", avatar: nil)
    }
}
