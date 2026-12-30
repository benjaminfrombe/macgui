import AppKit
let apps = NSWorkspace.shared.runningApplications.filter { ($0.localizedName ?? "") == "ZwiftAppSilicon" || ($0.localizedName ?? "").hasPrefix("Zwift") }
if let app = apps.first(where: { ($0.localizedName ?? "") == "ZwiftAppSilicon" }) ?? apps.first {
    let ok = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    print("activated Zwift pid \(app.processIdentifier): \(ok)")
    exit(0)
}
exit(1)
