import AppKit
import Combine
import Sparkle

/// Auto-update with Sparkle. Only release builds (release.sh) have a feed URL in their Info.plist; builds made
/// with build.sh have none and never check, so a contributor's build doesn't replace itself with a release.
///
/// The check is a GET of the appcast from github.com, without Sparkle's system profile. Sparkle asks once,
/// on the second launch, whether to check automatically; the switch in Settings → General changes it later.
final class Updates: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
  static let shared = Updates()

  private var controller: SPUStandardUpdaterController?
  private var watchers: Set<AnyCancellable> = []
  @Published private(set) var canCheck = false
  @Published private(set) var automaticallyChecks = false
  /// A scheduled check found an update while Woo wasn't in front: the menu offers it instead of a window
  /// popping up over your work.
  @Published private(set) var pending: String?

  /// false for builds made with build.sh and the command-line modes
  var enabled: Bool { controller != nil || previewing }
  /// `--snapshot-settings` draws the release build's controls without starting the updater
  var previewing = false { didSet { canCheck = previewing } }

  /// Starts the updater, if this is Woo.app with a feed. Call once, at launch.
  func start() {
    guard controller == nil, Bundle.main.bundleURL.pathExtension == "app",
          Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
    let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    controller = c
    c.updater.publisher(for: \.canCheckForUpdates).receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.canCheck = $0 }.store(in: &watchers)
    c.updater.publisher(for: \.automaticallyChecksForUpdates).receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.automaticallyChecks = $0 }.store(in: &watchers)
  }

  func check() {
    NSApp.activate(ignoringOtherApps: true)   // an accessory app's windows otherwise open behind the front app
    controller?.checkForUpdates(nil)
  }

  func setAutomaticallyChecks(_ on: Bool) { controller?.updater.automaticallyChecksForUpdates = on }

  // ---------- gentle reminders (Sparkle's recommendation for menu bar apps) ----------
  var supportsGentleScheduledUpdateReminders: Bool { true }

  /// Show the update window only when Woo is already in front (e.g. Settings is open); otherwise wait for a click.
  func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
    immediateFocus
  }

  func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
    if !handleShowingUpdate { pending = update.displayVersionString }
  }

  func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { pending = nil }

  func standardUserDriverWillFinishUpdateSession() { pending = nil }
}
