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
NS_ASSUME_NONNULL_END
#undef RGPPadView
