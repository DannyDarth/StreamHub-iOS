import Foundation

/// The last Home and Subscriptions lists, kept on the phone so the YouTube tab shows them at once
/// next time while the fresh ones load. Home is also fetched at launch.
enum YouTubeFeedCache {
    private static func url(_ name: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("youtube-\(name).json")
    }

    static func load(_ name: String) -> [YTVideo] {
        guard let url = url(name), let data = try? Data(contentsOf: url),
              let feed = try? JSONDecoder().decode(YTFeed.self, from: data) else { return [] }
        return feed.videos
    }

    static func save(_ name: String, _ videos: [YTVideo]) {
        guard let url = url(name), !videos.isEmpty,
              let data = try? JSONEncoder().encode(YTFeed(videos: Array(videos.prefix(40)), next: nil)) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// At launch: YouTube's connection, then a fresh Home list (and the AI labels of its videos).
    static func prefetch() async {
        await YouTubeAPI.shared.warmUp()
        guard let feed = try? await YouTubeAPI.shared.home() else { return }
        let videos = await YouTubeFilter.shared.quick(feed.videos)
        save("home", videos)
        _ = await YouTubeFilter.shared.aiLabelled(videos.map(\.id))
        _ = await YouTubeFilter.shared.newsCategory(videos)
    }
}
