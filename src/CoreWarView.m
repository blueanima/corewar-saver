#import "CoreWarView.h"
#import "crt_pass.h"
#import <CoreGraphics/CoreGraphics.h>
#import <stdlib.h>
#import <string.h>
#import <math.h>

#define kCols 100
#define kRows 80
#define kLevels 8
#define kMaxWarriors 6
#define kNumPrinciples 6

#define kSpeedDefault    24.0
#define kSpeedMin         4.0
#define kSpeedMax       480.0
#define kTrailDefault  1800.0
#define kTrailMin        60.0
#define kTrailMax      6000.0
#define kRunDefault      18.0
#define kRunMin           3.0
#define kRunMax          30.0
#define kHoldDefault      5.5
#define kHoldMin          1.5
#define kHoldMax         10.0

/* Key-step commentary: run flat-out between key points, then freeze briefly
   on the single most important event (kill > scan > split > bomb). */
#define kKeyGapDefault    4.5   /* live seconds before another freeze */
#define kKeyHoldDefault   3.2   /* freeze seconds per key point */
#define kKeyHoldMax       6.0
#define kDefaultsRev        3   /* bump to migrate old persisted speeds */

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

/* Speed slider is quadratic so the slow, readable range is easy to fine-tune. */
static CGFloat cwSliderFromSpeed(double s)
{
    double t = (cw_clamp(s, kSpeedMin, kSpeedMax) - kSpeedMin) / (kSpeedMax - kSpeedMin);
    return (CGFloat)sqrt(t);
}

static double cwSpeedFromSlider(CGFloat t)
{
    double v = kSpeedMin + (kSpeedMax - kSpeedMin) * (double)t * (double)t;
    return cw_clamp(v, kSpeedMin, kSpeedMax);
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

static NSFont *cwFont(NSString *s, CGFloat size, BOOL bold)
{
    BOOL ascii = [s canBeConvertedToEncoding:NSASCIIStringEncoding];
    NSFont *f = ascii
        ? [NSFont fontWithName:(bold ? @"Menlo-Bold" : @"Menlo-Regular") size:size]
        : (bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size]);
    if (!f) f = bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
    return f;
}

/* yTop is measured downward from the top of bounds (AppKit convention). */
static void cwText(NSString *s, CGFloat x, CGFloat yTop, NSRect bounds,
                   CGFloat size, NSColor *col, BOOL bold)
{
    NSFont *f = cwFont(s, size, bold);
    [s drawAtPoint:NSMakePoint(x, bounds.size.height - yTop - size - 2)
      withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: col}];
}

static CGFloat cwTextWidth(NSString *s, CGFloat size, BOOL bold)
{
    NSFont *f = cwFont(s, size, bold);
    return [s sizeWithAttributes:@{NSFontAttributeName: f}].width;
}

/* Truncate with an ellipsis so fixed-width panels never spill or collide. */
static NSString *cwFitText(NSString *s, CGFloat size, BOOL bold, CGFloat maxW)
{
    if (maxW <= 0) return @"";
    if (cwTextWidth(s, size, bold) <= maxW) return s;
    NSString *ell = @"…";
    CGFloat ew = cwTextWidth(ell, size, bold);
    NSMutableString *out = [NSMutableString string];
    CGFloat used = 0;
    for (NSUInteger i = 0; i < [s length]; i++) {
        NSString *ch = [s substringWithRange:NSMakeRange(i, 1)];
        CGFloat w = cwTextWidth(ch, size, bold);
        if (used + w + ew > maxW) break;
        [out appendString:ch];
        used += w;
    }
    [out appendString:ell];
    return out;
}

static void cwTextFit(NSString *s, CGFloat x, CGFloat yTop, CGFloat maxW,
                      NSRect bounds, CGFloat size, NSColor *col, BOOL bold)
{
    cwText(cwFitText(s, size, bold, maxW), x, yTop, bounds, size, col, bold);
}

static void cwTextRight(NSString *s, CGFloat rightX, CGFloat yTop, NSRect bounds,
                        CGFloat size, NSColor *col, BOOL bold)
{
    cwText(s, rightX - cwTextWidth(s, size, bold), yTop, bounds, size, col, bold);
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

/* What a folded step is actually doing, in plain bilingual language. */
static void cwStepMeaning(CWOpcode op, int repeats,
                          const char **cn, const char **en)
{
    if (repeats > 1) {
        *cn = "重复执行同一条指令（已自动合并）";
        *en = "Repeated the same instruction (folded)";
        return;
    }
    switch (op) {
        case CW_MOV:  *cn = "把指令复制到目标格，覆写内存"; *en = "Copies an instruction into the target cell"; break;
        case CW_DAT:  *cn = "执行 DAT，进程立即终止";       *en = "Executes DAT — process dies immediately"; break;
        case CW_SPL:  *cn = "分裂出一个新进程，共享核心";   *en = "Forks a new process into the queue"; break;
        case CW_ADD: case CW_SUB: case CW_MUL: case CW_DIV: case CW_MOD:
            *cn = "改写目标格的字段数值";                   *en = "Mutates fields in the target cell"; break;
        case CW_CMP: case CW_SNE: case CW_SLT:
            *cn = "比较两块内存，命中则跳转";               *en = "Compares two cells, branches on match"; break;
        case CW_JMP: case CW_JMZ: case CW_JMN: case CW_DJN:
            *cn = "跳转到指定地址或循环计数";               *en = "Branches to a target address or loops"; break;
        default:      *cn = "空操作，消耗一个周期";         *en = "No-op, consumes one cycle"; break;
    }
}

/* Tactical key-point explanation shown in the EVENT STREAM panel's lower half. */
static void cwKeyText(int kind, const char **label,
                      const char **cn, const char **en)
{
    switch (kind) {
        case 1:
            *label = "投弹 BOMB";
            *cn = "把 DAT 写进对手的执行路径，踩中即进程死亡。";
            *en = "Dropped a DAT bomb into the opponent's code path.";
            break;
        case 2:
            *label = "击杀 KILL";
            *cn = "进程执行到 DAT，该进程立即出局。";
            *en = "A process hit DAT and was terminated.";
            break;
        case 3:
            *label = "分裂 SPLIT";
            *cn = "SPL 复制进程，多个进程轮流抢周期。";
            *en = "SPL forked a process; both now share the cycle queue.";
            break;
        case 4:
            *label = "扫描命中 SCAN HIT";
            *cn = "CMP 比较命中目标，跳转进入下一步动作。";
            *en = "CMP matched a target and branched to the next action.";
            break;
        case 5:
            *label = "本局结束 ROUND END";
            *cn = "只剩一名存活者，胜场 +1，随后自动开新局。";
            *en = "One warrior survived, scored a win, next round starts.";
            break;
        default:
            *label = "等待关键点 / AWAITING KEY POINT";
            *cn = "重复指令自动合并，投弹 / 击杀 / 分裂 / 扫描命中将在此解说。";
            *en = "Repeats are folded; bombs, kills, splits and scan hits appear here.";
            break;
    }
}

/* Visual-width aware wrap: Latin words stay intact, CJK wraps per character. */
static int cwDrawWrapped(NSString *s, CGFloat x, CGFloat yTop, CGFloat w,
                         NSRect bounds, CGFloat fs, NSColor *col, int maxLines)
{
    NSMutableArray *toks = [NSMutableArray array];
    NSMutableString *word = [NSMutableString string];
    for (NSUInteger i = 0; i < [s length]; i++) {
        unichar ch = [s characterAtIndex:i];
        BOOL isWordChar = ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
                           (ch >= '0' && ch <= '9') || ch == '-' || ch == '\'' ||
                           ch == '/' || ch == '.');
        if (isWordChar) {
            [word appendFormat:@"%C", ch];
        } else {
            if ([word length]) { [toks addObject:word]; word = [NSMutableString string]; }
            [toks addObject:[NSString stringWithFormat:@"%C", ch]];
        }
    }
    if ([word length]) [toks addObject:word];

    CGFloat used = 0.0, lineY = yTop;
    int lines = 0;
    NSMutableString *buf = [NSMutableString string];
    for (NSString *tok in toks) {
        CGFloat tw = 0.0;
        for (NSUInteger i = 0; i < [tok length]; i++) {
            unichar ch = [tok characterAtIndex:i];
            tw += (ch < 128) ? (fs * 0.56) : fs;
        }
        BOOL isSpace = ([tok length] == 1 && [tok characterAtIndex:0] == ' ');
        if (used + tw > w && [buf length] > 0) {
            cwText(buf, x, lineY, bounds, fs, col, NO);
            lines++;
            lineY += fs + 4.0;
            if (lines >= maxLines) return lines;
            [buf setString:@""];
            used = 0.0;
            if (isSpace) continue;
        }
        if (isSpace && [buf length] == 0) continue;
        [buf appendString:tok];
        used += tw;
    }
    if ([buf length] > 0 && lines < maxLines) {
        cwText(buf, x, lineY, bounds, fs, col, NO);
        lines++;
    }
    return lines;
}

@implementation CoreWarView

- (void)migrateDefaultsIfNeeded:(NSUserDefaults *)d
{
    if ([d integerForKey:@"CoreWarSaver.rev"] >= kDefaultsRev) return;
    /* Older builds persisted 4 cycles/s and auto-pause on; the new model runs
       ordinary steps at full speed and only freezes on key points. */
    [d setDouble:kSpeedDefault forKey:@"CoreWarSaver.speed"];
    [d setBool:NO forKey:@"CoreWarSaver.autoPause"];
    [d setInteger:kDefaultsRev forKey:@"CoreWarSaver.rev"];
}

- (id)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview
{
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self) {
        [self setAnimationTimeInterval:1.0 / 60.0];
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [self migrateDefaultsIfNeeded:d];
        _preset = (int)cw_clamp([d integerForKey:@"CoreWarSaver.preset"], 0, 2);
        NSNumber *spd = [d objectForKey:@"CoreWarSaver.speed"];
        NSNumber *trl = [d objectForKey:@"CoreWarSaver.trail"];
        NSNumber *run = [d objectForKey:@"CoreWarSaver.runInterval"];
        NSNumber *hld = [d objectForKey:@"CoreWarSaver.pauseDuration"];
        _speed = cw_clamp(spd ? [spd doubleValue] : kSpeedDefault, kSpeedMin, kSpeedMax);
        _trail = cw_clamp(trl ? [trl doubleValue] : kTrailDefault, kTrailMin, kTrailMax);
        _autoPause = ([d objectForKey:@"CoreWarSaver.autoPause"] == nil)
            ? NO : [d boolForKey:@"CoreWarSaver.autoPause"];
        _runInterval = cw_clamp(run ? [run doubleValue] : kRunDefault, kRunMin, kRunMax);
        _pauseDuration = cw_clamp(hld ? [hld doubleValue] : kHoldDefault, kHoldMin, kHoldMax);
        _holdUntil = 0;
        _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
        _phase = CWPhaseLive;
        _principleIndex = 0;
        _roundOver = NO;
        _sheet = nil;
        _nextKeyAllowed = [NSDate timeIntervalSinceReferenceDate] + kKeyGapDefault;
        _pendingValid = NO;
        [self setupPrograms];
        _protoMode = 3; /* X-ray core + Metal phosphor CRT */
        const char *proto = getenv("CW_PROTO");
        if (proto && !strcasecmp(proto, "base")) _protoMode = 0;
        else if (proto && !strcasecmp(proto, "xray")) _protoMode = 1;
        else if (proto && !strcasecmp(proto, "crt")) _protoMode = 2;
        uint64_t seed = (uint64_t)time(NULL) ^ 0x5A17C0DEULL;
        const char *seedEnv = getenv("CW_SEED");
        if (seedEnv && *seedEnv) seed = strtoull(seedEnv, NULL, 0);
        cw_init(&_mars, seed);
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
    [self migrateDefaultsIfNeeded:d];
    int p = (int)cw_clamp([d integerForKey:@"CoreWarSaver.preset"], 0, 2);
    if (p != _preset) {
        _preset = p;
        [self setupPrograms];
        cw_init(&_mars, (uint64_t)time(NULL));
        _mars.max_cycles = 18000;
        cw_new_round(&_mars, _programs, _programCount);
        [self resetDigest];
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
        ? NO : [d boolForKey:@"CoreWarSaver.autoPause"];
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
        if (_phase == CWPhaseKeyHold) {
            _phase = CWPhaseLive;
            _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
            _nextKeyAllowed = [NSDate timeIntervalSinceReferenceDate] + kKeyGapDefault;
            _pendingValid = NO;
        } else if (_phase == CWPhaseManualHold) {
            _phase = CWPhaseLive;
            _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
        } else {
            _phase = CWPhaseManualHold;
        }
        return;
    }
    [super keyDown:event];
}

- (void)resetDigest
{
    _digestCount = 0;
    _currentValid = NO;
    _keyCardValid = NO;
    _pendingValid = NO;
    /* Let the new round run flat-out for a while before the first freeze. */
    _nextKeyAllowed = [NSDate timeIntervalSinceReferenceDate] + kKeyGapDefault;
    _foldedSteps = 0;
    _keyUntil = 0;
}

- (void)pushDigest:(CWStepDigest)d
{
    if (d.repeats <= 0) return;
    if (_digestCount == 12) {
        memmove(_digest, _digest + 1, sizeof(CWStepDigest) * 11);
        _digestCount = 11;
    }
    _digest[_digestCount++] = d;
}

/* Fold consecutive identical instructions (same warrior + disassembly) into
   one digest entry with a repeat count, unless a key point occurred. */
- (void)foldStep:(CWTraceLine *)t
{
    CWStepDigest d;
    memset(&d, 0, sizeof(d));
    d.warrior = t->warrior;
    d.addr = t->addr;
    d.op = t->op;
    d.firstCycle = t->cycle;
    d.lastCycle = t->cycle;
    d.repeats = 1;
    d.keyKind = _mars.step_key;
    d.keyAddr = _mars.step_key_addr;
    strncpy(d.text, t->text, sizeof(d.text) - 1);

    if (_currentValid && _mars.step_key == 0 &&
        _current.warrior == d.warrior &&
        strcmp(_current.text, d.text) == 0 &&
        _current.repeats < 9999) {
        _current.repeats++;
        _current.lastCycle = d.lastCycle;
        _current.addr = d.addr;
        _foldedSteps++;
        return;
    }
    if (_currentValid) [self pushDigest:_current];
    _current = d;
    _currentValid = YES;
    _foldedSteps++;
}

/* Queue a key point. Ordinary steps never slow the run down; when the
   cooldown window has elapsed, freeze on the highest-priority event seen
   since the last hold (kill > scan hit > split > bomb). */
- (void)considerKey:(CWStepDigest)d now:(double)now
{
    static const int prio[6] = { 0, 1, 4, 2, 3, 5 };
    int k = (d.keyKind >= 0 && d.keyKind < 6) ? d.keyKind : 0;
    int old = (_pendingKey.keyKind >= 0 && _pendingKey.keyKind < 6) ? _pendingKey.keyKind : 0;
    if (!_pendingValid || prio[k] >= prio[old]) {
        _pendingKey = d;
        _pendingValid = YES;
    }
    if (_pendingValid && now >= _nextKeyAllowed) {
        _keyCard = _pendingKey;
        _keyCardValid = YES;
        _pendingValid = NO;
        _phase = CWPhaseKeyHold;
        _keyUntil = now + kKeyHoldDefault;
    }
}

- (void)animateOneFrame
{
    double now = [NSDate timeIntervalSinceReferenceDate];
    [self refreshConfig];

    if (_phase == CWPhaseRoundHold) {
        if (now >= _holdUntil) {
            cw_new_round(&_mars, _programs, _programCount);
            [self resetDigest];
            _nextKeyAllowed = now + kKeyGapDefault;
            _roundOver = NO;
            _accum = 0;
            _phase = CWPhaseLive;
            _phaseUntil = now + _runInterval;
        }
    } else if (_phase == CWPhaseKeyHold) {
        if (now >= _keyUntil) {
            _phase = CWPhaseLive;
            _phaseUntil = now + _runInterval;
            _nextKeyAllowed = now + kKeyGapDefault;
            _pendingValid = NO;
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
            BOOL held = NO;
            for (int i = 0; i < n; i++) {
                int over = cw_step(&_mars);
                CWTraceLine *t = &_mars.trace[(_mars.trace_head - 1 + CW_MAX_TRACE) % CW_MAX_TRACE];
                [self foldStep:t];
                if (_mars.step_key) {
                    _keyCard = _current;
                    _currentValid = NO;
                    _keyCardValid = YES;
                    if (over || _mars.step_key == 5) {
                        _roundOver = YES;
                        _holdUntil = now + 2.2;
                        _phase = CWPhaseRoundHold;
                        _pendingValid = NO;
                        held = YES;
                        break;
                    }
                    [self considerKey:_current now:now];
                    if (_phase == CWPhaseKeyHold) { held = YES; break; }
                }
                if (over) {
                    _roundOver = YES;
                    _holdUntil = now + 2.2;
                    _phase = CWPhaseRoundHold;
                    _pendingValid = NO;
                    held = YES;
                    break;
                }
            }
            /* Cooldown window just elapsed with a queued key point: freeze now. */
            if (!held && _pendingValid && now >= _nextKeyAllowed &&
                _phase == CWPhaseLive) {
                _keyCard = _pendingKey;
                _keyCardValid = YES;
                _pendingValid = NO;
                _phase = CWPhaseKeyHold;
                _keyUntil = now + kKeyHoldDefault;
            }
        }
    }
    _scanPhase = fmod(_scanPhase + 0.0020, 1.0);
    if (_protoMode & 1) {
        /* Sample per-process instruction-pointer trails for the X-ray view. */
        int shown = _mars.pnprocs < 160 ? _mars.pnprocs : 160;
        for (int k = 0; k < shown; k++) {
            CWProcess p = _mars.procs[(_mars.phead + k) % CW_MAX_PROCESSES];
            int pid = p.pid;
            if (pid < 0 || pid >= 256) continue;
            _threadPos[pid][_threadHead[pid]] = p.pc;
            _threadHead[pid] = (_threadHead[pid] + 1) % 10;
            if (_threadLen[pid] < 10) _threadLen[pid]++;
            _threadWarrior[pid] = p.warrior;
        }
    }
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

/* ---------- X-ray core: read rays + process filaments ---------- */

static inline CGFloat cwCellCenterX(CGFloat ox, CGFloat cell, int i)
{
    return ox + (i % kCols) * cell + cell * 0.5;
}

static inline CGFloat cwCellCenterY(CGFloat oy, CGFloat cell, int i)
{
    return oy + (kRows - 1 - i / kCols) * cell + cell * 0.5;
}

- (void)drawXRay:(CGContextRef)ctx
              ox:(CGFloat)ox oy:(CGFloat)oy cell:(CGFloat)cell
{
    if (cell < 2.0) return;
    CGContextSaveGState(ctx);
    CGContextSetLineCap(ctx, kCGLineCapRound);

    /* 1. Read rays: who read whom, curving gently across the shared core. */
    int maxAge = (_phase == CWPhaseLive) ? 42 : 80;
    int limit = (_phase == CWPhaseLive) ? 64 : 96;
    int shown = 0;
    for (int k = 1; k <= _mars.rdcount && shown < limit; k++) {
        CWReadEvent *r = &_mars.reads[(_mars.rdhead - k + CW_MAX_READS) % CW_MAX_READS];
        double age = (double)(_mars.cycle - r->cycle);
        if (age < 0 || age > maxAge) continue;
        if (r->warrior < 0 || r->warrior >= _programCount) continue;
        if (r->pc == r->addr || r->pc < 0 || r->addr < 0) continue;
        shown++;
        CGFloat x1 = cwCellCenterX(ox, cell, r->pc);
        CGFloat y1 = cwCellCenterY(oy, cell, r->pc);
        CGFloat x2 = cwCellCenterX(ox, cell, r->addr);
        CGFloat y2 = cwCellCenterY(oy, cell, r->addr);
        CGFloat dx = x2 - x1, dy = y2 - y1;
        CGFloat dist = hypot(dx, dy);
        int scan = (r->op == CW_CMP || r->op == CW_SNE || r->op == CW_SLT);
        CGFloat fade = exp(-age / (scan ? 16.0 : 11.0));
        CGFloat alpha = (scan ? 0.14 : 0.08) + fade * (scan ? 0.56 : 0.36);
        CGColorRef ray = cwCG(kWarriorRGB[r->warrior][0],
                              kWarriorRGB[r->warrior][1],
                              kWarriorRGB[r->warrior][2], alpha);
        CGContextSetStrokeColorWithColor(ctx, ray);
        CGContextSetLineWidth(ctx, scan ? 1.1 : 0.8);
        if (dist >= cell * 0.8) {
            if (scan) CGContextSetLineDash(ctx, 0, (const CGFloat[]){ 3.0, 3.0 }, 2);
            CGContextBeginPath(ctx);
            CGContextMoveToPoint(ctx, x1, y1);
            CGFloat bend = cw_clamp(dist * 0.09, 4.0, 42.0) * (r->is_b ? -1.0 : 1.0);
            CGContextAddQuadCurveToPoint(ctx, (x1 + x2) * 0.5 - dy / dist * bend,
                                         (y1 + y2) * 0.5 + dx / dist * bend, x2, y2);
            CGContextStrokePath(ctx);
            if (scan) CGContextSetLineDash(ctx, 0, NULL, 0);
        }
        CGContextSetLineWidth(ctx, 0.75);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(x2 - cell * 0.44, y2 - cell * 0.44,
                                                     cell * 0.88, cell * 0.88));
        CGColorRelease(ray);
    }

    /* 2. Process filaments: each pid's recent instruction-pointer trajectory. */
    for (int pid = 0; pid < 256; pid++) {
        int len = _threadLen[pid];
        if (len < 2) continue;
        int w = _threadWarrior[pid];
        if (w < 0 || w >= _programCount) continue;
        int prev = -1;
        for (int k = len - 1; k >= 0; k--) {
            int idx = (_threadHead[pid] - 1 - k + 10) % 10;
            int addr = _threadPos[pid][idx];
            if (addr < 0 || addr >= CW_CORESIZE) { prev = -1; continue; }
            if (prev >= 0 && prev != addr) {
                CGFloat t = (CGFloat)(len - k) / (CGFloat)len;
                CGColorRef fil = cwCG(kWarriorRGB[w][0], kWarriorRGB[w][1],
                                     kWarriorRGB[w][2], 0.08 + t * 0.58);
                CGContextSetStrokeColorWithColor(ctx, fil);
                CGContextSetLineWidth(ctx, 0.8 + t * 1.2);
                CGContextBeginPath(ctx);
                CGContextMoveToPoint(ctx, cwCellCenterX(ox, cell, prev),
                                          cwCellCenterY(oy, cell, prev));
                CGContextAddLineToPoint(ctx, cwCellCenterX(ox, cell, addr),
                                             cwCellCenterY(oy, cell, addr));
                CGContextStrokePath(ctx);
                CGColorRelease(fil);
            }
            prev = addr;
        }
    }
    CGContextRestoreGState(ctx);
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

/* ---------- bottom-left current step dock ---------- */

- (void)drawStepDock:(CGContextRef)ctx bounds:(NSRect)bounds
                grid:(CGRect)grid compact:(BOOL)compact
{
    if (compact) return;
    CWStepDigest *d = _currentValid ? &_current
                    : (_digestCount > 0 ? &_digest[_digestCount - 1] : NULL);
    if (!d) return;
    CGFloat w = MIN(grid.size.width - 24.0, 620.0);
    if (w < 260.0) return;
    CGFloat h = 76.0;
    CGFloat x = grid.origin.x + 12.0;
    CGFloat yTop = grid.origin.y + grid.size.height - h - 12.0;

    CGRect r = CGRectMake(x, bounds.size.height - yTop - h, w, h);
    CGColorRef bg = cwCG(0.012, 0.030, 0.029, 0.90);
    CGContextSetFillColorWithColor(ctx, bg);
    CGContextFillRect(ctx, r);
    CGColorRelease(bg);
    int ow = (d->warrior >= 0 && d->warrior < _programCount) ? d->warrior : 0;
    CGColorRef bar = cwCG(kWarriorRGB[ow][0], kWarriorRGB[ow][1],
                          kWarriorRGB[ow][2], 0.95);
    CGContextSetFillColorWithColor(ctx, bar);
    CGContextFillRect(ctx, CGRectMake(x, bounds.size.height - yTop - h, 3.0, h));
    CGColorRef edge = cwCG(0.22, 0.56, 0.48, 0.50);
    CGContextSetStrokeColorWithColor(ctx, edge);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeRect(ctx, r);
    CGColorRelease(edge);
    CGColorRelease(bar);

    NSString *head = [NSString stringWithFormat:@"▶ 当前步骤 NOW  ·  %s %@  ·  重复 ×%d",
                      _programs[ow].name,
                      [NSString stringWithUTF8String:kWarriorCN[ow]], d->repeats];
    cwText(head, x + 12, yTop + 6, bounds, 11.5,
           cwWarriorNS(ow, 0.98), YES);
    NSString *ins = [NSString stringWithFormat:@"0x%04X   %s", d->addr, d->text];
    cwText(ins, x + 12, yTop + 24, bounds, 15.0,
           cwNS(0.88, 0.96, 0.92, 0.98), YES);

    const char *cn = NULL, *en = NULL;
    cwStepMeaning(d->op, d->repeats, &cn, &en);
    cwText([NSString stringWithUTF8String:cn], x + 12, yTop + 48, bounds, 11.0,
           cwNS(0.72, 0.88, 0.82, 0.94), NO);
    cwText([NSString stringWithUTF8String:en], x + 12, yTop + 62, bounds, 10.0,
           cwNS(0.52, 0.70, 0.66, 0.88), NO);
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
        cwTextFit(@"图例 LEGEND  ● 进程 PROC  ▣ DAT 炸弹 BOMB  亮=新 NEW",
               x + 10.0, yTop + 5.0, w - 20.0, bounds, 10.0,
               cwNS(0.62, 0.82, 0.76, 0.94), NO);
        CGFloat colStep = MAX(96.0, (w - 20.0) / 3.0);
        for (int i = 0; i < _programCount && i < 6; i++) {
            int owner = kPresetIdx[_preset][i];
            int row = i / 3, col = i % 3;
            CGFloat cx = x + 10.0 + col * colStep;
            CGFloat cy = yTop + 24.0 + row * 18.0;
            CGColorRef c = cwCG(kWarriorRGB[owner][0], kWarriorRGB[owner][1],
                                kWarriorRGB[owner][2], 0.96);
            CGContextSetFillColorWithColor(ctx, c);
            CGContextFillRect(ctx, CGRectMake(cx, bounds.size.height - cy - 9.0, 8, 8));
            CGColorRelease(c);
            NSString *nm = [NSString stringWithFormat:@"%s %@",
                            _programs[i].name,
                            [NSString stringWithUTF8String:kWarriorCN[owner]]];
            cwTextFit(nm, cx + 12.0, cy, colStep - 16.0, bounds, 10.0,
                   cwWarriorNS(owner, 0.96), YES);
        }
        return;
    }

    CGFloat sw = 10.0;
    CGFloat cy = yTop + 10.0;
    CGFloat cx = x + 10.0;
    cwTextFit(@"图例 LEGEND", cx, cy, 80.0, bounds, 11.0,
           cwNS(0.56, 0.86, 0.78, 0.96), YES);
    cx += 84.0;

    NSString *tail = @"● 进程 PROC   ▣ DAT 炸弹 BOMB   ■ 起点 START   亮→暗 新→旧 NEW→OLD";
    CGFloat tailW = cwTextWidth(tail, 11.0, NO);
    BOOL showTail = (cx + _programCount * 106.0 + 14.0 + tailW + 10.0 <= x + w);
    CGFloat step = 106.0;
    if (!showTail && _programCount > 0) {
        step = MAX(60.0, (w - 94.0 - 40.0) / (CGFloat)_programCount);
        step = MIN(106.0, step);
    }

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
        cwTextFit(nm, cx + sw + 4.0, cy, step - sw - 8.0, bounds, 11.0,
               cwWarriorNS(owner, 0.96), YES);
        cx += step;
    }

    if (showTail) {
        cwText(tail, cx + 14.0, cy, bounds, 11.0,
               cwNS(0.62, 0.80, 0.74, 0.92), NO);
    }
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
    CGFloat statX = compact ? x + 108 : x + 162;
    /* Only show the role sub-line when the row is tall enough to hold it
       without colliding with the next row or its own share bar. */
    BOOL showRole = (!compact && rowH >= 33.0);
    CGFloat nameSize = compact ? 10.0 : 13.5;
    CGFloat statSize = compact ? 9.2 : 12.0;
    CGFloat roleSize = rowH >= 42.0 ? 10.5 : 10.0;
    CGFloat barW = compact ? (w - 116) : (w - 178);
    CGFloat bx = compact ? x + 108 : x + 162;
    CGFloat barH = compact ? 16.0 : rowH - 4.0;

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
        cwTextFit(name, x + (compact ? 20 : 26), ry,
                  statX - (x + (compact ? 20 : 26)) - 4.0,
                  bounds, nameSize, cwWarriorNS(owner, 0.98), YES);

        NSString *stat = compact
            ? [NSString stringWithFormat:@"进程 P%-2d %4.1f%%", _mars.alive[owner], pct * 100.0]
            : [NSString stringWithFormat:@"进程 P:%-3d  %4.1f%%  胜 W%03d",
               _mars.alive[owner], pct * 100.0, _mars.wins[owner]];
        if (compact) {
            cwTextRight(stat, x + w - 8, ry, bounds, statSize,
                        cwNS(0.64, 0.78, 0.72, 0.90), NO);
        } else {
            cwTextFit(stat, statX, ry + 1, x + w - statX - 8, bounds,
                      statSize, cwNS(0.64, 0.78, 0.72, 0.90), NO);
        }

        if (showRole) {
            cwTextFit([NSString stringWithUTF8String:kWarriorRole[idx]], x + 26, ry + 17,
                      w - 36, bounds, roleSize, cwNS(0.52, 0.68, 0.62, 0.85), NO);
        }

        CGFloat by = bounds.size.height - (ry + barH);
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
            compact ? @"STEPS / 步骤（已合并）"
                    : @"STEP DIGEST  /  步骤解读（重复已合并）");

    /* Reserve the footer first so the digest rows can never ride over the
       fold statistics, and stretch rows only inside the remaining box. */
    BOOL showFoot = (!compact && h >= 150.0);
    CGFloat footH = compact ? 26.0 : (showFoot ? 66.0 : 26.0);
    CGFloat listTop = 28.0;
    CGFloat listH = MAX(16.0, h - listTop - footH - 2.0);
    CGFloat lineH = compact ? 20.0 : 21.0;
    CGFloat fontSize = compact ? 11.5 : 12.5;
    int nLines = (int)(listH / lineH);
    if (nLines < 1) nLines = 1;
    if (nLines > (compact ? 7 : 12)) nLines = compact ? 7 : 12;

    /* Build a display list: folded history + in-progress current step. */
    CWStepDigest list[13];
    int total = 0;
    for (int i = 0; i < _digestCount; i++) list[total++] = _digest[i];
    if (_currentValid) list[total++] = _current;
    int shown = MIN(nLines, total);
    int start = total - shown;
    /* Stretch row spacing when few folded steps exist so the panel stays
       balanced on full-screen displays, without invading the footer. */
    CGFloat rowH = shown > 0 ? MIN(34.0, listH / (CGFloat)shown) : lineH;

    if (shown <= 0) {
        cwText(@"等待执行 / AWAITING CYCLE", x + 12, yTop + 36, bounds, 10.5,
               cwNS(0.45, 0.62, 0.72, 0.8), NO);
        return;
    }

    for (int i = 0; i < shown; i++) {
        CWStepDigest *d = &list[start + i];
        CGFloat ry = yTop + listTop + i * rowH;
        BOOL isLatest = (i == shown - 1);
        int ow = (d->warrior >= 0 && d->warrior < _programCount) ? d->warrior : 0;

        if (isLatest) {
            CGColorRef hl = cwCG(kWarriorRGB[ow][0], kWarriorRGB[ow][1],
                                 kWarriorRGB[ow][2], 0.18);
            CGContextSetFillColorWithColor(ctx, hl);
            CGContextFillRect(ctx, CGRectMake(x + 6,
                                              bounds.size.height - ry - (rowH - 2),
                                              w - 12, rowH - 2));
            CGColorRelease(hl);
        }

        NSString *rep = [NSString stringWithFormat:@"×%-3d", d->repeats];
        NSString *line = compact
            ? [NSString stringWithFormat:@"%@%@ %04X %s",
               isLatest ? @"▶" : @" ", rep, d->addr, d->text]
            : [NSString stringWithFormat:@"%@%@ %06u %-6s %04X %s",
               isLatest ? @"▶" : @" ", rep, d->lastCycle,
               (d->warrior >= 0 && d->warrior < _programCount) ? _programs[d->warrior].name : "---",
               d->addr, d->text];
        cwTextFit(line, x + (compact ? 8 : 10), ry, w - (compact ? 16 : 20), bounds, fontSize,
               isLatest ? cwWarriorNS(ow, 1.0) : cwNS(0.62, 0.76, 0.70, 0.84), isLatest);
    }

    CWStepDigest *cur = _currentValid ? &_current : (total > 0 ? &list[total - 1] : NULL);
    CWOpcode op = cur ? cur->op : _mars.last_op;
    int rep = cur ? cur->repeats : 0;
    const char *cn = NULL, *en = NULL;
    cwStepMeaning(op, rep, &cn, &en);
    NSString *cnStr = [NSString stringWithUTF8String:cn];
    NSString *enStr = [NSString stringWithUTF8String:en];

    if (compact) {
        NSString *last = [NSString stringWithFormat:@"周期 %06u · 合并 %u 步",
                          _mars.cycle, _foldedSteps];
        cwTextFit(last, x + 8, yTop + h - 22, w - 16, bounds, 10.5,
                  cwNS(0.46, 0.86, 0.74, 0.92), NO);
        return;
    }

    if (showFoot) {
        CGColorRef sep = cwCG(0.24, 0.52, 0.44, 0.35);
        CGContextSetFillColorWithColor(ctx, sep);
        CGContextFillRect(ctx, CGRectMake(x + 10, bounds.size.height - (yTop + h - footH + 6.0),
                                          w - 20, 1.0));
        CGColorRelease(sep);
        int folds = _digestCount + (_currentValid ? 1 : 0);
        double ratio = _foldedSteps > 0
            ? (1.0 - (double)folds / (double)_foldedSteps) * 100.0 : 0.0;
        if (ratio < 0.0) ratio = 0.0;
        NSString *stat = [NSString stringWithFormat:
            @"折叠 FOLD  %u 周期 → %d 条摘要  ·  压缩 %.0f%%",
            _foldedSteps, folds, ratio];
        cwTextFit(stat, x + 10, yTop + h - footH + 12.0, w - 20, bounds, 10.5,
                  cwNS(0.52, 0.72, 0.66, 0.90), NO);
        NSString *meanCN = [NSString stringWithFormat:@"合并 %u 步 · %@",
                            _foldedSteps, cnStr];
        cwTextFit(meanCN, x + 10, yTop + h - footH + 28.0, w - 20, bounds, 10.0,
                  cwNS(0.46, 0.86, 0.74, 0.92), NO);
        cwTextFit(enStr, x + 10, yTop + h - footH + 44.0, w - 20, bounds, 9.5,
                  cwNS(0.44, 0.62, 0.68, 0.88), NO);
    } else {
        NSString *last = [NSString stringWithFormat:@"合并 %u 步 · %@",
                          _foldedSteps, cnStr];
        cwTextFit(last, x + 10, yTop + h - 22, w - 20, bounds, 10.5,
                  cwNS(0.46, 0.86, 0.74, 0.92), NO);
    }
}

- (void)drawEventPanel:(CGContextRef)ctx bounds:(NSRect)bounds
                     x:(CGFloat)x yTop:(CGFloat)yTop w:(CGFloat)w h:(CGFloat)h
                      compact:(BOOL)compact
{
    cwPanel(ctx, bounds, x, yTop, w, h,
            compact ? @"KEY EVENTS / 关键事件"
                    : @"KEY EVENTS & COMMENTARY / 关键事件与解说");

    /* Key events only (ordinary writes are folded into STEP DIGEST).
       Size this block to the actual number of events so the commentary card
       fills the rest of the panel even on a large full-screen display. */
    CGFloat lineH = compact ? 20.0 : 21.0;
    CGFloat evCap = (h - 36.0) * (compact ? 0.34 : 0.36);
    int maxLines = (int)((evCap - 4.0) / lineH);
    if (maxLines < 1) maxLines = 1;
    /* Compact cards keep exactly one event row so the commentary card below
       always has room for both languages. */
    if (maxLines > (compact ? 1 : 8)) maxLines = compact ? 1 : 8;

    CWEvent picked[16];
    int np = 0;
    for (int i = _mars.evcount - 1; i >= 0 && np < maxLines; i--) {
        CWEvent e = _mars.events[(_mars.evhead - _mars.evcount + i + CW_MAX_EVENTS) % CW_MAX_EVENTS];
        if (e.kind == CW_EV_WRITE) continue;
        picked[np++] = e;
    }
    CGFloat evH = MAX(22.0, np * lineH + 4.0);
    for (int i = 0; i < np; i++) {
        CWEvent e = picked[i];
        CGFloat ry = yTop + 28 + i * lineH;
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
        cwText(line, x + (compact ? 8 : 12), ry, bounds, compact ? 10.5 : 12.5,
               col, e.kind == CW_EV_KILL);
    }

    /* Lower half: tactical commentary card filling the previously empty area. */
    CGFloat cy = yTop + 28.0 + evH + 6.0;
    CGFloat ch = h - (cy - yTop) - 8.0;
    if (ch < 44.0) return;
    BOOL frozen = (_phase == CWPhaseKeyHold);
    CGRect r = CGRectMake(x + 6, bounds.size.height - cy - ch, w - 12, ch);
    CGColorRef bg = frozen ? cwCG(0.10, 0.055, 0.022, 0.96)
                           : cwCG(0.018, 0.042, 0.040, 0.92);
    CGContextSetFillColorWithColor(ctx, bg);
    CGContextFillRect(ctx, r);
    CGColorRelease(bg);
    CGColorRef edge = frozen ? cwCG(0.96, 0.72, 0.30, 0.85)
                             : cwCG(0.22, 0.56, 0.48, 0.45);
    CGContextSetStrokeColorWithColor(ctx, edge);
    CGContextSetLineWidth(ctx, frozen ? 1.5 : 1.0);
    CGContextStrokeRect(ctx, r);
    CGColorRelease(edge);

    const char *label = NULL, *cn = NULL, *en = NULL;
    cwKeyText(_keyCardValid ? _keyCard.keyKind : 0, &label, &cn, &en);
    NSColor *headCol = _keyCardValid ? cwNS(0.98, 0.76, 0.36, 0.98)
                                     : cwNS(0.56, 0.86, 0.78, 0.92);
    NSString *head = [NSString stringWithUTF8String:label];
    CGFloat headY = cy + (compact ? 4.0 : 5.0);
    CGFloat headMaxW = frozen ? (w - 12 - 12 - 104) : (w - 12 - 12);
    cwTextFit(head, x + 14, headY, headMaxW, bounds,
           compact ? 10.5 : 12.0, headCol, YES);
    if (frozen) {
        cwTextRight(@"❚❚ 定格 FREEZE", x + w - 12, headY, bounds,
               compact ? 9.0 : 10.5, cwNS(0.98, 0.72, 0.30, 0.98), YES);
    }

    if (_keyCardValid) {
        int ow = (_keyCard.warrior >= 0 && _keyCard.warrior < _programCount)
            ? _keyCard.warrior : 0;
        NSString *who = [NSString stringWithFormat:@"%s %@  ·  周期 %06u  ·  0x%04X",
                         _programs[ow].name,
                         [NSString stringWithUTF8String:kWarriorCN[ow]],
                         _keyCard.firstCycle,
                         _keyCard.keyAddr >= 0 ? _keyCard.keyAddr : _keyCard.addr];
        cwTextFit(who, x + 14, cy + (compact ? 20.0 : 24.0), w - 28, bounds,
               compact ? 9.0 : 11.0, cwWarriorNS(ow, 0.96), NO);
    }

    /* Wrap and clamp the explanation to the space actually left in the card,
       so text never bleeds past the amber border on short panels. */
    CGFloat textY = cy + (compact ? 33.0 : 44.0);
    CGFloat cnFs = compact ? 9.5 : 11.5;
    CGFloat enFs = compact ? 8.5 : 10.5;
    CGFloat cnStep = cnFs + 4.0;
    CGFloat enStep = enFs + 4.0;
    BOOL showFoot = (!compact && ch >= 150.0);
    CGFloat bodyBottom = cy + ch - (showFoot ? 50.0 : (compact ? 6.0 : 8.0));
    CGFloat cnRoom = bodyBottom - textY;
    int cnMax = (int)(cnRoom / cnStep);
    if (cnMax < 1) cnMax = 1;
    if (cnMax > 2) cnMax = 2;
    int cnLines = cwDrawWrapped([NSString stringWithUTF8String:cn], x + 14, textY, w - 28,
                  bounds, cnFs, cwNS(0.88, 0.94, 0.96, 0.96), cnMax);
    CGFloat enY = textY + cnLines * cnStep + (compact ? 1.5 : 4.0);
    int enMax = (int)((bodyBottom - enY) / enStep);
    if (enMax > 2) enMax = 2;
    if (enMax >= 1) {
        cwDrawWrapped([NSString stringWithUTF8String:en], x + 14, enY, w - 28,
                      bounds, enFs, cwNS(0.60, 0.78, 0.86, 0.92), enMax);
    }

    /* On tall panels, anchor the trigger instruction and running totals at
       the bottom of the card so no dead space remains. */
    if (showFoot) {
        CGColorRef sep = cwCG(0.24, 0.52, 0.44, 0.35);
        CGContextSetFillColorWithColor(ctx, sep);
        CGContextFillRect(ctx, CGRectMake(x + 14, bounds.size.height - (cy + ch - 48.0),
                                          w - 28, 1.0));
        CGColorRelease(sep);
        if (_keyCardValid) {
            NSString *trig = [NSString stringWithFormat:@"触发指令 TRIGGER  0x%04X  %s",
                              _keyCard.addr, _keyCard.text];
            cwTextFit(trig, x + 14, cy + ch - 40, w - 28, bounds, 11.0,
                   cwNS(0.74, 0.90, 0.84, 0.92), NO);
        }
        NSString *tot = [NSString stringWithFormat:
            @"累计 TOTAL  写入 WR %u · 投弹 BOMB %u · 击杀 KILL %u · 分裂 SPL %u",
            _mars.total_writes, _mars.total_bombs,
            _mars.total_kills, _mars.total_splits];
        cwTextFit(tot, x + 14, cy + ch - 22, w - 28, bounds, 10.0,
               cwNS(0.50, 0.68, 0.62, 0.86), NO);
    }
}

/* ---------- main draw ---------- */

- (void)drawRect:(NSRect)dirtyRect
{
    NSRect bounds = [self bounds];
    double now = [NSDate timeIntervalSinceReferenceDate];

    /* Background: warm charcoal CRT glass */
    NSColor *c0 = cwNS(0.020, 0.036, 0.036, 1.0);
    NSColor *c1 = cwNS(0.004, 0.009, 0.011, 1.0);
    NSGradient *grad = [[NSGradient alloc] initWithStartingColor:c0 endingColor:c1];
    [grad drawInRect:bounds angle:90.0];

    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
    if (!ctx) return;

    /* Phosphor CRT: draw the arena into an offscreen bitmap so the Metal
       optic can process it before compositing back onto the main context. */
    BOOL crtOn = (_protoMode & 2) != 0;
    NSBitmapImageRep *arenaRep = nil;
    CGContextRef arenaCtx = ctx;
    CGFloat arenaShiftX = 0.0, arenaShiftY = 0.0;
    CGFloat arenaBmpW = 0.0, arenaBmpH = 0.0;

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

    /* Responsive layout: wide screens get arena + full-height telemetry column;
       narrow / System Settings preview gets arena on top + 2x2 compact cards. */
    BOOL wide = (bounds.size.width >= 980.0 &&
                 bounds.size.width / MAX(1.0, bounds.size.height) >= 1.15);
    CGFloat pad = wide ? 20.0 : 12.0;
    CGFloat topHUD = wide ? 62.0 : 28.0;
    CGFloat bottomBar = wide ? 70.0 : 92.0;
    CGFloat colGap = wide ? 24.0 : 10.0;
    CGFloat sideW = 0.0, sx = 0.0, ox = 0.0, oy = 0.0, cell = 0.0;
    CGFloat arenaW = 0.0, arenaH = 0.0, gridW = 0.0, gridH = 0.0, gridYTop = 0.0;
    CGFloat compactTop = 0.0, compactAvailH = 0.0, compactColW = 0.0, compactRowH = 0.0;

    if (wide) {
        CGFloat rightMargin = 16.0;
        arenaH = bounds.size.height - topHUD - bottomBar;
        /* Derive the telemetry column width from the grid aspect ratio so the
           100x80 arena fills the entire left column (top to bottom, edge to
           edge) instead of leaving empty bands below or beside the grid. */
        CGFloat idealArenaW = arenaH * ((CGFloat)kCols / (CGFloat)kRows);
        sideW = cw_clamp(bounds.size.width - pad - colGap - rightMargin - idealArenaW,
                         300.0, 700.0);
        arenaW = bounds.size.width - sideW - pad - rightMargin - colGap;
        cell = MIN((arenaW - 4.0) / kCols, (arenaH - 4.0) / kRows);
        gridW = cell * kCols;
        gridH = cell * kRows;
        ox = pad + (arenaW - gridW) * 0.5;
        oy = bottomBar + (arenaH - gridH) * 0.5;
        gridYTop = bounds.size.height - (oy + gridH);
        sx = ox + gridW + colGap;
        sideW = MAX(0.0, bounds.size.width - sx - rightMargin);
    } else {
        CGFloat availW = bounds.size.width - 2 * pad;
        CGFloat availH = MAX(160.0, (bounds.size.height - topHUD - bottomBar) * 0.48);
        cell = MIN((availW - 8.0) / kCols, (availH - 8.0) / kRows);
        gridW = cell * kCols;
        gridH = cell * kRows;
        ox = pad + MAX(0.0, (availW - gridW) * 0.5);
        gridYTop = topHUD + MAX(0.0, (availH - gridH) * 0.5);
        oy = bounds.size.height - gridYTop - gridH;
        compactTop = gridYTop + gridH + colGap;
        compactAvailH = MAX(120.0, bounds.size.height - compactTop - pad - bottomBar - colGap);
        compactRowH = (compactAvailH - colGap) * 0.5;
        compactColW = (bounds.size.width - 2 * pad - colGap) * 0.5;
    }
    CGFloat drawSize = MAX(1.0, cell - 1.0);

    /* Top HUD */
    if (wide) {
        cwTextFit(@"CORE WAR  //  MARS ARENA  ·  磁芯大战", pad, 12,
                  bounds.size.width - 2.0 * pad, bounds, 20.0,
                  cwNS(0.62, 0.90, 0.82, 0.98), YES);
        CGFloat statusX = sx - 300.0;
        cwTextFit([NSString stringWithFormat:@"ICWS'94  ·  8000 格环形核心 / RING  ·  磷光 CRT  ·  %@",
                [NSString stringWithUTF8String:kPresetName[_preset]]], pad, 40,
                  statusX - pad - 12.0, bounds, 11.5,
                  cwNS(0.46, 0.62, 0.56, 0.88), NO);

        BOOL holding = (_phase != CWPhaseLive);
        NSColor *statusCol = holding ? cwNS(0.96, 0.72, 0.32, 0.98)
                                     : cwNS(0.42, 0.90, 0.56, 0.98);
        NSString *status = (_phase == CWPhaseKeyHold)
            ? @"❚❚ 关键点定格 / KEY POINT HOLD"
            : (holding ? @"❚❚ 讲解暂停 / ANALYSIS HOLD" : @"● 实时运行 / SIMULATION LIVE");
        cwTextFit(status, statusX, 16, bounds.size.width - statusX - 10.0, bounds,
                  13.5, statusCol, YES);

        NSString *stat = [NSString stringWithFormat:@"周期 CYC %06u  回合 RD %04u  %u 周期/秒",
                          _mars.cycle, _mars.round, (unsigned)(_speed + 0.5)];
        cwTextFit(stat, statusX, 40, bounds.size.width - statusX - 10.0, bounds, 10.5,
               cwNS(0.55, 0.70, 0.66, 0.88), NO);
    } else {
        cwTextFit(@"CORE WAR // 磁芯大战", pad, 5, bounds.size.width * 0.62, bounds, 12.5,
               cwNS(0.62, 0.90, 0.82, 0.95), YES);
        NSString *st = [NSString stringWithFormat:@"%06u · %u 周期/秒",
                        _mars.cycle, (unsigned)(_speed + 0.5)];
        cwTextRight(st, bounds.size.width - pad, 6, bounds, 10.5,
               cwNS(0.52, 0.72, 0.64, 0.88), NO);
    }

    /* Arena backdrop (CGContext coordinates: oy = bottom of grid) */
    CGRect arenaCG = CGRectMake(ox - 4, oy - 4, gridW + 8, gridH + 8);
    if (crtOn) {
        arenaShiftX = ox - 4.0;
        arenaShiftY = oy - 4.0;
        arenaBmpW = ceil(gridW + 8.0);
        arenaBmpH = ceil(gridH + 8.0);
        arenaRep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:(NSInteger)arenaBmpW
                          pixelsHigh:(NSInteger)arenaBmpH
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSDeviceRGBColorSpace
                         bytesPerRow:0
                        bitsPerPixel:0];
        NSGraphicsContext *arenaNS = [NSGraphicsContext graphicsContextWithBitmapImageRep:arenaRep];
        arenaCtx = [arenaNS CGContext];
        CGContextTranslateCTM(arenaCtx, -arenaShiftX, -arenaShiftY);
    }
    CGColorRef arenaBg = cwCG(0.010, 0.020, 0.020, 0.94);
    CGContextSetFillColorWithColor(arenaCtx, arenaBg);
    CGContextFillRect(arenaCtx, arenaCG);
    CGColorRelease(arenaBg);

    CGColorRef frameCol = cwCG(0.26, 0.56, 0.48, 0.42);
    CGContextSetStrokeColorWithColor(arenaCtx, frameCol);
    CGContextSetLineWidth(arenaCtx, 1.0);
    CGContextStrokeRect(arenaCtx, arenaCG);
    CGColorRelease(frameCol);
    cwCorners(arenaCtx, bounds, ox - 4, gridYTop - 4, gridW + 8, gridH + 8, 14.0);

    /* Major cell grid lines every 10 cells */
    if (cell >= 4.0) {
        CGColorRef major = cwCG(0.20, 0.48, 0.42, 0.14);
        CGContextSetStrokeColorWithColor(arenaCtx, major);
        CGContextSetLineWidth(arenaCtx, 0.5);
        CGContextBeginPath(arenaCtx);
        for (int c = 0; c <= kCols; c += 10) {
            CGFloat gx = ox + c * cell;
            CGContextMoveToPoint(arenaCtx, gx, oy);
            CGContextAddLineToPoint(arenaCtx, gx, oy + gridH);
        }
        for (int r = 0; r <= kRows; r += 10) {
            CGFloat gy = oy + r * cell;
            CGContextMoveToPoint(arenaCtx, ox, gy);
            CGContextAddLineToPoint(arenaCtx, ox + gridW, gy);
        }
        CGContextStrokePath(arenaCtx);
        CGColorRelease(major);
    }

    /* Sweeping scanline across the core */
    CGFloat scanCGY = oy + gridH * (1.0 - _scanPhase);
    CGColorRef glow = cwCG(0.28, 0.76, 0.62, 0.045);
    CGContextSetFillColorWithColor(arenaCtx, glow);
    CGContextFillRect(arenaCtx, CGRectMake(ox, scanCGY - 18, gridW, 36));
    CGColorRelease(glow);
    CGColorRef line = cwCG(0.38, 0.88, 0.70, 0.18);
    CGContextSetFillColorWithColor(arenaCtx, line);
    CGContextFillRect(arenaCtx, CGRectMake(ox, scanCGY, gridW, 1.0));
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
                CGContextSetFillColorWithColor(arenaCtx, col);
                CGContextFillRects(arenaCtx, buckets[w][lv][bomb], (size_t)n);
                CGColorRelease(col);
            }
        }
    }

    /* Glowing highlights on freshly written cells */
    if (nfresh > 0) {
        CGColorRef gcol = cwCG(0.64, 0.96, 0.78, 0.95);
        CGColorRef gsh = cwCG(0.32, 0.88, 0.62, 0.65);
        CGContextSetShadowWithColor(arenaCtx, CGSizeMake(0, 0), 4.0, gsh);
        CGContextSetFillColorWithColor(arenaCtx, gcol);
        for (int k = 0; k < nfresh; k++) {
            int i = fresh[k];
            int col = i % kCols, row = i / kCols;
            CGFloat s = MAX(1.5, cell * 0.36);
            CGContextFillRect(arenaCtx, CGRectMake(ox + col * cell + (cell - s) * 0.5,
                                                   oy + (kRows - 1 - row) * cell + (cell - s) * 0.5,
                                                   s, s));
        }
        CGContextSetShadowWithColor(arenaCtx, CGSizeZero, 0, NULL);
        CGColorRelease(gsh);
        CGColorRelease(gcol);
    }

    /* X-ray core: read rays + process filaments sit under the pointers. */
    if (_protoMode & 1) {
        [self drawXRay:arenaCtx ox:ox oy:oy cell:cell];
    }

    /* Process heads (instruction pointers) */
    CGColorRef white = cwCG(1.0, 1.0, 1.0, 0.98);
    CGColorRef wsh = cwCG(0.60, 0.95, 1.00, 0.70);
    CGContextSetShadowWithColor(arenaCtx, CGSizeMake(0, 0), 3.0, wsh);
    CGContextSetFillColorWithColor(arenaCtx, white);
    int shown = _mars.pnprocs < 160 ? _mars.pnprocs : 160;
    for (int k = 0; k < shown; k++) {
        CWProcess p = _mars.procs[(_mars.phead + k) % CW_MAX_PROCESSES];
        int i = p.pc;
        if (i < 0 || i >= CW_CORESIZE) continue;
        int col = i % kCols, row = i / kCols;
        CGFloat s = MAX(2.0, cell * 0.46);
        CGContextFillRect(arenaCtx, CGRectMake(ox + col * cell + (cell - s) * 0.5,
                                               oy + (kRows - 1 - row) * cell + (cell - s) * 0.5,
                                               s, s));
    }
    CGContextSetShadowWithColor(arenaCtx, CGSizeZero, 0, NULL);
    CGColorRelease(wsh);
    CGColorRelease(white);

    if (crtOn) {
        /* Single-pass Metal phosphor optic replaces the flat scanline overlay. */
        int pw = (int)arenaBmpW, ph = (int)arenaBmpH;
        if (!_crtPass) {
            _crtPass = [[CWCRTPass alloc] initWithWidth:pw height:ph];
        }
        CWCRTPass *pass = (CWCRTPass *)_crtPass;
        CGImageRef raw = [arenaRep CGImage];
        if (raw && pass) {
            /* Warm the persistence buffer with a few decaying passes so the
               still capture carries real phosphor trails, not just one frame. */
            for (int w = 0; w < 3; w++) [pass feedCGImage:raw decay:0.60f];
            CGImageRef cooked = [pass currentDisplayImage];
            if (cooked) {
                CGContextDrawImage(ctx, CGRectMake(arenaShiftX, arenaShiftY, arenaBmpW, arenaBmpH), cooked);
                CGImageRelease(cooked);
            }
        }
    } else {
        /* CRT phosphor glass: horizontal scanlines + soft corner vignette */
        static CGRect scanlines[420];
        int nscan = 0;
        for (CGFloat yy = oy; yy < oy + gridH && nscan < 420; yy += 3.0)
            scanlines[nscan++] = CGRectMake(ox, yy, gridW, 1.0);
        CGColorRef sl = cwCG(0.0, 0.0, 0.0, 0.16);
        CGContextSetFillColorWithColor(arenaCtx, sl);
        CGContextFillRects(arenaCtx, scanlines, (size_t)nscan);
        CGColorRelease(sl);

        CGColorSpaceRef cspace = CGColorSpaceCreateDeviceRGB();
        CGFloat locs[2] = { 0.55, 1.0 };
        CGFloat comps[8] = { 0, 0, 0, 0.0,  0, 0, 0, 0.36 };
        CGGradientRef vig = CGGradientCreateWithColorComponents(cspace, comps, locs, 2);
        CGPoint vcenter = CGPointMake(ox + gridW * 0.5, oy + gridH * 0.5);
        CGContextDrawRadialGradient(arenaCtx, vig, vcenter, MIN(gridW, gridH) * 0.30,
                                    vcenter, MAX(gridW, gridH) * 0.72,
                                    kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(vig);
        CGColorSpaceRelease(cspace);
    }

    /* Telemetry: full-height right column (wide) or 2x2 compact grid (narrow) */
    if (wide && sideW > 0) {
        CGFloat gap = 10.0;
        CGFloat avail = bounds.size.height - bottomBar - 12.0 - 3.0 * gap;
        CGFloat ringH = cw_clamp(avail * 0.20, 140.0, 178.0);
        CGFloat warH = 34.0 + _programCount * 34.0;
        CGFloat minRest = 240.0;
        if (ringH + warH + minRest > avail) {
            CGFloat rh = MAX(20.0, (avail - ringH - minRest - 34.0) / (CGFloat)_programCount);
            warH = 34.0 + _programCount * rh;
        }
        CGFloat rem = MAX(0.0, avail - ringH - warH);
        CGFloat traceH = cw_clamp(rem * 0.42, 100.0, MAX(100.0, rem - 100.0));
        CGFloat eventH = MAX(0.0, rem - traceH);
        CGFloat sy = 12.0;
        [self drawRingPanel:ctx bounds:bounds x:sx yTop:sy w:sideW h:ringH compact:NO];
        sy += ringH + gap;
        [self drawWarriorPanel:ctx bounds:bounds x:sx yTop:sy w:sideW h:warH compact:NO];
        sy += warH + gap;
        [self drawTracePanel:ctx bounds:bounds x:sx yTop:sy w:sideW h:traceH compact:NO];
        sy += traceH + gap;
        if (eventH >= 60.0)
            [self drawEventPanel:ctx bounds:bounds x:sx yTop:sy w:sideW h:eventH compact:NO];
    } else if (!wide) {
        CGFloat x0 = pad;
        CGFloat x1 = pad + compactColW + colGap;
        CGFloat y0 = compactTop;
        CGFloat y1 = compactTop + compactRowH + colGap;
        [self drawRingPanel:ctx bounds:bounds x:x0 yTop:y0 w:compactColW h:compactRowH compact:YES];
        [self drawWarriorPanel:ctx bounds:bounds x:x1 yTop:y0 w:compactColW h:compactRowH compact:YES];
        [self drawTracePanel:ctx bounds:bounds x:x0 yTop:y1 w:compactColW h:compactRowH compact:YES];
        [self drawEventPanel:ctx bounds:bounds x:x1 yTop:y1 w:compactColW h:compactRowH compact:YES];
    }

    /* Bilingual visual legend above the bottom principle / counters bar */
    [self drawLegendBar:ctx bounds:bounds x:pad
                  yTop:bounds.size.height - (wide ? 64.0 : 86.0)
                      w:bounds.size.width - 2.0 * pad
                 compact:!wide];

    /* Bottom principle / counters bar (counters right-aligned, principle
       text truncated to the space left of them so they never collide). */
    {
        const CWPrinciple *pr = &kPrinciples[_principleIndex];
        if (wide) {
            NSString *cnt = [NSString stringWithFormat:@"写入 WR %u   投弹 BOMB %u   击杀 KILL %u   分裂 SPL %u",
                             _mars.total_writes, _mars.total_bombs,
                             _mars.total_kills, _mars.total_splits];
            CGFloat cntW = cwTextWidth(cnt, 11.5, NO);
            cwTextRight(cnt, bounds.size.width - pad, bounds.size.height - 24, bounds, 11.5,
                   cwNS(0.48, 0.64, 0.58, 0.85), NO);
            NSString *bar = [NSString stringWithFormat:@"原理 PRINCIPLE %02d/%02d  %s   ·   %@",
                             _principleIndex + 1, kNumPrinciples, pr->code,
                             [NSString stringWithUTF8String:pr->line1]];
            CGFloat barMaxW = bounds.size.width - 2.0 * pad - cntW - 20.0;
            cwTextFit(bar, pad, bounds.size.height - 24, barMaxW, bounds, 11.5,
                   cwNS(0.52, 0.82, 0.74, 0.92), NO);
        } else {
            NSString *cnt = [NSString stringWithFormat:@"写入 WR %u  击杀 KILL %u",
                             _mars.total_writes, _mars.total_kills];
            CGFloat cntW = cwTextWidth(cnt, 10.5, NO);
            cwTextRight(cnt, bounds.size.width - pad, bounds.size.height - 23, bounds, 10.5,
                   cwNS(0.48, 0.64, 0.58, 0.85), NO);
            NSString *bar = [NSString stringWithFormat:@"原理 %02d/%02d  %@",
                             _principleIndex + 1, kNumPrinciples,
                             [NSString stringWithUTF8String:pr->code]];
            cwTextFit(bar, pad, bounds.size.height - 23,
                      bounds.size.width - 2.0 * pad - cntW - 12.0, bounds, 10.5,
                   cwNS(0.52, 0.82, 0.74, 0.92), NO);
        }
    }

    /* Bottom-left step readout fills the sparse corner of the arena */
    [self drawStepDock:ctx bounds:bounds
                  grid:CGRectMake(ox, gridYTop, gridW, gridH)
               compact:!wide];

    /* Analysis hold overlay (principle showcase only; key points use the
       commentary card inside the EVENTS panel). */
    if (_phase == CWPhaseAutoHold || _phase == CWPhaseManualHold ||
        _phase == CWPhaseRoundHold) {
        [self drawHoldOverlay:ctx bounds:bounds
                         grid:CGRectMake(ox, bounds.size.height - oy - gridH, gridW, gridH)
                          now:now compact:!wide];
    }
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
    [sp setMinValue:0.0]; [sp setMaxValue:1.0];
    [sp setDoubleValue:cwSliderFromSpeed(_speed)];
    [sp setTarget:self]; [sp setAction:@selector(speedChanged:)];
    [v addSubview:sp];

    [v addSubview:[self label:@"Phosphor decay / 磷光余晖" at:NSMakePoint(20, 186) bold:NO]];
    NSSlider *tr = [[NSSlider alloc] initWithFrame:NSMakeRect(280, 184, 260, 20)];
    [tr setMinValue:kTrailMin]; [tr setMaxValue:kTrailMax]; [tr setDoubleValue:_trail];
    [tr setTarget:self]; [tr setAction:@selector(trailChanged:)];
    [v addSubview:tr];

    NSButton *autoP = [[NSButton alloc] initWithFrame:NSMakeRect(20, 152, 520, 22)];
    [autoP setButtonType:NSButtonTypeSwitch];
    [autoP setTitle:@"Auto principle pause (off = run through) / 自动原理暂停（关=连续运行）"];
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
    [self resetDigest];
    _roundOver = NO;
    _phase = CWPhaseLive;
    _phaseUntil = [NSDate timeIntervalSinceReferenceDate] + _runInterval;
}

- (IBAction)speedChanged:(id)sender
{
    _speed = cwSpeedFromSlider([(NSSlider *)sender doubleValue]);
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
    [self resetDigest];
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
