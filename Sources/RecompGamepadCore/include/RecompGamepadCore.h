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

// libretro digital bits, as sent to RGPInputHandler.
typedef NS_OPTIONS(uint16_t, RGPButton) {
    RGPButtonCross = 1u << 0, RGPButtonSquare = 1u << 1, RGPButtonSelect = 1u << 2, RGPButtonStart = 1u << 3,
    RGPButtonUp = 1u << 4, RGPButtonDown = 1u << 5, RGPButtonLeft = 1u << 6, RGPButtonRight = 1u << 7,
    RGPButtonCircle = 1u << 8, RGPButtonTriangle = 1u << 9, RGPButtonL1 = 1u << 10, RGPButtonR1 = 1u << 11,
    RGPButtonL2 = 1u << 12, RGPButtonR2 = 1u << 13, RGPButtonL3 = 1u << 14, RGPButtonR3 = 1u << 15,
};

// Touch layouts. PlayStation is the original arrangement and the default.
typedef NS_ENUM(NSInteger, RGPTouchLayout) {
    RGPTouchLayoutPlayStation = 0,  // D-pad above the left stick, like a DualShock
    RGPTouchLayoutXbox = 1,         // left stick above the D-pad, right stick below the face buttons
    RGPTouchLayoutRacing = 2,       // pedals on the right, steering on the left
};
#define RGPTouchLayoutCount 3

// What each racing control presses in one game. Change a game's row in
// RacingControls.m; the layout reads it from there.
typedef NS_ENUM(NSInteger, RGPRacingControl) {
    RGPRacingControlGas, RGPRacingControlBrake, RGPRacingControlHandbrake, RGPRacingControlNitro,
    RGPRacingControlCamera, RGPRacingControlLookBack, RGPRacingControlGearUp, RGPRacingControlGearDown,
    RGPRacingControlExtra, RGPRacingControlPause,
    RGPRacingControlAccept, RGPRacingControlBack,   // menu buttons beside the small D-pad
};
#define RGPRacingControlCount 12

typedef NS_ENUM(NSInteger, RGPSteering) {
    RGPSteeringStick,   // the steering bar moves the left stick's X axis
    RGPSteeringDPad,    // the steering bar presses D-pad left and right
};

typedef struct {
    const char *title;      // PS1 module id, or PS2/PS3 serial
    const char *name;       // the game, for tests and docs
    RGPSteering steering;
    uint16_t buttons[RGPRacingControlCount];  // RGPButton masks; 0 when the game has no such control
    const char *_Nullable extraLabel;         // on-screen label for RGPRacingControlExtra
} RGPRacingMap;

// Never NULL: titles without a row get a generic map (Cross gas, Square brake).
// Matching ignores case and punctuation, so SLES_535.59 and SLES-53559 are the same.
FOUNDATION_EXPORT const RGPRacingMap *RGPRacingMapForTitle(NSString *_Nullable title);
FOUNDATION_EXPORT const RGPRacingMap *RGPRacingMaps(NSUInteger *count);
FOUNDATION_EXPORT uint16_t RGPRacingButton(const RGPRacingMap *map, RGPRacingControl control);
FOUNDATION_EXPORT NSString *RGPRacingControlLabel(const RGPRacingMap *map, RGPRacingControl control);

// Layout choice, saved in UserDefaults: one global default, plus an optional
// choice for each title (module id or serial). Values are "playstation",
// "xbox" and "racing".
FOUNDATION_EXPORT NSString *const RGPTouchLayoutKey;   // the global default
FOUNDATION_EXPORT NSString *RGPTouchLayoutTitleKey(NSString *title);
FOUNDATION_EXPORT NSString *RGPTouchLayoutName(RGPTouchLayout layout);   // "PlayStation", "Xbox-style", "Racing"
FOUNDATION_EXPORT RGPTouchLayout RGPTouchLayoutDefault(void);
FOUNDATION_EXPORT void RGPSetTouchLayoutDefault(RGPTouchLayout layout);
FOUNDATION_EXPORT NSInteger RGPTouchLayoutChoice(NSString *title);     // -1: the title follows the default
FOUNDATION_EXPORT void RGPSetTouchLayoutChoice(NSString *title, NSInteger layout);   // -1 clears
FOUNDATION_EXPORT RGPTouchLayout RGPTouchLayoutForTitle(NSString *_Nullable title);
// Menu rows: the next setting, and the text to show for the current one.
FOUNDATION_EXPORT RGPTouchLayout RGPCycleTouchLayoutDefault(void);
FOUNDATION_EXPORT NSInteger RGPCycleTouchLayoutChoice(NSString *title);  // Default, then the other two
FOUNDATION_EXPORT NSString *RGPTouchLayoutDetail(NSString *_Nullable title);  // nil: the global default
// Posted after any saved choice changes. Controllers that follow the saved
// layout update themselves.
FOUNDATION_EXPORT NSNotificationName const RGPTouchLayoutDidChangeNotification;

// The "Touch controls" menu row, so every host shows the same thing. Pass nil
// for the launcher settings row (the default for every game) and the game's
// title for its in-game row (that game's own choice).
FOUNDATION_EXPORT NSString *const RGPTouchLayoutMenuTitle;   // "Touch controls"
FOUNDATION_EXPORT NSString *const RGPTouchLayoutMenuIcon;    // SF Symbol name
FOUNDATION_EXPORT NSString *RGPTouchLayoutMenuHint(NSString *_Nullable title);  // one line of help
FOUNDATION_EXPORT void RGPTouchLayoutMenuSelect(NSString *_Nullable title);     // moves to the next choice

@interface RGPControllerView : RGPPadView
@property(nonatomic,copy,nullable) RGPInputHandler onInput;
@property(nonatomic,copy,nullable) void (^onMenu)(void);
@property(nonatomic) BOOL menuOnly;
@property(nonatomic) BOOL separatePanel;
// Setting touchLayout yourself turns off followSavedLayoutForTitle:.
@property(nonatomic) RGPTouchLayout touchLayout; // default PlayStation
@property(nonatomic) BOOL sticks;                // default YES; NO hides both sticks, L3 and R3
@property(nonatomic,copy,nullable) NSString *titleID;  // picks the racing map
@property(nonatomic,readonly) BOOL followsSavedLayout;
// Show the player's saved layout for this game (module id or serial; nil for
// the global default) and keep showing it when the choice changes in a menu.
// Also sets titleID. This is all a host needs to do for the layouts.
- (void)followSavedLayoutForTitle:(nullable NSString *)title;
#if TARGET_OS_IOS
@property(nonatomic,copy) NSDictionary<NSString *, NSString *> *buttonLabels;
#endif
- (void)resetTouches;
// Where a control is, in view coordinates, for tests and previews: "Cross",
// "Up", "L3", "Gas", "Brake", "Menu", "LeftStick", "Steering". CGRectNull if
// the current layout has no such control.
- (CGRect)frameOfControl:(NSString *)name;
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
