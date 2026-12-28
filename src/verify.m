#import <AppKit/AppKit.h>
#import <ScreenSaver/ScreenSaver.h>
#import "mars.h"
#import <objc/runtime.h>
#include <stddef.h>

/* Mirrors CoreWarView.h (kept local so this harness stays bundle-agnostic). */
enum { kCWPhaseLive = 0, kCWPhaseAutoHold = 1, kCWPhaseRoundHold = 3, kCWPhaseKeyHold = 4 };

int main(int argc, char **argv)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        /* Exercise the optional periodic principle pause in this process's
           own defaults domain without touching the installed saver's prefs. */
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"CoreWarSaver.autoPause"];
        [[NSUserDefaults standardUserDefaults] setInteger:3 forKey:@"CoreWarSaver.rev"];

        NSString *path = argc > 1 ? [NSString stringWithUTF8String:argv[1]]
                                  : [@"~/Library/Screen Savers/CoreWar.saver" stringByExpandingTildeInPath];
        NSBundle *b = [NSBundle bundleWithPath:path];
        if (!b || ![b load]) { fprintf(stderr, "bundle load failed\n"); return 1; }
        Class cls = [b principalClass];
        if (!cls) { fprintf(stderr, "no principal class\n"); return 1; }
        ScreenSaverView *v = [[cls alloc] initWithFrame:NSMakeRect(0, 0, 800, 600) isPreview:YES];
        if (!v) { fprintf(stderr, "init failed\n"); return 1; }
        [v startAnimation];
        for (int i = 0; i < 30; i++) [v animateOneFrame];
        BOOL hasSheet = [v hasConfigureSheet];
        NSWindow *sheet = hasSheet ? [v configureSheet] : nil;
        printf("OK: class=%s animation=%d configureSheet=%s\n",
               [NSStringFromClass(cls) UTF8String],
               [v isAnimating],
               sheet ? "yes" : "no");

        /* Verify the optional auto-pause -> freeze -> auto-resume machine.
           Park key-point holds first so they cannot steal the phase. */
        NSDate *now = [NSDate date];
        [v setValue:@(kCWPhaseLive) forKey:@"_phase"];
        [v setValue:@NO forKey:@"_pendingValid"];
        [v setValue:@(1.0e12) forKey:@"_nextKeyAllowed"];
        [v setValue:@([now timeIntervalSinceReferenceDate] - 0.1) forKey:@"_phaseUntil"];
        [v animateOneFrame];
        int held = [[v valueForKey:@"_phase"] intValue];
        Ivar iv = class_getInstanceVariable([v class], "_mars");
        uint32_t *cycle = (uint32_t *)((uint8_t *)(__bridge void *)v +
                                       ivar_getOffset(iv) + offsetof(CWMars, cycle));
        uint32_t c1 = *cycle;
        for (int i = 0; i < 5; i++) [v animateOneFrame];
        uint32_t c2 = *cycle;
        [v setValue:@([now timeIntervalSinceReferenceDate] - 0.1) forKey:@"_phaseUntil"];
        [v animateOneFrame];
        int resumed = [[v valueForKey:@"_phase"] intValue];
        for (int i = 0; i < 5; i++) [v animateOneFrame];
        uint32_t c3 = *cycle;
        printf("OK: auto-pause=%d frozen=%d auto-resume=%d advanced=%d\n",
               held == 1, c1 == c2, resumed == 0, c3 > c2);
        if (held != 1 || c1 != c2 || resumed != 0 || c3 <= c2) return 2;

        /* Key-point freeze must auto-resume and then advance again. */
        double t = [NSDate timeIntervalSinceReferenceDate];
        [v setValue:@(kCWPhaseKeyHold) forKey:@"_phase"];
        [v setValue:@(t + 5.0) forKey:@"_keyUntil"];
        [v setValue:@(1.0e12) forKey:@"_nextKeyAllowed"];
        uint32_t c4 = *cycle;
        [v animateOneFrame];
        uint32_t c5 = *cycle;
        [v setValue:@(t - 0.1) forKey:@"_keyUntil"];
        [v animateOneFrame];
        int keyResumed = [[v valueForKey:@"_phase"] intValue];
        for (int i = 0; i < 30; i++) [v animateOneFrame];
        uint32_t c6 = *cycle;
        printf("OK: key-hold-frozen=%d key-resume=%d key-advanced=%d\n",
               c4 == c5, keyResumed == 0, c6 > c5);
        if (c4 != c5 || keyResumed != 0 || c6 <= c5) return 3;

        [v stopAnimation];
    }
    return 0;
}
