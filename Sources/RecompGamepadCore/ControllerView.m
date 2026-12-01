// Based on the UIKit pad used by NFSPS3Recomp (inFAMOUSreborn, 7da6c1e).
#import "RecompGamepadCore.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <string.h>

#if TARGET_OS_OSX
#define PadColor NSColor
#else
#define PadColor UIColor
#endif

static CGPathRef oval(CGRect rect) { return CGPathCreateWithEllipseInRect(rect, NULL); }
static CGPathRef pill(CGRect rect) {
    CGFloat radius = rect.size.height / 2;
    return CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
}
static void assignPath(CAShapeLayer *layer, CGPathRef path) {
    layer.path = path;
    CGPathRelease(path);
}
static CGRect centered(CGPoint center, CGFloat w, CGFloat h) {
    return CGRectMake(center.x-w/2, center.y-h/2, w, h);
}

// One touch target. Layouts fill a list of these on every layout pass.
enum { SHAPE_ROUND, SHAPE_PILL, SHAPE_PEDAL };
enum { SLIDE_NONE, SLIDE_PAD, SLIDE_PEDALS };   // a held touch may slide to another slot in its group
typedef struct {
    CGRect rect;
    uint16_t mask;
    const char *label;    // NULL draws a D-pad arrow
    const char *name;     // frameOfControl: and buttonLabels key
    const char *speech;   // VoiceOver label when buttonLabels has none
    uint8_t shape, arrow, slide;   // arrow: direction index + 1
} Slot;
enum { MAX_SLOTS = 24 };
enum { ROLE_LSTICK = -2, ROLE_RSTICK = -1 };   /* >= 0: a slot index */
static const CGPoint kDirections[] = {{0, -1}, {1, 0}, {0, 1}, {-1, 0}};
static const char *const kArrowNames[] = {"Up", "Right", "Down", "Left"};
static const uint16_t kArrowMasks[] = {RGPButtonUp, RGPButtonRight, RGPButtonDown, RGPButtonLeft};
static const char *const kFaceLabels[] = {"△", "○", "✕", "□"};
static const char *const kFaceNames[] = {"Triangle", "Circle", "Cross", "Square"};
static const uint16_t kFaceMasks[] = {RGPButtonTriangle, RGPButtonCircle, RGPButtonCross, RGPButtonSquare};

#if TARGET_OS_OSX
@interface PadMenuElement : NSAccessibilityElement
@property(nonatomic,weak) RGPControllerView *pad;
@end
@implementation PadMenuElement
- (BOOL)accessibilityPerformPress {
    if (!self.pad.onMenu) return NO;
    self.pad.onMenu();
    return YES;
}
@end
#else
@interface PadAccessibilityButton : UIAccessibilityElement
@property(nonatomic,copy) void (^press)(void);
@end
@implementation PadAccessibilityButton
- (BOOL)accessibilityActivate { self.press(); return YES; }
@end
#endif

@implementation RGPControllerView {
    Slot          _slot[MAX_SLOTS];
    int           _count;
    CAShapeLayer* _shape[MAX_SLOTS];
    CAShapeLayer* _decor[MAX_SLOTS];  /* D-pad arrow or pedal grip */
    CATextLayer*  _text[MAX_SLOTS];
    CGRect        _previousSafe;
    CAShapeLayer* _stickBase[2];
    CAShapeLayer* _stickKnob[2];
    BOOL          _stickOn[2];
    BOOL          _steering;          /* racing: stick 0 is a horizontal steering bar */
    CGPoint       _stickOrigin[2];
    CGPoint       _stickPos[2];
    CGPoint       _stickHome[2];
    CGFloat       _stickRadius;
    const RGPRacingMap *_map;
    NSMapTable*   _roles;            /* UITouch -> NSNumber role */
    uint32_t      _shown;            /* slots drawn pressed */
    uint32_t      _accessibilitySlots;
    CGRect        _menuRect;
    CAShapeLayer* _menuShape;
    CATextLayer*  _menuText;
#if TARGET_OS_OSX
    PadMenuElement *_accessibleMenu;
#endif
}

- (instancetype)initWithFrame:(CGRect)frame
{
    if (!(self = [super initWithFrame:frame])) return nil;
#if TARGET_OS_OSX
    self.wantsLayer = YES;
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityGroupRole;
    _accessibleMenu = [PadMenuElement accessibilityElementWithRole:NSAccessibilityButtonRole
                                                            frame:NSZeroRect label:@"Menu" parent:self];
    _accessibleMenu.pad = self;
    self.accessibilityChildren = @[_accessibleMenu];
    CGFloat scale = NSScreen.mainScreen.backingScaleFactor;
#else
    CGFloat scale = UIScreen.mainScreen.scale;
    self.multipleTouchEnabled = YES;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.isAccessibilityElement = NO;
#endif
    _sticks = YES;
    _map = RGPRacingMapForTitle(nil);
    _roles = [NSMapTable strongToStrongObjectsMapTable];
    for (int i = 0; i < MAX_SLOTS; i++) {
        _shape[i] = [CAShapeLayer layer];
        _shape[i].fillColor = [PadColor colorWithWhite:1 alpha:0.18].CGColor;
        _shape[i].strokeColor = [PadColor colorWithWhite:1 alpha:0.45].CGColor;
        _shape[i].lineWidth = 1.5;
        [self.layer addSublayer:_shape[i]];
        _decor[i] = [CAShapeLayer layer];
        _decor[i].fillColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
        [self.layer addSublayer:_decor[i]];
        _text[i] = [CATextLayer layer];
        _text[i].alignmentMode = kCAAlignmentCenter;
        _text[i].foregroundColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
        _text[i].contentsScale = scale;
        [self.layer addSublayer:_text[i]];
    }
    for (int s = 0; s < 2; s++) {
        _stickBase[s] = [CAShapeLayer layer];
        _stickBase[s].fillColor = [PadColor colorWithWhite:1 alpha:0.08].CGColor;
        _stickBase[s].strokeColor = [PadColor colorWithWhite:1 alpha:0.35].CGColor;
        _stickBase[s].lineWidth = 1.5;
        [self.layer addSublayer:_stickBase[s]];
        _stickKnob[s] = [CAShapeLayer layer];
        _stickKnob[s].fillColor = [PadColor colorWithWhite:1 alpha:0.30].CGColor;
        [self.layer addSublayer:_stickKnob[s]];
    }
    _menuShape = [CAShapeLayer layer];
    _menuShape.fillColor = [PadColor colorWithWhite:1 alpha:0.18].CGColor;
    _menuShape.strokeColor = [PadColor colorWithWhite:1 alpha:0.45].CGColor;
    _menuShape.lineWidth = 1.5;
    [self.layer addSublayer:_menuShape];
    _menuText = [CATextLayer layer];
    _menuText.string = @"MENU";
    _menuText.alignmentMode = kCAAlignmentCenter;
    _menuText.foregroundColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
    _menuText.contentsScale = scale;
    [self.layer addSublayer:_menuText];
    return self;
}

#pragma mark - Slots

- (int)add:(CGRect)rect mask:(uint16_t)mask label:(const char *)label name:(const char *)name
     shape:(int)shape slide:(int)slide
{
    if (_count >= MAX_SLOTS) return -1;
    _slot[_count] = (Slot){ rect, mask, label, name, name, (uint8_t)shape, 0, (uint8_t)slide };
    return _count++;
}

- (void)addFace:(CGPoint)c step:(CGFloat)step size:(CGFloat)size {
    for (int i = 0; i < 4; i++)
        [self add:centered(CGPointMake(c.x + kDirections[i].x * step, c.y + kDirections[i].y * step), size, size)
             mask:kFaceMasks[i] label:kFaceLabels[i] name:kFaceNames[i] shape:SHAPE_ROUND slide:SLIDE_PAD];
}

- (void)addDPad:(CGPoint)c step:(CGFloat)step size:(CGFloat)size {
    for (int i = 0; i < 4; i++) {
        int s = [self add:centered(CGPointMake(c.x + kDirections[i].x * step, c.y + kDirections[i].y * step), size, size)
                     mask:kArrowMasks[i] label:NULL name:kArrowNames[i] shape:SHAPE_ROUND slide:SLIDE_PAD];
        if (s >= 0) _slot[s].arrow = (uint8_t)(i + 1);
    }
}

static const char *const kRacingNames[RGPRacingControlCount] = {
    "Gas", "Brake", "Handbrake", "Nitro", "Camera", "Look back", "Gear up", "Gear down", "Extra", "Pause",
    "Accept", "Back",
};

// A racing control, if this game has it. Returns the slot or -1.
- (int)addRacing:(RGPRacingControl)control rect:(CGRect)rect shape:(int)shape slide:(int)slide {
    uint16_t mask = RGPRacingButton(_map, control);
    if (!mask) return -1;
    int s = [self add:rect mask:mask label:RGPRacingControlLabel(_map, control).UTF8String
                 name:kRacingNames[control] shape:shape slide:slide];
    if (s >= 0 && control == RGPRacingControlExtra && _map->extraLabel) _slot[s].speech = _map->extraLabel;
    return s;
}

#pragma mark - Layout

#if TARGET_OS_OSX
- (BOOL)isFlipped { return YES; }
- (void)layout {
    [super layout];
#else
- (void)layoutSubviews {
    [super layoutSubviews];
#endif
    // SwiftUI gives the overlay the full game surface. Use the actual window
    // safe area for the button margins, including the landscape camera cutout.
    CGRect safe = self.bounds;
#if !TARGET_OS_OSX
    if (self.window) {
        safe = CGRectIntersection(self.bounds, [self convertRect:self.window.safeAreaLayoutGuide.layoutFrame fromView:self.window]);
        if (CGRectIsEmpty(safe)) safe = self.bounds;
    }
#endif
    _count = 0;
    _steering = _touchLayout == RGPTouchLayoutRacing;
    _stickOn[0] = _steering || _sticks;
    _stickOn[1] = !_steering && _sticks;
    if (self.separatePanel) {
        if (_steering) [self layoutRacingPanel:safe];
        else [self layoutSeparatePanel:safe];
    } else {
        if (_steering) [self layoutRacingOverlay:safe];
        else [self layoutOverlay:safe];
    }
    if (!CGRectEqualToRect(_previousSafe, safe)) {
        _previousSafe = safe;
        [self resetTouches];
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < MAX_SLOTS; i++) {
        const BOOL used = i < _count;
        _shape[i].hidden = !used || _menuOnly;
        _decor[i].hidden = !used || _menuOnly || !(_slot[i].arrow || _slot[i].shape == SHAPE_PEDAL);
        _text[i].hidden = !used || _menuOnly || !_slot[i].label;
        if (!used) continue;
        const Slot *slot = &_slot[i];
        const CGRect r = slot->rect;
        if (slot->shape == SHAPE_PEDAL) {
            const CGFloat corner = r.size.width * 0.18;
            assignPath(_shape[i], CGPathCreateWithRoundedRect(r, corner, corner, NULL));
            // Grip ribs across the lower part of the pedal.
            CGMutablePathRef ribs = CGPathCreateMutable();
            const CGFloat rw = r.size.width * 0.56, rh = MAX(2, r.size.height * 0.025);
            for (int k = 0; k < 3; k++) {
                const CGFloat y = CGRectGetMaxY(r) - r.size.height * (0.14 + 0.09 * k);
                CGPathAddRoundedRect(ribs, NULL, CGRectMake(CGRectGetMidX(r) - rw / 2, y - rh / 2, rw, rh), rh / 2, rh / 2);
            }
            assignPath(_decor[i], ribs);
        } else {
            assignPath(_shape[i], slot->shape == SHAPE_ROUND ? oval(r) : pill(r));
        }
        if (slot->arrow) {
            CGPoint d = kDirections[slot->arrow - 1];
            CGFloat x = CGRectGetMidX(r), y = CGRectGetMidY(r), a = r.size.width * 0.22;
            CGMutablePathRef path = CGPathCreateMutable();
            CGPathMoveToPoint(path, NULL, x+a*d.x, y+a*d.y);
            CGPathAddLineToPoint(path, NULL, x-a*(0.65*d.x+d.y), y+a*(d.x-0.65*d.y));
            CGPathAddLineToPoint(path, NULL, x+a*(d.y-0.65*d.x), y-a*(d.x+0.65*d.y));
            CGPathCloseSubpath(path);
            assignPath(_decor[i], path);
            continue;
        }
        NSString *label = [NSString stringWithUTF8String:slot->label];
        CGFloat fs = slot->shape == SHAPE_ROUND ? r.size.height * 0.45 : r.size.height * 0.42;
        if (slot->shape == SHAPE_PEDAL) fs = r.size.width * 0.27;
        // Longer racing labels shrink to fit; the PlayStation labels already do.
        // A circle is narrower than its box away from the middle, so round
        // buttons get less of their width.
        const CGFloat fit = slot->shape == SHAPE_ROUND ? 0.68 : 0.86;
        fs = fmin(fs, r.size.width * fit / (0.62 * MAX(1, (CGFloat)label.length)));
        CGFloat y = r.origin.y + (r.size.height - fs * 1.2) / 2;
        if (slot->shape == SHAPE_PEDAL) y = r.origin.y + r.size.height * 0.2;
        _text[i].string = label;
        _text[i].fontSize = fs;
        _text[i].frame = CGRectMake(r.origin.x, y, r.size.width, fs * 1.25);
    }
    assignPath(_menuShape, pill(_menuRect));
    const CGFloat mfs = _menuRect.size.height * 0.42;
    _menuText.fontSize = mfs;
    _menuText.frame = CGRectMake(_menuRect.origin.x, _menuRect.origin.y + (_menuRect.size.height - mfs * 1.2) / 2,
                                 _menuRect.size.width, mfs * 1.25);
    for (int s = 0; s < 2; s++) _stickBase[s].hidden = _stickKnob[s].hidden = _menuOnly || !_stickOn[s];
    [CATransaction commit];
    for (int s = 0; s < 2; s++)
        if (![self stickHeld:s]) { _stickOrigin[s] = _stickPos[s] = _stickHome[s]; }
    [self redraw];
#if TARGET_OS_OSX
    _accessibleMenu.accessibilityFrame = [self.window convertRectToScreen:[self convertRect:_menuRect toView:nil]];
#else
    [self updateAccessibility];
#endif
}

// Landscape: the controls overlay the game. PlayStation puts the D-pad above
// the left stick; Xbox-style swaps them and moves the right stick in under the
// face buttons. Face buttons, shoulders and the middle row do not move.
- (void)layoutOverlay:(CGRect)safe {
    const CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    const CGFloat u = fmin(CGRectGetWidth(safe) / 12.5, fmax(40.0, fmin(W, H) * 0.085));   /* face button size */
    const CGFloat L = CGRectGetMinX(safe) + 0.3 * u, R = CGRectGetMaxX(safe) - 0.3 * u;
    const CGFloat T = CGRectGetMinY(safe) + 0.3 * u, B = CGRectGetMaxY(safe) - 0.3 * u;
    const BOOL xbox = _touchLayout == RGPTouchLayoutXbox;

    /* face buttons: a diamond in the bottom right */
    const CGPoint fc = CGPointMake(R - 1.9 * u, B - 1.9 * u);
    [self addFace:fc step:1.15 * u size:u];

    const CGFloat du = 0.8 * u;
    _stickRadius = 1.25 * u;
    const CGPoint upper = CGPointMake(L + 1.6 * u, T + 1.4 * u + 1.5 * du);   /* under the shoulders */
    CGPoint dc;
    if (xbox) {
        _stickHome[0] = CGPointMake(L + 1.65 * u, upper.y);
        dc = CGPointMake(L + 3.4 * u, B - 1.5 * du);
        _stickHome[1] = CGPointMake(fc.x - 3.0 * u, B - _stickRadius);
    } else {
        dc = upper;
        _stickHome[0] = CGPointMake(L + 1.9 * u + _stickRadius * 0.6, B - _stickRadius - 0.2 * u);
        _stickHome[1] = CGPointMake(fc.x - 3.6 * u, B - _stickRadius - 0.2 * u);
    }
    [self addDPad:dc step:du size:du];

    /* shoulders */
    const CGFloat sw = 1.7 * u, sh = 0.75 * u;
    [self add:CGRectMake(L, T, sw, sh) mask:RGPButtonL1 label:"L1" name:"L1" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectMake(L + sw + 0.3 * u, T, sw, sh) mask:RGPButtonL2 label:"L2" name:"L2" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectMake(R - sw, T, sw, sh) mask:RGPButtonR1 label:"R1" name:"R1" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectMake(R - 2 * sw - 0.3 * u, T, sw, sh) mask:RGPButtonR2 label:"R2" name:"R2" shape:SHAPE_PILL slide:SLIDE_NONE];

    /* SELECT / START */
    const CGFloat pw = 1.6 * u, ph = 0.55 * u;
    [self add:CGRectMake(W / 2 - pw - 0.25 * u, T, pw, ph) mask:RGPButtonSelect label:"SELECT" name:"Select" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectMake(W / 2 + 0.25 * u, T, pw, ph) mask:RGPButtonStart label:"START" name:"Start" shape:SHAPE_PILL slide:SLIDE_NONE];
    /* MENU: centred under them */
    _menuRect = CGRectMake(W / 2 - 0.6 * u, T + ph + 0.3 * u, 1.2 * u, 0.5 * u);

    /* L3 / R3: small, beside the stick homes */
    if (!_sticks) return;
    const CGFloat su = 0.6 * u;
    const CGRect l3 = xbox ? centered(CGPointMake(_stickHome[0].x + _stickRadius + 0.2 * u + su / 2, _stickHome[0].y), su, su)
                           : CGRectMake(_stickHome[0].x + _stickRadius + 0.2 * u, B - su, su, su);
    [self add:l3 mask:RGPButtonL3 label:"L3" name:"L3" shape:SHAPE_ROUND slide:SLIDE_NONE];
    [self add:CGRectMake(_stickHome[1].x - _stickRadius - 0.2 * u - su, B - su, su, su)
         mask:RGPButtonR3 label:"R3" name:"R3" shape:SHAPE_ROUND slide:SLIDE_NONE];
}

// A dedicated controller has room for aligned D-pad and face-button diamonds
// and a lower row of sticks. All coordinates use the panel's own safe area.
- (void)layoutSeparatePanel:(CGRect)safe {
    CGFloat w = CGRectGetWidth(safe), h = CGRectGetHeight(safe);
    CGFloat u = MIN(60, MIN(w/8.9, h/6.1));
    CGFloat left = CGRectGetMinX(safe), top = CGRectGetMinY(safe), middle = CGRectGetMidX(safe);
    CGFloat inset = MIN(18, u*0.25), sw = u*1.36, sh = u*0.78;
    CGFloat right = CGRectGetMaxX(safe), bottom = CGRectGetMaxY(safe);
    const BOOL xbox = _touchLayout == RGPTouchLayoutXbox;
    CGFloat y = top+h*0.45;
    CGFloat xLeft = left+w*0.235, xRight = right-w*0.235, step = u*0.99;
    _stickRadius = u*0.92;
    CGFloat sy = bottom-_stickRadius-inset;

    [self addFace:CGPointMake(xRight, y) step:step size:u];
    CGPoint dc;
    if (xbox) {
        /* left stick where the D-pad was; D-pad and right stick on the lower row, inside the sticks */
        CGFloat low = bottom-inset-step-u/2;
        dc = CGPointMake(xLeft+0.3*(middle-xLeft), low);
        _stickHome[0] = CGPointMake(xLeft, y);
        _stickHome[1] = CGPointMake(xRight-0.3*(xRight-middle), low);
    } else {
        dc = CGPointMake(xLeft, y);
        _stickHome[0] = CGPointMake(xLeft, sy);
        _stickHome[1] = CGPointMake(xRight, sy);
    }
    [self addDPad:dc step:step size:u];

    CGRect l1 = CGRectMake(left+inset, top+inset, sw, sh), r1 = CGRectMake(right-inset-sw, top+inset, sw, sh);
    [self add:l1 mask:RGPButtonL1 label:"L1" name:"L1" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectOffset(l1, sw+0.16*u, 0) mask:RGPButtonL2 label:"L2" name:"L2" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:r1 mask:RGPButtonR1 label:"R1" name:"R1" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectOffset(r1, -sw-0.16*u, 0) mask:RGPButtonR2 label:"R2" name:"R2" shape:SHAPE_PILL slide:SLIDE_NONE];
    _menuRect = centered(CGPointMake(middle, top+inset+sh/2), 1.40*u, 0.65*u);

    CGFloat cy = top+inset+sh+0.55*u;
    [self add:centered(CGPointMake(middle-0.87*u,cy), 1.55*u, 0.64*u) mask:RGPButtonSelect label:"SELECT" name:"Select" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:centered(CGPointMake(middle+0.87*u,cy), 1.55*u, 0.64*u) mask:RGPButtonStart label:"START" name:"Start" shape:SHAPE_PILL slide:SLIDE_NONE];
    if (!_sticks) return;
    CGPoint l3 = xbox ? CGPointMake(_stickHome[0].x+1.52*u, _stickHome[0].y) : CGPointMake(xLeft+1.52*u, sy);
    CGPoint r3 = xbox ? CGPointMake(_stickHome[1].x+1.52*u, _stickHome[1].y) : CGPointMake(xRight-1.52*u, sy);
    [self add:centered(l3, 0.70*u, 0.70*u) mask:RGPButtonL3 label:"L3" name:"L3" shape:SHAPE_ROUND slide:SLIDE_NONE];
    [self add:centered(r3, 0.70*u, 0.70*u) mask:RGPButtonR3 label:"R3" name:"R3" shape:SHAPE_ROUND slide:SLIDE_NONE];
}

// Racing, landscape: steering bar bottom left, pedals bottom right, the
// game's extra controls along the top and above the pedals, and a small D-pad
// with accept and back for menus.
- (void)layoutRacingOverlay:(CGRect)safe {
    const CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    const CGFloat u = fmin(CGRectGetWidth(safe) / 12.5, fmax(40.0, fmin(W, H) * 0.085));
    const CGFloat L = CGRectGetMinX(safe) + 0.3 * u, R = CGRectGetMaxX(safe) - 0.3 * u;
    const CGFloat T = CGRectGetMinY(safe) + 0.3 * u, B = CGRectGetMaxY(safe) - 0.3 * u;

    const CGRect gas = CGRectMake(R - 1.7 * u, B - 3.0 * u, 1.7 * u, 3.0 * u);
    const CGRect brake = CGRectMake(CGRectGetMinX(gas) - 0.35 * u - 1.7 * u, B - 2.2 * u, 1.7 * u, 2.2 * u);
    [self addRacing:RGPRacingControlGas rect:gas shape:SHAPE_PEDAL slide:SLIDE_PEDALS];
    [self addRacing:RGPRacingControlBrake rect:brake shape:SHAPE_PEDAL slide:SLIDE_PEDALS];
    const CGFloat bu = 1.2 * u;
    [self addRacing:RGPRacingControlNitro rect:centered(CGPointMake(CGRectGetMidX(gas), CGRectGetMinY(gas) - 0.3 * u - bu / 2), bu, bu)
              shape:SHAPE_ROUND slide:SLIDE_PEDALS];
    [self addRacing:RGPRacingControlHandbrake rect:centered(CGPointMake(CGRectGetMidX(brake), CGRectGetMinY(brake) - 0.3 * u - bu / 2), bu, bu)
              shape:SHAPE_ROUND slide:SLIDE_PEDALS];
    [self addRacing:RGPRacingControlExtra rect:centered(CGPointMake(CGRectGetMinX(brake) - 0.95 * u, B - 1.9 * u), u, u)
              shape:SHAPE_ROUND slide:SLIDE_NONE];

    /* top row: camera and look back on the left, gears on the right */
    const CGFloat sw = 1.7 * u, sh = 0.75 * u;
    [self addRacing:RGPRacingControlCamera rect:CGRectMake(L, T, sw, sh) shape:SHAPE_PILL slide:SLIDE_NONE];
    [self addRacing:RGPRacingControlLookBack rect:CGRectMake(L + sw + 0.3 * u, T, sw, sh) shape:SHAPE_PILL slide:SLIDE_NONE];
    [self addRacing:RGPRacingControlGearDown rect:CGRectMake(R - 2 * sw - 0.3 * u, T, sw, sh) shape:SHAPE_PILL slide:SLIDE_NONE];
    [self addRacing:RGPRacingControlGearUp rect:CGRectMake(R - sw, T, sw, sh) shape:SHAPE_PILL slide:SLIDE_NONE];
    const CGFloat ph = 0.55 * u;
    [self addRacing:RGPRacingControlPause rect:CGRectMake(W / 2 - 0.8 * u, T, 1.6 * u, ph) shape:SHAPE_PILL slide:SLIDE_NONE];
    _menuRect = CGRectMake(W / 2 - 0.6 * u, T + ph + 0.3 * u, 1.2 * u, 0.5 * u);

    /* menus: a small D-pad with accept and back */
    const CGFloat du = 0.6 * u;
    const CGPoint dc = CGPointMake(L + 0.3 * u + 1.5 * du, T + sh + 0.4 * u + 1.5 * du);
    [self addDPad:dc step:du size:du];
    [self addRacing:RGPRacingControlAccept rect:centered(CGPointMake(dc.x + 2.3 * u, dc.y + 0.5 * u), 0.75 * u, 0.75 * u)
              shape:SHAPE_ROUND slide:SLIDE_PAD];
    [self addRacing:RGPRacingControlBack rect:centered(CGPointMake(dc.x + 3.2 * u, dc.y - 0.35 * u), 0.75 * u, 0.75 * u)
              shape:SHAPE_ROUND slide:SLIDE_PAD];

    _stickRadius = 1.7 * u;
    _stickHome[0] = CGPointMake(L + _stickRadius + 0.6 * u, B - 0.7 * u);
    _stickHome[1] = _stickHome[0];
}

// Racing on a separate controller panel (portrait or a folded display).
- (void)layoutRacingPanel:(CGRect)safe {
    CGFloat w = CGRectGetWidth(safe), h = CGRectGetHeight(safe);
    CGFloat u = MIN(60, MIN(w/8.9, h/6.1));
    CGFloat left = CGRectGetMinX(safe), top = CGRectGetMinY(safe), middle = CGRectGetMidX(safe);
    CGFloat right = CGRectGetMaxX(safe), bottom = CGRectGetMaxY(safe);
    CGFloat inset = MIN(18, u*0.25), sw = u*1.36, sh = u*0.78;
    CGFloat xRight = right-w*0.235;

    CGRect gas = CGRectMake(right-inset-1.5*u, bottom-inset-2.8*u, 1.5*u, 2.8*u);
    CGRect brake = CGRectMake(CGRectGetMinX(gas)-0.3*u-1.5*u, bottom-inset-2.0*u, 1.5*u, 2.0*u);
    [self addRacing:RGPRacingControlGas rect:gas shape:SHAPE_PEDAL slide:SLIDE_PEDALS];
    [self addRacing:RGPRacingControlBrake rect:brake shape:SHAPE_PEDAL slide:SLIDE_PEDALS];
    CGFloat bu = 1.1*u;
    [self addRacing:RGPRacingControlNitro rect:centered(CGPointMake(CGRectGetMidX(gas), CGRectGetMinY(gas)-0.25*u-bu/2), bu, bu)
              shape:SHAPE_ROUND slide:SLIDE_PEDALS];
    [self addRacing:RGPRacingControlHandbrake rect:centered(CGPointMake(CGRectGetMidX(brake), CGRectGetMinY(brake)-0.25*u-bu/2), bu, bu)
              shape:SHAPE_ROUND slide:SLIDE_PEDALS];
    CGFloat my = top+h*0.36;
    [self addRacing:RGPRacingControlExtra rect:centered(CGPointMake(xRight-0.6*u, my), 0.95*u, 0.95*u)
              shape:SHAPE_ROUND slide:SLIDE_NONE];

    CGRect cam = CGRectMake(left+inset, top+inset, sw, sh), up = CGRectMake(right-inset-sw, top+inset, sw, sh);
    [self addRacing:RGPRacingControlCamera rect:cam shape:SHAPE_PILL slide:SLIDE_NONE];
    [self addRacing:RGPRacingControlLookBack rect:CGRectOffset(cam, sw+0.16*u, 0) shape:SHAPE_PILL slide:SLIDE_NONE];
    [self addRacing:RGPRacingControlGearDown rect:CGRectOffset(up, -sw-0.16*u, 0) shape:SHAPE_PILL slide:SLIDE_NONE];
    [self addRacing:RGPRacingControlGearUp rect:up shape:SHAPE_PILL slide:SLIDE_NONE];
    _menuRect = centered(CGPointMake(middle, top+inset+sh/2), 1.40*u, 0.65*u);
    [self addRacing:RGPRacingControlPause rect:centered(CGPointMake(middle, top+inset+sh+0.55*u), 1.55*u, 0.64*u)
              shape:SHAPE_PILL slide:SLIDE_NONE];

    CGFloat du = 0.8*u;
    CGPoint dc = CGPointMake(left+inset+1.5*du, my);
    [self addDPad:dc step:du size:du];
    [self addRacing:RGPRacingControlAccept rect:centered(CGPointMake(dc.x+2.1*u, dc.y+0.45*u), du, du)
              shape:SHAPE_ROUND slide:SLIDE_PAD];
    [self addRacing:RGPRacingControlBack rect:centered(CGPointMake(dc.x+2.9*u, dc.y-0.45*u), du, du)
              shape:SHAPE_ROUND slide:SLIDE_PAD];

    _stickRadius = 1.6*u;
    _stickHome[0] = CGPointMake(left+inset+_stickRadius+0.5*u, bottom-inset-0.6*u);
    _stickHome[1] = _stickHome[0];
}

- (void)relayout {
    [self resetTouches];
#if TARGET_OS_OSX
    self.needsLayout = YES;
#else
    [self setNeedsLayout];
#endif
}

- (void)setSeparatePanel:(BOOL)separatePanel {
    if (_separatePanel == separatePanel) return;
    _separatePanel = separatePanel;
    [self relayout];
}

- (void)setTouchLayout:(RGPTouchLayout)layout {
    _followsSavedLayout = NO;
    [self showLayout:layout];
}

- (void)showLayout:(RGPTouchLayout)layout {
    if (layout < 0 || layout >= RGPTouchLayoutCount) layout = RGPTouchLayoutPlayStation;
    if (_touchLayout == layout) return;
    _touchLayout = layout;
    [self relayout];
}

- (void)followSavedLayoutForTitle:(NSString *)title {
    self.titleID = title;
    if (!_followsSavedLayout) {
        _followsSavedLayout = YES;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(savedLayoutChanged)
                                                   name:RGPTouchLayoutDidChangeNotification object:nil];
    }
    [self showLayout:RGPTouchLayoutForTitle(title)];
}

- (void)savedLayoutChanged {
    if (!NSThread.isMainThread) {
        __weak RGPControllerView *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf savedLayoutChanged]; });
        return;
    }
    if (_followsSavedLayout) [self showLayout:RGPTouchLayoutForTitle(_titleID)];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self name:RGPTouchLayoutDidChangeNotification object:nil];
}

- (void)setSticks:(BOOL)sticks {
    if (_sticks == sticks) return;
    _sticks = sticks;
    [self relayout];
}

- (void)setTitleID:(NSString *)titleID {
    if (titleID == _titleID || [titleID isEqualToString:_titleID]) return;
    _titleID = [titleID copy];
    _map = RGPRacingMapForTitle(_titleID);
    [self relayout];
}

- (CGRect)frameOfControl:(NSString *)name {
#if TARGET_OS_OSX
    [self layoutSubtreeIfNeeded];
#else
    [self layoutIfNeeded];
#endif
    if ([name isEqualToString:@"Menu"]) return _menuRect;
    const CGFloat r = _stickRadius;
    if ([name isEqualToString:@"Steering"])
        return _steering ? CGRectMake(_stickHome[0].x - r * 1.32, _stickHome[0].y - r * 0.32, r * 2.64, r * 0.64) : CGRectNull;
    for (int s = 0; s < 2; s++)
        if (!_steering && _stickOn[s] && [name isEqualToString:s ? @"RightStick" : @"LeftStick"])
            return CGRectMake(_stickHome[s].x - r, _stickHome[s].y - r, 2 * r, 2 * r);
    const char *key = name.UTF8String;
    for (int i = 0; i < _count; i++)
        if (!strcmp(_slot[i].name, key)) return _slot[i].rect;
    return CGRectNull;
}

#pragma mark - Touches

- (BOOL)stickHeld:(int)s
{
    for (id t in _roles) if ([[_roles objectForKey:t] intValue] == (s ? ROLE_RSTICK : ROLE_LSTICK)) return YES;
    return NO;
}

- (int)buttonAt:(CGPoint)p
{
    int best = -1; CGFloat bestd = 1e9;
    for (int i = 0; i < _count; i++) {
        const CGRect r = CGRectInset(_slot[i].rect, -0.18 * _slot[i].rect.size.width, -0.18 * _slot[i].rect.size.height);
        if (!CGRectContainsPoint(r, p)) continue;
        const CGFloat dx = p.x - CGRectGetMidX(r), dy = p.y - CGRectGetMidY(r), d = dx * dx + dy * dy;
        if (d < bestd) { bestd = d; best = i; }
    }
    return best;
}

- (void)beginContact:(id)contact at:(CGPoint)p {
    if (CGRectContainsPoint(CGRectInset(_menuRect, -0.15 * _menuRect.size.width, -0.3 * _menuRect.size.height), p)) {
        [self resetTouches];
        if (self.onMenu) self.onMenu();
        return;
    }
    if (self.menuOnly) return;
    int role = [self buttonAt:p];
    if (role < 0) {
        int stick = p.x < CGRectGetMidX(self.bounds) ? 0 : 1;
        if (!_stickOn[stick] || (_steering && stick) || [self stickHeld:stick]) return;
        role = stick ? ROLE_RSTICK : ROLE_LSTICK;
        _stickOrigin[stick] = _stickPos[stick] = p;
    }
    [_roles setObject:@(role) forKey:contact];
}

- (void)moveContact:(id)contact to:(CGPoint)p {
    NSNumber *role = [_roles objectForKey:contact];
    if (!role) return;
    const int held = role.intValue;
    if (held < 0) {
        const int stick = held == ROLE_RSTICK;
        _stickPos[stick] = _steering ? CGPointMake(p.x, _stickOrigin[stick].y) : p;
    } else if (_slot[held].slide != SLIDE_NONE) {
        int button = [self buttonAt:p];
        if (button >= 0 && _slot[button].slide == _slot[held].slide) [_roles setObject:@(button) forKey:contact];
    }
}

- (void)endContact:(id)contact {
    NSNumber *role = [_roles objectForKey:contact];
    if (role && role.intValue < 0) {
        int stick = role.intValue == ROLE_RSTICK;
        _stickOrigin[stick] = _stickPos[stick] = _stickHome[stick];
    }
    [_roles removeObjectForKey:contact];
}

#if TARGET_OS_OSX
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)e { [self beginContact:@0 at:[self convertPoint:e.locationInWindow fromView:nil]]; [self publish]; }
- (void)mouseDragged:(NSEvent *)e { [self moveContact:@0 to:[self convertPoint:e.locationInWindow fromView:nil]]; [self publish]; }
- (void)mouseUp:(NSEvent *)e { [self endContact:@0]; [self publish]; }
#else
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) [self beginContact:touch at:[touch locationInView:self]];
    [self publish];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) [self moveContact:touch to:[touch locationInView:self]];
    [self publish];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) [self endContact:touch];
    [self publish];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self touchesEnded:touches withEvent:event]; }
#endif

static int16_t stick_axis(CGFloat delta, CGFloat radius) {
    return radius > 0 ? (int16_t)lround(fmin(1., fmax(-1., delta/radius)) * INT16_MAX) : 0;
}

- (void)publish
{
    uint32_t pressed = _accessibilitySlots;
    for (id t in _roles) {
        const int role = [[_roles objectForKey:t] intValue];
        if (role >= 0 && role < _count) pressed |= 1u << role;
    }
    unsigned btn = 0;
    for (int i = 0; i < _count; i++) if (pressed & (1u << i)) btn |= _slot[i].mask;
    int16_t ax[4];
    for (int s = 0; s < 2; s++) {
        CGFloat dx = _stickPos[s].x - _stickOrigin[s].x, dy = _stickPos[s].y - _stickOrigin[s].y;
        const CGFloat len = sqrt(dx * dx + dy * dy);
        if (len > _stickRadius) {   /* drag the origin along: the stick never sticks at the edge */
            _stickOrigin[s].x = _stickPos[s].x - dx * _stickRadius / len;
            _stickOrigin[s].y = _stickPos[s].y - dy * _stickRadius / len;
            dx = _stickPos[s].x - _stickOrigin[s].x; dy = _stickPos[s].y - _stickOrigin[s].y;
        }
        ax[s * 2]     = stick_axis(dx, _stickRadius);
        ax[s * 2 + 1] = stick_axis(dy, _stickRadius);
    }
    if (_steering) {
        ax[1] = ax[2] = ax[3] = 0;
        if (_map->steering == RGPSteeringDPad) {   /* a third of the way over presses the D-pad */
            if (ax[0] <= -INT16_MAX / 3) btn |= RGPButtonLeft;
            if (ax[0] >= INT16_MAX / 3) btn |= RGPButtonRight;
            ax[0] = 0;
        }
    }
    if (self.onInput) self.onInput((uint16_t)btn, ax[0], ax[1], ax[2], ax[3]);
    _shown = pressed;
    [self redraw];
}

- (void)redraw
{
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < _count; i++)
        _shape[i].fillColor = [PadColor colorWithWhite:1 alpha:(_shown & (1u << i)) ? 0.55 : 0.18].CGColor;
    for (int s = 0; s < 2; s++) {
        const CGPoint o = _stickOrigin[s], k = _stickPos[s];
        const CGFloat r = _stickRadius;
        if (_steering && s == 0) {   /* a horizontal bar with a round grip */
            const CGFloat kr = r * 0.32;
            assignPath(_stickBase[s], pill(CGRectMake(o.x - r - kr, o.y - kr, 2 * (r + kr), 2 * kr)));
            assignPath(_stickKnob[s], oval(CGRectMake(k.x - kr, k.y - kr, 2 * kr, 2 * kr)));
            continue;
        }
        const CGFloat kr = r * 0.45;
        assignPath(_stickBase[s], oval(CGRectMake(o.x - r, o.y - r, 2 * r, 2 * r)));
        assignPath(_stickKnob[s], oval(CGRectMake(k.x - kr, k.y - kr, 2 * kr, 2 * kr)));
    }
    [CATransaction commit];
}

- (void)resetTouches {
    [_roles removeAllObjects];
    _accessibilitySlots = 0;
    for (int s = 0; s < 2; s++) _stickOrigin[s] = _stickPos[s] = _stickHome[s];
    [self publish];
}

- (void)setMenuOnly:(BOOL)menuOnly {
    if (_menuOnly == menuOnly) return;
    _menuOnly = menuOnly;
    [self resetTouches];
    for (int i = 0; i < MAX_SLOTS; i++) {
        const BOOL used = i < _count;
        _shape[i].hidden = !used || menuOnly;
        _decor[i].hidden = !used || menuOnly || !(_slot[i].arrow || _slot[i].shape == SHAPE_PEDAL);
        _text[i].hidden = !used || menuOnly || !_slot[i].label;
    }
    for (int s = 0; s < 2; s++) _stickBase[s].hidden = _stickKnob[s].hidden = menuOnly || !_stickOn[s];
#if !TARGET_OS_OSX
    [self updateAccessibility];
#endif
}

#if !TARGET_OS_OSX
- (void)setButtonLabels:(NSDictionary<NSString *, NSString *> *)labels {
    if ([_buttonLabels isEqualToDictionary:labels]) return;
    _buttonLabels = [labels copy];
    [self updateAccessibility];
}

- (void)updateAccessibility {
    NSMutableArray *items = [NSMutableArray array];
    __weak RGPControllerView *owner = self;
    for (int i = self.menuOnly ? _count : 0; i <= _count; i++) {
        PadAccessibilityButton *button = [[PadAccessibilityButton alloc] initWithAccessibilityContainer:self];
        NSString *name = i == _count ? @"Menu" : @(_slot[i].name);
        NSString *spoken = i == _count ? name : @(_slot[i].speech);
        button.accessibilityLabel = self.buttonLabels[name] ?: spoken;
        button.accessibilityTraits = UIAccessibilityTraitButton;
        button.accessibilityFrameInContainerSpace = i == _count ? _menuRect : _slot[i].rect;
        const int count = _count;
        button.press = ^{
            RGPControllerView *pad = owner;
            if (!pad) return;
            if (i == count) { if (pad.onMenu) pad.onMenu(); return; }
            const uint32_t bit = 1u << i;
            pad->_accessibilitySlots |= bit;
            [pad publish];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                pad->_accessibilitySlots &= ~bit;
                [pad publish];
            });
        };
        [items addObject:button];
    }
    self.accessibilityElements = items;
}
#endif
@end
