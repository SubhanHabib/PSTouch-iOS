@import XCTest;
@import QuartzCore;
#import "PSTouchCore.h"

// Drive the same per-contact entry points used by UIKit and AppKit.
@interface RGPControllerView (LayoutContacts)
- (void)beginContact:(id)contact at:(CGPoint)position;
- (void)moveContact:(id)contact to:(CGPoint)position;
- (void)endContact:(id)contact;
- (void)publish;
@end

static CGPoint mid(CGRect r) { return CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); }

@interface LayoutContactTests : XCTestCase
@end

@implementation LayoutContactTests {
    RGPControllerView *_pad;
    uint16_t _buttons;
    int16_t _axes[4];
}

- (void)setUpPad:(RGPTouchLayout)layout size:(CGSize)size title:(NSString *)title {
    [NSApplication sharedApplication];
    _pad = [[RGPControllerView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
    _pad.titleID = title;
    _pad.touchLayout = layout;
    [_pad layout];
    __unsafe_unretained LayoutContactTests *test = self;
    _pad.onInput = ^(uint16_t b, int16_t lx, int16_t ly, int16_t rx, int16_t ry) {
        test->_buttons = b; test->_axes[0] = lx; test->_axes[1] = ly; test->_axes[2] = rx; test->_axes[3] = ry;
    };
}

- (void)tearDown {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[RGPRacingSteeringKey, RGPRacingSteerOutputKey,
                            [RGPRacingButtonKey(RGPRacingControlGas) stringByAppendingString:@".BLES00175"]])
        [d removeObjectForKey:key];
    [super tearDown];
}

- (void)setRacing:(NSString *)key to:(id)value {
    [NSUserDefaults.standardUserDefaults setObject:value forKey:key];
}

- (void)press:(NSString *)name contact:(int)contact {
    CGRect r = [_pad frameOfControl:name];
    XCTAssertFalse(CGRectIsNull(r), @"%@", name);
    [_pad beginContact:@(contact) at:mid(r)];
    [_pad publish];
}

// A touch just off a button still presses it, on every screen; the sticks keep their own circle.
- (void)testTouchAreasAreLargerThanTheButtons {
    const struct { CGSize size; BOOL separate; } screens[] = {
        {{874, 402}, NO}, {{402, 437}, YES}, {{669, 475}, YES}, {{951, 669}, NO}, {{1194, 834}, NO},
    };
    NSDictionary<NSString *, NSNumber *> *outer = @{ @"Left": @(RGPButtonLeft), @"L1": @(RGPButtonL1), @"R1": @(RGPButtonR1),
                                                     @"Circle": @(RGPButtonCircle) };
    for (size_t i = 0; i < sizeof screens / sizeof *screens; i++) {
        for (int layout = RGPTouchLayoutPlayStation; layout <= RGPTouchLayoutXbox; layout++) {
            [self setUpPad:layout size:screens[i].size title:nil];
            _pad.separatePanel = screens[i].separate;
            [_pad layout];
            for (NSString *name in outer) {
                const CGRect r = [_pad frameOfControl:name];
                const BOOL left = CGRectGetMidX(r) < screens[i].size.width / 2;
                [_pad beginContact:@1 at:CGPointMake(left ? CGRectGetMinX(r) - 9 : CGRectGetMaxX(r) + 9, CGRectGetMidY(r))];
                [_pad publish];
                XCTAssertEqual(_buttons, outer[name].intValue, @"%@ on screen %zu", name, i);
                [_pad endContact:@1];
            }
            // every button still answers at its own centre
            for (NSString *name in @[@"Up", @"Right", @"Down", @"Left", @"L2", @"R2", @"L3", @"R3", @"Select", @"Start",
                                     @"Triangle", @"Cross", @"Square"]) {
                [self press:name contact:1];
                XCTAssertEqual(__builtin_popcount(_buttons), 1, @"%@ on screen %zu", name, i);
                [_pad endContact:@1];
            }
            for (NSString *name in @[@"LeftStick", @"RightStick"]) {
                const CGRect r = [_pad frameOfControl:name];
                for (int k = 0; k < 8; k++) {
                    const CGFloat a = k * M_PI / 4, d = 0.7 * r.size.width / 2;
                    [_pad beginContact:@1 at:CGPointMake(CGRectGetMidX(r) + d * cos(a), CGRectGetMidY(r) + d * sin(a))];
                    [_pad publish];
                    XCTAssertEqual(_buttons, 0, @"%@ on screen %zu", name, i);
                    [_pad endContact:@1];
                }
            }
        }
    }
}

- (void)testXboxControlsPressWhereTheyAreDrawn {
    [self setUpPad:RGPTouchLayoutXbox size:CGSizeMake(874, 402) title:nil];
    [self press:@"Up" contact:1];
    [self press:@"L3" contact:2];
    [self press:@"R3" contact:3];
    XCTAssertEqual(_buttons, RGPButtonUp | RGPButtonL3 | RGPButtonR3);
    [_pad resetTouches];
    // The left stick floats from any free spot on the left half.
    CGPoint home = mid([_pad frameOfControl:@"LeftStick"]);
    [_pad beginContact:@1 at:home];
    [_pad moveContact:@1 to:CGPointMake(home.x, home.y - 200)];
    CGPoint right = mid([_pad frameOfControl:@"RightStick"]);
    [_pad beginContact:@2 at:right];
    [_pad moveContact:@2 to:CGPointMake(right.x + 20, right.y)];
    [_pad publish];
    XCTAssertEqual(_buttons, 0);
    XCTAssertEqual(_axes[1], -INT16_MAX);
    XCTAssertGreaterThan(_axes[2], 0);
}

- (void)testRacingPedalsSteeringAndSlides {
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    const RGPRacingMap *map = RGPRacingMapForTitle(@"BLES00175");
    [self press:@"Gas" contact:1];
    XCTAssertEqual(_buttons, RGPRacingButton(map, RGPRacingControlGas));
    // Slide from gas to brake without lifting.
    [_pad moveContact:@1 to:mid([_pad frameOfControl:@"Brake"])];
    [_pad publish];
    XCTAssertEqual(_buttons, RGPRacingButton(map, RGPRacingControlBrake));
    [_pad endContact:@1];

    CGPoint wheel = mid([_pad frameOfControl:@"Steering"]);
    [_pad beginContact:@2 at:wheel];
    [_pad moveContact:@2 to:CGPointMake(wheel.x - 300, wheel.y - 80)];
    [_pad publish];
    XCTAssertEqual(_axes[0], -INT16_MAX);
    XCTAssertEqual(_axes[1], 0, @"steering ignores up and down");
    XCTAssertEqual(_axes[2], 0);
    XCTAssertEqual(_buttons, 0);
    [_pad moveContact:@2 to:CGPointMake(wheel.x - 300 + 136, wheel.y)];   // back across the centre
    [_pad publish];
    XCTAssertEqual(_axes[0], INT16_MAX);

    // A free spot on the right half does nothing.
    [_pad beginContact:@3 at:CGPointMake(560, 200)];
    [_pad publish];
    XCTAssertEqual(_buttons, 0);
    [self press:@"Start" contact:4];
    XCTAssertEqual(_buttons, RGPButtonStart);
    [_pad endContact:@4];
    [self press:@"Select" contact:5];
    XCTAssertEqual(_buttons, RGPButtonSelect);
}

- (void)testWheelTurnsAQuarterToFullLockAndSpringsBack {
    [self setRacing:RGPRacingSteeringKey to:@"wheel"];
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    CGRect wheel = [_pad frameOfControl:@"Steering"];
    CGPoint c = mid(wheel);
    CGFloat r = 0.8 * wheel.size.width / 2;
    [_pad beginContact:@1 at:CGPointMake(c.x, c.y - r)];          // top of the rim
    [_pad moveContact:@1 to:CGPointMake(c.x + r * M_SQRT1_2, c.y - r * M_SQRT1_2)];
    [_pad publish];
    XCTAssertEqualWithAccuracy(_axes[0], INT16_MAX / 2, 2, @"an eighth of a turn is half lock");
    [_pad moveContact:@1 to:CGPointMake(c.x + r, c.y)];
    [_pad moveContact:@1 to:CGPointMake(c.x, c.y + r)];           // past the lock
    [_pad publish];
    XCTAssertEqual(_axes[0], INT16_MAX);
    XCTAssertEqual(_buttons, 0);
    [_pad endContact:@1];
    [_pad publish];
    XCTAssertEqual(_axes[0], 0, @"the wheel springs back");
    // Turning the other way.
    [_pad beginContact:@2 at:CGPointMake(c.x, c.y - r)];
    [_pad moveContact:@2 to:CGPointMake(c.x - r, c.y)];
    [_pad publish];
    XCTAssertEqual(_axes[0], -INT16_MAX);
}

- (void)testArrowsSteerAndCancelOut {
    [self setRacing:RGPRacingSteeringKey to:@"arrows"];
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    [self press:@"Steer left" contact:1];
    XCTAssertEqual(_axes[0], -INT16_MAX);
    [self press:@"Steer right" contact:2];
    XCTAssertEqual(_axes[0], 0, @"both held: straight on");
    [_pad endContact:@1];
    [_pad publish];
    XCTAssertEqual(_axes[0], INT16_MAX);
    [_pad endContact:@2];
    // The touch area is taller than the drawn arrow.
    CGRect left = [_pad frameOfControl:@"Steer left"];
    [_pad beginContact:@3 at:CGPointMake(CGRectGetMidX(left), CGRectGetMinY(left) - 20)];
    [_pad publish];
    XCTAssertEqual(_axes[0], -INT16_MAX);
    // Slide across to the other arrow without lifting.
    [_pad moveContact:@3 to:mid([_pad frameOfControl:@"Steer right"])];
    [_pad publish];
    XCTAssertEqual(_axes[0], INT16_MAX);
    XCTAssertEqual(_buttons, 0);
}

- (void)testSliderSteersAlongItsTrack {
    [self setRacing:RGPRacingSteeringKey to:@"slider"];
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    CGRect track = [_pad frameOfControl:@"Steering"];
    XCTAssertGreaterThan(track.size.width, 3 * track.size.height);
    CGPoint c = mid(track);
    [_pad beginContact:@1 at:c];
    [_pad moveContact:@1 to:CGPointMake(c.x + track.size.width, c.y - 50)];
    [_pad publish];
    XCTAssertEqual(_axes[0], INT16_MAX);
    XCTAssertEqual(_axes[1], 0);
    [_pad endContact:@1];
    [_pad publish];
    XCTAssertEqual(_axes[0], 0);
}

- (void)testSteeringCanPressTheDPad {
    [self setRacing:RGPRacingSteerOutputKey to:@"dpad"];
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    CGPoint c = mid([_pad frameOfControl:@"Steering"]);
    [_pad beginContact:@1 at:c];
    [_pad moveContact:@1 to:CGPointMake(c.x - 200, c.y)];
    [_pad publish];
    XCTAssertEqual(_buttons, RGPButtonLeft);
    XCTAssertEqual(_axes[0], 0);
}

- (void)testRemappedGasPressesItsNewButton {
    [self setRacing:[RGPRacingButtonKey(RGPRacingControlGas) stringByAppendingString:@".BLES00175"] to:@"r1"];
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    [self press:@"Gas" contact:1];
    XCTAssertEqual(_buttons, RGPButtonR1);
}

- (void)testDigitalSteeringPressesTheDPad {
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"unknown game"];
    XCTAssertEqual(RGPRacingMapForTitle(@"unknown game")->steering, RGPSteeringDPad);
    CGPoint wheel = mid([_pad frameOfControl:@"Steering"]);
    [_pad beginContact:@1 at:wheel];
    [_pad moveContact:@1 to:CGPointMake(wheel.x + 10, wheel.y)];
    [_pad publish];
    XCTAssertEqual(_buttons, 0, @"a small nudge is the dead zone");
    [_pad moveContact:@1 to:CGPointMake(wheel.x + 60, wheel.y)];
    [_pad publish];
    XCTAssertEqual(_buttons, RGPButtonRight);
    XCTAssertEqual(_axes[0], 0);
    [_pad moveContact:@1 to:CGPointMake(wheel.x - 200, wheel.y)];
    [_pad publish];
    XCTAssertEqual(_buttons, RGPButtonLeft);
}

- (void)testPS1GasIsCross {
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"high-stakes"];
    [self press:@"Gas" contact:1];
    [self press:@"Brake" contact:2];
    XCTAssertEqual(_buttons, RGPButtonCross | RGPButtonSquare);
}

- (void)testNoSticksIgnoresFreeTouches {
    [self setUpPad:RGPTouchLayoutPlayStation size:CGSizeMake(874, 402) title:nil];
    _pad.sticks = NO;
    [_pad layout];
    [_pad beginContact:@1 at:CGPointMake(260, 220)];
    [_pad moveContact:@1 to:CGPointMake(320, 220)];
    [_pad publish];
    XCTAssertEqual(_axes[0], 0);
    XCTAssertEqual(_buttons, 0);
    [self press:@"Cross" contact:2];
    XCTAssertEqual(_buttons, RGPButtonCross);
}

static int bitOf(uint16_t mask) { return __builtin_ctz(mask); }

- (void)testPedalsPressHarderHigherUp {
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    const RGPRacingMap *map = RGPRacingMapForTitle(@"BLES00175");
    const int gas = bitOf(RGPRacingButton(map, RGPRacingControlGas));
    const int brake = bitOf(RGPRacingButton(map, RGPRacingControlBrake));
    uint8_t *seen = calloc(16, 1);
    _pad.onPressure = ^(const uint8_t *p) { memcpy(seen, p, 16); };
    const CGRect r = [_pad frameOfControl:@"Gas"];
    // A light touch at the bottom edge still presses the button.
    [_pad beginContact:@1 at:CGPointMake(CGRectGetMidX(r), CGRectGetMaxY(r) - 1)];
    [_pad publish];
    XCTAssertEqual(_buttons, RGPRacingButton(map, RGPRacingControlGas));
    XCTAssertGreaterThan(seen[gas], 0);
    XCTAssertLessThan(seen[gas], 40);
    // Sliding up presses harder; the top is full.
    [_pad moveContact:@1 to:mid(r)];
    [_pad publish];
    XCTAssertGreaterThan(seen[gas], 140);
    XCTAssertLessThan(seen[gas], 180);
    [_pad moveContact:@1 to:CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r) + 1)];
    [_pad publish];
    XCTAssertEqual(seen[gas], 255);
    // Sliding onto the brake: the brake follows the finger, the gas is released.
    const CGRect b = [_pad frameOfControl:@"Brake"];
    [_pad moveContact:@1 to:CGPointMake(CGRectGetMidX(b), CGRectGetMaxY(b) - 0.25 * b.size.height)];
    [_pad publish];
    XCTAssertEqual(seen[gas], 0);
    XCTAssertGreaterThan(seen[brake], 60);
    XCTAssertLessThan(seen[brake], 130);
    [_pad endContact:@1];
    [_pad publish];
    XCTAssertEqual(seen[brake], 0);
    // Other buttons are full presses.
    [self press:@"Menu" contact:2];
    uint8_t ps[16];
    seen[gas] = 77;
    RGPPlayStationPressure(seen, ps);
    XCTAssertEqual(ps[RGPRacingButton(map, RGPRacingControlGas) == RGPButtonR2 ? 9 : 8], 77);
    _pad.onPressure = nil;
    free(seen);
}

// The 10 % white layers that fill a pedal from the bottom.
- (NSArray<NSNumber *> *)pedalFillHeights {
    NSMutableArray *heights = [NSMutableArray array];
    for (CALayer *layer in _pad.layer.sublayers.firstObject.sublayers) {
        if (![layer isKindOfClass:CAShapeLayer.class] || layer.hidden) continue;
        CAShapeLayer *shape = (CAShapeLayer *)layer;
        if (!shape.fillColor || fabs(CGColorGetAlpha(shape.fillColor) - 0.1) > 0.001) continue;
        [heights addObject:@(shape.path ? CGPathGetPathBoundingBox(shape.path).size.height : 0)];
    }
    return heights;
}

- (void)testPedalFillShowsHowHardItIsPressed {
    [self setUpPad:RGPTouchLayoutRacing size:CGSizeMake(874, 402) title:@"BLES00175"];
    _pad.onPressure = ^(const uint8_t *p) {};
    const CGRect r = [_pad frameOfControl:@"Gas"];
    XCTAssertEqualObjects([self pedalFillHeights], (@[@0, @0]));
    [_pad beginContact:@1 at:mid(r)];
    [_pad publish];
    NSArray<NSNumber *> *h = [self pedalFillHeights];
    const CGFloat filled = MAX(h[0].doubleValue, h[1].doubleValue);
    XCTAssertGreaterThan(filled, 0.55 * r.size.height);
    XCTAssertLessThan(filled, 0.7 * r.size.height);
    [_pad endContact:@1];
    // A host without pressure gets full presses, so the pedal fills all the way.
    _pad.onPressure = nil;
    [_pad beginContact:@1 at:CGPointMake(CGRectGetMidX(r), CGRectGetMaxY(r) - 1)];
    [_pad publish];
    h = [self pedalFillHeights];
    XCTAssertEqualWithAccuracy(MAX(h[0].doubleValue, h[1].doubleValue), r.size.height, 0.5);
}

- (void)testSwitchingLayoutReleasesEverything {
    [self setUpPad:RGPTouchLayoutPlayStation size:CGSizeMake(874, 402) title:nil];
    [self press:@"Cross" contact:1];
    XCTAssertEqual(_buttons, RGPButtonCross);
    _pad.touchLayout = RGPTouchLayoutRacing;
    XCTAssertEqual(_buttons, 0);
    [_pad layout];
    XCTAssertFalse(CGRectIsNull([_pad frameOfControl:@"Gas"]));
}
@end
