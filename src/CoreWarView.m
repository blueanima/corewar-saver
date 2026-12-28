#import "CoreWarView.h"
#import <CoreGraphics/CoreGraphics.h>

#define kCols 100
#define kRows 80
#define kLevels 8
#define kMaxWarriors 6
#define kNumPrinciples 6

#define kSpeedDefault     4.0
#define kSpeedMin         2.0
#define kSpeedMax       240.0
#define kTrailDefault  1800.0
#define kTrailMin        60.0
#define kTrailMax      6000.0
#define kRunDefault      18.0
#define kRunMin           3.0
#define kRunMax          30.0
#define kHoldDefault      5.5
#define kHoldMin          1.5
#define kHoldMax         10.0

/* Muted phosphor palette: 1990s CRT terminal, not modern neon. */
static const CGFloat kWarriorRGB[kMaxWarriors][3] = {
    { 0.36, 0.86, 0.84 },   /* imp      - cyan phosphor */
    { 0.90, 0.44, 0.60 },   /* dwarf    - warm rose */
    { 0.92, 0.72, 0.34 },   /* paper    - amber */
    { 0.48, 0.82, 0.52 },   /* stone    - P1 green */
    { 0.68, 0.56, 0.88 },   /* scanner  - violet */
    { 0.88, 0.52, 0.34 }    /* vampire  - orange */
};

static const int kPresetIdx[3][6] = {
    { 0, 1, 2, 3, 4, 5 },
    { 2, 3, 4, 0, 0, 0 },
    { 0, 1, 0, 0, 0, 0 }
};
static const int kPresetCount[3] = { 6, 3, 2 };
static const char *kPresetName[3] = {
    "ALL-OUT MELEE / 六战士混战",
    "REPLICATOR VS BOMBER / 复制体 vs 轰炸机",
    "CLASSIC: IMP VS DWARF / 经典：小鬼 vs 矮人"
};
static const char *kWarriorRole[6] = {
    "SELF-COPY / 自我复制", "BOMB / DAT 投弹", "SPL REPLICATOR / 分裂复制",
    "FAST BOMBER / 快速轰炸", "SCANNER / 扫描器", "GATE / VAMPIRE 门控吸血"
};

static const char *kWarriorCN[6] = {
    "小鬼", "矮人", "纸片", "石头", "扫描器", "吸血鬼"
};

typedef struct {
    const char *code;       /* short English tag */
    const char *title;      /* bilingual title */
    const char *line1;      /* Chinese explanation 1 */
    const char *en1;        /* English explanation 1 */
    const char *line2;      /* Chinese explanation 2 */
    const char *en2;        /* English explanation 2 */
} CWPrinciple;

static const CWPrinciple kPrinciples[kNumPrinciples] = {
    { "RING MEMORY", "RING MEMORY / 环形内存",
      "8000 格核心首尾相接，所有战士共享同一地址空间。",
      "8000 cells wrap around; all warriors share one core.",
      "地址 7999 的下一格是 0；指令与数据都在同一块内存里。",
      "7999 -> 0; code and data share the same memory." },
    { "PROCESS QUEUE", "PROCESS QUEUE / 进程轮转",
      "每个周期只执行队首进程的一条指令，随后放回队尾。",
      "One instruction per cycle, head process goes to tail.",
      "白点是当前进程指针；SPL 分裂出的进程会一起排队抢周期。",
      "White dots = pointers; SPL forks join the queue." },
    { "MOV = WEAPON", "MOV = WEAPON / 覆写即攻击",
      "没有独立攻击指令：MOV 把指令写进对手的执行路径。",
      "No attack opcode: MOV overwrites enemy code.",
      "格子颜色代表最后写入者，亮度随写入时间衰减。",
      "Cell colour = last writer; brightness decays." },
    { "DAT = BOMB", "DAT = BOMB / 炸弹与死亡",
      "把 DAT 写进别人代码就是投弹，红色闪点为炸弹落点。",
      "Writing DAT into enemy code is a bomb (red flash).",
      "进程指针一旦执行 DAT，该进程立即终止。",
      "Executing DAT kills that process instantly." },
    { "SCAN & SPLIT", "SCAN & SPLIT / 扫描与增殖",
      "CMP 扫描内存寻找目标，SPL 复制进程扩散控制权。",
      "CMP scans for targets; SPL forks spread control.",
      "复制子靠指数扩张淹没核心，轰炸机靠定点清除对手。",
      "Replicators flood the core; bombers prune them." },
    { "VICTORY", "VICTORY / 胜局判定",
      "某战士全部进程消亡即出局，最后存活者赢下本局。",
      "Lose all processes and you are out; last one wins.",
      "到达周期上限判平局，随后自动重开下一局并累计胜场。",
      "Cycle limit = draw; a new round starts automatically." }
};

static double cw_clamp(double v, double lo, double hi)
{
    return v < lo ? lo : (v > hi ? hi : v);
}

static CGColorRef cwCG(CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
    return CGColorCreateGenericRGB(r, g, b, a);
}

static NSColor *cwNS(CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
    return [NSColor colorWithCalibratedRed:r green:g blue:b alpha:a];
}

static NSColor *cwWarriorNS(int w, CGFloat a)
{
    return cwNS(kWarriorRGB[w][0], kWarriorRGB[w][1], kWarriorRGB[w][2], a);
}

/* yTop is measured downward from the top of bounds (AppKit convention). */
static void cwText(NSString *s, CGFloat x, CGFloat yTop, NSRect bounds,
                   CGFloat size, NSColor *col, BOOL bold)
{
    BOOL ascii = [s canBeConvertedToEncoding:NSASCIIStringEncoding];
    NSFont *f = ascii
        ? [NSFont fontWithName:(bold ? @"Menlo-Bold" : @"Menlo-Regular") size:size]
        : (bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size]);
    if (!f) f = bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
    [s drawAtPoint:NSMakePoint(x, bounds.size.height - yTop - size - 2)
      withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: col}];
}

static void cwPanel(CGContextRef ctx, NSRect bounds, CGFloat x, CGFloat yTop,
                    CGFloat w, CGFloat h, NSString *title)
{
    CGRect r = CGRectMake(x, bounds.size.height - yTop - h, w, h);
    CGColorRef bg = cwCG(0.022, 0.045, 0.044, 0.84);
    CGContextSetFillColorWithColor(ctx, bg);
    CGContextFillRect(ctx, r);
    CGColorRelease(bg);

    CGColorRef edge = cwCG(0.20, 0.54, 0.46, 0.44);
    CGContextSetStrokeColorWithColor(ctx, edge);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeRect(ctx, r);
    CGColorRelease(edge);

    /* Header strip */
    CGRect hr = CGRectMake(r.origin.x, r.origin.y + r.size.height - 24, w, 24);
    CGColorRef hb = cwCG(0.05, 0.13, 0.12, 0.90);
    CGContextSetFillColorWithColor(ctx, hb);
    CGContextFillRect(ctx, hr);
    CGColorRelease(hb);

    CGColorRef dot = cwCG(0.20, 0.92, 1.00, 0.95);
    CGContextSetFillColorWithColor(ctx, dot);
    CGContextFillRect(ctx, CGRectMake(x + 8, bounds.size.height - yTop - 15, 6, 6));
    CGColorRelease(dot);

    if (title) {
        cwText(title, x + 20, yTop + 3, bounds, 13.0,
               cwNS(0.62, 0.88, 0.84, 0.95), YES);
    }
}

static void cwCorners(CGContextRef ctx, NSRect bounds, CGFloat x, CGFloat yTop,
                      CGFloat w, CGFloat h, CGFloat len)
{
    CGFloat y = bounds.size.height - yTop - h;
    CGColorRef col = cwCG(0.30, 0.86, 0.70, 0.75);
    CGContextSetStrokeColorWithColor(ctx, col);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextBeginPath(ctx);
    /* top-left */
    CGContextMoveToPoint(ctx, x, y + h - len); CGContextAddLineToPoint(ctx, x, y + h); CGContextAddLineToPoint(ctx, x + len, y + h);
    /* top-right */
    CGContextMoveToPoint(ctx, x + w - len, y + h); CGContextAddLineToPoint(ctx, x + w, y + h); CGContextAddLineToPoint(ctx, x + w, y + h - len);
    /* bottom-left */
    CGContextMoveToPoint(ctx, x, y + len); CGContextAddLineToPoint(ctx, x, y); CGContextAddLineToPoint(ctx, x + len, y);
    /* bottom-right */
    CGContextMoveToPoint(ctx, x + w - len, y); CGContextAddLineToPoint(ctx, x + w, y); CGContextAddLineToPoint(ctx, x + w, y + len);
    CGContextStrokePath(ctx);
    CGColorRelease(col);
}

static const char *cwEventKindName(int kind)
{
    switch (kind) {
        case CW_EV_BOMB:  return "投弹 BOMB";
        case CW_EV_KILL:  return "击杀 KILL";
        case CW_EV_SPLIT: return "分裂 SPLIT";
        case CW_EV_ROUND: return "终局 END";
        default:          return "写入 WRITE";
    }
}

static const char *cwOpHint(CWOpcode op)
{
    switch (op) {
        case CW_MOV: return "COPY / 覆写";
        case CW_DAT: return "DAT / 终止进程";
        case CW_SPL: return "SPL / 分裂进程";
        case CW_ADD: case CW_SUB: case CW_MUL: case CW_DIV: case CW_MOD:
            return "MUTATE / 改写目标";
        case CW_CMP: case CW_SNE: case CW_SLT: return "SCAN / 扫描比较";
        case CW_JMP: case CW_JMZ: case CW_JMN: case CW_DJN: return "BRANCH / 跳转循环";
        default: return "NOP / 空操作";
    }
}

@implementation CoreWarView

- (id)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview
{
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self) {
        [self setAnimationTimeInterval:1.0 / 60.0];
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        _preset = (int)cw_clamp([d integerForKey:@"CoreWarSaver.preset"], 0, 2);
        NSNumber *spd = [d objectForKey:@"CoreWarSaver.speed"];
        NSNumber *trl = [d objectForKey:@"CoreWarSaver.trail"];
        NSNumber *run = [d objectForKey:@"CoreWarSaver.runInterval"];
        NSNumber *hld = [d objectForKey:@"CoreWarSaver.pauseDuration"];
        _speed = cw_clamp(spd ? [spd doubleValue] : kSpeedDefault, kSpeedMin, kSpeedMax);
        _trail = cw_clamp(trl ? [trl doubleValue] : kTrailDefault, kTrailMin, kTrailMax);
        _autoPause = ([d objectForKey:@"CoreWarSaver.autoPause"] == nil)
            ? YES : [d boolForKey:@"CoreWarSaver.autoPause"];
        _runInterval = cw_clamp(run ? [run doubleValue] : kRunDefault, kRunMin, kRunMax);
        _pauseDuration = cw_clamp(hld ? [hld doubleValue] : kHoldDefault, kHoldMin, kHoldMax);
        _holdUntil = 0;
        _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
        _phase = CWPhaseLive;
        _principleIndex = 0;
        _roundOver = NO;
        memset(&_shown, 0, sizeof(_shown));
        _shown.warrior = -1;
        _shownAt = 0;
        _sheet = nil;
        [self setupPrograms];
        cw_init(&_mars, (uint64_t)time(NULL) ^ 0x5A17C0DEULL);
        _mars.max_cycles = 18000;
        cw_new_round(&_mars, _programs, _programCount);
    }
    return self;
}

- (void)setupPrograms
{
    _programCount = kPresetCount[_preset];
    for (int i = 0; i < _programCount; i++)
        _programs[i] = cw_builtin_programs[kPresetIdx[_preset][i]];
}

- (void)refreshConfig
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (!d) return;
    int p = (int)cw_clamp([d integerForKey:@"CoreWarSaver.preset"], 0, 2);
    if (p != _preset) {
        _preset = p;
        [self setupPrograms];
        cw_init(&_mars, (uint64_t)time(NULL));
        _mars.max_cycles = 18000;
        cw_new_round(&_mars, _programs, _programCount);
        _roundOver = NO;
        _phase = CWPhaseLive;
        _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
    }
    NSNumber *spd = [d objectForKey:@"CoreWarSaver.speed"];
    NSNumber *trl = [d objectForKey:@"CoreWarSaver.trail"];
    NSNumber *run = [d objectForKey:@"CoreWarSaver.runInterval"];
    NSNumber *hld = [d objectForKey:@"CoreWarSaver.pauseDuration"];
    _speed = cw_clamp(spd ? [spd doubleValue] : kSpeedDefault, kSpeedMin, kSpeedMax);
    _trail = cw_clamp(trl ? [trl doubleValue] : kTrailDefault, kTrailMin, kTrailMax);
    _autoPause = ([d objectForKey:@"CoreWarSaver.autoPause"] == nil)
        ? YES : [d boolForKey:@"CoreWarSaver.autoPause"];
    _runInterval = cw_clamp(run ? [run doubleValue] : kRunDefault, kRunMin, kRunMax);
    _pauseDuration = cw_clamp(hld ? [hld doubleValue] : kHoldDefault, kHoldMin, kHoldMax);
}

- (void)startAnimation
{
    [super startAnimation];
    [self refreshConfig];
    _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
}

- (void)stopAnimation
{
    [super stopAnimation];
}

- (void)keyDown:(NSEvent *)event
{
    unsigned short key = [event keyCode];
    NSString *ch = [event charactersIgnoringModifiers];
    if (key == 49 || [ch isEqualToString:@" "]) {
        if (_phase == CWPhaseManualHold) {
            _phase = CWPhaseLive;
            _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
        } else {
            _phase = CWPhaseManualHold;
        }
        return;
    }
    [super keyDown:event];
}

- (void)animateOneFrame
{
    double now = [NSDate timeIntervalSinceReferenceDate];
    [self refreshConfig];

    if (_phase == CWPhaseRoundHold) {
        if (now >= _holdUntil) {
            cw_new_round(&_mars, _programs, _programCount);
            _roundOver = NO;
            _accum = 0;
            _phase = CWPhaseLive;
            _phaseUntil = now + _runInterval;
        }
    } else if (_phase == CWPhaseAutoHold) {
        if (now >= _phaseUntil || !_autoPause) {
            _phase = CWPhaseLive;
            _phaseUntil = now + _runInterval;
        }
    } else if (_phase == CWPhaseManualHold) {
        /* Frozen until space / Options button; principle card stays put. */
    } else { /* CWPhaseLive */
        if (_autoPause && now >= _phaseUntil) {
            _phase = CWPhaseAutoHold;
            _phaseUntil = now + _pauseDuration;
            _principleIndex = (_principleIndex + 1) % kNumPrinciples;
        } else {
            _accum += _speed / 60.0;
            int n = (int)_accum;
            if (n > 400) n = 400;
            _accum -= n;
            for (int i = 0; i < n; i++) {
                if (cw_step(&_mars)) {
                    _roundOver = YES;
                    _holdUntil = now + 2.0;
                    _phase = CWPhaseRoundHold;
                    break;
                }
            }
        }
    }
    if (_phase == CWPhaseLive && _mars.trace_count > 0 &&
        (now - _shownAt >= 2.0 || _mars.cycle - _shown.cycle >= 8 || _shown.warrior < 0)) {
        _shown = _mars.trace[(_mars.trace_head - 1 + CW_MAX_TRACE) % CW_MAX_TRACE];
        _shownAt = now;
    }
    _scanPhase = fmod(_scanPhase + 0.0020, 1.0);
    [self setNeedsDisplay:YES];
}

- (CGColorRef)colorForOwner:(int)owner level:(int)level
{
    CGFloat b = (CGFloat)level / (CGFloat)(kLevels - 1);
    CGFloat r = 0.020 + b * (kWarriorRGB[owner][0] - 0.020);
    CGFloat g = 0.045 + b * (kWarriorRGB[owner][1] - 0.045);
    CGFloat bl = 0.075 + b * (kWarriorRGB[owner][2] - 0.075);
    return CGColorCreateGenericRGB(r, g, bl, 0.96);
}

/* ---------- principle showcase overlay ---------- */

- (void)drawHoldOverlay:(CGContextRef)ctx bounds:(NSRect)bounds
                   grid:(CGRect)grid now:(double)now compact:(BOOL)compact
{
    const CWPrinciple *pr = &kPrinciples[_principleIndex];
    BOOL isRound = (_phase == CWPhaseRoundHold);
    BOOL isManual = (_phase == CWPhaseManualHold);
    double remaining = _phaseUntil - now;
    if (remaining < 0) remaining = 0;
    double total = _pauseDuration > 0 ? _pauseDuration : 1.0;

    CGFloat w = compact ? MIN(bounds.size.width - 24.0, grid.size.width)
                        : MIN(grid.size.width * 0.86, 700.0);
    CGFloat h = compact ? 188.0 : 206.0;
    CGFloat x = grid.origin.x + (grid.size.width - w) * 0.5;
    CGFloat yTop = grid.origin.y + (grid.size.height - h) * 0.42;

    CGRect r = CGRectMake(x, bounds.size.height - yTop - h, w, h);
    CGColorRef bg = cwCG(0.010, 0.026, 0.024, 0.95);
    CGContextSetFillColorWithColor(ctx, bg);
    CGContextFillRect(ctx, r);
    CGColorRelease(bg);
    cwCorners(ctx, bounds, x, yTop, w, h, 16.0);

    CGColorRef edge = cwCG(0.26, 0.72, 0.58, 0.55);
    CGContextSetStrokeColorWithColor(ctx, edge);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeRect(ctx, r);
    CGColorRelease(edge);

    NSString *status;
    if (isRound) {
        status = @"■ 本局结束 / ROUND COMPLETE  //  下一场即将开始";
    } else if (isManual) {
        status = @"❚❚ 执行冻结 / FROZEN  //  按空格继续 / PRESS SPACE";
    } else {
        status = [NSString stringWithFormat:@"❚❚ 讲解暂停 / ANALYSIS HOLD  //  %.1fs 后自动继续", remaining];
    }
    cwText(status, x + 16, yTop + 10, bounds, compact ? 10.5 : 12.5,
           cwNS(0.95, 0.72, 0.30, 0.98), YES);

    NSString *head = [NSString stringWithFormat:@"原理 PRINCIPLE %02d/%02d  ·  %@",
                      _principleIndex + 1, kNumPrinciples,
                      [NSString stringWithUTF8String:pr->title]];
    cwText(head, x + 16, yTop + 32, bounds, compact ? 13.0 : 17.0,
           cwNS(0.52, 0.94, 0.76, 1.0), YES);

    NSString *l1 = [NSString stringWithUTF8String:pr->line1];
    NSString *e1 = [NSString stringWithUTF8String:pr->en1];
    NSString *l2 = [NSString stringWithUTF8String:pr->line2];
    NSString *e2 = [NSString stringWithUTF8String:pr->en2];
    cwText(l1, x + 16, yTop + (compact ? 60 : 66), bounds, compact ? 11.5 : 14.5,
           cwNS(0.86, 0.94, 0.98, 0.96), NO);
    cwText(e1, x + 16, yTop + (compact ? 80 : 90), bounds, compact ? 10.0 : 12.5,
           cwNS(0.62, 0.80, 0.90, 0.92), NO);
    cwText(l2, x + 16, yTop + (compact ? 104 : 120), bounds, compact ? 11.5 : 14.5,
           cwNS(0.74, 0.86, 0.94, 0.94), NO);
    cwText(e2, x + 16, yTop + (compact ? 124 : 144), bounds, compact ? 10.0 : 12.5,
           cwNS(0.56, 0.74, 0.84, 0.90), NO);

    /* Progress bar (auto-hold only) */
    CGFloat barY = bounds.size.height - (yTop + h - 15);
    CGFloat barW = w - 40;
    CGColorRef bbg = cwCG(0.10, 0.22, 0.18, 0.85);
    CGContextSetFillColorWithColor(ctx, bbg);
    CGContextFillRect(ctx, CGRectMake(x + 20, barY, barW, 3));
    CGColorRelease(bbg);

    CGFloat frac = isRound ? 1.0 - (remaining / 2.0)
                 : isManual ? 1.0 : (1.0 - remaining / total);
    frac = cw_clamp(frac, 0.0, 1.0);
    CGColorRef bfg = cwCG(isRound ? 1.0 : 0.30, isRound ? 0.45 : 0.88, isRound ? 0.30 : 0.68, 0.95);
    CGContextSetFillColorWithColor(ctx, bfg);
    CGContextFillRect(ctx, CGRectMake(x + 20, barY, barW * frac, 3));
    CGColorRelease(bfg);
}

/* ---------- minimal single-instruction readout ---------- */

- (void)drawInstructionDock:(CGContextRef)ctx bounds:(NSRect)bounds
                         x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w h:(CGFloat)h
                    compact:(BOOL)compact
{
    CGRect r = CGRectMake(x, bounds.size.height - yTop - h, w, h);
    CGColorRef bg = cwCG(0.018, 0.040, 0.040, 0.90);
    CGContextSetFillColorWithColor(ctx, bg);
    CGContextFillRect(ctx, r);
    CGColorRelease(bg);

    int ow = (_shown.warrior >= 0 && _shown.warrior < _programCount) ? _shown.warrior : 0;
    CGColorRef accent = cwCG(kWarriorRGB[ow][0], kWarriorRGB[ow][1], kWarriorRGB[ow][2], 0.95);
    CGContextSetFillColorWithColor(ctx, accent);
    CGContextFillRect(ctx, CGRectMake(x, r.origin.y + r.size.height - 3.0, w, 3.0));
    CGColorRelease(accent);

    CGColorRef edge = cwCG(kWarriorRGB[ow][0], kWarriorRGB[ow][1], kWarriorRGB[ow][2], 0.42);
    CGContextSetStrokeColorWithColor(ctx, edge);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeRect(ctx, r);
    CGColorRelease(edge);

    CGColorRef swatch = cwCG(kWarriorRGB[ow][0], kWarriorRGB[ow][1], kWarriorRGB[ow][2], 0.98);
    CGContextSetFillColorWithColor(ctx, swatch);
    CGContextFillRect(ctx, CGRectMake(x + 14, bounds.size.height - yTop - (compact ? 30 : 36),
                                      compact ? 12 : 16, compact ? 12 : 16));
    CGColorRelease(swatch);

    NSColor *wcol = cwWarriorNS(ow, 0.98);
    NSString *wname = [NSString stringWithFormat:@"%s %@",
                       _programs[ow].name,
                       [NSString stringWithUTF8String:kWarriorCN[ow]]];
    cwText(wname, x + (compact ? 32 : 38), yTop + (compact ? 9 : 12), bounds,
           compact ? 15.0 : 21.0, wcol, YES);

    if (!compact) {
        cwText([NSString stringWithUTF8String:kWarriorRole[ow]],
               x + 38, yTop + 42, bounds, 11.5,
               cwNS(0.50, 0.66, 0.60, 0.88), NO);
        NSString *meta = [NSString stringWithFormat:@"周期 CYC %06u   ·   地址 0x%04X   ·   每 2 秒更新 / 2s READOUT",
                          _shown.cycle, _shown.addr];
        cwText(meta, x + w - 430, yTop + 16, bounds, 11.0,
               cwNS(0.58, 0.76, 0.70, 0.90), NO);
    } else {
        NSString *meta = [NSString stringWithFormat:@"周期 CYC %06u  0x%04X",
                          _shown.cycle, _shown.addr];
        cwText(meta, x + w - 168, yTop + 11, bounds, 10.0,
               cwNS(0.58, 0.76, 0.70, 0.90), NO);
    }

    NSString *ins = [NSString stringWithUTF8String:_shown.text];
    cwText(ins, x + (compact ? 14 : 38), yTop + (compact ? 34 : 66), bounds,
           compact ? 18.0 : 28.0, wcol, YES);

    cwText([NSString stringWithUTF8String:cwOpHint(_shown.op)],
           x + (compact ? 14 : 38), yTop + (compact ? 60 : 104), bounds,
           compact ? 11.0 : 13.5,
           cwNS(0.66, 0.86, 0.80, 0.94), NO);
}

- (void)drawMiniLegend:(CGContextRef)ctx bounds:(NSRect)bounds
                    x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w
               compact:(BOOL)compact
{
    CGFloat sw = compact ? 8.0 : 9.0;
    CGFloat fs = compact ? 9.5 : 10.5;
    CGFloat ly = yTop + (compact ? 2.0 : 4.0);
    CGFloat cx = x + 4.0;
    if (!compact) {
        cwText(@"图例 LEGEND", cx, ly, bounds, fs,
               cwNS(0.56, 0.86, 0.78, 0.94), YES);
        cx += 78.0;
    }

    for (int i = 0; i < _programCount; i++) {
        int owner = kPresetIdx[_preset][i];
        CGColorRef c = cwCG(kWarriorRGB[owner][0], kWarriorRGB[owner][1],
                            kWarriorRGB[owner][2], 0.96);
        CGContextSetFillColorWithColor(ctx, c);
        CGContextFillRect(ctx, CGRectMake(cx, bounds.size.height - ly - sw - 1.0, sw, sw));
        CGColorRelease(c);
        NSString *nm = compact
            ? [NSString stringWithUTF8String:kWarriorCN[owner]]
            : [NSString stringWithFormat:@"%s %@",
               _programs[i].name,
               [NSString stringWithUTF8String:kWarriorCN[owner]]];
        cwText(nm, cx + sw + 3.0, ly, bounds, fs,
               cwWarriorNS(owner, 0.94), NO);
        cx += compact ? 50.0 : 92.0;
    }

    if (compact) {
        cwText(@"图例 LEGEND  ● 进程 PROC  ▣ DAT 炸弹 BOMB  亮=新 NEW",
               x + 4.0, ly + 19.0, bounds, 9.5,
               cwNS(0.58, 0.74, 0.68, 0.90), NO);
    } else {
        cwText(@"● 进程 PROC   ▣ DAT 炸弹 BOMB   ■ 起点 START   亮→暗 新→旧 NEW→OLD",
               cx + 4.0, ly, bounds, fs,
               cwNS(0.58, 0.74, 0.68, 0.90), NO);
    }
}

/* ---------- bilingual visual legend ---------- */

- (void)drawLegendBar:(CGContextRef)ctx bounds:(NSRect)bounds
                   x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w
              compact:(BOOL)compact
{
    CGFloat h = compact ? 62.0 : 32.0;
    CGRect r = CGRectMake(x, bounds.size.height - yTop - h, w, h);
    CGColorRef bg = cwCG(0.022, 0.045, 0.044, 0.88);
    CGContextSetFillColorWithColor(ctx, bg);
    CGContextFillRect(ctx, r);
    CGColorRelease(bg);
    CGColorRef edge = cwCG(0.20, 0.54, 0.46, 0.42);
    CGContextSetStrokeColorWithColor(ctx, edge);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeRect(ctx, r);
    CGColorRelease(edge);

    if (compact) {
        cwText(@"图例 LEGEND  ● 进程 PROC  ▣ DAT 炸弹 BOMB  亮=新 NEW",
               x + 10.0, yTop + 5.0, bounds, 10.0,
               cwNS(0.62, 0.82, 0.76, 0.94), NO);
        for (int i = 0; i < _programCount; i++) {
            int owner = kPresetIdx[_preset][i];
            int row = i / 3, col = i % 3;
            CGFloat cx = x + 10.0 + col * 124.0;
            CGFloat cy = yTop + 24.0 + row * 18.0;
            CGColorRef c = cwCG(kWarriorRGB[owner][0], kWarriorRGB[owner][1],
                                kWarriorRGB[owner][2], 0.96);
            CGContextSetFillColorWithColor(ctx, c);
            CGContextFillRect(ctx, CGRectMake(cx, bounds.size.height - cy - 9.0, 8, 8));
            CGColorRelease(c);
            NSString *nm = [NSString stringWithFormat:@"%s %@",
                            _programs[i].name,
                            [NSString stringWithUTF8String:kWarriorCN[owner]]];
            cwText(nm, cx + 12.0, cy, bounds, 10.0,
                   cwWarriorNS(owner, 0.96), YES);
        }
        return;
    }

    CGFloat sw = 10.0;
    CGFloat cy = yTop + 10.0;
    CGFloat cx = x + 10.0;
    cwText(@"图例 LEGEND", cx, cy, bounds, 11.0,
           cwNS(0.56, 0.86, 0.78, 0.96), YES);
    cx += 84.0;

    for (int i = 0; i < _programCount; i++) {
        int owner = kPresetIdx[_preset][i];
        CGColorRef col = cwCG(kWarriorRGB[owner][0], kWarriorRGB[owner][1],
                              kWarriorRGB[owner][2], 0.96);
        CGContextSetFillColorWithColor(ctx, col);
        CGContextFillRect(ctx, CGRectMake(cx, bounds.size.height - cy - sw - 1.0, sw, sw));
        CGColorRelease(col);
        NSString *nm = [NSString stringWithFormat:@"%s %@",
                        _programs[i].name,
                        [NSString stringWithUTF8String:kWarriorCN[owner]]];
        cwText(nm, cx + sw + 4.0, cy, bounds, 11.0,
               cwWarriorNS(owner, 0.96), YES);
        cx += 106.0;
    }

    cwText(@"● 进程 PROC   ▣ DAT 炸弹 BOMB   ■ 起点 START   亮→暗 新→旧 NEW→OLD",
           cx + 14.0, cy, bounds, 11.0,
           cwNS(0.62, 0.80, 0.74, 0.92), NO);
}

/* ---------- right-hand telemetry panels ---------- */

- (void)drawRingPanel:(CGContextRef)ctx bounds:(NSRect)bounds
                    x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w h:(CGFloat)h
                     compact:(BOOL)compact
{
    cwPanel(ctx, bounds, x, yTop, w, h,
            compact ? @"RING  /  环形核心" : @"RING TOPOLOGY  /  环形核心");

    CGFloat R = compact ? MIN(24.0, (h - 106.0) * 0.5)
                        : MIN(62.0, (h - 48.0) * 0.5);
    CGFloat cx = compact ? x + w * 0.5 : x + 20.0 + R + 8.0;
    CGFloat cyTop = compact ? yTop + 30.0 + R : yTop + 26.0 + (h - 26.0) * 0.5;
    CGFloat cy = bounds.size.height - cyTop;

    CGColorRef ring = cwCG(0.24, 0.60, 0.52, 0.78);
    CGContextSetStrokeColorWithColor(ctx, ring);
    CGContextSetLineWidth(ctx, 1.6);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - R, cy - R, 2 * R, 2 * R));
    CGColorRelease(ring);

    CGColorRef inner = cwCG(0.16, 0.40, 0.36, 0.35);
    CGContextSetStrokeColorWithColor(ctx, inner);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - R * 0.56, cy - R * 0.56, R * 1.12, R * 1.12));
    CGColorRelease(inner);

    for (int k = 0; k < 4; k++) {
        double a = -M_PI_2 + k * M_PI_2;
        CGContextBeginPath(ctx);
        CGContextMoveToPoint(ctx, cx + cos(a) * (R - 5), cy + sin(a) * (R - 5));
        CGContextAddLineToPoint(ctx, cx + cos(a) * (R + 5), cy + sin(a) * (R + 5));
        CGContextStrokePath(ctx);
    }

    for (int w2 = 0; w2 < _programCount; w2++) {
        int pos = _mars.start_pos[w2];
        if (pos < 0) continue;
        double a = -M_PI_2 + (double)pos / CW_CORESIZE * 2.0 * M_PI;
        CGColorRef col = cwCG(kWarriorRGB[w2][0], kWarriorRGB[w2][1], kWarriorRGB[w2][2], 0.95);
        CGContextSetFillColorWithColor(ctx, col);
        CGContextFillRect(ctx, CGRectMake(cx + cos(a) * R - (compact ? 3.0 : 4.0),
                                          cy + sin(a) * R - (compact ? 3.0 : 4.0),
                                          compact ? 6.0 : 8.0, compact ? 6.0 : 8.0));
        CGColorRelease(col);
    }

    int shown = _mars.pnprocs < 160 ? _mars.pnprocs : 160;
    for (int k = 0; k < shown; k++) {
        CWProcess p = _mars.procs[(_mars.phead + k) % CW_MAX_PROCESSES];
        if (p.warrior < 0 || p.warrior >= _programCount) continue;
        double a = -M_PI_2 + (double)p.pc / CW_CORESIZE * 2.0 * M_PI;
        CGColorRef col = cwCG(kWarriorRGB[p.warrior][0], kWarriorRGB[p.warrior][1],
                              kWarriorRGB[p.warrior][2], 0.75);
        CGContextSetFillColorWithColor(ctx, col);
        CGContextFillEllipseInRect(ctx, CGRectMake(cx + cos(a) * (R - 7) - 1.6,
                                                   cy + sin(a) * (R - 7) - 1.6, 3.2, 3.2));
        CGColorRelease(col);
    }

    if (compact) {
        CGFloat tx = x + 12;
        CGFloat ty = yTop + 30 + 2 * R + 8;
        cwText(@"8000 格 CELLS", tx, ty, bounds, 12.5,
               cwNS(0.72, 0.90, 0.82, 0.94), YES);
        cwText(@"回绕 WRAP 7999→0", tx, ty + 20, bounds, 11.5,
               cwNS(0.42, 0.92, 0.76, 0.95), NO);
        cwText([NSString stringWithFormat:@"进程 PROCS %d", _mars.pnprocs], tx, ty + 40, bounds, 13.0,
               cwNS(0.90, 0.96, 0.88, 0.95), YES);
        if (ty + 62 < yTop + h) {
            cwText(@"■ 起点 START • 进程 PROC", tx, ty + 62, bounds, 10.0,
                   cwNS(0.58, 0.74, 0.68, 0.86), NO);
        }
        return;
    }

    cwText(@"RING / 环形", cx - 34, cyTop - 6, bounds, 12.5, cwNS(0.56, 0.82, 0.74, 0.9), YES);
    cwText(@"8000", cx - 18, cyTop + 9, bounds, 12.0, cwNS(0.72, 0.90, 0.82, 0.9), NO);

    CGFloat tx = x + 20 + 2 * R + 22;
    CGFloat step = (h - 34.0) / 5.0;
    cwText(@"地址 ADDR 0x0000..0x1F40", tx, yTop + 28, bounds, 12.0,
           cwNS(0.58, 0.82, 0.76, 0.92), NO);
    cwText(@"回绕 WRAP 7999 -> 0", tx, yTop + 28 + step, bounds, 12.0,
           cwNS(0.42, 0.92, 0.76, 0.95), YES);
    cwText(@"■ 起点 START POS", tx, yTop + 28 + step * 2, bounds, 12.0,
           cwNS(0.64, 0.78, 0.72, 0.9), NO);
    cwText(@"• 活跃进程 LIVE PROCESS", tx, yTop + 28 + step * 3, bounds, 12.0,
           cwNS(0.64, 0.78, 0.72, 0.9), NO);
    cwText([NSString stringWithFormat:@"进程 PROCS %d", _mars.pnprocs], tx, yTop + 28 + step * 4, bounds, 14.0,
           cwNS(0.90, 0.96, 0.88, 0.95), YES);
}

- (void)drawWarriorPanel:(CGContextRef)ctx bounds:(NSRect)bounds
                       x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w h:(CGFloat)h
                        compact:(BOOL)compact
{
    cwPanel(ctx, bounds, x, yTop, w, h,
            compact ? @"WARRIORS  /  战士" : @"WARRIOR TELEMETRY  /  战士状态");

    CGFloat rowH = (h - 30.0) / (CGFloat)_programCount;
    CGFloat statX = compact ? x + 102 : x + 162;
    CGFloat barW = compact ? (w - 112) : (w - 178);
    CGFloat bx = compact ? x + 102 : x + 162;

    for (int i = 0; i < _programCount; i++) {
        CGFloat ry = yTop + 30.0 + i * rowH;
        int owner = i;
        int idx = kPresetIdx[_preset][i];
        int share = _cellOwnerCount[owner];
        double pct = (double)share / CW_CORESIZE;

        CGColorRef col = cwCG(kWarriorRGB[owner][0], kWarriorRGB[owner][1], kWarriorRGB[owner][2], 0.95);
        CGContextSetFillColorWithColor(ctx, col);
        CGContextFillRect(ctx, CGRectMake(x + 10, bounds.size.height - ry - (compact ? 11 : 13),
                                          compact ? 7 : 9, compact ? 7 : 9));
        CGColorRelease(col);

        NSString *cn = [NSString stringWithUTF8String:kWarriorCN[idx]];
        NSString *name = compact
            ? [NSString stringWithFormat:@"%s %@", _programs[i].name, cn]
            : [NSString stringWithFormat:@"%s / %@", _programs[i].name, cn];
        cwText(name, x + (compact ? 20 : 26), ry, bounds, compact ? 10.5 : 13.5,
               cwWarriorNS(owner, 0.98), YES);

        NSString *stat = compact
            ? [NSString stringWithFormat:@"进程 P%-2d %4.1f%%", _mars.alive[owner], pct * 100.0]
            : [NSString stringWithFormat:@"进程 P:%-3d  %4.1f%%  胜 W%03d",
               _mars.alive[owner], pct * 100.0, _mars.wins[owner]];
        cwText(stat, statX, ry + (compact ? 0 : 1), bounds, compact ? 10.0 : 12.0,
               cwNS(0.64, 0.78, 0.72, 0.90), NO);

        if (!compact && rowH >= 30) {
            cwText([NSString stringWithUTF8String:kWarriorRole[idx]], x + 26, ry + 18, bounds, 11.0,
                   cwNS(0.52, 0.68, 0.62, 0.85), NO);
        }

        CGFloat by = bounds.size.height - (ry + (compact ? 16 : 31));
        CGColorRef bbg = cwCG(0.08, 0.16, 0.15, 0.9);
        CGContextSetFillColorWithColor(ctx, bbg);
        CGContextFillRect(ctx, CGRectMake(bx, by, barW, 2.5));
        CGColorRelease(bbg);
        CGColorRef bfg = cwCG(kWarriorRGB[owner][0], kWarriorRGB[owner][1], kWarriorRGB[owner][2], 0.9);
        CGContextSetFillColorWithColor(ctx, bfg);
        CGContextFillRect(ctx, CGRectMake(bx, by, barW * cw_clamp(pct * 3.0, 0.0, 1.0), 2.5));
        CGColorRelease(bfg);
    }
}

- (void)drawTracePanel:(CGContextRef)ctx bounds:(NSRect)bounds
                     x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w h:(CGFloat)h
                      compact:(BOOL)compact
{
    cwPanel(ctx, bounds, x, yTop, w, h,
            compact ? @"TRACE  /  指令" : @"EXECUTION TRACE  /  指令追踪");

    CGFloat lineH = compact ? 21.0 : 22.0;
    CGFloat fontSize = compact ? 13.0 : 14.0;
    int nLines = (int)((h - 52.0) / lineH);
    if (nLines < 3) nLines = 3;
    if (nLines > (compact ? 7 : 12)) nLines = compact ? 7 : 12;
    if (nLines > CW_MAX_TRACE) nLines = CW_MAX_TRACE;

    int shown = MIN(nLines, _mars.trace_count);
    if (shown <= 0) {
        cwText(@"等待执行 / AWAITING CYCLE", x + 12, yTop + 36, bounds, 10.5,
               cwNS(0.45, 0.62, 0.72, 0.8), NO);
        return;
    }

    int newest = (_mars.trace_head - 1 + CW_MAX_TRACE) % CW_MAX_TRACE;
    for (int i = 0; i < shown; i++) {
        int idx = (newest - (shown - 1 - i) + CW_MAX_TRACE) % CW_MAX_TRACE;
        CWTraceLine *t = &_mars.trace[idx];
        CGFloat ry = yTop + 28 + i * lineH;
        BOOL isLatest = (i == shown - 1);
        int ow = (t->warrior >= 0 && t->warrior < _programCount) ? t->warrior : 0;

        if (isLatest) {
            CGColorRef hl = cwCG(kWarriorRGB[ow][0], kWarriorRGB[ow][1],
                                 kWarriorRGB[ow][2], 0.18);
            CGContextSetFillColorWithColor(ctx, hl);
            CGContextFillRect(ctx, CGRectMake(x + 6,
                                              bounds.size.height - ry - (lineH - 2),
                                              w - 12, lineH - 2));
            CGColorRelease(hl);
        }

        NSString *line = compact
            ? [NSString stringWithFormat:@"%@ %04X %s",
               isLatest ? @"▶" : @" ", t->addr, t->text]
            : [NSString stringWithFormat:@"%@ %06u %-6s 0x%04X  %s",
               isLatest ? @"▶" : @" ", t->cycle,
               (t->warrior >= 0 && t->warrior < _programCount) ? _programs[t->warrior].name : "---",
               t->addr, t->text];
        cwText(line, x + (compact ? 8 : 12), ry, bounds, fontSize,
               isLatest ? cwWarriorNS(ow, 1.0) : cwNS(0.62, 0.76, 0.70, 0.84), isLatest);
    }

    NSString *hint = [NSString stringWithUTF8String:cwOpHint(_mars.last_op)];
    NSString *last = compact
        ? [NSString stringWithFormat:@"周期 %06u  %@", _mars.cycle, hint]
        : [NSString stringWithFormat:@"周期 CYC %06u  %s  ->  %@",
           _mars.cycle,
           _mars.last_warrior >= 0 ? _programs[_mars.last_warrior].name : "---",
           hint];
    cwText(last, x + (compact ? 8 : 12), yTop + h - 23, bounds, compact ? 11.0 : 12.5,
           cwNS(0.46, 0.86, 0.74, 0.92), NO);
}

- (void)drawEventPanel:(CGContextRef)ctx bounds:(NSRect)bounds
                     x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w h:(CGFloat)h
                      compact:(BOOL)compact
{
    cwPanel(ctx, bounds, x, yTop, w, h,
            compact ? @"EVENTS  /  事件" : @"EVENT STREAM  /  内存事件");

    if (_mars.evcount <= 0) {
        cwText(@"暂无事件 / NO EVENTS", x + 12, yTop + 36, bounds, 10.0,
               cwNS(0.45, 0.62, 0.72, 0.8), NO);
        return;
    }

    CGFloat lineH = compact ? 21.0 : 22.0;
    int maxLines = (int)((h - 38.0) / lineH);
    if (maxLines < 3) maxLines = 3;
    if (maxLines > (compact ? 7 : 12)) maxLines = compact ? 7 : 12;

    /* Balanced selection: newest kills/splits, bombs and ordinary writes. */
    CWEvent picked[16];
    int np = 0;
    int quotaKill = MAX(2, maxLines / 4);
    int quotaBomb = MAX(3, maxLines / 3);
    int quotaWrite = maxLines - quotaKill - quotaBomb;
    int nkill = 0, nbomb = 0, nwrite = 0;
    for (int i = _mars.evcount - 1; i >= 0; i--) {
        CWEvent e = _mars.events[(_mars.evhead - _mars.evcount + i + CW_MAX_EVENTS) % CW_MAX_EVENTS];
        if ((e.kind == CW_EV_KILL || e.kind == CW_EV_SPLIT || e.kind == CW_EV_ROUND) && nkill < quotaKill) {
            picked[np++] = e; nkill++;
        } else if (e.kind == CW_EV_BOMB && nbomb < quotaBomb) {
            picked[np++] = e; nbomb++;
        } else if (e.kind == CW_EV_WRITE && nwrite < quotaWrite) {
            picked[np++] = e; nwrite++;
        }
        if (np >= maxLines) break;
    }
    for (int i = 0; i < np; i++) {
        CWEvent e = picked[i];
        CGFloat ry = yTop + 30 + i * lineH;
        int ow = (e.warrior >= 0 && e.warrior < _programCount) ? e.warrior : 0;
        NSColor *col;
        if (e.kind == CW_EV_KILL)      col = cwNS(1.00, 0.28, 0.34, 0.98);
        else if (e.kind == CW_EV_BOMB) col = cwNS(1.00, 0.52, 0.30, 0.95);
        else if (e.kind == CW_EV_SPLIT)col = cwNS(0.42, 1.00, 0.55, 0.95);
        else                           col = cwWarriorNS(ow, 0.90);

        const char *wn = (e.warrior >= 0 && e.warrior < _programCount)
            ? _programs[e.warrior].name : "----";
        NSString *kind = [NSString stringWithUTF8String:cwEventKindName(e.kind)];
        NSString *line = (e.addr >= 0)
            ? [NSString stringWithFormat:@"%06u %@ %s 0x%04X",
               e.cycle, kind, wn, e.addr]
            : [NSString stringWithFormat:@"%06u %@ %s ----",
               e.cycle, kind, wn];
        cwText(line, x + (compact ? 8 : 12), ry, bounds, compact ? 10.5 : 13.0,
               col, e.kind == CW_EV_KILL);
    }
}

/* ---------- main draw ---------- */

- (void)drawRect:(NSRect)dirtyRect
{
    NSRect bounds = [self bounds];
    NSRect vis = [self visibleRect];
    BOOL clipped = (vis.size.width >= 200.0 && vis.size.height >= 200.0 &&
                    (vis.size.width < bounds.size.width - 2.0 ||
                     vis.size.height < bounds.size.height - 2.0));
    static NSSize cwLastLogged = { 0, 0 };
    if (!NSEqualSizes(bounds.size, cwLastLogged)) {
        cwLastLogged = bounds.size;
        NSWindow *win = [self window];
        NSView *sup = [self superview];
        NSScreen *scr = [NSScreen mainScreen];
        NSString *line = [NSString stringWithFormat:
            @"bounds=%.0fx%.0f frame=%.0fx%.0f@%.0f,%.0f preview=%d "
            @"window=%.0fx%.0f@%.0f,%.0f scale=%.2f "
            @"superview=%.0fx%.0f visible=%.0fx%.0f@%.0f,%.0f clipped=%d screen=%.0fx%.0f\n",
            bounds.size.width, bounds.size.height,
            self.frame.size.width, self.frame.size.height,
            self.frame.origin.x, self.frame.origin.y, (int)[self isPreview],
            win.frame.size.width, win.frame.size.height,
            win.frame.origin.x, win.frame.origin.y, [win backingScaleFactor],
            sup.bounds.size.width, sup.bounds.size.height,
            vis.size.width, vis.size.height, vis.origin.x, vis.origin.y,
            (int)clipped, scr.frame.size.width, scr.frame.size.height];
        [line writeToFile:@"/tmp/corewar-saver-diag.txt" atomically:YES
                 encoding:NSUTF8StringEncoding error:nil];
    }
    double now = [NSDate timeIntervalSinceReferenceDate];

    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
    if (!ctx) return;

    /* Full-bleed backing before any visible-region correction */
    CGColorRef glass = cwCG(0.006, 0.013, 0.015, 1.0);
    CGContextSetFillColorWithColor(ctx, glass);
    CGContextFillRect(ctx, bounds);
    CGColorRelease(glass);

    /* Some screen saver hosts size the view larger than the visible window.
       Lay out inside visibleRect so all HUD elements remain on screen. */
    if (clipped) {
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, -vis.origin.x, -vis.origin.y);
        bounds = vis;
    }

    /* Background: warm charcoal CRT glass */
    NSColor *c0 = cwNS(0.020, 0.036, 0.036, 1.0);
    NSColor *c1 = cwNS(0.004, 0.009, 0.011, 1.0);
    NSGradient *grad = [[NSGradient alloc] initWithStartingColor:c0 endingColor:c1];
    [grad drawInRect:bounds angle:90.0];

    /* Fine technical grid in background */
    CGColorRef micro = cwCG(0.14, 0.34, 0.32, 0.06);
    CGContextSetStrokeColorWithColor(ctx, micro);
    CGContextSetLineWidth(ctx, 0.5);
    CGContextBeginPath(ctx);
    for (CGFloat gx = 0; gx < bounds.size.width; gx += 40) {
        CGContextMoveToPoint(ctx, gx, 0); CGContextAddLineToPoint(ctx, gx, bounds.size.height);
    }
    for (CGFloat gy = 0; gy < bounds.size.height; gy += 40) {
        CGContextMoveToPoint(ctx, 0, gy); CGContextAddLineToPoint(ctx, bounds.size.width, gy);
    }
    CGContextStrokePath(ctx);
    CGColorRelease(micro);

    /* Minimal layout: full-width core arena + one slow instruction readout. */
    BOOL compact = (bounds.size.width < 700.0 || bounds.size.height < 560.0);
    CGFloat pad = compact ? 12.0 : 24.0;
    CGFloat topHUD = compact ? 34.0 : 62.0;
    CGFloat dockH = compact ? 104.0 : 134.0;
    CGFloat legendH = compact ? 38.0 : 24.0;
    CGFloat dockGap = compact ? 6.0 : 8.0;
    CGFloat bottomZone = pad + legendH + dockGap + dockH + 10.0;
    CGFloat ox = 0.0, oy = 0.0, cell = 0.0;
    CGFloat gridW = 0.0, gridH = 0.0, gridYTop = 0.0;

    CGFloat availW = MAX(80.0, bounds.size.width - 2.0 * pad);
    CGFloat availH = MAX(80.0, bounds.size.height - topHUD - bottomZone);
    cell = MIN((availW - 16.0) / kCols, (availH - 16.0) / kRows);
    gridW = cell * kCols;
    gridH = cell * kRows;
    ox = pad + MAX(0.0, (availW - gridW) * 0.5);
    oy = bottomZone + MAX(0.0, (availH - gridH) * 0.5);
    gridYTop = bounds.size.height - (oy + gridH);
    CGFloat drawSize = MAX(1.0, cell - 1.0);

    /* Top HUD */
    if (!compact) {
        cwText(@"CORE WAR  //  MARS ARENA  ·  磁芯大战", pad, 12, bounds, 20.0,
               cwNS(0.62, 0.90, 0.82, 0.98), YES);
        cwText([NSString stringWithFormat:@"ICWS'94  ·  8000 格环形核心 / RING  ·  磷光 CRT  ·  %@",
                [NSString stringWithUTF8String:kPresetName[_preset]]], pad, 40, bounds, 11.5,
               cwNS(0.46, 0.62, 0.56, 0.88), NO);

        BOOL holding = (_phase != CWPhaseLive);
        NSColor *statusCol = holding ? cwNS(0.96, 0.72, 0.32, 0.98)
                                     : cwNS(0.42, 0.90, 0.56, 0.98);
        NSString *status = holding ? @"❚❚ 讲解暂停 / ANALYSIS HOLD" : @"● 实时运行 / SIMULATION LIVE";
        cwText(status, bounds.size.width - pad - 320, 14, bounds, 13.5, statusCol, YES);

        NSString *stat = [NSString stringWithFormat:@"周期 CYC %06u  回合 RD %04u  %u 周期/秒",
                          _mars.cycle, _mars.round, (unsigned)_speed];
        cwText(stat, bounds.size.width - pad - 320, 40, bounds, 11.0,
               cwNS(0.55, 0.70, 0.66, 0.88), NO);
    } else {
        cwText(@"CORE WAR // 磁芯大战", pad, 5, bounds, 12.5,
               cwNS(0.62, 0.90, 0.82, 0.95), YES);
        NSString *st = [NSString stringWithFormat:@"%06u · %u 周期/秒",
                        _mars.cycle, (unsigned)_speed];
        cwText(st, bounds.size.width - pad - 140, 6, bounds, 10.5,
               cwNS(0.52, 0.72, 0.64, 0.88), NO);
    }

    /* Arena backdrop (CGContext coordinates: oy = bottom of grid) */
    CGRect arenaCG = CGRectMake(ox - 4, oy - 4, gridW + 8, gridH + 8);
    CGColorRef arenaBg = cwCG(0.010, 0.020, 0.020, 0.94);
    CGContextSetFillColorWithColor(ctx, arenaBg);
    CGContextFillRect(ctx, arenaCG);
    CGColorRelease(arenaBg);

    CGColorRef frameCol = cwCG(0.26, 0.56, 0.48, 0.42);
    CGContextSetStrokeColorWithColor(ctx, frameCol);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeRect(ctx, arenaCG);
    CGColorRelease(frameCol);
    cwCorners(ctx, bounds, ox - 4, gridYTop - 4, gridW + 8, gridH + 8, 14.0);

    /* Major cell grid lines every 10 cells */
    if (cell >= 4.0) {
        CGColorRef major = cwCG(0.20, 0.48, 0.42, 0.14);
        CGContextSetStrokeColorWithColor(ctx, major);
        CGContextSetLineWidth(ctx, 0.5);
        CGContextBeginPath(ctx);
        for (int c = 0; c <= kCols; c += 10) {
            CGFloat gx = ox + c * cell;
            CGContextMoveToPoint(ctx, gx, oy);
            CGContextAddLineToPoint(ctx, gx, oy + gridH);
        }
        for (int r = 0; r <= kRows; r += 10) {
            CGFloat gy = oy + r * cell;
            CGContextMoveToPoint(ctx, ox, gy);
            CGContextAddLineToPoint(ctx, ox + gridW, gy);
        }
        CGContextStrokePath(ctx);
        CGColorRelease(major);
    }

    /* Sweeping scanline across the core */
    CGFloat scanCGY = oy + gridH * (1.0 - _scanPhase);
    CGColorRef glow = cwCG(0.28, 0.76, 0.62, 0.045);
    CGContextSetFillColorWithColor(ctx, glow);
    CGContextFillRect(ctx, CGRectMake(ox, scanCGY - 18, gridW, 36));
    CGColorRelease(glow);
    CGColorRef line = cwCG(0.38, 0.88, 0.70, 0.18);
    CGContextSetFillColorWithColor(ctx, line);
    CGContextFillRect(ctx, CGRectMake(ox, scanCGY, gridW, 1.0));
    CGColorRelease(line);

    /* Bucket core cells by (owner, brightness, DAT-bomb flag) */
    static CGRect buckets[kMaxWarriors][kLevels][2][CW_CORESIZE];
    int counts[kMaxWarriors][kLevels][2];
    memset(counts, 0, sizeof(counts));
    memset(_cellOwnerCount, 0, sizeof(_cellOwnerCount));

    int fresh[CW_CORESIZE];
    int nfresh = 0;
    double bombWindow = (_phase == CWPhaseLive) ? 90.0 : 300.0;

    for (int i = 0; i < CW_CORESIZE; i++) {
        CWCell *c = &_mars.core[i];
        if (c->owner < 0 || c->owner >= _programCount) continue;
        _cellOwnerCount[c->owner]++;
        double age = (double)(_mars.cycle - c->epoch);
        if (age < 0) age = 0;
        double v = exp(-age / _trail);
        int level = (int)(v * (kLevels - 1) + 0.5);
        if (level < 1) level = 1;
        if (level > kLevels - 1) level = kLevels - 1;
        /* A dropped DAT flashes warm red only briefly, then fades back to
           the last-writer colour so the arena stays readable. */
        int bomb = (c->bomb_flag && age < bombWindow) ? 1 : 0;
        if (bomb) {
            double bv = exp(-age / 40.0);
            level = (int)(bv * (kLevels - 1) + 0.5);
            if (level < 2) level = 2;
        }
        int col = i % kCols;
        int row = i / kCols;
        CGRect r = CGRectMake(ox + col * cell + 0.5,
                              oy + (kRows - 1 - row) * cell + 0.5,
                              drawSize, drawSize);
        buckets[c->owner][level][bomb][counts[c->owner][level][bomb]++] = r;
        if (age < 24.0 && nfresh < 160) fresh[nfresh++] = i;
    }

    for (int w = 0; w < _programCount; w++) {
        for (int lv = 1; lv < kLevels; lv++) {
            for (int bomb = 0; bomb < 2; bomb++) {
                int n = counts[w][lv][bomb];
                if (!n) continue;
                CGColorRef col;
                if (bomb) {
                    CGFloat b = (CGFloat)lv / (CGFloat)(kLevels - 1);
                    col = cwCG(0.25 + b * 0.75, 0.06 + b * 0.28, 0.08 + b * 0.12, 0.96);
                } else {
                    col = [self colorForOwner:w level:lv];
                }
                CGContextSetFillColorWithColor(ctx, col);
                CGContextFillRects(ctx, buckets[w][lv][bomb], (size_t)n);
                CGColorRelease(col);
            }
        }
    }

    /* Glowing highlights on freshly written cells */
    if (nfresh > 0) {
        CGColorRef gcol = cwCG(0.64, 0.96, 0.78, 0.95);
        CGColorRef gsh = cwCG(0.32, 0.88, 0.62, 0.65);
        CGContextSetShadowWithColor(ctx, CGSizeMake(0, 0), 4.0, gsh);
        CGContextSetFillColorWithColor(ctx, gcol);
        for (int k = 0; k < nfresh; k++) {
            int i = fresh[k];
            int col = i % kCols, row = i / kCols;
            CGFloat s = MAX(1.5, cell * 0.36);
            CGContextFillRect(ctx, CGRectMake(ox + col * cell + (cell - s) * 0.5,
                                              oy + (kRows - 1 - row) * cell + (cell - s) * 0.5,
                                              s, s));
        }
        CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
        CGColorRelease(gsh);
        CGColorRelease(gcol);
    }

    /* Process heads (instruction pointers) */
    CGColorRef white = cwCG(1.0, 1.0, 1.0, 0.98);
    CGColorRef wsh = cwCG(0.60, 0.95, 1.00, 0.70);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, 0), 3.0, wsh);
    CGContextSetFillColorWithColor(ctx, white);
    int shown = _mars.pnprocs < 160 ? _mars.pnprocs : 160;
    for (int k = 0; k < shown; k++) {
        CWProcess p = _mars.procs[(_mars.phead + k) % CW_MAX_PROCESSES];
        int i = p.pc;
        if (i < 0 || i >= CW_CORESIZE) continue;
        int col = i % kCols, row = i / kCols;
        CGFloat s = MAX(2.0, cell * 0.46);
        CGContextFillRect(ctx, CGRectMake(ox + col * cell + (cell - s) * 0.5,
                                          oy + (kRows - 1 - row) * cell + (cell - s) * 0.5,
                                          s, s));
    }
    CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
    CGColorRelease(wsh);
    CGColorRelease(white);

    /* CRT phosphor glass: horizontal scanlines + soft corner vignette */
    static CGRect scanlines[420];
    int nscan = 0;
    for (CGFloat yy = oy; yy < oy + gridH && nscan < 420; yy += 3.0)
        scanlines[nscan++] = CGRectMake(ox, yy, gridW, 1.0);
    CGColorRef sl = cwCG(0.0, 0.0, 0.0, 0.16);
    CGContextSetFillColorWithColor(ctx, sl);
    CGContextFillRects(ctx, scanlines, (size_t)nscan);
    CGColorRelease(sl);

    CGColorSpaceRef cspace = CGColorSpaceCreateDeviceRGB();
    CGFloat locs[2] = { 0.55, 1.0 };
    CGFloat comps[8] = { 0, 0, 0, 0.0,  0, 0, 0, 0.36 };
    CGGradientRef vig = CGGradientCreateWithColorComponents(cspace, comps, locs, 2);
    CGPoint vcenter = CGPointMake(ox + gridW * 0.5, oy + gridH * 0.5);
    CGContextDrawRadialGradient(ctx, vig, vcenter, MIN(gridW, gridH) * 0.30,
                                vcenter, MAX(gridW, gridH) * 0.72,
                                kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(vig);
    CGColorSpaceRelease(cspace);

    /* Slow single-instruction readout + bilingual legend */
    CGFloat legendY = bounds.size.height - pad - legendH;
    CGFloat dockY = legendY - dockGap - dockH;
    [self drawInstructionDock:ctx bounds:bounds x:pad yTop:dockY
                            w:bounds.size.width - 2.0 * pad h:dockH
                       compact:compact];
    [self drawMiniLegend:ctx bounds:bounds x:pad yTop:legendY
                       w:bounds.size.width - 2.0 * pad
                  compact:compact];

    /* Analysis hold overlay */
    if (_phase != CWPhaseLive) {
        [self drawHoldOverlay:ctx bounds:bounds
                         grid:CGRectMake(ox, bounds.size.height - oy - gridH, gridW, gridH)
                          now:now compact:compact];
    }
    if (clipped) CGContextRestoreGState(ctx);
}

/* ---------- configuration sheet ---------- */

- (BOOL)hasConfigureSheet { return YES; }

- (NSWindow *)configureSheet
{
    if (_sheet) return _sheet;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 330)
                                              styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    [w setTitle:@"磁芯大战屏保 / Core War Saver"];
    NSView *v = [w contentView];

    [v addSubview:[self label:@"CORE WAR / 磁芯大战内存竞技场" at:NSMakePoint(20, 294) bold:YES]];

    [v addSubview:[self label:@"Warrior set / 战士组合" at:NSMakePoint(20, 258) bold:NO]];
    NSPopUpButton *pop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(240, 254, 300, 24)];
    [pop addItemsWithTitles:@[@"All-out melee (6) / 六战士混战",
                              @"Replicator vs bomber (3) / 复制体 vs 轰炸机",
                              @"Classic: imp vs dwarf (2) / 经典：小鬼 vs 矮人"]];
    [pop selectItemAtIndex:_preset];
    [pop setTarget:self];
    [pop setAction:@selector(presetChanged:)];
    [v addSubview:pop];

    [v addSubview:[self label:@"Speed (cycles/s) / 速度（周期/秒）" at:NSMakePoint(20, 220) bold:NO]];
    NSSlider *sp = [[NSSlider alloc] initWithFrame:NSMakeRect(280, 218, 260, 20)];
    [sp setMinValue:kSpeedMin]; [sp setMaxValue:kSpeedMax]; [sp setDoubleValue:_speed];
    [sp setTarget:self]; [sp setAction:@selector(speedChanged:)];
    [v addSubview:sp];

    [v addSubview:[self label:@"Phosphor decay / 磷光余晖" at:NSMakePoint(20, 186) bold:NO]];
    NSSlider *tr = [[NSSlider alloc] initWithFrame:NSMakeRect(280, 184, 260, 20)];
    [tr setMinValue:kTrailMin]; [tr setMaxValue:kTrailMax]; [tr setDoubleValue:_trail];
    [tr setTarget:self]; [tr setAction:@selector(trailChanged:)];
    [v addSubview:tr];

    NSButton *autoP = [[NSButton alloc] initWithFrame:NSMakeRect(20, 152, 520, 22)];
    [autoP setButtonType:NSButtonTypeSwitch];
    [autoP setTitle:@"Auto analysis pause (principle showcase) / 自动暂停讲解"];
    [autoP setState:_autoPause ? NSControlStateValueOn : NSControlStateValueOff];
    [autoP setTarget:self]; [autoP setAction:@selector(autoPauseChanged:)];
    [v addSubview:autoP];

    [v addSubview:[self label:@"Run interval (s) / 运行时长（秒）" at:NSMakePoint(20, 118) bold:NO]];
    NSSlider *ri = [[NSSlider alloc] initWithFrame:NSMakeRect(280, 116, 260, 20)];
    [ri setMinValue:kRunMin]; [ri setMaxValue:kRunMax]; [ri setDoubleValue:_runInterval];
    [ri setTarget:self]; [ri setAction:@selector(runIntervalChanged:)];
    [v addSubview:ri];

    [v addSubview:[self label:@"Hold duration (s) / 暂停时长（秒）" at:NSMakePoint(20, 84) bold:NO]];
    NSSlider *pd = [[NSSlider alloc] initWithFrame:NSMakeRect(280, 82, 260, 20)];
    [pd setMinValue:kHoldMin]; [pd setMaxValue:kHoldMax]; [pd setDoubleValue:_pauseDuration];
    [pd setTarget:self]; [pd setAction:@selector(pauseDurationChanged:)];
    [v addSubview:pd];

    NSButton *pauseBtn = [[NSButton alloc] initWithFrame:NSMakeRect(20, 20, 170, 28)];
    [pauseBtn setTitle:@"暂停/继续 · Pause/Resume"];
    [pauseBtn setBezelStyle:NSBezelStyleRounded];
    [pauseBtn setTarget:self]; [pauseBtn setAction:@selector(togglePause:)];
    [v addSubview:pauseBtn];

    NSButton *restart = [[NSButton alloc] initWithFrame:NSMakeRect(195, 20, 170, 28)];
    [restart setTitle:@"重新开始 / New Battle"];
    [restart setBezelStyle:NSBezelStyleRounded];
    [restart setTarget:self]; [restart setAction:@selector(restartBattle:)];
    [v addSubview:restart];

    NSButton *done = [[NSButton alloc] initWithFrame:NSMakeRect(370, 20, 170, 28)];
    [done setTitle:@"完成 / Done"];
    [done setBezelStyle:NSBezelStyleRounded];
    [done setKeyEquivalent:@"\r"];
    [done setTarget:self]; [done setAction:@selector(doneSheet:)];
    [v addSubview:done];

    _sheet = w;
    return w;
}

- (NSTextField *)label:(NSString *)text at:(NSPoint)p bold:(BOOL)bold
{
    NSTextField *t = [[NSTextField alloc] initWithFrame:NSMakeRect(p.x, p.y, 255, 20)];
    [t setStringValue:text];
    [t setBezeled:NO];
    [t setDrawsBackground:NO];
    [t setEditable:NO];
    [t setSelectable:NO];
    [t setFont:bold ? [NSFont boldSystemFontOfSize:13] : [NSFont systemFontOfSize:12]];
    return t;
}

- (IBAction)presetChanged:(id)sender
{
    _preset = (int)[(NSPopUpButton *)sender indexOfSelectedItem];
    [[NSUserDefaults standardUserDefaults] setInteger:_preset forKey:@"CoreWarSaver.preset"];
    [self setupPrograms];
    cw_init(&_mars, (uint64_t)time(NULL));
    _mars.max_cycles = 18000;
    cw_new_round(&_mars, _programs, _programCount);
    _roundOver = NO;
    _phase = CWPhaseLive;
    _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
}

- (IBAction)speedChanged:(id)sender
{
    _speed = [(NSSlider *)sender doubleValue];
    [[NSUserDefaults standardUserDefaults] setDouble:_speed forKey:@"CoreWarSaver.speed"];
}

- (IBAction)trailChanged:(id)sender
{
    _trail = [(NSSlider *)sender doubleValue];
    [[NSUserDefaults standardUserDefaults] setDouble:_trail forKey:@"CoreWarSaver.trail"];
}

- (IBAction)autoPauseChanged:(id)sender
{
    _autoPause = ([(NSButton *)sender state] == NSControlStateValueOn);
    [[NSUserDefaults standardUserDefaults] setBool:_autoPause forKey:@"CoreWarSaver.autoPause"];
    if (_autoPause && _phase == CWPhaseLive) {
        _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
    }
}

- (IBAction)runIntervalChanged:(id)sender
{
    _runInterval = [(NSSlider *)sender doubleValue];
    [[NSUserDefaults standardUserDefaults] setDouble:_runInterval forKey:@"CoreWarSaver.runInterval"];
    if (_phase == CWPhaseLive)
        _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
}

- (IBAction)pauseDurationChanged:(id)sender
{
    _pauseDuration = [(NSSlider *)sender doubleValue];
    [[NSUserDefaults standardUserDefaults] setDouble:_pauseDuration forKey:@"CoreWarSaver.pauseDuration"];
}

- (IBAction)togglePause:(id)sender
{
    (void)sender;
    if (_phase == CWPhaseManualHold) {
        _phase = CWPhaseLive;
        _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
    } else {
        _phase = CWPhaseManualHold;
    }
}

- (IBAction)restartBattle:(id)sender
{
    (void)sender;
    cw_new_round(&_mars, _programs, _programCount);
    _roundOver = NO;
    _phase = CWPhaseLive;
    _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
}

- (IBAction)doneSheet:(id)sender
{
    [[NSUserDefaults standardUserDefaults] synchronize];
    [NSApp endSheet:_sheet];
    [_sheet orderOut:sender];
}

@end
