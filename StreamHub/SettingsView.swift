import WebKit
import SwiftUI

/// Clean slate for Twitch playback experiments. The previous adblocking and
/// proxy controls are intentionally removed from Settings.
struct SettingsView: View {
    private let retiredKeys = [
        "streamhub.twitchClientAdFiltering",
        "streamhub.twitchWebAdDiagnostics",
        "streamhub.braveStyleFilteringEnabled",
        "streamhub.autoReturnOnTwitchAdMarker",
        "streamhub.twitchProxyEnabled",
        "streamhub.twitchProxyURL",
        "streamhub.twitchForwardProxyPreference",
        "streamhub.twitchForwardProxyFallback"
    ]

    @AppStorage(UpdateChecker.enabledKey) private var checkForUpdates = true
    @AppStorage(UpdateChecker.testsKey) private var testBuilds = false
    @AppStorage(YouTubeWebPlayer.unstickKey) private var ytUnstick = true
    @AppStorage(SponsorAhead.key) private var sbAhead = true
    @AppStorage(FinishedVideos.hideKey) private var hideFinished = true
    @AppStorage(YouTubeFilter.newsCategoryKey) private var hideNewsCategory = true
    @AppStorage(UpdateChecker.whatsNewKey) private var showWhatsNew = true
    @ObservedObject private var updates = UpdateChecker.shared
    @AppStorage("streamhub.ytComments") private var showYouTubeComments = true
    @AppStorage(YouTubeFilter.hideAIKey) private var hideAI = true
    @AppStorage(YouTubeFilter.wordsKey) private var hiddenWords = ""
    @AppStorage(NewsFilter.key) private var hideNews = true
    @ObservedObject private var filters = YouTubeFilter.shared
    @AppStorage(Service.twitch.key) private var twitchOn = true
    @AppStorage(TwitchAdFreeResolver.hideAdsKey) private var hideTwitchAds = true
    @AppStorage(TwitchPage.asYouKey) private var twitchAsYou = true
    @AppStorage(TwitchPage.copyKey) private var twitchAdFreeCopy = true
    @AppStorage(Service.kick.key) private var kickOn = true
    @AppStorage(Service.youtube.key) private var youtubeOn = true
    @AppStorage(Service.crunchyroll.key) private var crunchyrollOn = true

    /// "Twitch, Kick and Crunchyroll": the services that are on.
    private var activeNames: String {
        let names = [("Twitch", twitchOn), ("Kick", kickOn), ("YouTube", youtubeOn), ("Crunchyroll", crunchyrollOn)]
            .filter(\.1).map(\.0)
        switch names.count {
        case 0: return "everything"
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }

    /// One service's switch; the last one on can't be turned off.
    private func serviceToggle(_ name: String, _ isOn: Binding<Bool>) -> some View {
        let onCount = [twitchOn, kickOn, youtubeOn, crunchyrollOn].filter { $0 }.count
        return Toggle(name, isOn: isOn).disabled(isOn.wrappedValue && onCount == 1)
    }
    @State private var sponsorBlock = SponsorBlock.actions
    @State private var signOutConfirm = false
    /// The release Check now found, for the "download it?" prompt.
    @State private var offered: UpdateChecker.Release?
    @State private var ipaCopied = false
    @Environment(\.openURL) private var openURL
    @State private var signedOut = false

    private func signOut() {
        SignInVault.clear()
        let store = WKWebsiteDataStore.default()
        let domains = ["twitch.tv", "kick.com", "crunchyroll.com", "youtube.com", "google.com"]
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let matching = records.filter { record in
                domains.contains { record.displayName == $0 || record.displayName.hasSuffix("." + $0) }
            }
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: matching) {
                signedOut = true
            }
        }
    }

    var body: some View {
        Form {
            Section {
                Button("Sign out of \(activeNames)", role: .destructive) {
                    signOutConfirm = true
                }
                .confirmationDialog("Sign out of \(activeNames)?", isPresented: $signOutConfirm,
                                    titleVisibility: .visible) {
                    Button("Sign out", role: .destructive) { signOut() }
                }
                if signedOut {
                    Text("Signed out.").font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Sign-ins")
            } footer: {
                Text("Your sign-ins are kept on this iPhone when you install a new version, so you don't have to sign in (and do two-factor) again. They're saved in the iPhone's Keychain and never leave the device.")
            }
            Section {
                serviceToggle("Twitch", $twitchOn)
                serviceToggle("Kick", $kickOn)
                serviceToggle("YouTube", $youtubeOn)
                serviceToggle("Crunchyroll", $crunchyrollOn)
            } header: {
                Text("Select services to activate")
            } footer: {
                Text("A service that's off is hidden from the main screen, Followed and these settings until you turn it back on. Its sign-in and settings are kept.")
            }
            if twitchOn {
            Section {
                Toggle("Ask for streams as you", isOn: $twitchAsYou)
                Toggle("Ad-free copy during ad breaks", isOn: $twitchAdFreeCopy)
                Toggle("Hide ads instead of stopping", isOn: $hideTwitchAds)
            } header: {
                Text("Twitch")
            } footer: {
                Text("Ask for streams as you: when you're signed in on the Twitch tab, StreamHub also asks Twitch for the stream as you, as twitch.tv does. Twitch usually leaves the opening ad out then, so streams start at full quality. Your sign-in stays with Twitch's page in StreamHub.\n\nAd-free copy: during an ad break, StreamHub plays a lower-quality copy of the stream without the ad, and goes back to full quality when the break is over.\n\nHide ads: when there's no ad-free stream at all, the stream plays with the ad covered and muted until it's over, instead of stopping. The ad is never shown.")
            }
            }
            if youtubeOn {
            Section {
                Toggle("Show comments", isOn: $showYouTubeComments)
                Toggle("Reload videos YouTube holds back", isOn: $ytUnstick)
                Toggle("Look up SponsorBlock for videos on screen", isOn: $sbAhead)
                Toggle("Hide videos you've finished from Home", isOn: $hideFinished)
            } header: {
                Text("YouTube")
            } footer: {
                Text("A video's comments show under the bigger player (the speech-bubble button under a playing video opens it).\n\nReload: YouTube sometimes keeps a video on a black screen. If a video hasn't started after 5 seconds, StreamHub starts it again in a fresh player (up to twice).\n\nLook up SponsorBlock: as videos show in a list, StreamHub looks up their SponsorBlock segments (a couple at a time), so they're ready when you open one.\n\nFinished videos: once you've watched 90% of a video (or dragged to the end), here or signed in on YouTube anywhere, Home stops recommending it. YouTube isn't told you're not interested, so your recommendations stay as they are.")
            }
            Section {
                Toggle("Hide AI-labelled videos", isOn: $hideAI)
                Toggle("Hide news, weather and politics", isOn: $hideNews)
                    .onChange(of: hideNews) { _ in filters.changed() }
                    .onChange(of: hideAI) { _ in filters.changed() }
                Toggle("Hide News & Politics videos (YouTube's category)", isOn: $hideNewsCategory)
                    .onChange(of: hideNewsCategory) { _ in filters.changed() }
                TextField("Hide titles with: ai generated, sora", text: $hiddenWords)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: hiddenWords) { _ in filters.changed() }
                if filters.hiddenChannels.isEmpty {
                    Text("No hidden channels. Use ⋯ → Hide channel on a video.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filters.hiddenChannels) { channel in
                        HStack {
                            Text(channel.name)
                            Spacer()
                            Button("Show again") { filters.unhide(channel) }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text("YouTube filters")
            } footer: {
                Text("On Home, Shorts, Subscriptions, search and channel pages (not History or Watch later). Videos YouTube labels \"Made with AI\" are hidden; YouTube only labels what creators disclose or it detects, so some AI videos still get through: hide their channel or add title words (separated by commas).\n\nNews & Politics: each video's own YouTube category is looked up once, and videos filed under News & Politics are hidden, with the rest of that channel's videos from then on. Catches news channels the words miss; a channel that files commentary or podcasts there is hidden too.")
            }
            Section {
                ForEach(SponsorBlock.categories) { category in
                    Picker(selection: Binding(
                        get: { sponsorBlock[category.id] ?? .off },
                        set: { value in
                            sponsorBlock[category.id] = value
                            SponsorBlock.actions = sponsorBlock
                        }
                    )) {
                        ForEach(SponsorBlock.Action.allCases, id: \.self) { Text($0.label).tag($0) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.title)
                            Text(category.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Reset to the defaults") {
                    sponsorBlock = SponsorBlock.defaults
                    SponsorBlock.actions = sponsorBlock
                }
            } header: {
                Text("YouTube · SponsorBlock")
            } footer: {
                Text("Parts of videos the SponsorBlock community marked. Skip automatically jumps past them; Show a Skip button lets you choose each time. Applies to the next video you open.")
            }
            }
            if youtubeOn {
            Section {
                Text("Share a YouTube link to StreamHub: tap Share (or press and hold the link) and choose StreamHub.")
                Text("Or let links open StreamHub by themselves: delete the YouTube app so links open in Safari, then turn on StreamHub in Settings → Apps → Safari → Extensions and allow it on youtube.com.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("YouTube links from other apps")
            }
            }
            if twitchOn {
            Section("Playback") {
                Text("Twitch streams play ad-free through StreamHub's ad-free servers. Kick uses its regular player.")
                Text("Ads never interrupt a Twitch stream: if no ad-free server works, the stream doesn't play. The regular Twitch player is only used if you choose it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            }
            Section {
                Toggle("Check for updates", isOn: $checkForUpdates)
                Toggle("Show what's new after an update", isOn: $showWhatsNew)
                Toggle("Tell me about test builds", isOn: $testBuilds)
                    .onChange(of: testBuilds) { _ in
                        Task { await updates.check(force: true) }
                    }
                LabeledContent("Version", value: UpdateChecker.displayVersion)
                Button(updates.checking ? "Checking…" : "Check now") {
                    Task {
                        await updates.check(force: true)
                        ipaCopied = false
                        offered = updates.available
                    }
                }
                .disabled(updates.checking)
                .confirmationDialog(
                    "Would you like to download the newest update?",
                    isPresented: Binding(get: { offered != nil }, set: { if !$0 { offered = nil } }),
                    titleVisibility: .visible,
                    presenting: offered
                ) { release in
                    if let ipa = release.ipa {
                        Button("Download the IPA") { openURL(ipa) }
                        Button("Copy the IPA link") {
                            UIPasteboard.general.url = ipa
                            ipaCopied = true
                        }
                    }
                    Button("Open the release page") { openURL(release.page) }
                    Button("Not now", role: .cancel) {}
                } message: { release in
                    Text("StreamHub iOS \(release.version) is available (you have \(UpdateChecker.displayVersion)). Install it with your signing service.")
                }
                if let status = updates.status {
                    Text(ipaCopied ? "IPA link copied: paste it into your signing service." : status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Updates")
            } footer: {
                Text("StreamHub checks GitHub for a new version and shows a banner with a download link, plus a notification (also while StreamHub is closed, with Background App Refresh on). Install the new IPA with your signing service (Signulous, AltStore, Sideloadly…). Use the same bundle ID so it installs over this one and keeps your settings and sign-ins.\n\nTest builds: new things to try before they're released. Turn it off to stay on releases; the next release then installs over a test build.")
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            // Remove persisted opt-ins, including those left enabled by older
            // sideloaded builds. Default behavior is ordinary web playback.
            for key in retiredKeys {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }
}
