import Foundation
import SwiftUI

/// YouTube filters: hide videos YouTube labels as made with AI, videos whose title has one of your
/// words, and channels you've hidden. Used on Home, Shorts, Subscriptions, search and channel pages
/// (not History or Watch later: you picked those).
///
/// The AI label isn't in YouTube's lists, only on each video's own page, so each video is checked
/// once (YouTubeAPI.aiLabels) and the answer remembered.
@MainActor
final class YouTubeFilter: ObservableObject {
    static let shared = YouTubeFilter()

    static let hideAIKey = "streamhub.yt.hideAI"
    static let wordsKey = "streamhub.yt.hiddenWords"
    private static let channelsKey = "streamhub.yt.hiddenChannels"
    private static let labelsKey = "streamhub.yt.aiLabels"
    /// Settings → YouTube → "Hide News & Politics videos" (YouTube's own category).
    static let newsCategoryKey = "streamhub.yt.hideNewsCategory"
    private static let categoriesKey = "streamhub.yt.categories"
    private static let newsChannelsKey = "streamhub.yt.newsChannels"
    private static let news = "News & Politics"

    struct HiddenChannel: Codable, Hashable, Identifiable {
        let id: String
        let name: String
    }

    @Published private(set) var hiddenChannels: [HiddenChannel] = []
    /// Bumped when a filter changes, so lists redraw.
    @Published private(set) var version = 0
    private var labels: [String: Bool] = [:]
    private var labelOrder: [String] = []
    private var categories: [String: String] = [:]
    private var categoryOrder: [String] = []
    private var newsChannels = Set<String>()

    private init() {
        UserDefaults.standard.register(defaults: [Self.hideAIKey: true, Self.newsCategoryKey: true])
        if let saved = UserDefaults.standard.array(forKey: Self.categoriesKey) as? [[String]] {
            for pair in saved where pair.count == 2 {
                categories[pair[0]] = pair[1]
                categoryOrder.append(pair[0])
            }
        }
        newsChannels = Set(UserDefaults.standard.stringArray(forKey: Self.newsChannelsKey) ?? [])
        if let data = UserDefaults.standard.data(forKey: Self.channelsKey),
           let saved = try? JSONDecoder().decode([HiddenChannel].self, from: data) {
            hiddenChannels = saved
        }
        if let saved = UserDefaults.standard.array(forKey: Self.labelsKey) as? [[Any]] {
            for pair in saved {
                if let id = pair.first as? String, let ai = pair.last as? Bool {
                    labels[id] = ai
                    labelOrder.append(id)
                }
            }
        }
    }

    var hideAI: Bool { UserDefaults.standard.bool(forKey: Self.hideAIKey) }

    private var words: [String] {
        (UserDefaults.standard.string(forKey: Self.wordsKey) ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
    }

    func changed() { version += 1 }

    func hide(channelId: String, name: String) {
        guard !hiddenChannels.contains(where: { $0.id == channelId }) else { return }
        hiddenChannels.append(HiddenChannel(id: channelId, name: name))
        saveChannels()
    }

    /// Whether a channel (from a Short: id when known, and name) is hidden.
    func isHidden(id: String?, name: String) -> Bool {
        hiddenChannels.contains { channel in
            (id != nil && channel.id == id) || (channel.id.hasPrefix("name:") && channel.name.lowercased() == name.lowercased())
        }
    }

    func unhide(_ channel: HiddenChannel) {
        hiddenChannels.removeAll { $0.id == channel.id }
        saveChannels()
    }

    private func saveChannels() {
        if let data = try? JSONEncoder().encode(hiddenChannels) {
            UserDefaults.standard.set(data, forKey: Self.channelsKey)
        }
        changed()
    }

    /// Hidden channels and title words (no waiting). `channels: false` on a channel's own page.
    func quick(_ videos: [YTVideo], channels: Bool = true) -> [YTVideo] {
        let ids = Set(hiddenChannels.map(\.id))
        // hidden from Shorts before the channel's id was known: by name
        let names = Set(hiddenChannels.filter { $0.id.hasPrefix("name:") }.map { $0.name.lowercased() })
        let ws = words
        return videos.filter { video in
            if channels, let id = video.channelId, ids.contains(id) { return false }
            if channels, !video.channel.isEmpty, names.contains(video.channel.lowercased()) { return false }
            let title = video.title.lowercased()
            if ws.contains(where: { title.contains($0) }) { return false }
            // news, weather and politics (Settings → YouTube); not on a channel's own page
            if channels, NewsFilter.on, NewsFilter.isNews(title: video.title, channel: video.channel) { return false }
            // YouTube's category, where already known (Settings → YouTube)
            if channels, hideNewsCategory, isNewsCategory(video) { return false }
            return true
        }
    }

    /// Whether YouTube labels these videos as made with AI (checked once each, then remembered).
    func aiLabelled(_ ids: [String]) async -> Set<String> {
        guard hideAI else { return [] }
        var seen = Set<String>()
        let unknown = ids.filter { labels[$0] == nil && seen.insert($0).inserted }
        var start = 0
        while start < unknown.count {
            let batch = Array(unknown[start..<min(start + 20, unknown.count)])
            start += 20
            let result = (try? await YouTubeAPI.shared.aiLabels(batch)) ?? [:]
            for id in batch {
                // couldn't check: show it
                remember(id, result[id] ?? false)
            }
        }
        if !unknown.isEmpty { saveLabels() }
        return Set(ids.filter { labels[$0] == true })
    }

    var hideNewsCategory: Bool { UserDefaults.standard.bool(forKey: Self.newsCategoryKey) }

    private func isNewsCategory(_ video: YTVideo) -> Bool {
        categories[video.id] == Self.news || (video.channelId.map { newsChannels.contains($0) } ?? false)
    }

    /// Which of these videos are News & Politics by YouTube's category, or from a channel that
    /// posts them (each video looked up once; a news channel is remembered).
    func newsCategory(_ videos: [YTVideo]) async -> Set<String> {
        guard hideNewsCategory else { return [] }
        var seen = Set<String>()
        let unknown = videos.filter { !$0.live && categories[$0.id] == nil && !isNewsCategory($0) && seen.insert($0.id).inserted }.map(\.id)
        var start = 0
        while start < unknown.count {
            let batch = Array(unknown[start..<min(start + 20, unknown.count)])
            start += 20
            let result = (try? await YouTubeAPI.shared.categories(batch)) ?? [:]
            for (id, found) in result {
                if categories[id] == nil { categoryOrder.append(id) }
                categories[id] = found.c
                if found.c == Self.news, !found.ch.isEmpty { newsChannels.insert(found.ch) }
            }
        }
        if !unknown.isEmpty { saveCategories() }
        return Set(videos.filter(isNewsCategory).map(\.id))
    }

    private func saveCategories() {
        categoryOrder = Array(categoryOrder.suffix(6000))
        let pairs: [[String]] = categoryOrder.compactMap { id in categories[id].map { [id, $0] } }
        UserDefaults.standard.set(pairs, forKey: Self.categoriesKey)
        UserDefaults.standard.set(Array(newsChannels), forKey: Self.newsChannelsKey)
    }

    /// All the filters.
    func clean(_ videos: [YTVideo], channels: Bool = true) async -> [YTVideo] {
        var kept = quick(videos, channels: channels)
        if channels, !kept.isEmpty {
            let newsIds = await newsCategory(kept)
            kept.removeAll { newsIds.contains($0.id) }
        }
        guard hideAI, !kept.isEmpty else { return kept }
        let ai = await aiLabelled(kept.map(\.id))
        return kept.filter { !ai.contains($0.id) }
    }

    private func remember(_ id: String, _ ai: Bool) {
        if labels[id] == nil { labelOrder.append(id) }
        labels[id] = ai
    }

    private func saveLabels() {
        let keep = labelOrder.suffix(6000)
        labelOrder = Array(keep)
        let pairs: [[Any]] = keep.compactMap { id in labels[id].map { [id, $0] } }
        UserDefaults.standard.set(pairs, forKey: Self.labelsKey)
    }
}
