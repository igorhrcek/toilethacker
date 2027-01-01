import SafariServices

/// Minimal native host handler for the Toilet Hacker Safari Web Extension.
/// All preferences live in `browser.storage.local` so zero paid App Groups entitlements are needed.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: ["status": "ok"]]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
