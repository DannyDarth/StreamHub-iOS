import SwiftUI
import WebKit

/// The YouTube tab: your Home, Shorts and Subscriptions (signed in on Google's own page), search and
/// channel pages. Videos play in StreamHub's player with no ads and SponsorBlock.
struct YouTubeView: View {
    private enum FeedSection: String, CaseIterable, Identifiable {
        case home = "Home"
        case shorts = "Shorts"
        case subscriptions = "Subscriptions"
        case history = "History"
        case later = "Watch later"
        case you = "You"
        var id: String { rawValue }
        /// Short enough for four tabs on an iPhone.
        var label: String { self == .subscriptions ? "Subs" : rawValue }
    }

    @State private var section: FeedSection = .home
    /// The section Watch later goes back to.
    @State private var lastMain: FeedSection = .home
    /// Filter by channel: any channel you're subscribed to; shows its latest videos.
    @State private var channelFilter: YTChannel?
    @State private var subscribed: [YTChannel] = []
    @State private var channels: [String] = []
    @State private var query = ""
    @State private var searching = false
    @State private var signedIn = false
    @State private var account: YTAccount?
    @State private var showSignIn = false
    @State private var reloadToken = 0
    @ObservedObject private var host = YouTubePlayerHost.shared

    var body: some View {
        VStack(spacing: 10) {
            // YouTube's look: a search pill and your account picture, then a row of chips
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search YouTube", text: $query)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onSubmit { searching = !query.trimmingCharacters(in: .whitespaces).isEmpty }
                    if searching || !query.isEmpty {
                        Button {
                            query = ""
                            searching = false
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Color(white: 0.15), in: Capsule())
                if signedIn {
                    Menu {
                        if let account { Text(account.name) }
                        Button("Sign out of YouTube", role: .destructive) { Task { await signOut() } }
                    } label: {
                        if let avatar = account?.avatar {
                            YouTubeAvatar(url: avatar, size: 30)
                        } else {
                            Image(systemName: "person.crop.circle").font(.title2)
                        }
                    }
                    .accessibilityLabel("YouTube account")
                }
            }
            .padding(.horizontal, 12)

            if searching {
                YouTubeSearchResults(query: query, play: { YouTubePlayerHost.shared.play($0) })
                    .id(query)
            } else {
                // chips for the tab: You has History and Watch later; Home and Subscriptions have
                // Filter by channel
                if section == .home || section == .subscriptions {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            if section == .history || section == .later {
                                chip("History", selected: section == .history) { section = .history }
                                if signedIn {
                                    chip("Watch later", selected: section == .later) { section = .later }
                                }
                            } else {
                                chip("All", selected: channelFilter == nil) { channelFilter = nil }
                                ForEach(subscribed) { channel in
                                    chip(channel.name, selected: channelFilter?.id == channel.id) { channelFilter = channel }
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }

                if !signedIn {
                    Button {
                        showSignIn = true
                    } label: {
                        Label("Sign in to YouTube for your recommendations and subscriptions", systemImage: "person.crop.circle.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(10)
                            .background(Color.red.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }

                if let channel = channelFilter {
                    YouTubeChannelView(id: channel.id, play: { YouTubePlayerHost.shared.play($0) }, compact: true)
                        .id("filter-\(channel.id)")
                } else {
                switch section {
                case .you:
                    YouTubeYouView(signedIn: signedIn, account: account,
                                   signIn: { showSignIn = true },
                                   signOut: { Task { await signOut() } })
                        .id("you-\(reloadToken)")
                case .shorts:
                    YouTubeShortsView().id("shorts-\(reloadToken)")
                case .home:
                    YouTubeFeedList(kind: .home, play: { YouTubePlayerHost.shared.play($0) }, channels: $channels).id("home-\(reloadToken)")
                case .subscriptions:
                    if signedIn {
                        YouTubeFeedList(kind: .subscriptions, play: { YouTubePlayerHost.shared.play($0) }, channels: $channels).id("subs-\(reloadToken)")
                    } else {
                        Spacer()
                        Text("Sign in to see new videos from your subscriptions.")
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                case .later:
                    if signedIn {
                        YouTubeFeedList(kind: .later, play: { YouTubePlayerHost.shared.play($0) }, channels: $channels).id("later-\(reloadToken)")
                    } else {
                        Spacer()
                        Text("Sign in to see your Watch later list.")
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                case .history:
                    if signedIn {
                        YouTubeFeedList(kind: .history, play: { YouTubePlayerHost.shared.play($0) }, channels: $channels).id("history-\(reloadToken)")
                    } else {
                        Spacer()
                        Text("Sign in to see the videos you've watched.")
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .task {
            await refreshAccount()
            if signedIn { subscribed = (try? await YouTubeAPI.shared.subscribedChannels()) ?? [] }
        }
        .fullScreenCover(isPresented: $host.expanded) { ExpandedYouTubePlayer() }
        .sheet(isPresented: $showSignIn) {
            YouTubeSignInSheet {
                showSignIn = false
                Task {
                    await refreshAccount()
                    reloadToken += 1
                }
            }
        }
    }

    /// YouTube's bottom bar: Home, Shorts, Subscriptions, You (History and Watch later).
    private var bottomBar: some View {
        HStack {
            tab("Home", icon: "house", selectedIcon: "house.fill", on: section == .home) { pick(.home) }
            tab("Shorts", icon: "play.rectangle.on.rectangle", selectedIcon: "play.rectangle.on.rectangle.fill", on: section == .shorts) { pick(.shorts) }
            tab("Subscriptions", icon: "rectangle.stack", selectedIcon: "rectangle.stack.fill", on: section == .subscriptions) { pick(.subscriptions) }
            Button { pick(.you) } label: {
                VStack(spacing: 3) {
                    if let avatar = account?.avatar {
                        YouTubeAvatar(url: avatar, size: 24)
                            .overlay(Circle().stroke(Color.white, lineWidth: section == .you ? 1.5 : 0))
                    } else {
                        Image(systemName: section == .you ? "person.crop.circle.fill" : "person.crop.circle").font(.system(size: 20))
                    }
                    Text("You").font(.system(size: 10, weight: section == .you ? .semibold : .regular))
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(section == .you ? Color.white : Color(white: 0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
        // black down to the bottom edge of the screen (behind the home indicator), as in YouTube's app
        .background(alignment: .top) {
            Color.black
                .overlay(alignment: .top) { Divider().opacity(0.5) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func pick(_ item: FeedSection) {
        searching = false
        channelFilter = nil
        section = item
    }

    private func tab(_ label: String, icon: String, selectedIcon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: on ? selectedIcon : icon).font(.system(size: 20))
                Text(label).font(.system(size: 10, weight: on ? .semibold : .regular))
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(on ? Color.white : Color(white: 0.7))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A YouTube-style chip: white when selected, dark grey otherwise.
    private func chip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(text, selected: selected) }
            .buttonStyle(.plain)
    }

    private func chipLabel(_ text: String, selected: Bool, icon: String? = nil) -> some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon) }
            Text(text).lineLimit(1)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(selected ? Color.white : Color(white: 0.15), in: RoundedRectangle(cornerRadius: 8))
        .foregroundStyle(selected ? Color.black : Color.white)
    }

    private func refreshAccount() async {
        signedIn = await YouTubeAPI.signedIn()
        account = signedIn ? try? await YouTubeAPI.shared.account() : nil
    }

    private func signOut() async {
        let store = WKWebsiteDataStore.default()
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        let google = records.filter { record in
            let name = record.displayName
            return ["youtube.com", "google.com"].contains { name == $0 || name.hasSuffix("." + $0) }
        }
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: google)
        await refreshAccount()
        reloadToken += 1
    }
}

/// The You page, as in YouTube's app: your picture and name, your History as a row, and your
/// Library (Watch later, Liked videos).
private struct YouTubeYouView: View {
    let signedIn: Bool
    let account: YTAccount?
    let signIn: () -> Void
    let signOut: () -> Void
    @State private var history: [YTVideo] = []
    @State private var historyLoaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if signedIn {
                    HStack(spacing: 16) {
                        YouTubeAvatar(url: account?.avatar, size: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account?.name ?? "Your account").font(.title2.weight(.bold)).lineLimit(1)
                            HStack(spacing: 4) {
                                if let handle = account?.handle, !handle.isEmpty {
                                    Text(handle.hasPrefix("@") ? handle : "@\(handle)")
                                        .foregroundStyle(.secondary)
                                    if account?.channelId != nil { Text("·").foregroundStyle(.secondary) }
                                }
                                // your own channel, as in YouTube's app
                                if let channelId = account?.channelId {
                                    NavigationLink {
                                        YouTubeChannelView(id: channelId, play: { YouTubePlayerHost.shared.play($0) })
                                    } label: {
                                        Text("View channel ›").fontWeight(.semibold).foregroundStyle(.white)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .font(.subheadline)
                            .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 16)
                    Button(role: .destructive, action: signOut) {
                        Text("Sign out of YouTube").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Color(white: 0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)

                    Divider()

                    NavigationLink {
                        list(.history, title: "History")
                    } label: {
                        HStack(spacing: 6) {
                            Text("History").font(.title3.weight(.bold))
                            Image(systemName: "chevron.right").font(.subheadline.weight(.semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(history) { video in historyCard(video) }
                            if historyLoaded && history.isEmpty {
                                Text("Nothing watched yet.").foregroundStyle(.secondary)
                            } else if !historyLoaded {
                                ProgressView().frame(width: 160, height: 90)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    Text("Library").font(.title3.weight(.bold)).padding(.horizontal, 16)
                    libraryRow("Watch later", icon: "clock", kind: .later)
                    libraryRow("Liked videos", icon: "hand.thumbsup", kind: .liked)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "person.crop.circle").font(.system(size: 64)).foregroundStyle(.secondary)
                        Text("Sign in to see your history, Watch later and liked videos.")
                            .multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("Sign in to YouTube", action: signIn)
                            .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
            }
            .padding(.vertical, 12)
        }
        .task {
            guard signedIn, !historyLoaded else { return }
            history = Array(((try? await YouTubeAPI.shared.history())?.videos ?? []).prefix(12))
            historyLoaded = true
        }
    }

    private func list(_ kind: YouTubeFeedList.Kind, title: String) -> some View {
        YouTubeFeedList(kind: kind, play: { YouTubePlayerHost.shared.play($0) }, channels: .constant([]))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private func historyCard(_ video: YTVideo) -> some View {
        Button {
            // opens in the big player
            YouTubePlayerHost.shared.play(video)
            YouTubePlayerHost.shared.expanded = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color.black
                    .frame(width: 160, height: 90)
                    .overlay {
                        AsyncImage(url: video.thumbnail) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: { Color(white: 0.12) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if !video.duration.isEmpty {
                            Text(video.duration).font(.caption2.weight(.semibold))
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                                .padding(5)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text(video.title).font(.footnote.weight(.semibold)).lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(video.channel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 160, alignment: .leading)
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func libraryRow(_ title: String, icon: String, kind: YouTubeFeedList.Kind) -> some View {
        NavigationLink {
            list(kind, title: title)
        } label: {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(white: 0.15))
                    .frame(width: 120, height: 68)
                    .overlay(Image(systemName: icon).font(.title2))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text("Private").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

/// Home, Subscriptions or History, loading more as you scroll. Subscriptions and History are
/// grouped by day.
private struct YouTubeFeedList: View {
    enum Kind { case home, subscriptions, history, later, liked }
    let kind: Kind
    let play: (YTVideo) -> Void
    /// Only this channel's videos (Filter by channel); the list's channels go back up for the menu.
    var filter: String? = nil
    @Binding var channels: [String]

    @State private var videos: [YTVideo] = []
    @State private var next: String?
    /// Pages in a row that added no new video (Home's fresh sets can repeat): 3 ends the list.
    @State private var stalePages = 0
    @State private var loading = false
    @State private var error: String?
    @State private var loaded = false
    /// Showing the saved list: the fresh one replaces it.
    @State private var showingCached = false
    @ObservedObject private var filters = YouTubeFilter.shared

    private var cacheName: String? {
        kind == .home ? "home" : kind == .subscriptions ? "subscriptions" : nil
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if kind == .subscriptions || kind == .history {
                    ForEach(groups) { group in
                        Text(group.label).font(.headline).padding(.horizontal, 12).padding(.top, 4)
                        ForEach(group.videos) { video in row(video) }
                    }
                } else {
                    ForEach(shown) { video in
                        row(video)
                            // the next page loads 8 videos before the end, so it's usually there
                            // by the time you get to it
                            .onAppear {
                                guard loaded, !showingCached, !loading, next != nil,
                                      let i = shown.firstIndex(of: video), i >= shown.count - 8 else { return }
                                Task { await load(more: true) }
                            }
                    }
                }
                if let error {
                    VStack(spacing: 8) {
                        Text(error).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Try again") { Task { await load(more: !videos.isEmpty) } }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else if loading || (next != nil) || !loaded {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding()
                        .id(videos.count)
                        .onAppear { Task { await load(more: loaded && !showingCached) } }
                }
            }
            .padding(.vertical, 8)
        }
        .onAppear {
            // the last list at once (Home and Subscriptions), while the fresh one loads
            if videos.isEmpty, let name = cacheName {
                let cached = YouTubeFeedCache.load(name)
                if !cached.isEmpty {
                    videos = cached
                    showingCached = true
                    // the fresh list now, not when you reach the bottom (that kept the saved one up)
                    Task { await load(more: false) }
                }
            }
            reportChannels()
        }
        .onChange(of: videos.count) { _ in reportChannels() }
        .refreshable {
            videos = []
            next = nil
            loaded = false
            await load(more: false)
        }
    }

    private func row(_ video: YTVideo) -> some View {
        switch kind {
        case .history:
            return YouTubeVideoRow(video: video, play: play, onRemove: video.remove != nil ? { remove(video) } : nil)
        case .later:
            return YouTubeVideoRow(video: video, play: play, onRemove: { removeFromLater(video) },
                                   removeLabel: "Remove from Watch later")
        default:
            return YouTubeVideoRow(video: video, play: play, onHide: { hidden in videos.removeAll { $0.id == hidden.id } })
        }
    }

    /// Watch later: take a video off the list.
    private func removeFromLater(_ video: YTVideo) {
        Task {
            do {
                try await YouTubeAPI.shared.editWatchLater(video.id, add: false)
                videos.removeAll { $0.id == video.id }
            } catch {
                self.error = "Couldn't remove it: \(error.localizedDescription)"
            }
        }
    }

    /// History: take a video out of your YouTube watch history.
    private func remove(_ video: YTVideo) {
        guard let token = video.remove else { return }
        Task {
            do {
                try await YouTubeAPI.shared.removeFromHistory(token)
                videos.removeAll { $0.id == video.id }
                if YouTubePlayerHost.shared.isPlaying(video) { YouTubePlayerHost.shared.close() }
            } catch {
                self.error = "Couldn't remove it: \(error.localizedDescription)"
            }
        }
    }

    /// Home and Subscriptions are filtered (AI label, words, hidden channels); History and Watch
    /// later aren't: you picked those.
    private var filtered: Bool { kind == .home || kind == .subscriptions }

    private var shown: [YTVideo] {
        let list = filtered ? filters.quick(videos) : videos
        guard let filter else { return list }
        return list.filter { $0.channel == filter }
    }

    private func reportChannels() {
        var seen = Set<String>()
        channels = videos.map(\.channel).filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private struct DayGroup: Identifiable {
        let label: String
        var videos: [YTVideo]
        var id: String { label }
    }

    private var groups: [DayGroup] {
        var result: [DayGroup] = []
        // Subscriptions: newest first (YouTube's list isn't always in date order); History keeps
        // YouTube's own days and order
        let ordered = kind == .subscriptions
            ? shown.enumerated()
                .sorted { a, b in
                    let (x, y) = (YouTubeDays.age(a.element.published), YouTubeDays.age(b.element.published))
                    return x != y ? x < y : a.offset < b.offset
                }
                .map(\.element)
            : shown
        for video in ordered {
            let label = kind == .history
                ? ((video.day?.isEmpty == false) ? video.day! : "Earlier")
                : video.live ? "Live now" : YouTubeDays.label(video.published)
            if let index = result.firstIndex(where: { $0.label == label }) {
                result[index].videos.append(video)
            } else {
                result.append(DayGroup(label: label, videos: [video]))
            }
        }
        return result
    }

    private func load(more: Bool) async {
        guard !loading, !(more && next == nil) else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let page: YTFeed
            switch kind {
            case .home: page = try await YouTubeAPI.shared.home(next: more ? next : nil)
            case .subscriptions: page = try await YouTubeAPI.shared.subscriptions(next: more ? next : nil)
            case .history: page = try await YouTubeAPI.shared.history(next: more ? next : nil)
            case .later: page = try await YouTubeAPI.shared.watchLater(next: more ? next : nil)
            case .liked: page = try await YouTubeAPI.shared.likedVideos(next: more ? next : nil)
            }
            if !more {
                // the fresh list replaces the saved one (and a pull to refresh)
                videos = []
                showingCached = false
            }
            let seen = Set(videos.map(\.id))
            var fresh = page.videos.filter { !seen.contains($0.id) }
            if filtered { fresh = YouTubeFilter.shared.quick(fresh) }
            videos += fresh
            stalePages = (more && page.videos.allSatisfy { seen.contains($0.id) }) ? stalePages + 1 : 0
            next = stalePages >= 3 ? nil : page.next
            // Home never ends: past YouTube's own pages, more like videos already on it
            if kind == .home, next == nil || fresh.isEmpty, stalePages < 8 {
                let picked = videos.suffix(60).filter { !$0.live }.shuffled().prefix(3).map(\.id)
                next = picked.isEmpty ? nil : "rel:" + picked.joined(separator: ",")
            }
            loaded = true
            if !more, let name = cacheName { YouTubeFeedCache.save(name, videos) }
            // AI labels: the videos show now; ones YouTube labels as made with AI go a moment later
            // (labels already known take effect at once)
            if filtered {
                let ids = fresh.map(\.id)
                Task {
                    let ai = await YouTubeFilter.shared.aiLabelled(ids)
                    if !ai.isEmpty { videos.removeAll { ai.contains($0.id) } }
                }
            }
            // a whole page hidden by the filters: get the next one
            if filtered && fresh.isEmpty && !page.videos.isEmpty && next != nil && videos.count < 8 {
                loading = false
                await load(more: true)
                return
            }
            if videos.isEmpty {
                switch kind {
                case .home: error = "YouTube didn't recommend any videos."
                case .subscriptions: error = "No new videos."
                case .history: error = "Your watch history is empty (or turned off in your YouTube account)."
                case .later: error = "Nothing in Watch later. Save videos with ⋯ → Save to Watch later."
                case .liked: error = "No liked videos yet."
                }
            }
        } catch {
            self.error = error.localizedDescription
            loaded = true
        }
    }
}

private struct YouTubeSearchResults: View {
    let query: String
    let play: (YTVideo) -> Void
    @State private var results: YTSearch?
    @ObservedObject private var filters = YouTubeFilter.shared
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if let results {
                    if !results.channels.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                ForEach(results.channels) { channel in
                                    NavigationLink {
                                        YouTubeChannelView(id: channel.id, play: play)
                                    } label: {
                                        VStack(spacing: 6) {
                                            YouTubeAvatar(url: channel.avatar, size: 64)
                                            Text(channel.name).font(.caption.weight(.semibold)).lineLimit(1)
                                        }
                                        .frame(width: 84)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    ForEach(filters.quick(results.videos)) { YouTubeVideoRow(video: $0, play: play) }
                    if results.videos.isEmpty && results.channels.isEmpty {
                        Text("Nothing found.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding()
                    }
                } else if let error {
                    Text(error).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding()
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
            }
            .padding(.vertical, 8)
        }
        .task {
            do {
                var found = try await YouTubeAPI.shared.search(query)
                let hidden = Set(YouTubeFilter.shared.hiddenChannels.map(\.id))
                found.channels = found.channels.filter { !hidden.contains($0.id) }
                found.videos = await YouTubeFilter.shared.clean(found.videos)
                results = found
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct YouTubeChannelView: View {
    let id: String
    let play: (YTVideo) -> Void
    /// Inside the YouTube tab (Filter by channel): no navigation title.
    var compact = false
    @State private var page: YTChannelPage?
    @State private var error: String?
    @ObservedObject private var filter = YouTubeFilter.shared

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if let page {
                    HStack(spacing: 12) {
                        YouTubeAvatar(url: page.avatar, size: 56)
                        Text(page.name).font(.title2.weight(.bold))
                    }
                    .padding(.horizontal, 16)
                    dontRecommend(page)
                        .padding(.horizontal, 16)
                    if !page.description.isEmpty {
                        Text(page.description).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                            .padding(.horizontal, 16)
                    }
                    ForEach(page.videos) { YouTubeVideoRow(video: $0, play: play, showChannel: false) }
                } else if let error {
                    Text(error).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding()
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
            }
            .padding(.vertical, 8)
        }
        .navigationTitle(compact ? "" : (page?.name ?? ""))
        .animation(.default, value: filter.hiddenChannels.count)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                var loaded = try await YouTubeAPI.shared.channel(id)
                loaded.videos = await YouTubeFilter.shared.clean(loaded.videos, channels: false)
                page = loaded
            } catch { self.error = error.localizedDescription }
        }
    }

    /// Don't recommend channel: nothing from it in any list (Home, Subscriptions, search, Shorts);
    /// undone here or in Settings → YouTube → Hidden channels.
    @ViewBuilder
    private func dontRecommend(_ page: YTChannelPage) -> some View {
        if let hidden = filter.hiddenChannels.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Not recommended: nothing from \(page.name) shows in your lists", systemImage: "hand.raised.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Recommend again") {
                    filter.unhide(hidden)
                    filter.changed()
                }
                .buttonStyle(.bordered)
            }
        } else {
            Button {
                filter.hide(channelId: id, name: page.name)
                filter.changed()
            } label: {
                Label("Don't recommend channel", systemImage: "hand.raised")
            }
            .buttonStyle(.bordered)
            .tint(.red)
        }
    }
}

private struct YouTubeVideoRow: View {
    let video: YTVideo
    let play: (YTVideo) -> Void
    var showChannel = true
    /// History or Watch later: take it off the list.
    var onRemove: (() -> Void)? = nil
    var removeLabel = "Remove from watch history"
    /// Not interested / Don't recommend channel worked: take it out of the list.
    var onHide: ((YTVideo) -> Void)? = nil
    @State private var savedForLater = false
    @ObservedObject private var host = YouTubePlayerHost.shared

    var body: some View {
        if host.isPlaying(video) {
            VStack(alignment: .leading, spacing: 8) {
                InlineYouTubePlayer(video: video)
                details.padding(.horizontal, 12)
            }
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { play(video) } label: {
                // full width, edge to edge, 16:9, as in YouTube's app; the length on the picture
                Color.black
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        AsyncImage(url: video.thumbnail) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            Color(white: 0.12)
                        }
                    }
                    .clipped()
                    .overlay(alignment: .bottomTrailing) {
                        if video.live {
                            Label("LIVE", systemImage: "dot.radiowaves.left.and.right")
                                .font(.caption2.weight(.bold)).padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.red, in: RoundedRectangle(cornerRadius: 4)).padding(8)
                        } else if !video.duration.isEmpty {
                            Text(video.duration).font(.caption2.weight(.semibold)).padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4)).padding(8)
                        }
                    }
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            details.padding(.horizontal, 12)
        }
    }

    private var details: some View {
            HStack(alignment: .top, spacing: 10) {
                if showChannel {
                    channelLink { YouTubeAvatar(url: video.avatar, size: 36) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Button { play(video) } label: {
                        Text(video.title).font(.subheadline.weight(.medium)).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    // channel · views · age on one line, as in YouTube's app
                    channelLink {
                        Text([showChannel ? video.channel : "", video.views, video.published]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Group {
                    Spacer(minLength: 4)
                    Menu {
                        if let url = URL(string: "https://www.youtube.com/watch?v=\(video.id)") {
                            ShareLink(item: url, subject: Text(video.title)) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                        }
                        if !video.live && removeLabel != "Remove from Watch later" {
                            Button {
                                Task {
                                    if (try? await YouTubeAPI.shared.editWatchLater(video.id, add: true)) != nil { savedForLater = true }
                                }
                            } label: {
                                Label(savedForLater ? "Saved to Watch later" : "Save to Watch later",
                                      systemImage: savedForLater ? "checkmark" : "clock")
                            }
                            .disabled(savedForLater)
                        }
                        if let token = video.notInterested {
                            Button { feedback(token) } label: {
                                Label("Not interested", systemImage: "nosign")
                            }
                        }
                        if let token = video.dontRecommend {
                            Button { feedback(token) } label: {
                                Label("Don't recommend channel", systemImage: "person.crop.circle.badge.minus")
                            }
                        }
                        if onRemove == nil, let channelId = video.channelId, !video.channel.isEmpty {
                            Button(role: .destructive) {
                                YouTubeFilter.shared.hide(channelId: channelId, name: video.channel)
                                onHide?(video)
                            } label: {
                                Label("Hide channel", systemImage: "eye.slash")
                            }
                        }
                        if let onRemove {
                            Button(role: .destructive, action: onRemove) {
                                Label(removeLabel, systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .rotationEffect(.degrees(90))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 32)
                    }
                    .tint(.white)
                    .accessibilityLabel("More")
                }
            }
    }

    /// Not interested / Don't recommend channel: tell YouTube, then hide the video here.
    private func feedback(_ token: String) {
        Task {
            if (try? await YouTubeAPI.shared.sendFeedback(token)) != nil { onHide?(video) }
        }
    }

    @ViewBuilder
    private func channelLink<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        if let channelId = video.channelId {
            NavigationLink { YouTubeChannelView(id: channelId, play: play) } label: { label() }
                .buttonStyle(.plain)
        } else {
            label()
        }
    }
}

private struct YouTubeAvatar: View {
    let url: String?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:))) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Color(uiColor: .tertiarySystemBackground)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// "3 hours ago" → Today, Yesterday, a weekday, Last week… (the same as StreamHub desktop).
enum YouTubeDays {
    /// How old a video is, in seconds, from YouTube's "3 hours ago" text: upcoming first (-1),
    /// ones without an age last.
    static func age(_ published: String) -> Int {
        let text = published.lowercased()
        if text.contains("scheduled") || text.contains("premieres") || text.contains("upcoming") { return -1 }
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(second|minute|hour|day|week|month|year)"#),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let nRange = Range(m.range(at: 1), in: text), let unitRange = Range(m.range(at: 2), in: text) else {
            return Int.max
        }
        let n = Int(text[nRange]) ?? 0
        let seconds: [String: Int] = ["second": 1, "minute": 60, "hour": 3600, "day": 86400,
                                      "week": 604800, "month": 2629800, "year": 31557600]
        return n * (seconds[String(text[unitRange])] ?? 1)
    }

    static func label(_ published: String, now: Date = Date()) -> String {
        let text = published.lowercased()
        if text.contains("scheduled") || text.contains("premieres") || text.contains("upcoming") { return "Upcoming" }
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(second|minute|hour|day|week|month|year)"#),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let nRange = Range(m.range(at: 1), in: text), let unitRange = Range(m.range(at: 2), in: text) else {
            return "Earlier"
        }
        let n = Int(text[nRange]) ?? 0
        let unit = String(text[unitRange])
        if unit.hasPrefix("week") { return n == 1 ? "Last week" : "\(n) weeks ago" }
        if unit.hasPrefix("month") { return n == 1 ? "Last month" : "\(n) months ago" }
        if unit.hasPrefix("year") { return n == 1 ? "Last year" : "\(n) years ago" }
        let hours = unit.hasPrefix("day") ? n * 24 : unit.hasPrefix("hour") ? n : 0
        let date = now.addingTimeInterval(-Double(hours) * 3600)
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        if days < 7 {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEEE"
            return formatter.string(from: date)
        }
        return "Last week"
    }
}

/// Sign in to YouTube on Google's own page. StreamHub never sees the password; the sign-in stays
/// in the app's web data (and the Keychain copy that survives new versions).
private struct YouTubeSignInSheet: View {
    let done: () -> Void

    var body: some View {
        NavigationStack {
            YouTubeSignInWebView(done: done)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Sign in to YouTube")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) }
                }
        }
    }
}

private struct YouTubeSignInWebView: UIViewRepresentable {
    let done: () -> Void
    static let mobileSafari = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: configuration)
        // Google refuses sign-in in embedded web views it recognizes: present as Safari
        view.customUserAgent = Self.mobileSafari
        view.navigationDelegate = context.coordinator
        if #available(iOS 16.4, *) { view.isInspectable = false }
        view.load(URLRequest(url: URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26next%3D%252F")!))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let done: () -> Void
        private var finished = false
        init(done: @escaping () -> Void) { self.done = done }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.scheme?.lowercased() == "https", url.user == nil,
                  let host = url.host?.lowercased() else {
                decisionHandler(action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
                return
            }
            let allowed = ["google.com", "youtube.com", "gstatic.com", "googleusercontent.com", "google.co.uk"]
                .contains { host == $0 || host.hasSuffix("." + $0) }
            decisionHandler(allowed || action.targetFrame?.isMainFrame == false ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished, let host = webView.url?.host?.lowercased(),
                  host == "www.youtube.com" || host == "m.youtube.com" else { return }
            Task { @MainActor in
                if await YouTubeAPI.signedIn() {
                    finished = true
                    done()
                }
            }
        }
    }
}
