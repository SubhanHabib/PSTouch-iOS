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
// How hard each button is pressed, 0 to 255, for the 16 libretro bits. Held
// buttons are 255; a racing pedal follows the finger (higher is harder).
typedef void (^RGPPressureHandler)(const uint8_t *pressure);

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
// Reorders 16 libretro pressures to PlayStation bits (8 is L2, 9 is R2).
FOUNDATION_EXPORT void RGPPlayStationPressure(const uint8_t *libretroPressure, uint8_t *playStationPressure);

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
// The small tag the racing layout shows for a button: "✕", "R2", "SELECT", "↑".
FOUNDATION_EXPORT NSString *RGPButtonTag(uint16_t mask);
FOUNDATION_EXPORT const char *RGPButtonTagCString(uint16_t mask);   // the same, as a static C string

// What the player can change in the racing layout. All of it is in the game
// settings (Racing group), saved for every game in the launcher and for one
// game in its pause menu. The functions below read the saved values directly,
// so they work whether or not the settings rows are registered.
typedef NS_ENUM(NSInteger, RGPSteeringStyle) {
    RGPSteeringStyleStick,    // a stick that starts where the thumb lands; left and right only (the default)
    RGPSteeringStyleSlider,   // a bar that starts where the thumb lands
    RGPSteeringStyleWheel,    // a wheel: turn it a quarter turn for full lock
    RGPSteeringStyleArrows,   // left and right buttons, full lock while held
};
#define RGPSteeringStyleCount 4
FOUNDATION_EXPORT NSString *const RGPRacingSteeringKey;   // "stick", "slider", "wheel", "arrows"
FOUNDATION_EXPORT NSString *const RGPRacingSizeKey;       // NSNumber, percent: 90, 100, 115
FOUNDATION_EXPORT NSString *const RGPRacingOpacityKey;    // NSNumber, percent: 50, 70, 85, 100
FOUNDATION_EXPORT NSString *const RGPRacingTagsKey;       // BOOL: show each control's button
FOUNDATION_EXPORT NSString *const RGPRacingSteerOutputKey;  // "game", "stick", "dpad"
// One row per driving control (gas to extra). "game" keeps the game's button;
// "cross", "r2", "select", "up", ... press that button; "off" hides the control.
FOUNDATION_EXPORT NSString *RGPRacingButtonKey(RGPRacingControl control);
FOUNDATION_EXPORT RGPSteeringStyle RGPRacingSteeringStyleForTitle(NSString *_Nullable title);
FOUNDATION_EXPORT CGFloat RGPRacingSizeForTitle(NSString *_Nullable title);      // 1.0 = 100%
FOUNDATION_EXPORT CGFloat RGPRacingOpacityForTitle(NSString *_Nullable title);   // 0.85 by default
FOUNDATION_EXPORT BOOL RGPRacingTagsForTitle(NSString *_Nullable title);
// What a control presses for this title: the player's choice, else the map's.
FOUNDATION_EXPORT uint16_t RGPRacingButtonForTitle(const RGPRacingMap *map, NSString *_Nullable title,
                                                   RGPRacingControl control);
FOUNDATION_EXPORT RGPSteering RGPRacingSteeringForTitle(const RGPRacingMap *map, NSString *_Nullable title);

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
// Called right after onInput. With it set, the racing pedals are analog and
// their fill shows how hard they are pressed; without it they press fully.
@property(nonatomic,copy,nullable) RGPPressureHandler onPressure;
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

// Game settings: one list the host declares once. The package shows it in the
// launcher's settings (before a game) and in the game's pause menu (during a
// game), so every setting can be changed in both places. Values are saved in
// UserDefaults under the setting's key, as the property-list object given in
// `values` (NSString or NSNumber), so existing @AppStorage keys keep working.
//
// Built in: "Touch controls" (Controls group, iOS only, saved per game),
// "Performance stats" (Graphics group), and on iOS the racing layout's rows:
// Racing (steering, size, opacity, tags) and Racing buttons (one remap row per
// driving control, in a game's menu only). Racing rows show in a game only
// while it uses the racing layout. Remove any with removeSettingForKey:.
// A perGame setting with inLauncher NO has no "Default" choice in a game.
//
// Title: nil for the launcher, the game's id (module id or serial) in its
// pause menu. A perGame setting is saved for that game only when changed in
// its menu; a game with no choice of its own follows the launcher value.
NS_SWIFT_NAME(GameSetting)
@interface RGPGameSetting : NSObject
- (instancetype)initWithKey:(NSString *)key title:(NSString *)title values:(NSArray *)values
                     labels:(NSArray<NSString *> *)labels defaultValue:(id)defaultValue NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property(nonatomic, readonly, copy) NSString *key;       // UserDefaults key, also the menu row id
@property(nonatomic, copy) NSString *title;               // "Render resolution"
@property(nonatomic, copy) NSArray *values;               // what is saved: NSString or NSNumber
@property(nonatomic, copy) NSArray<NSString *> *labels;   // what is shown, one for each value
@property(nonatomic, strong) id defaultValue;             // used while nothing is saved
@property(nonatomic, copy) NSString *icon;                // SF Symbol, default "slider.horizontal.3"
@property(nonatomic, copy) NSString *group;               // menu group, default "Graphics"
@property(nonatomic) BOOL perGame;                        // in a game, saved for that game only
@property(nonatomic) BOOL inLauncher;                     // default YES
@property(nonatomic) BOOL inGame;                         // default YES
// Optional. Return NO to hide the row, e.g. a choice this device cannot make.
@property(nonatomic, copy, nullable) BOOL (^visible)(NSString *_Nullable title);
// Optional. Extra text after the value, e.g. "after the app restarts".
@property(nonatomic, copy, nullable) NSString *_Nullable (^note)(id value, NSString *_Nullable title);
// Optional. Runs after the value changes, on the main thread. Apply it to the
// running game here, or observe RGPGameSettingsDidChangeNotification.
@property(nonatomic, copy, nullable) void (^didChange)(id value, NSString *_Nullable title);
@end

// Posted after a value changes. userInfo: RGPGameSettingKeyInfo (the key) and,
// for a game's own choice, RGPGameSettingTitleInfo.
FOUNDATION_EXPORT NSNotificationName const RGPGameSettingsDidChangeNotification;
FOUNDATION_EXPORT NSString *const RGPGameSettingKeyInfo;
FOUNDATION_EXPORT NSString *const RGPGameSettingTitleInfo;

NS_SWIFT_NAME(GameSettings)
@interface RGPGameSettings : NSObject
@property(class, nonatomic, readonly) RGPGameSettings *shared;
- (instancetype)init NS_UNAVAILABLE;
// Adds a setting, or replaces the one with the same key in its place. The
// menu shows groups in the order their first setting was added (the built-in
// rows come last in their group).
- (void)addSetting:(RGPGameSetting *)setting NS_SWIFT_NAME(add(_:));
- (void)removeSettingForKey:(NSString *)key;
@property(nonatomic, readonly) NSArray<RGPGameSetting *> *settings;
- (nullable RGPGameSetting *)settingForKey:(NSString *)key;

// The value a game uses: its own choice (perGame), else the saved value, else the default.
- (id)valueForKey:(NSString *)key title:(nullable NSString *)title;
// With a title and a perGame setting: that game's choice (nil clears it).
// Otherwise the saved value for every game (nil goes back to the default).
- (void)setValue:(nullable id)value forKey:(NSString *)key title:(nullable NSString *)title;
// "2×"; in a game, "Default (2×)" while it follows the launcher value.
- (NSString *)labelForKey:(NSString *)key title:(nullable NSString *)title;

// Menu rows, in group order. Each row: id, title, detail (value and note),
// icon, group, values (labels for a choice list), value (index into values),
// perGame (NSNumber). In a game a perGame row's values start with "Default (...)".
- (NSArray<NSDictionary<NSString *, id> *> *)rowsForTitle:(nullable NSString *)title inGame:(BOOL)inGame;
// A tap on a row: the next value. In a game, a perGame row goes Default, then
// each value that differs from the default. NO if the id is not a setting.
- (BOOL)selectNextForRow:(NSString *)rowID title:(nullable NSString *)title inGame:(BOOL)inGame;
// A value picked from the row's list (an index into its "values").
- (BOOL)chooseIndex:(NSInteger)index forRow:(NSString *)rowID title:(nullable NSString *)title inGame:(BOOL)inGame;
// The action string RGPCreateLauncher hands back: "id" (next value) or "id=index".
- (BOOL)handleAction:(NSString *)action title:(nullable NSString *)title inGame:(BOOL)inGame;
@end
NS_ASSUME_NONNULL_END
#undef RGPPadView
