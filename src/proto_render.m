#import <AppKit/AppKit.h>
#import "CoreWarView.h"

/* Local prototype comparison renderer. Not shipped in CoreWar.saver.
   Renders the same deterministic battle under CW_PROTO=base|xray|crt|both. */

static void cwSavePNG(NSView *view, NSString *outPath)
{
    NSRect frame = [view bounds];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:(NSInteger)frame.size.width
                      pixelsHigh:(NSInteger)frame.size.height
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSDeviceRGBColorSpace
                     bytesPerRow:0
                    bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [view drawRect:frame];
    [NSGraphicsContext restoreGraphicsState];

    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [png writeToFile:outPath atomically:YES];
    printf("wrote %s (%lu bytes, %.0fx%.0f)\n", [outPath UTF8String],
           (unsigned long)[png length], frame.size.width, frame.size.height);
}

static void cwRun(CoreWarView *view, int frames)
{
    for (int i = 0; i < frames; i++) {
        [view animateOneFrame];
        int phase = [[view valueForKey:@"_phase"] intValue];
        double now = [NSDate timeIntervalSinceReferenceDate];
        if (phase == CWPhaseKeyHold) {
            [view setValue:@(now + 3.2) forKey:@"_nextKeyAllowed"];
            [view setValue:@(CWPhaseLive) forKey:@"_phase"];
        } else if (phase == CWPhaseRoundHold) {
            [view setValue:@(now - 1.0) forKey:@"_holdUntil"];
            [view animateOneFrame];
        } else if (phase == CWPhaseAutoHold) {
            [view setValue:@(now - 1.0) forKey:@"_phaseUntil"];
            [view animateOneFrame];
        }
    }
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *dir = argc > 1 ? [NSString stringWithUTF8String:argv[1]]
                                 : @"/Users/ra/WorkBuddy/2026-12-26-16-11-26/corewar-saver/build/proto";
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
        setenv("CW_SEED", "0xC0DE1234", 1);

        const char *modes[4] = { "base", "xray", "crt", "both" };
        NSRect frame = NSMakeRect(0, 0, 1440, 900);
        NSWindow *win = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
        for (int m = 0; m < 4; m++) {
            setenv("CW_PROTO", modes[m], 1);
            CoreWarView *view = [[CoreWarView alloc] initWithFrame:frame isPreview:NO];
            [win setContentView:view];
            cwRun(view, 3600);
            cwSavePNG(view, [dir stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"%s-wide-live.png", modes[m]]]);

            [view setValue:@(CWPhaseKeyHold) forKey:@"_phase"];
            [view setValue:@([NSDate timeIntervalSinceReferenceDate] + 2.6)
                    forKey:@"_keyUntil"];
            cwSavePNG(view, [dir stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"%s-wide-key.png", modes[m]]]);

            [view setValue:@(CWPhaseAutoHold) forKey:@"_phase"];
            [view setValue:@([NSDate timeIntervalSinceReferenceDate] + 2.4)
                    forKey:@"_phaseUntil"];
            [view setValue:@(2) forKey:@"_principleIndex"];
            cwSavePNG(view, [dir stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"%s-wide-hold.png", modes[m]]]);

            if (m == 3) {
                [view setValue:@(CWPhaseLive) forKey:@"_phase"];
                [view setFrame:NSMakeRect(0, 0, 420, 800)];
                cwRun(view, 3600);
                cwSavePNG(view, [dir stringByAppendingPathComponent:@"both-compact-live.png"]);
            }
            [win setContentView:nil];
        }
    }
    return 0;
}
