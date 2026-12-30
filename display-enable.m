#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

extern CFUUIDRef CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID displayID);
extern CGError SLSBeginDisplayConfiguration(CGDisplayConfigRef *);
extern CGError SLSConfigureDisplayEnabled(CGDisplayConfigRef, CGDirectDisplayID, bool);
extern CGError SLSCompleteDisplayConfiguration(CGDisplayConfigRef, CGConfigureOption, uint32_t);

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 3) { fprintf(stderr, "usage: display-enable <display-id|uuid> <0|1>\n"); return 1; }
        uint32_t wanted = (uint32_t)strtoul(argv[1], NULL, 10);
        bool enable = atoi(argv[2]) != 0;
        CGDirectDisplayID target = 0;
        uint32_t count = 0;
        CGGetOnlineDisplayList(0, NULL, &count);
        CGDirectDisplayID ids[32];
        if (count > 32) count = 32;
        CGGetOnlineDisplayList(count, ids, &count);
        for (uint32_t i = 0; i < count; i++) {
            if (ids[i] == wanted) { target = ids[i]; break; }
            CFUUIDRef u = CGDisplayCreateUUIDFromDisplayID(ids[i]);
            if (u) {
                CFStringRef s = CFUUIDCreateString(kCFAllocatorDefault, u);
                if (s) {
                    if ([(__bridge NSString *)s caseInsensitiveCompare:[NSString stringWithUTF8String:argv[1]]] == NSOrderedSame) target = ids[i];
                    CFRelease(s);
                }
                CFRelease(u);
            }
            if (target) break;
        }
        if (!target) {
            // Disabled displays disappear from CGGetOnline/ActiveDisplayList; allow enabling a numeric id directly.
            if (enable && wanted != 0) {
                target = wanted;
            } else {
                fprintf(stderr, "display not found: %s\n", argv[1]);
                return 2;
            }
        }
        printf("%u\n", target);
        fflush(stdout);
        CGDisplayConfigRef cfg = NULL;
        CGError err = SLSBeginDisplayConfiguration(&cfg);
        if (err != kCGErrorSuccess || !cfg) { fprintf(stderr, "SLSBegin failed: %d\n", err); return 3; }
        err = SLSConfigureDisplayEnabled(cfg, target, enable);
        fprintf(stderr, "SLSConfigureDisplayEnabled(%u, %d): %d\n", target, enable ? 1 : 0, err);
        CGError done = SLSCompleteDisplayConfiguration(cfg, kCGConfigureForSession, 0);
        fprintf(stderr, "SLSCompleteDisplayConfiguration: %d\n", done);
        return (err == kCGErrorSuccess && done == kCGErrorSuccess) ? 0 : 4;
    }
}
