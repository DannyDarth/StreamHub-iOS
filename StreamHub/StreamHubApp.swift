import SwiftUI

@main
struct StreamHubApp: App {
    init() {
        // Retire all saved adblocking/proxy experiments before any WKWebView
        // or Twitch player is created, even if Settings is never opened.
        for key in [
            "streamhub.twitchClientAdFiltering",
            "streamhub.twitchWebAdDiagnostics",
            "streamhub.braveStyleFilteringEnabled",
            "streamhub.autoReturnOnTwitchAdMarker",
            "streamhub.twitchProxyEnabled",
            "streamhub.twitchProxyURL",
            "streamhub.twitchForwardProxyPreference",
            "streamhub.twitchForwardProxyFallback"
        ] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var signInsRestored = false

    var body: some Scene {
        WindowGroup {
            Group {
                if signInsRestored {
                    ContentView()
                } else {
                    // a moment at launch: saved sign-ins go back before any site loads
                    Color.black.ignoresSafeArea()
                }
            }
            .preferredColorScheme(.dark)
            // "Open in StreamHub" from the share sheet, or a streamhub:// link
            .onOpenURL { url in
                Task { await YouTubeLinks.shared.open(url) }
            }
            .task {
                // thumbnails stay on the phone instead of downloading again
                URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
                await SignInVault.restore()
                signInsRestored = true
                // YouTube's connection and the Home list get ready while you look around
                if Service.youtube.isOn { Task { await YouTubeFeedCache.prefetch() } }
                // a notification when an update is out (asked once), also while StreamHub is closed
                await UpdateChecker.askForNotifications()
                UpdateChecker.scheduleRefresh()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active, signInsRestored {
                Task { await SignInVault.save() }
            }
            if phase == .background { UpdateChecker.scheduleRefresh() }
        }
        // iOS wakes StreamHub now and then to look for an update (Background App Refresh)
        .backgroundTask(.appRefresh(UpdateChecker.refreshID)) {
            await UpdateChecker.shared.backgroundCheck()
        }
    }
}
