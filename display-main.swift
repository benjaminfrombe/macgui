import CoreGraphics
import Foundation
let args = CommandLine.arguments
guard args.count >= 3, let a = UInt32(args[1]), let b = UInt32(args[2]) else {
    fputs("usage: display-main <main-display-id> <secondary-display-id>\n", stderr)
    exit(1)
}
let mainID = CGDirectDisplayID(a)
let otherID = CGDirectDisplayID(b)
let w = Int(CGDisplayBounds(mainID).width)
var cfg: CGDisplayConfigRef?
guard CGBeginDisplayConfiguration(&cfg) == .success, let c = cfg else { exit(2) }
let e1 = CGConfigureDisplayOrigin(c, mainID, 0, 0)
let e2 = CGConfigureDisplayOrigin(c, otherID, Int32(w), 0)
let e3 = CGCompleteDisplayConfiguration(c, .forSession)
print("main \(mainID) at 0,0; \(otherID) at \(w),0; rc", e1.rawValue, e2.rawValue, e3.rawValue)
exit(e1 == .success && e2 == .success && e3 == .success ? 0 : 3)
