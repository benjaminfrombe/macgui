import AppKit
import CoreGraphics

let wanted = Array(CommandLine.arguments.dropFirst())
if wanted.isEmpty {
    fputs("usage: screen-blackout <display-id|uuid> [...]\n", stderr)
    exit(1)
}

func uuidString(for id: CGDirectDisplayID) -> String? {
    guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
    guard let cs = CFUUIDCreateString(kCFAllocatorDefault, u) else { return nil }
    return cs as String
}

var ids: [CGDirectDisplayID] = []
var count: UInt32 = 0
CGGetOnlineDisplayList(0, nil, &count)
var online = [CGDirectDisplayID](repeating: 0, count: Int(count))
CGGetOnlineDisplayList(count, &online, &count)
for id in online {
    if wanted.contains(String(id)) { ids.append(id); continue }
    if let u = uuidString(for: id), wanted.contains(where: { $0.caseInsensitiveCompare(u) == .orderedSame }) {
        ids.append(id)
    }
}
if ids.isEmpty { exit(2) }

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

func makeWindows() -> [NSWindow] {
    var result: [NSWindow] = []
    for screen in NSScreen.screens {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
        let id = CGDirectDisplayID(num.uint32Value)
        if !ids.contains(id) { continue }
        let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        w.backgroundColor = .black
        w.isOpaque = true
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        w.orderFrontRegardless()
        result.append(w)
    }
    return result
}

var windows = makeWindows()
if windows.isEmpty { exit(3) }

signal(SIGTERM) { _ in exit(0) }
signal(SIGINT) { _ in exit(0) }

NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
    windows.forEach { $0.orderOut(nil) }
    windows = makeWindows()
}

app.run()
