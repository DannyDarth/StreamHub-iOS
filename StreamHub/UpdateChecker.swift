import BackgroundTasks
import Foundation
import SwiftUI
import UserNotifications

/// Checks GitHub for a newer StreamHub iOS release. Sideloaded apps don't update by themselves, so
/// StreamHub shows a banner with a link to the release page; installing stays a manual step
/// (AltStore or Sideloadly).
final class UpdateChecker: ObservableObject {
    struct Release: Equatable {
        let version: String
        let page: URL
        /// The IPA itself, for signing services that take a link (Signulous and others).
        let ipa: URL?
        /// What's new in it (its release notes, without the install part).
        var notes: String = ""
    }

    /// A release's notes without its title, install part and build lines (markdown).
    static func whatsNew(_ body: String?) -> String {
        guard var text = body else { return "" }
        if let install = text.range(of: "\n## Install") { text = String(text[..<install.lowerBound]) }
        let skip = ["# ", "Test build from", "test-build:", "base:", "Direct IPA link", "Not a release"]
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in !skip.contains { line.hasPrefix($0) } }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The first thing in the notes, in plain words (for the notification).
    static func headline(_ notes: String) -> String? {
        notes.split(separator: "\n").first { $0.hasPrefix("- ") }
            .map { $0.dropFirst(2).replacingOccurrences(of: "**", with: "") }
    }

    static let shared = UpdateChecker()

    static let enabledKey = "streamhub.updateCheck"
    /// Settings → Updates → "Tell me about test builds": the newest test build counts too.
    static let testsKey = "streamhub.updateTestBuilds"
    private static let testURL = URL(string: "https://api.github.com/repos/DannyDarth/StreamHub-iOS/releases/tags/streamhub-ios-test")!
    private static let lastCheckKey = "streamhub.updateLastCheck"
    private static let skippedKey = "streamhub.updateSkippedVersion"
    private static let latestURL = URL(string: "https://api.github.com/repos/DannyDarth/StreamHub-iOS/releases/latest")!
    private static let releasesPrefix = "https://github.com/DannyDarth/StreamHub-iOS/releases/"
    private static let tagPrefix = "streamhub-ios-v"
    /// Checked at most this often in the app (every launch or return after that).
    private static let interval: TimeInterval = 30 * 60
    /// The last version a notification was sent for (one each).
    private static let notifiedKey = "streamhub.updateNotifiedVersion"
    /// iOS wakes StreamHub now and then to check (Background App Refresh).
    static let refreshID = "com.streamhub.ios.updatecheck"

    /// Settings → Updates → "Show what's new after an update".
    static let whatsNewKey = "streamhub.showWhatsNew"
    /// The version whose What's new was seen.
    private static let whatsNewSeenKey = "streamhub.whatsNewSeen"

    /// This copy, just updated: what's new in it (until it's seen).
    @Published private(set) var installed: Release?

    /// A newer release the user hasn't dismissed.
    @Published private(set) var available: Release?
    /// What the last manual check found, for Settings.
    @Published private(set) var status: String?
    @Published private(set) var checking = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static var tests: Bool {
        UserDefaults.standard.bool(forKey: testsKey)
    }

    /// This copy's test build number (0: a release). Test builds have it in their Info.plist.
    static var installedTestBuild: Int {
        if let n = Bundle.main.object(forInfoDictionaryKey: "StreamHubTestBuild") as? String { return Int(n) ?? 0 }
        return Bundle.main.object(forInfoDictionaryKey: "StreamHubTestBuild") as? Int ?? 0
    }

    /// "1.9.4", or "1.9.4 test build 812".
    static var displayVersion: String {
        installedTestBuild > 0 ? "\(currentVersion) test build \(installedTestBuild)" : currentVersion
    }

    /// On launch and when the app comes back: at most every 30 minutes, unless `force`.
    @MainActor
    func check(force: Bool = false) async {
        guard force || Self.enabled, !checking else { return }
        let defaults = UserDefaults.standard
        if !force, Date().timeIntervalSince1970 - defaults.double(forKey: Self.lastCheckKey) < Self.interval {
            return
        }
        checking = true
        defer { checking = false }
        do {
            var release = try await Self.latest()
            var newer = Self.isNewer(release.version, than: Self.currentVersion)
            // a test build, if it's newer than this copy and not older than the release
            if Self.tests, let test = try? await Self.latestTest() {
                let current = Self.currentVersion
                let testNewer = Self.isNewer(test.base, than: current)
                    || (test.base == current && test.run > Self.installedTestBuild)
                if testNewer, !Self.isNewer(release.version, than: test.base) {
                    release = test.release
                    newer = true
                }
            }
            defaults.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
            if newer {
                if force || defaults.string(forKey: Self.skippedKey) != release.version {
                    available = release
                }
                Self.notify(release)
                status = "StreamHub iOS \(release.version) is available."
            } else {
                available = nil
                status = "You have the latest version (\(Self.displayVersion))."
            }
        } catch {
            status = "Couldn't check for updates: \(error.localizedDescription)"
        }
    }

    /// After an update: this version's release notes, once (Settings → Updates).
    func checkInstalled() async {
        let defaults = UserDefaults.standard
        let version = Self.displayVersion
        guard defaults.object(forKey: Self.whatsNewKey) as? Bool ?? true,
              defaults.string(forKey: Self.whatsNewSeenKey) != version, installed == nil else { return }
        var found: Release?
        if Self.installedTestBuild > 0 {
            if let test = try? await Self.latestTest(), test.run == Self.installedTestBuild {
                found = Release(version: version, page: test.release.page, ipa: nil, notes: test.release.notes)
            }
        } else if let release = try? await Self.release(tag: Self.tagPrefix + Self.currentVersion) {
            found = release
        }
        if let found, !found.notes.isEmpty {
            await MainActor.run { installed = found }
        } else if found != nil {
            defaults.set(version, forKey: Self.whatsNewSeenKey)
        }
    }

    /// What's new after an update was seen (or closed).
    func installedSeen() {
        UserDefaults.standard.set(Self.displayVersion, forKey: Self.whatsNewSeenKey)
        installed = nil
    }

    /// The release with this tag (a real release of this app).
    private static func release(tag: String) async throws -> Release {
        let url = URL(string: "https://api.github.com/repos/DannyDarth/StreamHub-iOS/releases/tags/\(tag)")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("StreamHub-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "api.github.com", data.count < 1_000_000 else { throw CheckError.badResponse }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard release.draft != true, release.tag_name == tag, release.html_url.hasPrefix(releasesPrefix),
              let page = URL(string: release.html_url) else { throw CheckError.badResponse }
        return Release(version: String(tag.dropFirst(tagPrefix.count)), page: page, ipa: nil, notes: whatsNew(release.body))
    }

    /// A notification for a new version (once each), so it's seen without opening StreamHub.
    private static func notify(_ release: Release) {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: notifiedKey) != release.version else { return }
        defaults.set(release.version, forKey: notifiedKey)
        let content = UNMutableNotificationContent()
        content.title = "StreamHub iOS \(release.version) is available"
        let how = "Open StreamHub, tap Get it → Copy the IPA link, and paste it into your signing service."
        content.body = headline(release.notes).map { "New: \($0)\n\(how)" } ?? how
        content.sound = .default
        let request = UNNotificationRequest(identifier: "streamhub.update", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Asks once whether StreamHub may notify about updates (when update checks are on).
    static func askForNotifications() async {
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// The next background check, in a few hours (iOS decides exactly when).
    static func scheduleRefresh() {
        guard enabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Run by iOS in the background: check, notify if there's a new version, plan the next one.
    @MainActor
    func backgroundCheck() async {
        Self.scheduleRefresh()
        await check(force: false)
    }

    /// Hide the banner for this version.
    @MainActor
    func dismiss() {
        if let available {
            UserDefaults.standard.set(available.version, forKey: Self.skippedKey)
        }
        available = nil
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]?
    }

    private enum CheckError: LocalizedError {
        case badResponse
        var errorDescription: String? { "GitHub sent an unexpected answer." }
    }

    private static func latest() async throws -> Release {
        var request = URLRequest(url: latestURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("StreamHub-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "api.github.com", data.count < 1_000_000 else {
            throw CheckError.badResponse
        }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        // only real releases of this app, linking to this app's release pages
        guard release.draft != true, release.prerelease != true,
              release.tag_name.hasPrefix(tagPrefix),
              release.html_url.hasPrefix(releasesPrefix),
              let page = URL(string: release.html_url) else {
            throw CheckError.badResponse
        }
        let version = String(release.tag_name.dropFirst(tagPrefix.count))
        guard !version.isEmpty, version.allSatisfy({ $0.isNumber || $0 == "." }) else {
            throw CheckError.badResponse
        }
        let ipa = release.assets?
            .first { $0.name.hasSuffix(".ipa") && $0.browser_download_url.hasPrefix(releasesPrefix + "download/") }
            .flatMap { URL(string: $0.browser_download_url) }
        return Release(version: version, page: page, ipa: ipa, notes: whatsNew(release.body))
    }

    /// The rolling test build prerelease (from the newest pull request build): its version, and
    /// its build number (the "test-build:" and "base:" lines of its notes).
    private static func latestTest() async throws -> (release: Release, base: String, run: Int) {
        var request = URLRequest(url: testURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("StreamHub-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "api.github.com", data.count < 1_000_000 else {
            throw CheckError.badResponse
        }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard release.draft != true, release.prerelease == true,
              release.tag_name == "streamhub-ios-test",
              release.html_url.hasPrefix(releasesPrefix),
              let page = URL(string: release.html_url),
              let body = release.body else {
            throw CheckError.badResponse
        }
        func field(_ name: String) -> String? {
            body.split(whereSeparator: \.isNewline)
                .first { $0.hasPrefix(name + ": ") }
                .map { String($0.dropFirst(name.count + 2)).trimmingCharacters(in: .whitespaces) }
        }
        guard let run = field("test-build").flatMap(Int.init), run > 0,
              let base = field("base"), !base.isEmpty, base.allSatisfy({ $0.isNumber || $0 == "." }) else {
            throw CheckError.badResponse
        }
        let ipa = release.assets?
            .first { $0.name.hasSuffix(".ipa") && $0.browser_download_url.hasPrefix(releasesPrefix + "download/") }
            .flatMap { URL(string: $0.browser_download_url) }
        return (Release(version: "\(base) test build \(run)", page: page, ipa: ipa, notes: whatsNew(body)), base, run)
    }

    /// "1.10.0" is newer than "1.9.2".
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// The banner at the top of the app when a new version is out.
struct UpdateBanner: View {
    @ObservedObject var checker: UpdateChecker
    @Environment(\.openURL) private var openURL
    @State private var copied = false
    @State private var showNotes = false
    @State private var noSignulous = false

    @State private var showInstalled = false

    var body: some View {
        if let release = checker.installed, checker.available == nil {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Updated to \(release.version)").font(.subheadline.weight(.semibold))
                    Text("Tap to see what's new.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button {
                    checker.installedSeen()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Close")
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture { showInstalled = true }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .sheet(isPresented: $showInstalled, onDismiss: { checker.installedSeen() }) {
                ReleaseNotesView(release: release)
            }
        } else if let release = checker.available {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("StreamHub iOS \(release.version) is available")
                        .font(.subheadline.weight(.semibold))
                    Text(copied && noSignulous ? "Link copied. Signulous can't be opened from here: open it and paste."
                         : copied ? "IPA link copied: paste it into your signing service."
                         : release.notes.isEmpty ? "Install the new IPA with your signing service." : "Tap to see what's new.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Menu {
                    if !release.notes.isEmpty {
                        Button {
                            showNotes = true
                        } label: {
                            Label("What's new", systemImage: "sparkles")
                        }
                    }
                    Button {
                        openURL(release.page)
                    } label: {
                        Label("Open the release page", systemImage: "safari")
                    }
                    if let ipa = release.ipa {
                        // copies the link, then opens Signulous if it can be opened from another app
                        Button {
                            UIPasteboard.general.url = ipa
                            copied = true
                            if let signulous = URL(string: "signulous://") {
                                openURL(signulous) { opened in noSignulous = !opened }
                            }
                        } label: {
                            Label("Copy link & open Signulous", systemImage: "arrow.up.forward.app")
                        }
                        Button {
                            UIPasteboard.general.url = ipa
                            copied = true
                        } label: {
                            Label("Copy the IPA link", systemImage: "doc.on.doc")
                        }
                        Button {
                            openURL(ipa)
                        } label: {
                            Label("Download the IPA", systemImage: "arrow.down.circle")
                        }
                    }
                } label: {
                    Text("Get it")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
                Button {
                    checker.dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Hide until the next version")
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture { if !release.notes.isEmpty { showNotes = true } }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .sheet(isPresented: $showNotes) {
                ReleaseNotesView(release: release)
            }
        }
    }
}

/// What's new in a version: its release notes (headings, bullet points, bold).
struct ReleaseNotesView: View {
    let release: UpdateChecker.Release
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(release.notes.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                        if line.hasPrefix("## ") {
                            Text(line.dropFirst(3)).font(.headline).padding(.top, 8)
                        } else if line.hasPrefix("- ") {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•")
                                Text(Self.inline(String(line.dropFirst(2))))
                            }
                        } else {
                            Text(Self.inline(String(line)))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("What's new in \(release.version)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
