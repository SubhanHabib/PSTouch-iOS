#import "RecompGamepadCore.h"
#import <Metal/Metal.h>
#include <mach/mach.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <sys/resource.h>

// Counters shared by every thread that reports. The stats view takes them
// (and sets them back to zero) twice a second, on the main thread.
NSString *const RGPPerformanceStatsKey = @"RGPShowPerformanceStats";

static _Atomic uint64_t shown, game_frames, game_skipped, gpu_count;
static _Atomic uint64_t gpu_us, worst_us;          // microseconds
static _Atomic double last_shown;                 // CACurrentMediaTime of the last shown picture
static _Atomic int watchers;                      // stats views on screen
static os_unfair_lock detail_lock = OS_UNFAIR_LOCK_INIT;
static NSString *detail_text;

static void raise_max(_Atomic uint64_t *slot, uint64_t value) {
    uint64_t old = atomic_load_explicit(slot, memory_order_relaxed);
    while (value > old && !atomic_compare_exchange_weak(slot, &old, value)) {}
}

void RGPPerfFrameShown(void) {
    double now = CACurrentMediaTime();
    double previous = atomic_exchange(&last_shown, now);
    atomic_fetch_add_explicit(&shown, 1, memory_order_relaxed);
    // A gap over a second is a pause (menu, background), not a slow frame.
    if (previous > 0 && now - previous < 1.0)
        raise_max(&worst_us, (uint64_t)((now - previous) * 1e6));
}

void RGPPerfCountWhenShown(id<MTLDrawable> drawable) {
    if (!drawable || atomic_load_explicit(&watchers, memory_order_relaxed) <= 0) return;
#if TARGET_OS_SIMULATOR
    RGPPerfFrameShown();
#else
    [drawable addPresentedHandler:^(id<MTLDrawable> shown) { if (shown.presentedTime > 0) RGPPerfFrameShown(); }];
#endif
}

void RGPPerfGameFrame(bool drawn) {
    atomic_fetch_add_explicit(&game_frames, 1, memory_order_relaxed);
    if (!drawn) atomic_fetch_add_explicit(&game_skipped, 1, memory_order_relaxed);
}

void RGPPerfGPUTime(double seconds) {
    if (!(seconds > 0) || seconds > 1) return;
    atomic_fetch_add_explicit(&gpu_us, (uint64_t)(seconds * 1e6), memory_order_relaxed);
    atomic_fetch_add_explicit(&gpu_count, 1, memory_order_relaxed);
}

void RGPPerfSetDetail(NSString *text) {
    NSString *copy = [text copy];
    os_unfair_lock_lock(&detail_lock);
    detail_text = copy;
    os_unfair_lock_unlock(&detail_lock);
}

static NSString *current_detail(void) {
    os_unfair_lock_lock(&detail_lock);
    NSString *text = detail_text;
    os_unfair_lock_unlock(&detail_lock);
    return text;
}

static double cpu_seconds(void) {
    struct rusage usage;
    if (getrusage(RUSAGE_SELF, &usage)) return 0;
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

static double memory_mb(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint / 1048576.0;
}

static NSString *thermal_name(void) {
    switch (NSProcessInfo.processInfo.thermalState) {
    case NSProcessInfoThermalStateNominal: return @"Cool";
    case NSProcessInfoThermalStateFair: return @"Warm";
    case NSProcessInfoThermalStateSerious: return @"Hot";
    case NSProcessInfoThermalStateCritical: return @"Too hot";
    }
    return @"";
}

// One reading over the time since the last one. Lines:
//   60 fps · worst 18 ms
//   Game 30/s (2 skipped) · GPU 4.1 ms
//   CPU 182% · 1.24 GB · Warm
//   (the host's detail, e.g. render and output size)
NSString *RGPPerfTake(double seconds) {
    if (seconds <= 0) seconds = 1;
    uint64_t frames = atomic_exchange(&shown, 0), worst = atomic_exchange(&worst_us, 0);
    uint64_t game = atomic_exchange(&game_frames, 0), skipped = atomic_exchange(&game_skipped, 0);
    uint64_t gpu = atomic_exchange(&gpu_us, 0), gpus = atomic_exchange(&gpu_count, 0);
    static double last_cpu = -1, last_time;
    double now = CACurrentMediaTime(), cpu = cpu_seconds();
    double cpu_percent = last_cpu >= 0 && now > last_time ? (cpu - last_cpu) / (now - last_time) * 100 : 0;
    last_cpu = cpu; last_time = now;

    NSMutableString *text = [NSMutableString stringWithFormat:@"%.0f fps", frames / seconds];
    if (worst) [text appendFormat:@" · worst %.0f ms", worst / 1000.0];
    NSMutableArray *second = [NSMutableArray array];
    if (game) [second addObject:skipped ? [NSString stringWithFormat:@"Game %.0f/s (%llu skipped)", game / seconds, skipped]
                                        : [NSString stringWithFormat:@"Game %.0f/s", game / seconds]];
    if (gpus) [second addObject:[NSString stringWithFormat:@"GPU %.1f ms", gpu / 1000.0 / gpus]];
    if (second.count) [text appendFormat:@"\n%@", [second componentsJoinedByString:@" · "]];
    double mb = memory_mb();
    [text appendFormat:@"\nCPU %.0f%% · %@ · %@", cpu_percent,
        mb >= 1024 ? [NSString stringWithFormat:@"%.2f GB", mb / 1024] : [NSString stringWithFormat:@"%.0f MB", mb],
        thermal_name()];
    NSString *detail = current_detail();
    if (detail.length) [text appendFormat:@"\n%@", detail];
    return text;
}

@implementation RGPStatsView {
#if TARGET_OS_OSX
    NSTextField *_label;
#else
    UILabel *_label;
#endif
    NSTimer *_timer;
    double _last;
    BOOL _watching;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
#if TARGET_OS_OSX
    _label = [NSTextField labelWithString:@""];
    _label.font = [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightMedium];
    _label.textColor = NSColor.whiteColor;
    _label.maximumNumberOfLines = 0;
    self.wantsLayer = YES;
    self.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.55].CGColor;
    self.layer.cornerRadius = 4;
#else
    _label = [UILabel new];
    _label.font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightMedium];
    _label.textColor = UIColor.whiteColor;
    _label.numberOfLines = 0;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    self.layer.cornerRadius = 4;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
#endif
    [self addSubview:_label];
    return self;
}

#if TARGET_OS_OSX
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (BOOL)isFlipped { return YES; }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; [self run:self.window != nil]; }
#else
- (void)didMoveToWindow { [super didMoveToWindow]; [self run:self.window != nil]; }
#endif

static const CGFloat pad = 4;

- (CGSize)labelSize {
#if TARGET_OS_OSX
    return _label.intrinsicContentSize;
#else
    return [_label sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
#endif
}
- (CGSize)intrinsicContentSize {
    CGSize size = [self labelSize];
    return CGSizeMake(ceil(size.width) + 2 * pad, ceil(size.height) + 2 * pad);
}
#if TARGET_OS_OSX
- (void)layout { [super layout]; _label.frame = NSInsetRect(self.bounds, pad, pad); }
#else
- (CGSize)sizeThatFits:(CGSize)size { return self.intrinsicContentSize; }
- (void)layoutSubviews { [super layoutSubviews]; _label.frame = CGRectInset(self.bounds, pad, pad); }
#endif

- (void)run:(BOOL)on {
    [_timer invalidate];
    _timer = nil;
    if (on != _watching) {
        _watching = on;
        atomic_fetch_add(&watchers, on ? 1 : -1);
    }
    if (!on) return;
    _last = CACurrentMediaTime();
    RGPPerfTake(1);  // start a fresh window
    [self show:@"Measuring…"];
    __weak RGPStatsView *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)tick {
    double now = CACurrentMediaTime();
    NSString *text = RGPPerfTake(now - _last);
    _last = now;
    [self show:text];
}

- (void)show:(NSString *)text {
#if TARGET_OS_OSX
    _label.stringValue = text;
#else
    _label.text = text;
#endif
    [self invalidateIntrinsicContentSize];
    // A host without Auto Layout keeps the top-left corner and takes the new size.
    if (self.translatesAutoresizingMaskIntoConstraints) {
        CGRect frame = self.frame;
        frame.size = self.intrinsicContentSize;
        self.frame = frame;
    }
}

- (void)dealloc {
    [_timer invalidate];
    if (_watching) atomic_fetch_add(&watchers, -1);
}
@end
