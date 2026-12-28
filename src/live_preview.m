#import <AppKit/AppKit.h>
#import "CoreWarView.h"

static NSWindow *sWindow = nil;
static CoreWarView *sView = nil;

static void cw_usage(void)
{
    printf("Core War live preview runner\n\n"
           "Usage: ./build/live_preview [--help | --window | --fullscreen | --seconds N]\n\n"
           "  --help        Show this help\n"
           "  --window      Run in a 1440x900 window (default)\n"
           "  --fullscreen  Cover the main screen\n"
           "  --seconds N   Auto-quit after N seconds (default: run until ESC)\n\n"
           "Controls: Space pauses / resumes; ESC quits.\n");
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        BOOL fullscreen = NO;
        double seconds = 0;
        for (int i = 1; i < argc; i++) {
            if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
                cw_usage();
                return 0;
            } else if (!strcmp(argv[i], "--fullscreen")) {
                fullscreen = YES;
            } else if (!strcmp(argv[i], "--window")) {
                fullscreen = NO;
            } else if (!strcmp(argv[i], "--seconds") && i + 1 < argc) {
                seconds = atof(argv[++i]);
            } else {
                fprintf(stderr, "Unknown option: %s\n", argv[i]);
                cw_usage();
                return 2;
            }
        }

        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

        NSRect frame = fullscreen ? [[NSScreen mainScreen] frame]
                                  : NSMakeRect(0, 0, 1440, 900);
        sView = [[CoreWarView alloc] initWithFrame:frame isPreview:NO];
        sWindow = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:(NSWindowStyleMaskBorderless |
                                                         NSWindowStyleMaskResizable)
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
        [sWindow setContentView:sView];
        [sWindow setLevel:NSFloatingWindowLevel];
        [sWindow setOpaque:YES];
        [sWindow makeKeyAndOrderFront:nil];
        [sWindow center];
        if (fullscreen) [sWindow setFrame:[[NSScreen mainScreen] frame] display:YES];
        [NSApp activateIgnoringOtherApps:YES];
        [sView startAnimation];

        [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                                              handler:^NSEvent *(NSEvent *e) {
            if ([e keyCode] == 53) { /* ESC */
                [sView stopAnimation];
                [NSApp terminate:nil];
                return nil;
            }
            return e;
        }];
        if (seconds > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [sView stopAnimation];
                [NSApp terminate:nil];
            });
        }
        [NSApp run];
    }
    return 0;
}
