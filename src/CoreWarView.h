#import <ScreenSaver/ScreenSaver.h>
#import "mars.h"

enum {
    CWPhaseLive = 0,
    CWPhaseAutoHold = 1,      /* periodic principle showcase, auto-resumes */
    CWPhaseManualHold = 2,    /* space key / Options button */
    CWPhaseRoundHold = 3,     /* winner banner between rounds */
    CWPhaseKeyHold = 4        /* freeze on a key tactical moment */
};

/* One folded execution step: consecutive identical instructions collapse
   into a single digest with a repeat count. */
typedef struct {
    uint32_t firstCycle;
    uint32_t lastCycle;
    int warrior;
    int addr;
    CWOpcode op;
    int keyKind;              /* 0=none, 1=bomb, 2=kill, 3=split, 4=scan, 5=round */
    int keyAddr;
    int repeats;
    char text[48];
} CWStepDigest;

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

    /* Folded step digest + tactical key-point commentary */
    CWStepDigest _digest[12];
    int _digestCount;
    CWStepDigest _current;
    BOOL _currentValid;
    CWStepDigest _keyCard;
    BOOL _keyCardValid;
    double _keyUntil;
    double _nextKeyAllowed;   /* wall time when the next key freeze may start */
    CWStepDigest _pendingKey;
    BOOL _pendingValid;
    uint32_t _foldedSteps;
    int _pendingKeyKind;

    /* Visual optic mode: 3 = X-ray core + Metal phosphor CRT (default).
       CW_PROTO=base|xray|crt|both overrides for A/B regression renders.
       No persisted defaults, no engine behaviour change. */
    int _protoMode;
    int _threadPos[256][10];
    int _threadWarrior[256];
    int _threadLen[256];
    int _threadHead[256];
@public
    id _crtPass;                  /* CWCRTPass, created lazily when CRT is on */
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
