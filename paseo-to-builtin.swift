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
    if let val = AXValueCreate(.cgPoint, &pt) {
        AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, val)
    }
}

var count: UInt32 = 0
CGGetActiveDisplayList(0, nil, &count)
var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
CGGetActiveDisplayList(count, &ids, &count)
var builtinID: CGDirectDisplayID? = nil
for id in ids where CGDisplayIsBuiltin(id) != 0 { builtinID = id; break }
if builtinID == nil { builtinID = CGMainDisplayID() }
let b = CGDisplayBounds(builtinID!)

let mode = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "move"
let stateDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state")
let stateFile = stateDir.appendingPathComponent("paseo-builtin-pos")

guard let app = NSWorkspace.shared.runningApplications.first(where: { ($0.localizedName ?? "") == "Paseo" }) else { exit(0) }
let axApp = AXUIElementCreateApplication(app.processIdentifier)
guard let wins = attr(axApp, kAXWindowsAttribute) as? [AXUIElement] else { exit(0) }

if mode == "save" {
    var saved: [String] = []
    for (i, w) in wins.enumerated() {
        guard let p = getPoint(w) else { continue }
        saved.append("\(i) \(p.x) \(p.y)")
    }
    try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
    try? saved.joined(separator: "\n").write(to: stateFile, atomically: true, encoding: .utf8)
    print("saved Paseo position")
} else if mode == "move" {
    for w in wins {
        guard let p = getPoint(w), let sz = getSize(w) else { continue }
        let c = CGPoint(x: p.x + sz.width / 2, y: p.y + sz.height / 2)
        if !b.contains(c) {
            var tx = p.x + b.origin.x
            var ty = p.y + b.origin.y
            let maxX = b.origin.x + b.size.width - sz.width - 10
            if tx > maxX { tx = maxX }
            if tx < b.origin.x + 10 { tx = b.origin.x + 10 }
            let maxY = b.origin.y + b.size.height - sz.height - 10
            if ty > maxY { ty = max(maxY, b.origin.y + 10) }
            setPoint(w, CGPoint(x: tx, y: ty))
        }
    }
    print("moved Paseo onto built-in display")
} else if mode == "restore" {
    guard let text = try? String(contentsOf: stateFile, encoding: .utf8) else { exit(0) }
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: " ")
        guard parts.count == 3, let i = Int(parts[0]), let x = Double(parts[1]), let y = Double(parts[2]) else { continue }
        if i < wins.count {
            setPoint(wins[i], CGPoint(x: x, y: y))
        }
    }
    try? FileManager.default.removeItem(at: stateFile)
    print("restored Paseo to original position")
}
