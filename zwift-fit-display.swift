import AppKit
import ApplicationServices

func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
    var v: CFTypeRef?
    if AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success { return v }
    return nil
}
func getPoint(_ e: AXUIElement) -> CGPoint? {
    guard let v = attr(e, kAXPositionAttribute) else { return nil }
    var pt = CGPoint.zero
    if AXValueGetValue(v as! AXValue, .cgPoint, &pt) { return pt }
    return nil
}
func getSize(_ e: AXUIElement) -> CGSize? {
    guard let v = attr(e, kAXSizeAttribute) else { return nil }
    var sz = CGSize.zero
    if AXValueGetValue(v as! AXValue, .cgSize, &sz) { return sz }
    return nil
}
func setPoint(_ e: AXUIElement, _ p: CGPoint) {
    var pt = p
    if let val = AXValueCreate(.cgPoint, &pt) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, val) }
}
func setSize(_ e: AXUIElement, _ s: CGSize) {
    var sz = s
    if let val = AXValueCreate(.cgSize, &sz) { AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, val) }
}

var displayID: UInt32 = 0
if CommandLine.arguments.count > 1, let n = UInt32(CommandLine.arguments[1]) { displayID = n }
if displayID == 0, let txt = try? String(contentsOfFile: "/tmp/sunshine_vd_id", encoding: .utf8) {
    let digits = txt.filter { $0.isNumber }
    if let n = UInt32(digits) { displayID = n }
}
guard displayID != 0, CGDisplayIsOnline(displayID) != 0 else { fputs("no valid virtual display\n", stderr); exit(1) }
let b = CGDisplayBounds(displayID)

guard let app = NSWorkspace.shared.runningApplications.first(where: { ($0.localizedName ?? "") == "ZwiftAppSilicon" }) ?? NSWorkspace.shared.runningApplications.first(where: { ($0.localizedName ?? "").hasPrefix("Zwift") }) else {
    fputs("Zwift not running\n", stderr); exit(2)
}
// Activate first so macOS switches to Zwift's Space and its AX window becomes visible/queryable.
_ = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
usleep(900000)
let ax = AXUIElementCreateApplication(app.processIdentifier)
if let wins = attr(ax, kAXWindowsAttribute) as? [AXUIElement], let w = wins.first {
    if let p = getPoint(w), let s = getSize(w) {
        let onTarget = abs(p.x - b.origin.x) < 2 && abs(p.y - b.origin.y) < 2 && abs(s.width - b.width) < 3 && abs(s.height - b.height) < 3
        if !onTarget {
            setSize(w, b.size)
            setPoint(w, b.origin)
            print("moved/resized Zwift window to display \(displayID) \(Int(b.width))x\(Int(b.height)) at \(Int(b.origin.x)),\(Int(b.origin.y))")
        } else {
            print("Zwift window already on display \(displayID)")
        }
    }
} else {
    fputs("no AX window for Zwift\n", stderr)
    _ = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    exit(3)
}
_ = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
