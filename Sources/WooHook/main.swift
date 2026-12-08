// woo-hook: Claude Code hook for Woo. Reads the hook's JSON on stdin and keeps one marker file per
// session in ~/Library/Application Support/Woo/claude-waiting/ while that session waits on you in the
// middle of a turn (an approval prompt, a question, an elicitation). The session files of the Claude app
// don't record that state, so this is how Woo sees it.
//
// Foundation only, so it starts in a few milliseconds: it runs after every tool call. Never fails, never
// prints: Claude Code must not notice it.
import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser
let dir = home.appendingPathComponent("Library/Application Support/Woo/claude-waiting")
let data = FileHandle.standardInput.readDataToEndOfFile()

/// First `"name": "value"` in the payload. Tool output can make PostToolUse payloads large, and the
/// common fields come first, so a scan beats a full parse.
func field(_ name: String) -> String? {
  guard let s = String(data: data.prefix(16_384), encoding: .utf8) ?? String(data: data.prefix(16_383), encoding: .utf8),
        let key = s.range(of: "\"\(name)\"") else { return nil }
  var i = key.upperBound
  while i < s.endIndex, s[i] == " " || s[i] == ":" || s[i] == "\n" || s[i] == "\t" { i = s.index(after: i) }
  guard i < s.endIndex, s[i] == "\"" else { return nil }
  var out = "", j = s.index(after: i)
  while j < s.endIndex, s[j] != "\"" {
    if s[j] == "\\" { j = s.index(after: j); if j == s.endIndex { break } }
    out.append(s[j]); j = s.index(after: j)
  }
  return out
}

func log(_ line: String) {
  let url = home.appendingPathComponent("Library/Logs/Woo-hook.log")
  let fm = FileManager.default
  if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 262_144 { try? fm.removeItem(at: url) }
  if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
  guard let h = try? FileHandle(forWritingTo: url) else { return }
  h.seekToEndOfFile()
  h.write(Data("\(ISO8601DateFormatter().string(from: Date())) \(line)\n".utf8))
  try? h.close()
}

guard let sid = field("session_id"), !sid.isEmpty, !sid.contains("/"), let event = field("hook_event_name") else { exit(0) }
let marker = dir.appendingPathComponent(sid + ".json")
let debug = FileManager.default.fileExists(atPath: dir.appendingPathComponent(".debug").path)

var why: String?
switch event {
case "PermissionRequest": why = "approval: " + (field("tool_name") ?? "tool")
case "Notification":
  let type = field("notification_type") ?? ""
  if type == "permission_prompt" { why = "approval" } else if type == "elicitation_dialog" { why = "elicitation" }
case "PreToolUse": if field("tool_name") == "AskUserQuestion" { why = "question" }
default: break
}

if let why {
  try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let body = #"{"at":\#(Int64(Date().timeIntervalSince1970 * 1000)),"why":"\#(why)"}"#
  try? Data(body.utf8).write(to: marker, options: .atomic)
  log("\(sid.prefix(8)) \(event): waiting (\(why))")
} else if ["PostToolUse", "PostToolUseFailure", "UserPromptSubmit", "Stop", "SessionStart", "SessionEnd"].contains(event) {
  if (try? FileManager.default.removeItem(at: marker)) != nil { log("\(sid.prefix(8)) \(event): cleared") }
  else if debug { log("\(sid.prefix(8)) \(event)") }
} else if debug {
  log("\(sid.prefix(8)) \(event)")
}
exit(0)
