import Foundation
import SafariServices

/// StreamHub's Safari extension has no native side: its content script hands YouTube links to
/// StreamHub on its own.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        context.completeRequest(returningItems: nil)
    }
}
