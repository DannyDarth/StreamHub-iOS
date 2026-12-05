import UIKit
import UniformTypeIdentifiers

/// "Open in StreamHub" in the share sheet: takes the shared YouTube link and opens it in StreamHub
/// (streamhub://open?url=<link>).
final class ShareViewController: UIViewController {
    private var handled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !handled else { return }
        handled = true
        Task { @MainActor in
            if let link = await sharedLink(),
               var components = URLComponents(string: "streamhub://open") {
                components.queryItems = [URLQueryItem(name: "url", value: link.absoluteString)]
                if let url = components.url, openApp(url) {
                    extensionContext?.completeRequest(returningItems: nil)
                    return
                }
                showMessage("Couldn't open StreamHub.")
            } else {
                showMessage("That isn't a YouTube video link.")
            }
        }
    }

    /// The first YouTube link shared: a URL, or one inside shared text.
    private func sharedLink() async -> URL? {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL,
               Self.isYouTube(url) {
                return url
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String,
               let url = Self.firstYouTubeLink(in: text) {
                return url
            }
        }
        return nil
    }

    private static func isYouTube(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com")
    }

    private static func firstYouTubeLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap(\.url).first(where: isYouTube)
    }

    /// Share extensions can't open apps through the usual API; the app object in the responder
    /// chain still can.
    private func openApp(_ url: URL) -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current is UIApplication, current.responds(to: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let open = unsafeBitCast(current.method(for: selector), to: Open.self)
                open(current, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = current.next
        }
        return false
    }

    private func showMessage(_ text: String) {
        let alert = UIAlertController(title: "StreamHub", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        present(alert, animated: true)
    }
}
