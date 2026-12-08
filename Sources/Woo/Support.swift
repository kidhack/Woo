import Foundation
import Security

/// Appends to ~/Library/Logs/Woo.log (rotated at 1 MB) and echoes to stdout.
enum Log {
  static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Woo.log")
  private static let stamp: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()

  static func write(_ message: String) {
    let line = "\(stamp.string(from: Date())) \(message)\n"
    print(line, terminator: "")
    let fm = FileManager.default
    if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
      let old = url.appendingPathExtension("1")
      try? fm.removeItem(at: old)
      try? fm.moveItem(at: url, to: old)
    }
    if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
    if let h = try? FileHandle(forWritingTo: url) {
      h.seekToEndOfFile()
      h.write(Data(line.utf8))
      try? h.close()
    }
  }
}

/// The calendar feed URL is a secret (anyone with it can read the calendar), so it lives in the login
/// Keychain rather than in the app's defaults.
enum Keychain {
  static let service = "Woo calendar feed", account = "ics"

  static func feedURL() -> String {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                            kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    var out: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
    return String(data: d, encoding: .utf8) ?? ""
  }

  @discardableResult
  static func setFeedURL(_ value: String) -> Bool {
    let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    if value.isEmpty { let s = SecItemDelete(base as CFDictionary); return s == errSecSuccess || s == errSecItemNotFound }
    let data = Data(value.utf8)
    let s = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if s == errSecSuccess { return true }
    guard s == errSecItemNotFound else { Log.write("keychain update failed: \(s)"); return false }
    var add = base
    add[kSecValueData as String] = data
    add[kSecAttrLabel as String] = service
    let a = SecItemAdd(add as CFDictionary, nil)
    if a != errSecSuccess { Log.write("keychain add failed: \(a)") }
    return a == errSecSuccess
  }
}
