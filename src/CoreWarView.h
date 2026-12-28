#import <ScreenSaver/ScreenSaver.h>
#import "mars.h"

enum {
    CWPhaseLive = 0,
    CWPhaseAutoHold = 1,      /* periodic principle showcase, auto-resumes */
    CWPhaseManualHold = 2,    /* space key / Options button */
    CWPhaseRoundHold = 3      /* winner banner between rounds */
};

@interface CoreWarView : ScreenSaverView
{
    CWMars _mars;
    CWProgram _programs[CW_MAX_WARRIORS];
    int _programCount;
    int _preset;
    double _speed;          /* simulation cycles per second */
    double _trail;          /* decay half-life in cycles */
    double _accum;
    double _holdUntil;      /* wall time before next round */
    BOOL _roundOver;
    NSWindow *_sheet;

    /* Analysis hold / principle showcase */
    BOOL _autoPause;
    double _runInterval;    /* seconds of live simulation before a hold */
    double _pauseDuration;  /* seconds of automatic hold */
    double _phaseUntil;     /* wall time when current phase ends */
    int _phase;
    int _principleIndex;
    double _scanPhase;      /* 0..1 sweeping scanline */
    int _cellOwnerCount[CW_MAX_WARRIORS];

    /* Slow-paced single instruction readout */
    CWTraceLine _shown;
    double _shownAt;
}
- (IBAction)doneSheet:(id)sender;
- (IBAction)restartBattle:(id)sender;
- (IBAction)presetChanged:(id)sender;
- (IBAction)speedChanged:(id)sender;
- (IBAction)trailChanged:(id)sender;
- (IBAction)autoPauseChanged:(id)sender;
- (IBAction)runIntervalChanged:(id)sender;
- (IBAction)pauseDurationChanged:(id)sender;
- (IBAction)togglePause:(id)sender;
- (void)keyDown:(NSEvent *)event;
@end
