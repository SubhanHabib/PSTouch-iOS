#pragma once
#import <TargetConditionals.h>
#include <stdbool.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#define RGPPadView NSView
#else
#import <UIKit/UIKit.h>
#define RGPPadView UIView
#endif

NS_ASSUME_NONNULL_BEGIN

// Input callbacks use libretro digital bit positions and signed analog axes.
typedef void (^RGPInputHandler)(uint16_t, int16_t, int16_t, int16_t, int16_t);

typedef struct {
    CGRect game;
    CGRect controls;
    bool separate;
} RGPLayout;

FOUNDATION_EXPORT RGPLayout RGPLayoutForBounds(CGRect bounds, CGRect division);
#if TARGET_OS_IOS
FOUNDATION_EXPORT RGPLayout RGPLayoutForView(UIView *view);
#endif

// Digital and analog formats used by the PS2 and PS3 pad APIs.
FOUNDATION_EXPORT uint16_t RGPPlayStationButtons(uint16_t libretroButtons);
FOUNDATION_EXPORT uint8_t RGPPlayStationAxis(int16_t axis);

@interface RGPControllerView : RGPPadView
@property(nonatomic,copy,nullable) RGPInputHandler onInput;
@property(nonatomic,copy,nullable) void (^onMenu)(void);
@property(nonatomic) BOOL menuOnly;
@property(nonatomic) BOOL separatePanel;
#if TARGET_OS_IOS
@property(nonatomic,copy) NSDictionary<NSString *, NSString *> *buttonLabels;
#endif
- (void)resetTouches;
@end

// Performance stats. Any thread may report; each call is a few atomic adds.
// RGPStatsView shows them in small text, updated twice a second.
FOUNDATION_EXPORT NSString *const RGPPerformanceStatsKey;  // UserDefaults key for the menu toggle (BOOL)
FOUNDATION_EXPORT void RGPPerfFrameShown(void);            // a new picture reached the screen
// Call before presenting a drawable: counts it once it is on screen (at once on
// the simulator, which has no presented callback). Does nothing while no stats
// view is showing.
@protocol MTLDrawable;
FOUNDATION_EXPORT void RGPPerfCountWhenShown(id<MTLDrawable> drawable);
FOUNDATION_EXPORT void RGPPerfGameFrame(bool drawn);       // the game finished a frame; drawn=false if skipped
FOUNDATION_EXPORT void RGPPerfGPUTime(double seconds);     // GPU time for one shown picture
FOUNDATION_EXPORT void RGPPerfSetDetail(NSString *_Nullable text); // last line, e.g. render and output size
// The text for the time since the last call (resets the counters). RGPStatsView calls it.
FOUNDATION_EXPORT NSString *RGPPerfTake(double seconds);

// Not interactive (touches pass through). Sizes itself to its text: give it a
// top-left position, or pin its top and leading edges with Auto Layout.
@interface RGPStatsView : RGPPadView
@end
NS_ASSUME_NONNULL_END
#undef RGPPadView
