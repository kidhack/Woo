// Gmail installed as a browser app has no Dock badge of its own, so Woo ships a small browser extension
// (Extensions/GmailBadge) that sets it. Browsers only install extensions in one click from their store,
// so Woo does the rest: it copies the extension to Application Support, shows the folder in Finder and
// opens the browser's extensions page, where you turn on Developer mode and load the folder.
import AppKit

enum GmailExtension {
  static let folderName = "Woo Gmail Badge"

  struct Browser {
    let bundleID: String
    let name: String
    /// the extensions page, like chrome://extensions
    let extensionsPage: String
  }

  /// Chromium browsers name their app shims "<browser bundle id>.app.<app id>".
  static let chrome = Browser(bundleID: "com.google.Chrome", name: "Chrome", extensionsPage: "chrome://extensions")
  private static let browsers = [
    chrome,
    Browser(bundleID: "com.microsoft.edgemac", name: "Edge", extensionsPage: "edge://extensions"),
    Browser(bundleID: "com.brave.Browser", name: "Brave", extensionsPage: "brave://extensions"),
  ]

  /// The browser behind `appID` when it's a browser app that opens Gmail; nil for anything else.
  static func browser(forApp appID: String) -> Browser? {
    guard let b = browsers.first(where: { appID.hasPrefix($0.bundleID + ".app.") }),
          let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID),
          let start = Bundle(url: url)?.object(forInfoDictionaryKey: "CrAppModeShortcutURL") as? String,
          URL(string: start)?.host == "mail.google.com"
    else { return nil }
    return b
  }

  /// The copy in the app (build.sh puts it there); nil in a `swift build` binary.
  static var bundled: URL? {
    Bundle.main.resourceURL.map { $0.appendingPathComponent(folderName) }
      .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
  }

  /// Where the browser loads it from. Outside the app, so an update replacing Woo.app doesn't pull it
  /// out from under the browser.
  static var installed: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Woo").appendingPathComponent(folderName)
  }

  static var isCopied: Bool { FileManager.default.fileExists(atPath: installed.appendingPathComponent("manifest.json").path) }

  /// Copy the extension to `installed` (replacing an older copy), show it in Finder and open the
  /// browser's extensions page.
  static func install(for browser: Browser) throws {
    try copy()
    NSWorkspace.shared.activateFileViewerSelecting([installed])
    if let page = URL(string: browser.extensionsPage),
       let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID) {
      NSWorkspace.shared.open([page], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
  }

  /// At launch: keep a copy loaded earlier up to date with this version of Woo. The browser picks up
  /// the new files the next time it starts.
  static func refreshIfCopied() {
    guard isCopied, let bundled, !FileManager.default.contentsEqual(atPath: bundled.path, andPath: installed.path) else { return }
    try? copy()
  }

  private static func copy() throws {
    guard let bundled else { throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "This build of Woo doesn't include the extension (build it with build.sh)."]) }
    let fm = FileManager.default
    try fm.createDirectory(at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
    if fm.fileExists(atPath: installed.path) { try fm.removeItem(at: installed) }
    try fm.copyItem(at: bundled, to: installed)
  }
}
