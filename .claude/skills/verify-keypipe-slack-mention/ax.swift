// Reads and drives Slack's composer in Chrome through Accessibility. Built by drive.sh; not part of
// keypipe. Modes: front (bundle id of the front app), focus (click the composer), press <description>
// (AXPress the button with that description in the front window), check (exit 0 only when Chrome
// is in front and the focused element is the composer), dump (composer subtree, one node per
// line), value (the composer's AXValue, which is what keypipe reads as KEYPIPE_INPUT).
import AppKit
import ApplicationServices

func attr(_ e: AXUIElement, _ k: String) -> AnyObject? {
  var v: AnyObject?
  return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
}
func str(_ o: AnyObject?) -> String {
  guard let o = o else { return "" }
  return String(describing: o).replacingOccurrences(of: "\n", with: "⏎")
}
func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, "AXChildren") as? [AXUIElement]) ?? [] }
// Why: Slack's composer is a contenteditable that Chrome exposes as an AXTextArea with class
// ql-editor and the description "<name> へのメッセージ" (seen 2026-12-01).
func isComposer(_ e: AXUIElement) -> Bool {
  guard str(attr(e, "AXRole")) == "AXTextArea" else { return false }
  let cls = str(attr(e, "AXDOMClassList")), desc = str(attr(e, "AXDescription"))
  return cls.contains("ql-editor") || desc.contains("メッセージ") || desc.lowercased().contains("message")
}
func find(_ e: AXUIElement, _ d: Int, _ pred: (AXUIElement) -> Bool) -> AXUIElement? {
  if pred(e) { return e }
  if d > 60 { return nil }
  for c in children(e) { if let f = find(c, d + 1, pred) { return f } }
  return nil
}
func line(_ e: AXUIElement, _ d: Int) -> String {
  var s = String(repeating: " ", count: d) + str(attr(e, "AXRole"))
  let sub = str(attr(e, "AXSubrole"))
  if !sub.isEmpty { s += "/" + sub }
  for k in ["AXValue", "AXTitle", "AXDescription", "AXURL"] {
    let v = str(attr(e, k))
    if !v.isEmpty { s += " \(k)=\(v.prefix(300))" }
  }
  let cls = str(attr(e, "AXDOMClassList")).components(separatedBy: CharacterSet(charactersIn: "()⏎\", ")).filter { !$0.isEmpty }
  if !cls.isEmpty { s += " class=" + cls.joined(separator: ".") }
  return s
}
func dump(_ e: AXUIElement, _ d: Int) {
  print(line(e, d))
  if d < 30 { for c in children(e) { dump(c, d + 1) } }
}

let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "dump"
let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
if mode == "front" { print(front); exit(0) }
guard AXIsProcessTrusted() else {
  FileHandle.standardError.write("ax: no Accessibility grant for this terminal\n".data(using: .utf8)!)
  exit(2)
}
guard let chrome = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.google.Chrome" }) else {
  print("no Chrome"); exit(1)
}
let app = AXUIElementCreateApplication(chrome.processIdentifier)
AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
func focused() -> AXUIElement? { attr(app, "AXFocusedUIElement").map { $0 as! AXUIElement } }
func window() -> AXUIElement? { attr(app, "AXFocusedWindow").map { $0 as! AXUIElement } }

switch mode {
case "check":
  exit(front == "com.google.Chrome" && focused().map(isComposer) == true ? 0 : 1)
case "focus":
  // Why: setting AXFocused on the composer leaves DOM focus on the web area, so click it instead.
  // The click lands on whatever window is on top, so it is only sent while Chrome is in front.
  guard front == "com.google.Chrome" else { print("Chrome is not in front (\(front))"); exit(1) }
  guard let w = window(), let t = find(w, 0, isComposer), let pv = attr(t, "AXPosition"), let sv = attr(t, "AXSize") else {
    print("no composer"); exit(1)
  }
  var p = CGPoint.zero, sz = CGSize.zero
  AXValueGetValue(pv as! AXValue, .cgPoint, &p)
  AXValueGetValue(sv as! AXValue, .cgSize, &sz)
  let c = CGPoint(x: p.x + min(sz.width / 2, 40), y: p.y + sz.height / 2)
  for type in [CGEventType.leftMouseDown, .leftMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: c, mouseButton: .left)?.post(tap: .cghidEventTap)
  }
  usleep(400_000)
  exit(focused().map(isComposer) == true ? 0 : 1)
case "press":
  let want = args.count > 2 ? args[2] : ""
  let isButton: (AXUIElement) -> Bool = { str(attr($0, "AXRole")) == "AXButton" && str(attr($0, "AXDescription")) == want }
  guard let w = window(), let b = find(w, 0, isButton) else { print("no button \(want)"); exit(1) }
  exit(AXUIElementPerformAction(b, kAXPressAction as CFString) == .success ? 0 : 1)
case "value":
  guard let f = focused(), isComposer(f) else { print("composer not focused"); exit(1) }
  print(str(attr(f, "AXValue")))
default:
  guard let f = focused(), isComposer(f) else { print("composer not focused"); exit(1) }
  dump(f, 0)
}
