#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ColorSync/ColorSync.h>
#import <dlfcn.h>

typedef int (*GetFn)(uint32_t, float*);
typedef int (*SetFn)(uint32_t, float);

static uint32_t resolveDisplay(NSString *spec) {
    if ([spec rangeOfString:@"-"].location != NSNotFound) {
        uint32_t count = 0;
        CGGetOnlineDisplayList(0, NULL, &count);
        if (count > 32) count = 32;
        CGDirectDisplayID ids[32];
        CGGetOnlineDisplayList(count, ids, &count);
        for (uint32_t i = 0; i < count; i++) {
            CFUUIDRef u = CGDisplayCreateUUIDFromDisplayID(ids[i]);
            if (!u) continue;
            CFStringRef cs = CFUUIDCreateString(NULL, u);
            NSString *s = [NSString stringWithString:(__bridge NSString *)cs];
            CFRelease(cs);
            CFRelease(u);
            if ([s caseInsensitiveCompare:spec] == NSOrderedSame) return ids[i];
        }
        return 0;
    }
    return (uint32_t)[spec intValue];
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: display-brightness <display-id|uuid> [value]\n"); return 2; }
    uint32_t disp = resolveDisplay([NSString stringWithUTF8String:argv[1]]);
    if (disp == 0) { fprintf(stderr, "display not found: %s\n", argv[1]); return 3; }
    void *h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW);
    if (!h) { fprintf(stderr, "dlopen failed: %s\n", dlerror()); return 1; }
    GetFn get = (GetFn)dlsym(h, "DisplayServicesGetBrightness");
    SetFn set = (SetFn)dlsym(h, "DisplayServicesSetBrightness");
    if (!get || !set) { fprintf(stderr, "symbols missing\n"); return 1; }
    if (argc > 2) {
        float v = (float)atof(argv[2]);
        int rc = set(disp, v);
        printf("set disp %u -> %.3f rc=%d\n", disp, v, rc);
    }
    float b = -1;
    int rc = get(disp, &b);
    printf("disp %u brightness=%.4f rc=%d\n", disp, b, rc);
    return 0;
}
