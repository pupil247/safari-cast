import Foundation
import SafariServices
import os.log

/// Receives `browser.runtime.sendNativeMessage` calls from the extension and
/// answers them asynchronously via CastKit (discovery + Cast v2).
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    private static let log = Logger(subsystem: "com.pupil247.SafariCast.Extension", category: "native")

    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        let action = message["action"] as? String ?? "?"
        Self.log.info("native message: \(action, privacy: .public)")

        Task {
            let reply = await NativeMessageRouter.handle(message)
            if reply["ok"] as? Bool != true {
                Self.log.error("action \(action, privacy: .public) failed: \(String(describing: reply["error"] ?? ""), privacy: .public)")
            }
            let response = NSExtensionItem()
            response.userInfo = [SFExtensionMessageKey: reply]
            context.completeRequest(returningItems: [response], completionHandler: nil)
        }
    }
}
