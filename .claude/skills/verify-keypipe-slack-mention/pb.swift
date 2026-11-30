// Prints the general pasteboard. Built by drive.sh. pb: every type with its size and a preview.
// pb texty: only the slack/texty entry of Chrome's web custom data, the JSON Slack's composer puts
// on the clipboard when it copies (mentions are ops with attributes.slackmention.id).
import AppKit

// Chrome's web custom data is a pickle: uint32 payload size, uint32 entry count, then per entry a
// type and a value, each a uint32 UTF-16 length plus the UTF-16LE units padded to 4 bytes.
func customData(_ d: Data) -> [String: String] {
  var out: [String: String] = [:], at = 0
  func u32() -> Int? {
    guard at + 4 <= d.count else { return nil }
    defer { at += 4 }
    return d.subdata(in: at..<at + 4).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).littleEndian) }
  }
  func str() -> String? {
    guard let n = u32(), at + n * 2 <= d.count else { return nil }
    defer { at += (n * 2 + 3) / 4 * 4 }
    return String(data: d.subdata(in: at..<at + n * 2), encoding: .utf16LittleEndian)
  }
  guard d.count >= 8, let count = u32().flatMap({ _ in u32() }) else { return out }
  for _ in 0..<count { guard let k = str(), let v = str() else { break }; out[k] = v }
  return out
}

let items = NSPasteboard.general.pasteboardItems ?? []
if CommandLine.arguments.dropFirst().first == "texty" {
  for item in items {
    if let d = item.data(forType: NSPasteboard.PasteboardType("org.chromium.web-custom-data")),
       let j = customData(d)["slack/texty"] { print(j); exit(0) }
  }
  exit(1)
}
for item in items {
  for t in item.types {
    let d = item.data(forType: t) ?? Data()
    print("== \(t.rawValue) (\(d.count) bytes)")
    if t.rawValue == "org.chromium.web-custom-data" {
      for (k, v) in customData(d) { print("  [\(k)] \(v.prefix(4000))") }
    } else if let s = String(data: d, encoding: .utf8) { print(s.prefix(4000)) }
    else { print(d.prefix(400).map { String(format: "%02x", $0) }.joined()) }
  }
}