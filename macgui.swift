import Foundation
import Security
import CoreGraphics
import AppKit
import ApplicationServices

let SERVICE = "macgui-login"
let ACCOUNT = "jacobsben"
let KBHID = "/Users/jacobsben/.local/bin/kbhid-fast"
let LLGATE = "/usr/local/bin/llmgate"
let CLICLICK = "/opt/homebrew/bin/cliclick"
let TIMEOUT = "/usr/bin/timeout"
let DUMPDIR = "/Users/jacobsben/scratch/macgui"

func elog(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }
func out(_ s: String) { print(s) }
func sleepSec(_ t: Double) { usleep(useconds_t(t * 1_000_000)) }
func nowStamp() -> String { let f = ISO8601DateFormatter(); return f.string(from: Date()) }

// MARK: - Keychain

func keychainStore(_ pw: String) -> OSStatus {
    let data = pw.data(using: .utf8)!
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: SERVICE, kSecAttrAccount as String: ACCOUNT]
    SecItemDelete(q as CFDictionary)
    var ta: SecTrustedApplication?
    let s1 = SecTrustedApplicationCreateFromPath(nil, &ta)
    var access: SecAccess?
    var s2: OSStatus = errSecParam
    if s1 == errSecSuccess, let ta = ta {
        let arr = [ta] as CFArray
        s2 = SecAccessCreate("macgui-login" as CFString, arr, &access)
    }
    var add: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: SERVICE,
        kSecAttrAccount as String: ACCOUNT,
        kSecAttrLabel as String: "macgui-login",
        kSecValueData as String: data,
        kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
    ]
    if let access = access { add[kSecAttrAccess as String] = access }
    let s3 = SecItemAdd(add as CFDictionary, nil)
    elog("keychain store: ta=\(s1) access=\(s2) add=\(s3)")
    return s3
}

func keychainGet() -> String? {
    let q: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: SERVICE,
        kSecAttrAccount as String: ACCOUNT,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var item: CFTypeRef?
    let st = SecItemCopyMatching(q as CFDictionary, &item)
    guard st == errSecSuccess, let d = item as? Data, let s = String(data: d, encoding: .utf8) else {
        elog("keychain get failed: \(st)")
        return nil
    }
    return s
}

func rootSecretGet() -> String? {
    let (rc, d) = runProcess("/usr/bin/sudo", ["-n", LLGATE, "zsh", "cat /var/root/.macgui-login"], timeout: 8)
    if rc != 0 { return nil }
    guard var s = String(data: d, encoding: .utf8) else { return nil }
    if s.hasSuffix("\n") { s.removeLast() }
    return s.isEmpty ? nil : s
}

func rootSecretSet(_ pw: String) -> Bool {
    let (rc, _) = runProcess("/usr/bin/sudo", ["-n", LLGATE, "zsh", "umask 077 && cat > /var/root/.macgui-login"], stdin: (pw + "\n").data(using: .utf8), timeout: 8)
    return rc == 0
}

func getSecret() -> String? {
    if let s = rootSecretGet() { return s }
    return keychainGet()
}

func readStdinData() -> Data {
    var d = Data()
    let h = FileHandle.standardInput
    while true {
        let chunk = h.availableData
        if chunk.isEmpty { break }
        d.append(chunk)
    }
    return d
}

// MARK: - Process runner

func runProcess(_ path: String, _ args: [String], stdin: Data? = nil, timeout: Double = 25) -> (Int32, Data) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let inPipe = Pipe(); let outPipe = Pipe(); let errPipe = Pipe()
    p.standardInput = inPipe; p.standardOutput = outPipe; p.standardError = errPipe
    do { try p.run() } catch { return (-1, Data("spawn failed: \(error)".utf8)) }
    if let d = stdin { inPipe.fileHandleForWriting.write(d) }
    inPipe.fileHandleForWriting.closeFile()
    var output = Data()
    let sem = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
        let d1 = outPipe.fileHandleForReading.readDataToEndOfFile()
        let d2 = errPipe.fileHandleForReading.readDataToEndOfFile()
        output = d1 + d2
        sem.signal()
    }
    if sem.wait(timeout: .now() + timeout) == .timedOut {
        p.terminate()
        return (124, output)
    }
    p.waitUntilExit()
    return (p.terminationStatus, output)
}

func kbhidDaemonAlive() -> Bool {
    let (rc, _) = runProcess("/usr/bin/pgrep", ["-f", "kbhid-daemon serve"], timeout: 2)
    return rc == 0
}

func kbhidDaemonReady() -> Bool {
    FileManager.default.fileExists(atPath: "/var/run/kbhid.ready") && kbhidDaemonAlive()
}

func ensureKbhidDaemon() {
    if kbhidDaemonReady() { return }
    if !kbhidDaemonAlive() {
        _ = runProcess("/usr/bin/sudo", ["-n", LLGATE, "zsh", "rm -f /var/run/kbhid.ready /var/run/kbhid.fifo; nohup /Users/jacobsben/.local/bin/kbhid-daemon serve >/var/log/kbhid-daemon.log 2>&1 &!"], timeout: 5)
    }
    for _ in 0..<40 {
        if kbhidDaemonReady() { return }
        sleepSec(0.1)
    }
}

func kbhidType(_ text: String) -> (Int32, String) {
    let data = text.data(using: .utf8) ?? Data()
    ensureKbhidDaemon()
    if kbhidDaemonReady() {
        let (rc, outD) = runProcess("/usr/bin/sudo", ["-n", LLGATE, "zsh", "cat > /var/run/kbhid.fifo"], stdin: data, timeout: 8)
        return (rc, rc == 0 ? "daemon" : (String(data: outD, encoding: .utf8) ?? ""))
    }
    let cmd = "\(TIMEOUT) 25 \(KBHID) type"
    let (rc, outD) = runProcess("/usr/bin/sudo", ["-n", LLGATE, "zsh", cmd], stdin: data, timeout: 35)
    return (rc, String(data: outD, encoding: .utf8) ?? "")
}

// MARK: - Lock state

func lockInfo() -> (locked: Bool, onConsole: Bool, asleep: Bool, raw: [String: Any]) {
    let d = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
    let lockedVal = (d["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    let onConsole = (d["kCGSSessionOnConsoleKey"] as? NSNumber)?.boolValue ?? true
    let asleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
    return (lockedVal, onConsole, asleep, d)
}

// MARK: - AX helpers

func axAttr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    let r = AXUIElementCopyAttributeValue(el, name as CFString, &v)
    return r == .success ? v : nil
}

func axString(_ el: AXUIElement, _ name: String) -> String {
    guard let v = axAttr(el, name) else { return "" }
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
}

func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    if let arr = axAttr(el, kAXChildrenAttribute as String) as? [AXUIElement] { return arr }
    return []
}

func axRole(_ el: AXUIElement) -> String { axString(el, kAXRoleAttribute as String) }
func axSubrole(_ el: AXUIElement) -> String { axString(el, kAXSubroleAttribute as String) }

func axTitle(_ el: AXUIElement) -> String {
    let t = axString(el, kAXTitleAttribute as String)
    if !t.isEmpty { return t }
    let d = axString(el, kAXDescriptionAttribute as String)
    if !d.isEmpty { return d }
    let v = axString(el, kAXValueAttribute as String)
    if !v.isEmpty && v.count < 120 { return v }
    let h = axString(el, kAXHelpAttribute as String)
    return h
}

func axEnabled(_ el: AXUIElement) -> Bool {
    if let n = axAttr(el, kAXEnabledAttribute as String) as? NSNumber { return n.boolValue }
    return true
}

func axWalk(_ el: AXUIElement, _ depth: Int, _ maxDepth: Int, _ visit: (AXUIElement, Int) -> Bool) {
    if visit(el, depth) { return }
    if depth >= maxDepth { return }
    for c in axChildren(el) { axWalk(c, depth + 1, maxDepth, visit) }
}

func axDump(_ el: AXUIElement, _ maxDepth: Int, _ indent: Int = 0) -> String {
    var s = ""
    axWalk(el, 0, maxDepth) { e, d in
        let role = axRole(e)
        let sub = axSubrole(e)
        let t = axTitle(e).replacingOccurrences(of: "\n", with: " ")
        let en = axEnabled(e) ? "" : " [disabled]"
        s += String(repeating: "  ", count: d) + role + (sub.isEmpty ? "" : "/" + sub) + " '\(t.prefix(100))'" + en + "\n"
        return false
    }
    return s
}

func axPress(_ el: AXUIElement) -> Bool {
    let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
    return r == .success
}

func axClickCenter(_ el: AXUIElement) -> Bool {
    guard let pRef = axAttr(el, kAXPositionAttribute as String),
          let sRef = axAttr(el, kAXSizeAttribute as String) else { return false }
    var p = CGPoint.zero; var s = CGSize.zero
    AXValueGetValue(pRef as! AXValue, .cgPoint, &p)
    AXValueGetValue(sRef as! AXValue, .cgSize, &s)
    let x = Int(p.x + s.width / 2), y = Int(p.y + s.height / 2)
    elog("click at \(x),\(y) (element \(axRole(el)) '\(axTitle(el))')")
    let (rc, _) = runProcess(CLICLICK, ["c:\(x),\(y)"], timeout: 6)
    return rc == 0
}

func axPressOrClick(_ el: AXUIElement) -> Bool {
    if axPress(el) { return true }
    elog("AXPress failed, trying cliclick on center")
    return axClickCenter(el)
}

func selfServiceApps() -> [NSRunningApplication] {
    NSWorkspace.shared.runningApplications.filter { app in
        let n = app.localizedName ?? ""
        let path = app.bundleURL?.path ?? app.executableURL?.path ?? ""
        return n.contains("Self Service") || path.contains("Self Service+")
    }
}

func appAX(_ app: NSRunningApplication) -> AXUIElement { AXUIElementCreateApplication(app.processIdentifier) }

func findStatusItemOnce() -> (NSRunningApplication, AXUIElement)? {
    for app in selfServiceApps() {
        let ax = appAX(app)
        if let barRef = axAttr(ax, kAXExtrasMenuBarAttribute as String), CFGetTypeID(barRef) == AXUIElementGetTypeID() {
            let bar = barRef as! AXUIElement
            let kids = axChildren(bar)
            if let item = kids.first { return (app, item) }
        }
    }
    return nil
}

// When the menu bar is full (or a menu bar manager such as Thaw hides items), the
// Self Service+ status item sits behind the system "Show Hidden Menu Bar Items"
// chevron and has no AX extras bar. Click that chevron to reveal the hidden items.
func findHiddenItemsControl() -> AXUIElement? {
    for app in NSWorkspace.shared.runningApplications {
        let n = app.localizedName ?? ""
        if n != "MenuBarAgent" && n != "Control Center" && n != "SystemUIServer" && n != "Thaw" { continue }
        let ax = appAX(app)
        guard let barRef = axAttr(ax, kAXExtrasMenuBarAttribute as String), CFGetTypeID(barRef) == AXUIElementGetTypeID() else { continue }
        for k in axChildren(barRef as! AXUIElement) {
            let d = axString(k, kAXDescriptionAttribute as String)
            let t = axString(k, kAXTitleAttribute as String)
            // Thaw: use the "..." overflow icon (description "Thaw"), which opens
            // the Thaw Bar with the hidden items. NOT the 3px "Hidden section"
            // phantom: its position overlaps the neighbouring Ashley status item.
            if n == "Thaw" && (d == "Thaw" || t == "Thaw") { return k }
            if d.localizedCaseInsensitiveContains("Show Hidden Menu Bar Items") || t.localizedCaseInsensitiveContains("Show Hidden Menu Bar Items") ||
                d.localizedCaseInsensitiveContains("Hidden section") || t.localizedCaseInsensitiveContains("Hidden section") {
                return k
            }
        }
    }
    return nil
}

func findStatusItem() -> (NSRunningApplication, AXUIElement)? {
    if let found = findStatusItemOnce() { return found }
    if let ctrl = findHiddenItemsControl() {
        _ = axClickCenter(ctrl)
        sleepSec(0.5)
        if let found = findStatusItemOnce() { return found }
    }
    return nil
}

struct Found { let app: NSRunningApplication; let el: AXUIElement; let title: String }

func findThawBarButton() -> AXUIElement? {
    for app in NSWorkspace.shared.runningApplications where (app.localizedName ?? "") == "Thaw" {
        let ax = appAX(app)
        let wins = (axAttr(ax, kAXWindowsAttribute as String) as? [AXUIElement]) ?? []
        for w in wins {
            var found: AXUIElement?
            axWalk(w, 0, 9) { e, _ in
                if axRole(e) == "AXButton" && (axTitle(e).contains("Self Service") || axString(e, kAXDescriptionAttribute as String).contains("Self Service")) {
                    found = e
                    return true
                }
                return false
            }
            if let f = found { return f }
        }
    }
    return nil
}

// Open the Self Service+ status item menu, also when the item is hidden behind
// Thaw's "Hidden section" chevron or the macOS "Show Hidden Menu Bar Items" item.
func openSelfServiceStatusMenu() -> Bool {
    // Primary path: Thaw's "..." overflow icon (same spot every time, never
    // overlapping the Self Service+ / Ashley status items). It opens the Thaw
    // Bar with the hidden items; press "Self Service+" there with AXPress (no
    // coordinate click), which opens the Self Service+ menu.
    if findHiddenItemsControl() != nil {
        if findThawBarButton() == nil, let ctrl = findHiddenItemsControl() {
            _ = axClickCenter(ctrl)
        }
        for attempt in 0..<12 {
            sleepSec(0.25)
            if let b = findThawBarButton() {
                if axPress(b) { elog("Thaw: pressed Self Service+ button (AXPress)") }
                else { _ = axClickCenter(b) }
                return true
            }
            if attempt == 5, let ctrl = findHiddenItemsControl() { _ = axClickCenter(ctrl) }
        }
    }
    // Fallback: click the status item itself. No verification here: AXMenu is
    // always present in the AX tree, even when the menu is closed.
    if let si = findStatusItemOnce() { return axClickCenter(si.1) }
    return false
}

func findElements(apps: [NSRunningApplication], maxDepth: Int = 10, _ match: (AXUIElement, String) -> Bool) -> [Found] {
    var res: [Found] = []
    for app in apps {
        let ax = appAX(app)
        var roots: [AXUIElement] = []
        if let wins = axAttr(ax, kAXWindowsAttribute as String) as? [AXUIElement] { roots.append(contentsOf: wins) }
        if let bar = axAttr(ax, kAXExtrasMenuBarAttribute as String), CFGetTypeID(bar) == AXUIElementGetTypeID() { roots.append(bar as! AXUIElement) }
        if roots.isEmpty { roots.append(ax) }
        for r in roots {
            axWalk(r, 0, maxDepth) { e, _ in
                if match(e, axTitle(e)) { res.append(Found(app: app, el: e, title: axTitle(e))) }
                return false
            }
        }
    }
    return res
}

func isPressedOnce(_ key: String, _ used: inout [String: Int], max: Int = 1) -> Bool {
    let c = used[key] ?? 0
    if c >= max { return false }
    used[key] = c + 1
    return true
}

func isAdmin() -> Bool {
    let (rc, d) = runProcess("/usr/bin/id", ["-Gn"], timeout: 5)
    if rc != 0 { return false }
    let s = String(data: d, encoding: .utf8) ?? ""
    return s.split(separator: " ").contains("admin")
}

func findSecureField(apps: [NSRunningApplication]) -> Found? {
    let f = findElements(apps: apps, maxDepth: 9) { e, _ in
        axRole(e) == "AXTextField" && axSubrole(e) == "AXSecureTextField"
    }
    return f.first
}

// MARK: - Commands

func cmdDoctor() -> Int32 {
    out("macgui doctor \(nowStamp())")
    out("kbhid: \(FileManager.default.isExecutableFile(atPath: KBHID) ? "ok" : "MISSING")")
    out("llmgate: \(FileManager.default.isExecutableFile(atPath: LLGATE) ? "ok" : "MISSING")")
    out("cliclick: \(FileManager.default.isExecutableFile(atPath: CLICLICK) ? "ok" : "MISSING")")
    out("timeout: \(FileManager.default.isExecutableFile(atPath: TIMEOUT) ? "ok" : "MISSING")")
    let pw = rootSecretGet()
    out("root secret: \(pw == nil ? "MISSING" : "ok (len \(pw!.count))")")
    out("AX trusted: \(AXIsProcessTrusted())")
    let li = lockInfo()
    out("locked: \(li.locked) onConsole: \(li.onConsole) displayAsleep: \(li.asleep)")
    let (rc, d) = runProcess("/usr/bin/sudo", ["-n", "-l", LLGATE], timeout: 6)
    let s = String(data: d, encoding: .utf8) ?? ""
    out("sudo -n llmgate: rc=\(rc) \(s.split(separator: "\n").first.map(String.init) ?? "")")
    if let si = findStatusItem() {
        out("self service status item: app=\(si.0.localizedName ?? "?") pid=\(si.0.processIdentifier) role=\(axRole(si.1)) title='\(axTitle(si.1))'")
    } else if findHiddenItemsControl() != nil {
        out("self service status item: hidden behind menu bar overflow/Thaw (auto-revealed on elevate)")
    } else {
        out("self service status item: not found")
    }
    return 0
}

func cmdLockState() -> Int32 {
    let li = lockInfo()
    out("locked=\(li.locked) onConsole=\(li.onConsole) displayAsleep=\(li.asleep)")
    return 0
}

func cmdUnlock(dryRun: Bool) -> Int32 {
    var li = lockInfo()
    if !li.locked {
        out("already unlocked (onConsole=\(li.onConsole) displayAsleep=\(li.asleep))")
        return 0
    }
    if dryRun {
        out("dry-run: locked=\(li.locked) displayAsleep=\(li.asleep); would wake display and type password once via kbhid")
        return 0
    }
    guard let pw = getSecret() else { elog("no password available (root secret + keychain failed)"); return 3 }
    // wake the display without blocking (kbhid startup already takes ~1.8s)
    let wake = Process()
    wake.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
    wake.arguments = ["-u", "-d", "-t", "2"]
    try? wake.run()
    // the persistent kbhid daemon types immediately; give the display time to wake first
    if li.asleep { sleepSec(0.8) }
    // if the launcher pre-dimmed a display, re-apply brightness 0 after wake
    if let uuid = ProcessInfo.processInfo.environment["DIM_DISPLAY_UUID"], !uuid.isEmpty {
        _ = runProcess("/Users/jacobsben/.local/bin/display-brightness", [uuid, "0"], timeout: 3)
    }
    li = lockInfo()
    // one kbhid call: 2 backspaces absorb the first swallowed key, then password + Return
    let (rc, o) = kbhidType("\u{7f}\u{7f}" + pw + "\n")
    elog("kbhid rc=\(rc) \(o.trimmingCharacters(in: .whitespacesAndNewlines))")
    if rc != 0 { elog("kbhid failed; NOT retrying"); return 4 }
    for _ in 0..<32 {
        sleepSec(0.25)
        if !lockInfo().locked {
            out("unlocked (was locked=\(li.locked) asleep=\(li.asleep))")
            return 0
        }
    }
    elog("still locked after one password attempt; NOT retrying")
    return 2
}

func cmdSecureType() -> Int32 {
    let d = readStdinData()
    guard let s = String(data: d, encoding: .utf8), !s.isEmpty else { elog("empty stdin"); return 1 }
    let (rc, o) = kbhidType(s)
    if rc != 0 { elog("kbhid failed rc=\(rc): \(o)"); return 4 }
    out("typed \(s.count) chars")
    return 0
}

func dumpAll(reason: String) -> String {
    var s = "### dump \(nowStamp()) reason=\(reason)\n"
    for app in selfServiceApps() {
        s += "\n## app \(app.localizedName ?? "?") pid=\(app.processIdentifier) bundle=\(app.bundleURL?.path ?? "-")\n"
        let ax = appAX(app)
        if let barRef = axAttr(ax, kAXExtrasMenuBarAttribute as String), CFGetTypeID(barRef) == AXUIElementGetTypeID() {
            s += "-- extras bar:\n" + axDump(barRef as! AXUIElement, 5)
        }
        if let wins = axAttr(ax, kAXWindowsAttribute as String) as? [AXUIElement] {
            for (i, w) in wins.enumerated() {
                s += "-- window \(i):\n" + axDump(w, 8)
            }
        } else {
            s += "-- (no windows)\n"
        }
        s += "-- app tree:\n" + axDump(ax, 4)
    }
    return s
}

func writeDump(_ content: String, _ name: String) -> String {
    let path = "\(DUMPDIR)/\(name).txt"
    try? content.write(toFile: path, atomically: true, encoding: .utf8)
    return path
}

func cmdDump(filter: String?) -> Int32 {
    let apps: [NSRunningApplication]
    if let f = filter, !f.isEmpty {
        apps = NSWorkspace.shared.runningApplications.filter { ($0.localizedName ?? "").localizedCaseInsensitiveContains(f) }
    } else {
        apps = selfServiceApps()
    }
    for app in apps {
        out("## app \(app.localizedName ?? "?") pid=\(app.processIdentifier) bundle=\(app.bundleURL?.path ?? "-")")
        let ax = appAX(app)
        if let barRef = axAttr(ax, kAXExtrasMenuBarAttribute as String), CFGetTypeID(barRef) == AXUIElementGetTypeID() {
            out("-- extras bar:")
            out(axDump(barRef as! AXUIElement, 5))
        }
        if let wins = axAttr(ax, kAXWindowsAttribute as String) as? [AXUIElement] {
            for (i, w) in wins.enumerated() { out("-- window \(i):"); out(axDump(w, 8)) }
        } else { out("-- (no windows)") }
    }
    return 0
}

// After using Thaw's hidden-items bar or the menu bar chevron, dismiss it and
// move the pointer away so the Thaw Bar/window does not linger on screen.
func dismissHiddenItemsBar() {
    _ = runProcess(CLICLICK, ["kp:esc"], timeout: 3)
    if let f = NSScreen.main?.frame {
        let cx = Int(f.midX), cy = Int(f.midY)
        // Thaw's bar (a popover-style window) only closes on a click outside;
        // an empty spot in the middle of the menu bar is a harmless outside click.
        elog("cleanup: outside click at \(cx),12")
        _ = runProcess(CLICLICK, ["c:\(cx),12"], timeout: 3)
        _ = runProcess(CLICLICK, ["kp:esc"], timeout: 3)
        _ = runProcess(CLICLICK, ["m:\(cx),\(cy)"], timeout: 3)
    }
}

func cmdElevate(dryRun: Bool, demote: Bool) -> Int32 {
    if demote {
        guard openSelfServiceStatusMenu() else { elog("Self Service+ status item not found"); return 2 }
        sleepSec(0.2)
        var item: Found?
        for _ in 0..<30 {
            let f = findElements(apps: selfServiceApps(), maxDepth: 12) { e, t in
                let r = axRole(e)
                return r == "AXMenuItem" && axEnabled(e) && (t.localizedCaseInsensitiveContains("End Admin") || t.localizedCaseInsensitiveContains("Return to Standard") || t.localizedCaseInsensitiveContains("Demote") || t.localizedCaseInsensitiveContains("Remove Admin"))
            }
            if let x = f.first { item = x; break }
            sleepSec(0.1)
        }
        guard let it = item else {
            let p = writeDump(dumpAll(reason: "no demote item"), "demote_no_item")
            elog("no demote menu item; dump \(p)"); return 2
        }
        elog("pressing '\(it.title)'")
        _ = axPressOrClick(it.el)
        for _ in 0..<60 {
            sleepSec(0.2)
            if !isAdmin() { dismissHiddenItemsBar(); out("demoted: standard user"); return 0 }
        }
        dismissHiddenItemsBar()
        let p = writeDump(dumpAll(reason: "demote timeout"), "demote_fail_timeout")
        elog("still admin after demote; dump \(p)"); return 2
    }
    if isAdmin() {
        out("already admin")
        return 0
    }
    if dryRun {
        let p = writeDump(dumpAll(reason: "dry-run"), "elevate_dryrun")
        out("dry-run dump: \(p)")
        if let si = findStatusItem() { out("status item app=\(si.0.localizedName ?? "?") pid=\(si.0.processIdentifier)") }
        else if openSelfServiceStatusMenu() { out("status item hidden; opened via hidden-items control") }
        else { out("no status item") }
        return 0
    }
    guard let pw = getSecret() else { elog("no password available (root secret + keychain failed)"); return 3 }
    // 1) open the menu (directly, or via Thaw/macOS hidden-items control)
    if !openSelfServiceStatusMenu() {
        let p = writeDump(dumpAll(reason: "status press failed"), "elevate_fail_press")
        elog("Self Service+ status item not found; dump \(p)"); return 2
    }
    sleepSec(0.2)
    // 2) find "Request Admin Privileges" menu item
    var req: Found?
    for _ in 0..<30 {
        let f = findElements(apps: selfServiceApps(), maxDepth: 12) { e, t in
            let r = axRole(e)
            return (r == "AXMenuItem" || r == "AXButton") && t.localizedCaseInsensitiveContains("admin privileges")
        }
        if let x = f.first { req = x; break }
        sleepSec(0.1)
    }
    if let r = req {
        elog("pressing '\(r.title)'")
        if !axPressOrClick(r.el) {
            let p = writeDump(dumpAll(reason: "request admin press failed"), "elevate_fail_req")
            elog("could not press request item; dump \(p)"); return 2
        }
    } else {
        let p = writeDump(dumpAll(reason: "no request admin item (maybe already pressed?)"), "elevate_no_req")
        elog("no 'Request Admin Privileges' item found; dump \(p)")
    }
    // 3) walk the dialog: Adjust system settings -> Continue, password if asked
    var used: [String: Int] = [:]
    var typedPassword = false
    let deadline = Date().addingTimeInterval(22)
    while Date() < deadline {
        let apps = selfServiceApps()
        // secure field?
        if !typedPassword, let sf = findSecureField(apps: apps) {
            elog("secure field found in \(sf.app.localizedName ?? "?"), typing password once")
            let (rc, o) = kbhidType(pw + "\n")
            elog("kbhid rc=\(rc) \(o.trimmingCharacters(in: .whitespacesAndNewlines))")
            typedPassword = true
            sleepSec(0.2)
            continue
        }
        // buttons by title priority
        let wanted = ["adjust system settings", "continue", "allow", "ok"]
        var acted = false
        for w in wanted {
            let f = findElements(apps: apps, maxDepth: 12) { e, t in
                let r = axRole(e)
                return (r == "AXButton" || r == "AXMenuItem" || r == "AXRadioButton") && axEnabled(e) && t.localizedCaseInsensitiveContains(w)
            }
            if let x = f.first {
                let key = w
                if isPressedOnce(key, &used, max: w == "continue" ? 2 : 1) {
                    elog("pressing '\(x.title)' (\(axRole(x.el)))")
                    _ = axPressOrClick(x.el)
                    acted = true
                    sleepSec(0.15)
                    break
                }
            }
        }
        if isAdmin() {
            dismissHiddenItemsBar()
            out("elevated: admin membership active")
            return 0
        }
        if !acted { sleepSec(0.08) }
    }
    if isAdmin() {
        dismissHiddenItemsBar()
        out("elevated: admin membership active")
        return 0
    }
    dismissHiddenItemsBar()
    let p = writeDump(dumpAll(reason: "elevate timeout"), "elevate_fail_timeout")
    elog("elevation not confirmed after 22s; dump \(p)")
    return 2
}

func securityAgentApps() -> [NSRunningApplication] {
    NSWorkspace.shared.runningApplications.filter { app in
        let n = app.localizedName ?? ""; let b = app.bundleIdentifier ?? ""
        return n == "SecurityAgent" || b.contains("SecurityAgent")
    }
}

func promptSignatures(_ apps: [NSRunningApplication]) -> [String] {
    var sigs: [String] = []
    for app in apps {
        let ax = appAX(app)
        if let wins = axAttr(ax, kAXWindowsAttribute as String) as? [AXUIElement] {
            for w in wins {
                var texts: [String] = []; var hasSecure = false
                axWalk(w, 0, 9) { e, _ in
                    let r = axRole(e)
                    if r == "AXStaticText" { let t = axTitle(e); if !t.isEmpty { texts.append(t) } }
                    if r == "AXTextField" && axSubrole(e) == "AXSecureTextField" { hasSecure = true }
                    return false
                }
                if hasSecure { sigs.append(texts.joined(separator: " | ")) }
            }
        }
    }
    return sigs
}

func cmdElevFill(timeoutSec: Double, match: String?) -> Int32 {
    guard let pw = getSecret() else { elog("no password available"); return 3 }
    let deadline = Date().addingTimeInterval(timeoutSec)
    var before: [String]? = nil
    while Date() < deadline {
        let sigs = promptSignatures(securityAgentApps())
        var cand = sigs
        if let m = match, !m.isEmpty { cand = sigs.filter { $0.localizedCaseInsensitiveContains(m) } }
        if !cand.isEmpty {
            before = cand
            elog("SecurityAgent prompt detected (matches=\(cand.count)), typing password once")
            let (rc, o) = kbhidType(pw + "\n")
            elog("kbhid rc=\(rc) \(o.trimmingCharacters(in: .whitespacesAndNewlines))")
            if rc != 0 { return 4 }
            break
        }
        sleepSec(0.35)
    }
    guard let before = before else { elog("no SecurityAgent prompt within \(Int(timeoutSec))s"); return 2 }
    let end = Date().addingTimeInterval(7)
    while Date() < end {
        sleepSec(0.4)
        let now = Set(promptSignatures(securityAgentApps()))
        if before.allSatisfy({ !now.contains($0) }) { out("prompt filled"); return 0 }
    }
    elog("prompt still present after one attempt; NOT retrying")
    return 2
}

func cmdAxPress(appName: String, title: String) -> Int32 {
    let apps = NSWorkspace.shared.runningApplications.filter { ($0.localizedName ?? "").localizedCaseInsensitiveContains(appName) }
    let f = findElements(apps: apps, maxDepth: 10) { e, t in
        axRole(e) == "AXButton" && t.caseInsensitiveCompare(title) == .orderedSame
    }
    guard let x = f.first else { elog("button '\(title)' not found in app '\(appName)'"); return 2 }
    if axPress(x.el) { out("pressed '\(x.title)' in \(x.app.localizedName ?? "?")"); return 0 }
    elog("AXPress failed"); return 2
}

// Harmless test of the menu-open route: open the Self Service+ menu via the
// same path elevate/demote use (Thaw's "..." overflow icon) and press "About".
func cmdMenuAbout() -> Int32 {
    guard openSelfServiceStatusMenu() else { elog("could not open Self Service+ menu"); return 2 }
    sleepSec(0.2)
    let f = findElements(apps: selfServiceApps(), maxDepth: 12) { e, t in
        let r = axRole(e)
        return (r == "AXMenuItem" || r == "AXButton") && t == "About"
    }
    guard let about = f.first else { elog("no About menu item found"); return 2 }
    elog("pressing '\(about.title)'")
    if !axPressOrClick(about.el) { elog("could not press About"); return 2 }
    sleepSec(0.5)
    out("about: pressed (menu route OK)")
    return 0
}

// MARK: - main

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else {
    out("usage: macgui <doctor|lock-state|unlock [--dry-run]|secure-type|elevate [--dry-run|--demote]|elev-fill [--timeout N] [--match TEXT]|dump [filter]|about|keychain-set|keychain-len>")
    exit(64)
}
var code: Int32 = 0
switch cmd {
case "doctor": code = cmdDoctor()
case "about": code = cmdMenuAbout()
case "lock-state": code = cmdLockState()
case "unlock": code = cmdUnlock(dryRun: args.contains("--dry-run"))
case "secure-type": code = cmdSecureType()
case "elevate": code = cmdElevate(dryRun: args.contains("--dry-run"), demote: args.contains("--demote"))
case "elev-fill":
    var t: Double = 15
    if let i = args.firstIndex(of: "--timeout"), i + 1 < args.count, let v = Double(args[i + 1]) { t = v }
    var m: String?
    if let i = args.firstIndex(of: "--match"), i + 1 < args.count { m = args[i + 1] }
    code = cmdElevFill(timeoutSec: t, match: m)
case "dump":
    code = cmdDump(filter: args.count > 1 ? args[1] : nil)
case "axpress":
    if args.count < 3 { elog("usage: macgui axpress <app> <button title>"); code = 64 }
    else { code = cmdAxPress(appName: args[1], title: args[2]) }
case "keychain-set":
    let d = readStdinData()
    guard var s = String(data: d, encoding: .utf8), !s.isEmpty else { elog("empty stdin"); exit(1) }
    if s.hasSuffix("\n") { s.removeLast() }
    let st = keychainStore(s)
    out("keychain set status=\(st)")
    code = st == errSecSuccess ? 0 : 1
case "secret-len":
    if let pw = rootSecretGet() { out("len=\(pw.count)") } else { out("unreadable"); code = 1 }
case "secret-set":
    let d = readStdinData()
    guard var s = String(data: d, encoding: .utf8), !s.isEmpty else { elog("empty stdin"); exit(1) }
    if s.hasSuffix("\n") { s.removeLast() }
    out("secret set: \(rootSecretSet(s))")
    code = rootSecretSet(s) ? 0 : 1
default:
    elog("unknown command \(cmd)"); code = 64
}
exit(code)
