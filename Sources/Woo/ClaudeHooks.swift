// Adds or removes Woo's Claude Code hook (woo-hook) in ~/.claude/settings.json. The edit runs in
// JavaScriptCore so the file keeps its key order and two-space formatting; only entries whose command
// mentions /woo-hook are touched.
import Foundation
import JavaScriptCore

enum ClaudeHooks {
  static var settingsURL: URL {
    // WOO_CLAUDE_SETTINGS points the installer at another file (for testing)
    if let p = ProcessInfo.processInfo.environment["WOO_CLAUDE_SETTINGS"] { return URL(fileURLWithPath: p) }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
  }
  static var hookPath: String { Bundle.main.bundlePath + "/Contents/MacOS/woo-hook" }
  static var command: String { "\"\(hookPath)\" >/dev/null 2>&1 || true" }
  /// Waiting starts on an approval prompt, a question (AskUserQuestion) or an elicitation; it ends when the
  /// tool finishes, the user sends a message, or the turn or session ends.
  static let events: [(event: String, matcher: String?)] = [
    ("PermissionRequest", nil), ("Notification", nil), ("PreToolUse", "AskUserQuestion"),
    ("PostToolUse", nil), ("PostToolUseFailure", nil), ("UserPromptSubmit", nil), ("Stop", nil), ("SessionStart", nil), ("SessionEnd", nil),
  ]

  enum State: Equatable { case off, on, elsewhere(String) }

  enum HookError: Error, CustomStringConvertible {
    case unreadable(String), script(String)
    var description: String {
      switch self {
      case .unreadable(let m): return "can't read ~/.claude/settings.json (\(m))"
      case .script(let m): return "can't edit ~/.claude/settings.json (\(m))"
      }
    }
  }

  /// Whether the hook is installed, and whether it points at this copy of Woo.
  static func state() -> State {
    guard let data = try? Data(contentsOf: settingsURL),
          let s = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let hooks = s["hooks"] as? [String: Any] else { return .off }
    let commands = hooks.values.compactMap { $0 as? [[String: Any]] }.flatMap { $0 }
      .flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { $0["command"] as? String }.filter { $0.contains("/woo-hook") }
    guard let first = commands.first else { return .off }
    return commands.allSatisfy { $0 == command } ? .on : .elsewhere(first)
  }

  static func install() throws { try edit(add: true) }
  static func remove() throws { try edit(add: false) }

  private static let script = """
  function edit(text, cmd, events, add) {
    const s = text.trim() ? JSON.parse(text) : {};
    const ours = h => typeof h.command === 'string' && h.command.includes('/woo-hook');
    const hooks = s.hooks || {};
    for (const ev of Object.keys(hooks)) {
      if (!Array.isArray(hooks[ev])) continue;
      hooks[ev] = hooks[ev].map(g => ({ ...g, hooks: (g.hooks || []).filter(h => !ours(h)) })).filter(g => g.hooks.length);
      if (!hooks[ev].length) delete hooks[ev];
    }
    if (add) for (const [ev, matcher] of events) {
      const g = matcher ? { matcher, hooks: [] } : { hooks: [] };
      g.hooks.push({ type: 'command', command: cmd, timeout: 5 });
      (hooks[ev] = hooks[ev] || []).push(g);
    }
    if (Object.keys(hooks).length) s.hooks = hooks; else delete s.hooks;
    return JSON.stringify(s, null, 2) + '\\n';
  }
  """

  private static func edit(add: Bool) throws {
    let fm = FileManager.default
    let url = settingsURL
    var text = ""
    if fm.fileExists(atPath: url.path) {
      do { text = try String(contentsOf: url, encoding: .utf8) } catch { throw HookError.unreadable(error.localizedDescription) }
    }
    guard let ctx = JSContext() else { throw HookError.script("no JavaScript context") }
    var jsError: String?
    ctx.exceptionHandler = { _, e in jsError = e?.toString() }
    ctx.evaluateScript(script)
    let events = self.events.map { [$0.event, $0.matcher ?? ""] }
    let out = ctx.objectForKeyedSubscript("edit")?.call(withArguments: [text, command, events, add])?.toString()
    if let jsError { throw HookError.script(jsError) }
    guard let out, let data = out.data(using: .utf8), (try? JSONSerialization.jsonObject(with: data)) != nil else { throw HookError.script("result is not JSON") }
    if out == text { return }
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    if fm.fileExists(atPath: url.path) {
      let backup = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".bak-woo")
      try? fm.removeItem(at: backup)
      try? fm.copyItem(at: url, to: backup)
    }
    try data.write(to: url, options: .atomic)
    Log.write(add ? "Claude Code hook installed (\(hookPath))" : "Claude Code hook removed")
  }

  /// At launch: if the hook points at another copy of Woo (the app moved), point it here.
  static func repairIfMoved() {
    guard case .elsewhere = state(), FileManager.default.isExecutableFile(atPath: hookPath) else { return }
    do { try install() } catch { Log.write("could not update the Claude Code hook: \(error)") }
  }
}
