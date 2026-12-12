import Foundation
import UIKit
import WebKit

/// A hidden twitch.tv page. Twitch only answers some requests from its own website: asking for a
/// stream as you (signed in on the Twitch tab, with Twitch's browser check; Twitch usually leaves
/// the opening ad out then) and other kinds of player's copies of a stream (often without the ad,
/// in a lower quality). Those requests are made from this page, like a browser. Same sign-in as
/// the Twitch tab (the shared website data store).
@MainActor
final class TwitchPage: NSObject, WKNavigationDelegate {
    static let shared = TwitchPage()

    /// Settings → Twitch: ask for streams as you (needs your Twitch sign-in on the Twitch tab).
    static let asYouKey = "streamhub.twitchAsYou"
    /// Settings → Twitch: during an ad break, play an ad-free copy (lower quality).
    static let copyKey = "streamhub.twitchAdFreeCopy"
    static var asYou: Bool { UserDefaults.standard.object(forKey: asYouKey) as? Bool ?? true }
    static var adFreeCopy: Bool { UserDefaults.standard.object(forKey: copyKey) as? Bool ?? true }

    private var webView: WKWebView?
    private var ready = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var keepers = 0
    private var idleTask: Task<Void, Never>?

    /// A Twitch stream is playing (`true`) or has closed (`false`): the page stays while one plays,
    /// and closes a few minutes after (it runs part of Twitch's site).
    func keep(_ on: Bool) {
        keepers = max(0, keepers + (on ? 1 : -1))
        idleTask?.cancel()
        if on {
            _ = page()
        } else if keepers == 0 {
            idleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 10 * 60 * 1_000_000_000)
                guard let self, !Task.isCancelled, self.keepers == 0 else { return }
                self.close()
            }
        }
    }

    private func close() {
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        ready = false
    }

    private func page() -> WKWebView {
        if let webView { return webView }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: configuration)
        view.navigationDelegate = self
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        // in a window, so its scripts and timers run normally
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        window?.addSubview(view)
        webView = view
        ready = false
        // a page of Twitch's app (it loads Twitch's browser check) without a video
        view.load(URLRequest(url: URL(string: "https://www.twitch.tv/turbo")!))
        return view
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.ready = true
            let waiting = self.waiters
            self.waiters = []
            waiting.forEach { $0.resume() }
        }
    }

    private func waitReady() async -> Bool {
        _ = page()
        if ready { return true }
        let gate = Task { @MainActor in
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                if self.ready { c.resume() } else { self.waiters.append(c) }
            }
        }
        let timeout = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            let waiting = self.waiters
            self.waiters = []
            waiting.forEach { $0.resume() }
        }
        await gate.value
        timeout.cancel()
        return ready
    }

    private func run(_ body: String, channel: String) async -> Any? {
        guard await waitReady(), let webView else { return nil }
        let script = Self.headers + "\nconst channel = " + Self.jsString(channel.lowercased()) + ";\n" + body
        do {
            let result: Any? = try await webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page)
            return result is NSNull ? nil : result
        } catch {
            // a page that stops answering is made again next time
            close()
            return nil
        }
    }

    private static func jsString(_ s: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [s])
        let array = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(array.dropFirst().dropLast())
    }

    /// The stream's master playlist address (usher), asked for as you. Nil when you're not signed
    /// in to Twitch, or Twitch didn't answer.
    func signedMaster(channel: String) async -> URL? {
        guard TwitchAdFreeResolver.isValidChannel(channel) else { return nil }
        let value = await run(Self.signed, channel: channel) as? String
        guard let value, value.hasPrefix("https://usher.ttvnw.net/") else { return nil }
        return URL(string: value)
    }

    /// An ad-free copy of the stream now (its media playlist), else the copies that have the ad
    /// now (each copy's ad break can end before the stream's own: the player watches them).
    func adFreeCopy(channel: String) async -> (url: URL?, waiting: [URL]) {
        guard TwitchAdFreeResolver.isValidChannel(channel),
              let value = await run(Self.copy, channel: channel) as? [String: Any] else { return (nil, []) }
        let valid = { (s: String) -> URL? in
            guard s.hasPrefix("https://"), s.contains(".ttvnw.net/") else { return nil }
            return URL(string: s)
        }
        let url = (value["url"] as? String).flatMap(valid)
        let waiting = (value["waiting"] as? [String] ?? []).compactMap(valid)
        return (url, waiting)
    }

    // Twitch's headers, as twitch.tv sends them: your sign-in (if you're signed in), the page's
    // device ID and Twitch's browser check.
    private static let headers = """
    const CLIENT = "kimne78kx3ncx6brgo4mv6wki5h1ko";
    const cookie = (name) => { const m = document.cookie.match(new RegExp("(?:^|; )" + name + "=([^;]+)")); return m ? decodeURIComponent(m[1]) : null; };
    const headers = async () => {
      const h = { "Client-ID": CLIENT };
      const auth = cookie("auth-token");
      const device = cookie("unique_id");
      if (!auth) return h;
      h["Authorization"] = "OAuth " + auth;
      if (device) h["X-Device-Id"] = device;
      if (!window.__shIntegrity || Date.now() - window.__shIntegrityAt > 30 * 60 * 1000) {
        try {
          const r = await fetch("https://gql.twitch.tv/integrity", { method: "POST", headers: { ...h } });
          window.__shIntegrity = (await r.json())?.token ?? null;
          window.__shIntegrityAt = Date.now();
        } catch (e) {}
      }
      if (window.__shIntegrity) h["Client-Integrity"] = window.__shIntegrity;
      return h;
    };
    const query = `query PlaybackAccessToken_Template($login: String!, $playerType: String!, $platform: String!) { streamPlaybackAccessToken(channelName: $login, params: {platform: $platform, playerBackend: "mediaplayer", playerType: $playerType}) { value signature } }`;
    const usher = (t) => {
      const u = new URL(`https://usher.ttvnw.net/api/channel/hls/${channel}.m3u8`);
      for (const [k, v] of [["sig", t.signature], ["token", t.value], ["allow_source", "true"], ["allow_audio_only", "true"],
        ["fast_bread", "true"], ["player_backend", "mediaplayer"], ["playlist_include_framerate", "true"], ["supported_codecs", "h264"],
        ["p", String(Math.floor(Math.random() * 999999))]]) u.searchParams.set(k, v);
      return u.href;
    };
    const token = async (playerType, platform, h) => {
      const r = await fetch("https://gql.twitch.tv/gql", { method: "POST", headers: h, body: JSON.stringify({ query, variables: { login: channel, playerType, platform } }) });
      return (await r.json())?.data?.streamPlaybackAccessToken ?? null;
    };
    const isAd = (text) => /twitch-stitched-ad|X-TV-TWITCH-AD|"stitched-ad-/i.test(text) ||
      text.split("\\n").some((l) => l.startsWith("#EXTINF") && /,\\s*\\S/.test(l) && !/,\\s*live/i.test(l));
    """

    private static let signed = """
    const h = await headers();
    if (!h.Authorization) return null;
    const t = await token("site", "web", h);
    return t ? usher(t) : null;
    """

    private static let copy = """
    const h = await headers();
    const kinds = [["autoplay", "android"], ["picture-by-picture", "web"], ["embed", "web"], ["popout", "web"], ["site", "web"]];
    const tries = kinds.map(async ([playerType, platform]) => {
      try {
        const t = await token(playerType, platform, h);
        if (!t) return {};
        const master = await (await fetch(usher(t))).text();
        const lines = master.split("\\n");
        let best = null, bestHeight = -1;
        for (let i = 0; i < lines.length; i++) {
          const m = /RESOLUTION=\\d+x(\\d+)/.exec(lines[i]);
          if (m && lines[i + 1] && lines[i + 1].startsWith("http") && Number(m[1]) > bestHeight) { bestHeight = Number(m[1]); best = lines[i + 1]; }
        }
        if (!best) return {};
        const media = await (await fetch(best)).text();
        if (!media.includes("#EXTINF")) return {};
        return isAd(media) ? { waiting: best } : { url: best };
      } catch (e) { return {}; }
    });
    const waiting = [];
    for (const t of tries) {
      const r = await t;
      if (r.url) return { url: r.url, waiting: [] };
      if (r.waiting) waiting.push(r.waiting);
    }
    return { url: null, waiting };
    """
}
