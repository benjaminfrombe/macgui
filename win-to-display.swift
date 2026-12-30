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

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: win-to-display <appName> <displayIndex|id>"); exit(1) }
let appName = args[1]
var count: UInt32 = 0
CGGetActiveDisplayList(0, nil, &count)
var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
CGGetActiveDisplayList(count, &ids, &count)
var target: CGDirectDisplayID? = nil
if let wanted = UInt32(args[2]), ids.contains(where: { $0 == wanted }) {
    target = wanted
} else if let idx = Int(args[2]), idx >= 0, idx < ids.count {
    target = ids[idx]
}
guard let tid = target else { print("display not found"); exit(1) }
let b = CGDisplayBounds(tid)
guard let app = NSWorkspace.shared.runningApplications.first(where: { ($0.localizedName ?? "") == appName || ($0.bundleIdentifier ?? "") == appName }) else { print("app not running"); exit(1) }
let axApp = AXUIElementCreateApplication(app.processIdentifier)
guard let wins = attr(axApp, kAXWindowsAttribute) as? [AXUIElement], !wins.isEmpty else { print("no windows"); exit(1) }
var moved = 0
for (i, w) in wins.enumerated() {
    guard let p = getPoint(w), let sz = getSize(w) else { continue }
    let c = CGPoint(x: p.x + sz.width / 2, y: p.y + sz.height / 2)
    if !b.contains(c) {
        let tx = b.origin.x + 60 + CGFloat(i) * 30
        let ty = b.origin.y + 60 + CGFloat(i) * 30
        setPoint(w, CGPoint(x: tx, y: ty))
        moved += 1
    }
}
print("moved \(moved) window(s) to display \(tid) \(b)")
