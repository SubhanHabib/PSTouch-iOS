// Based on the UIKit pad used by NFSPS3Recomp (inFAMOUSreborn, 7da6c1e).
#import "PSTouchCore.h"
#import <QuartzCore/QuartzCore.h>
#import <ctype.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

#if TARGET_OS_OSX
#define PadColor NSColor
#define PadFont NSFont
#define PadFontMedium NSFontWeightMedium
#else
#define PadColor UIColor
#define PadFont UIFont
#define PadFontMedium UIFontWeightMedium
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
enum { SHAPE_ROUND, SHAPE_PILL, SHAPE_PEDAL, SHAPE_KEY };   // key: a rounded rectangle
enum { SLIDE_NONE, SLIDE_PAD, SLIDE_PEDALS, SLIDE_STEER };   // a held touch may slide to another slot in its group
enum { TEXT_MAIN, TEXT_UNDER, TEXT_TOP, TEXT_RIGHT };   // racing: where the label goes
enum {
    ICON_NONE, ICON_NITRO, ICON_EBRAKE, ICON_CAMERA, ICON_LOOK, ICON_PLUS, ICON_MINUS, ICON_HORN, ICON_SPEED,
    ICON_TECH, ICON_RESET, ICON_SELECT, ICON_START, ICON_LEFT, ICON_RIGHT, ICON_MENU, ICON_COUNT
};
typedef struct {
    CGRect rect;
    CGRect hit;           // a larger touch area; CGRectNull uses rect
    uint16_t mask;
    const char *label;    // NULL draws a D-pad arrow, or only the icon
    const char *name;     // frameOfControl: and buttonLabels key
    const char *speech;   // VoiceOver label when buttonLabels has none
    uint8_t shape, arrow, slide;   // arrow: direction index + 1
    uint8_t icon, text, bare;      // racing: icon, where the label goes, no background
    int8_t steer;                  // racing arrows: -1 steers left, +1 right
} Slot;

// Racing icons, as SVG paths in a w x h box (the same drawings as the design).
// size: drawn width in layout units; line: stroke width in the box (0: filled).
typedef struct { const char *d; CGFloat w, h, line, size; BOOL fill; } Icon;
static const Icon kIcons[ICON_COUNT] = {
    [ICON_NITRO] = {"M12 3c.6 3.4 5 5.4 5 10a5 5 0 0 1-10 0c0-2.3 1.2-3.7 2.4-4.7.1 1.8.8 2.9 2 3.4C10.9 9 11.2 6 12 3z", 24, 24, 2, 0.55, NO},
    [ICON_EBRAKE] = {"M5 7.5a8 8 0 0 0 0 9M19 7.5a8 8 0 0 1 0 9M17.5 12a5.5 5.5 0 1 1-11 0a5.5 5.5 0 1 1 11 0z"
                     "M10.6 14.8V9.2h1.9a1.6 1.6 0 0 1 0 3.2h-1.9", 24, 24, 2, 0.55, NO},
    [ICON_CAMERA] = {"M4.5 7h8.5a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H4.5a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2zM15 10.5l6.5-3.2v9.4L15 13.5",
                     24, 24, 2, 0.55, NO},
    [ICON_LOOK] = {"M9 5L4.5 9.5 9 14M4.5 9.5H15a5 5 0 0 1 0 10h-3", 24, 24, 2, 0.55, NO},
    [ICON_PLUS] = {"M12 6v12M6 12h12", 24, 24, 2.4, 0.5, NO},
    [ICON_MINUS] = {"M6 12h12", 24, 24, 2.4, 0.5, NO},
    [ICON_HORN] = {"M4 9.5v5h3.5l5 4v-13l-5 4zM16 9a4 4 0 0 1 0 6M18.5 6.5a7.5 7.5 0 0 1 0 11", 24, 24, 2, 0.55, NO},
    [ICON_SPEED] = {"M18.5 13.5a6.5 6.5 0 1 1-13 0a6.5 6.5 0 1 1 13 0zM12 13.5V10M10 3.5h4M12 3.5V7", 24, 24, 2, 0.55, NO},
    [ICON_TECH] = {"M13 2.5L5 13.5h6l-1 8 8-11h-6z", 24, 24, 2, 0.55, NO},
    [ICON_RESET] = {"M4 12a8 8 0 1 0 2.3-5.6M4 4v4h4", 24, 24, 2, 0.55, NO},
    [ICON_SELECT] = {"M6 0h22a6 6 0 0 1 0 12H6a6 6 0 0 1 0-12z", 34, 12, 0, 0.85, YES},
    [ICON_START] = {"M3 2.2v11.6a1 1 0 0 0 1.5.86l9.6-5.8a1 1 0 0 0 0-1.72L4.5 1.34A1 1 0 0 0 3 2.2z", 16, 16, 0, 0.4, YES},
    [ICON_LEFT] = {"M15 5l-7 7 7 7", 24, 24, 2.4, 0.75, NO},
    [ICON_RIGHT] = {"M9 5l7 7-7 7", 24, 24, 2.4, 0.75, NO},
    [ICON_MENU] = {"M4 6.5h16M4 12h16M4 17.5h16", 24, 24, 2.6, 0.5, NO},
};

// The steering wheel, in a 156-point box: rim, spokes, hub and top mark.
static const char *const kWheelParts[] = {
    "M142 78a64 64 0 1 1-128 0a64 64 0 1 1 128 0z", "M19 82h37M100 82h37M78 104v34",
    "M94 82a16 16 0 1 1-32 0a16 16 0 1 1 32 0z", "M78 10v8",
};
static const CGFloat kWheelLock = M_PI / 2;   // a quarter turn is full lock

// SVG arc to a circle arc (rx is used as the radius; the icons draw circles only).
static void addArcTo(CGMutablePathRef path, const CGAffineTransform *t, CGPoint p0, CGFloat r,
                     BOOL large, BOOL sweep, CGPoint p1) {
    const CGFloat x1 = (p0.x - p1.x) / 2, y1 = (p0.y - p1.y) / 2, d2 = x1 * x1 + y1 * y1;
    if (d2 <= 0) return;
    if (r * r < d2) r = sqrt(d2);
    const CGFloat coef = sqrt(fmax(0, (r * r - d2) / d2)) * (large == sweep ? -1 : 1);
    const CGFloat cx = coef * y1 + (p0.x + p1.x) / 2, cy = -coef * x1 + (p0.y + p1.y) / 2;
    const CGFloat a0 = atan2(p0.y - cy, p0.x - cx);
    CGFloat da = atan2(p1.y - cy, p1.x - cx) - a0;
    if (sweep && da < 0) da += 2 * M_PI;
    if (!sweep && da > 0) da -= 2 * M_PI;
    CGPathAddArc(path, t, cx, cy, r, a0, a0 + da, da < 0);
}

// Reads the SVG path commands the icons use: M L H V C A Z, absolute and relative.
static void addSVG(CGMutablePathRef path, const char *d, const CGAffineTransform *t) {
    CGPoint cur = CGPointZero, start = CGPointZero;
    char cmd = 0;
    const char *s = d;
    for (;;) {
        while (*s == ' ' || *s == ',') s++;
        if (!*s) break;
        if (isalpha((unsigned char)*s)) cmd = *s++;
        const BOOL rel = islower((unsigned char)cmd);
        double v[7];
        const int need = strchr("Mm", cmd) || strchr("Ll", cmd) ? 2 : strchr("HhVv", cmd) ? 1 : strchr("Cc", cmd) ? 6
                       : strchr("Aa", cmd) ? 7 : 0;
        if (cmd == 'Z' || cmd == 'z') {
            CGPathCloseSubpath(path);
            cur = start;
            cmd = 0;
            continue;
        }
        if (!need) return;
        for (int i = 0; i < need; i++) {
            while (*s == ' ' || *s == ',') s++;
            char *end;
            v[i] = strtod(s, &end);
            if (end == s) return;
            s = end;
        }
        const CGFloat ox = rel ? cur.x : 0, oy = rel ? cur.y : 0;
        switch (cmd) {
            case 'M': case 'm':
                cur = start = CGPointMake(ox + v[0], oy + v[1]);
                CGPathMoveToPoint(path, t, cur.x, cur.y);
                cmd = rel ? 'l' : 'L';   // more pairs are lines
                break;
            case 'L': case 'l': cur = CGPointMake(ox + v[0], oy + v[1]); CGPathAddLineToPoint(path, t, cur.x, cur.y); break;
            case 'H': case 'h': cur.x = ox + v[0]; CGPathAddLineToPoint(path, t, cur.x, cur.y); break;
            case 'V': case 'v': cur.y = oy + v[0]; CGPathAddLineToPoint(path, t, cur.x, cur.y); break;
            case 'C': case 'c':
                CGPathAddCurveToPoint(path, t, ox + v[0], oy + v[1], ox + v[2], oy + v[3], ox + v[4], oy + v[5]);
                cur = CGPointMake(ox + v[4], oy + v[5]);
                break;
            case 'A': case 'a': {
                const CGPoint to = CGPointMake(ox + v[5], oy + v[6]);
                addArcTo(path, t, cur, v[0], v[3] != 0, v[4] != 0, to);
                cur = to;
                break;
            }
        }
    }
}

// An icon's path, drawn into rect (its box scaled to fit).
static CGPathRef iconPath(int icon, CGRect rect) {
    const Icon *ic = &kIcons[icon];
    const CGAffineTransform t = CGAffineTransformMake(rect.size.width / ic->w, 0, 0, rect.size.height / ic->h,
                                                      rect.origin.x, rect.origin.y);
    CGMutablePathRef path = CGPathCreateMutable();
    addSVG(path, ic->d, &t);
    return path;
}
enum { MAX_SLOTS = 24 };
enum { ROLE_NONE = -4, ROLE_MENU = -3, ROLE_LSTICK = -2, ROLE_RSTICK = -1 };   /* >= 0: a slot index */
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

// Named outright: a text layer with no font can lose its colour and draw black.
static CFTypeRef labelFont(void) {
    static PadFont *font;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ font = [PadFont systemFontOfSize:12 weight:PadFontMedium]; });
    return (__bridge CFTypeRef)font;
}

@implementation RGPControllerView {
    Slot          _slot[MAX_SLOTS];
    int           _count;
    CAShapeLayer* _shape[MAX_SLOTS];
    CAShapeLayer* _decor[MAX_SLOTS];  /* D-pad arrow or pedal grip */
    CAShapeLayer* _fill[MAX_SLOTS];   /* racing pedals: how far the pedal is pressed */
    CGFloat       _amount[MAX_SLOTS]; /* racing pedals: 0 released, 0.1 light to 1 full */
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
    NSMapTable*   _where;            /* UITouch -> NSValue point, for the pedals */
    uint32_t      _shown;            /* slots drawn pressed */
    uint32_t      _accessibilitySlots;
    CGRect        _menuRect;
    CAShapeLayer* _menuShape;
    CAShapeLayer* _menuIcon;
    CALayer*      _controls;          /* holds every layer; racing sets its opacity */
    /* racing */
    RGPSteeringStyle _steerStyle;
    RGPSteering   _steerOutput;
    CGFloat       _unit;
    BOOL          _tags;
    CGFloat       _wheelAngle;        /* radians, + is clockwise; a quarter turn is full lock */
    CGFloat       _wheelGrab;         /* the held touch's last angle, NAN near the hub */
    CAShapeLayer* _wheelPart[4];      /* rim, spokes, hub, top mark */
    CAShapeLayer* _steerMark;         /* the slider's centre line */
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
#if !TARGET_OS_TV
    self.multipleTouchEnabled = YES;
#endif
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.isAccessibilityElement = NO;
#endif
    _sticks = YES;
    _map = RGPRacingMapForTitle(nil);
    _roles = [NSMapTable strongToStrongObjectsMapTable];
    _where = [NSMapTable strongToStrongObjectsMapTable];
    _wheelGrab = NAN;
    _controls = [CALayer layer];
    [self.layer addSublayer:_controls];
    for (int i = 0; i < MAX_SLOTS; i++) {
        _shape[i] = [CAShapeLayer layer];
        _shape[i].fillColor = [PadColor colorWithWhite:1 alpha:0.18].CGColor;
        _shape[i].strokeColor = [PadColor colorWithWhite:1 alpha:0.45].CGColor;
        _shape[i].lineWidth = 1.5;
        [_controls addSublayer:_shape[i]];
        _fill[i] = [CAShapeLayer layer];
        _fill[i].fillColor = [PadColor colorWithWhite:1 alpha:0.1].CGColor;
        [_controls addSublayer:_fill[i]];
        _decor[i] = [CAShapeLayer layer];
        _decor[i].fillColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
        [_controls addSublayer:_decor[i]];
        _text[i] = [CATextLayer layer];
        _text[i].alignmentMode = kCAAlignmentCenter;
        _text[i].foregroundColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
        _text[i].contentsScale = scale;
        [_controls addSublayer:_text[i]];
    }
    for (int s = 0; s < 2; s++) {
        _stickBase[s] = [CAShapeLayer layer];
        _stickBase[s].fillColor = [PadColor colorWithWhite:1 alpha:0.08].CGColor;
        _stickBase[s].strokeColor = [PadColor colorWithWhite:1 alpha:0.35].CGColor;
        _stickBase[s].lineWidth = 1.5;
        [_controls addSublayer:_stickBase[s]];
        _stickKnob[s] = [CAShapeLayer layer];
        _stickKnob[s].fillColor = [PadColor colorWithWhite:1 alpha:0.30].CGColor;
        [_controls addSublayer:_stickKnob[s]];
    }
    _menuShape = [CAShapeLayer layer];
    _menuShape.fillColor = [PadColor colorWithWhite:1 alpha:0.18].CGColor;
    _menuShape.strokeColor = [PadColor colorWithWhite:1 alpha:0.45].CGColor;
    _menuShape.lineWidth = 1.5;
    [_controls addSublayer:_menuShape];
    _menuIcon = [CAShapeLayer layer];
    [_controls addSublayer:_menuIcon];
    for (int k = 0; k < 4; k++) {
        _wheelPart[k] = [CAShapeLayer layer];
        _wheelPart[k].lineCap = kCALineCapRound;
        [_controls addSublayer:_wheelPart[k]];
    }
    _wheelPart[0].fillColor = [PadColor colorWithWhite:1 alpha:0.06].CGColor;
    _wheelPart[0].strokeColor = [PadColor colorWithWhite:1 alpha:0.4].CGColor;
    _wheelPart[1].fillColor = NULL;
    _wheelPart[1].strokeColor = [PadColor colorWithWhite:1 alpha:0.3].CGColor;
    _wheelPart[2].fillColor = [PadColor colorWithWhite:1 alpha:0.3].CGColor;
    _wheelPart[3].fillColor = NULL;
    _wheelPart[3].strokeColor = [PadColor colorWithWhite:1 alpha:0.85].CGColor;
    _steerMark = [CAShapeLayer layer];
    _steerMark.fillColor = [PadColor colorWithWhite:1 alpha:0.25].CGColor;
    [_controls addSublayer:_steerMark];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(gameSettingsChanged:)
                                               name:RGPGameSettingsDidChangeNotification object:nil];
    return self;
}

#pragma mark - Slots

- (int)add:(CGRect)rect mask:(uint16_t)mask label:(const char *)label name:(const char *)name
     shape:(int)shape slide:(int)slide
{
    if (_count >= MAX_SLOTS) return -1;
    _slot[_count] = (Slot){ rect, CGRectNull, mask, label, name, name, (uint8_t)shape, 0, (uint8_t)slide,
                            ICON_NONE, TEXT_MAIN, 0, 0 };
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

// The icon for the game's extra button, from its label.
static int extraIcon(const char *label) {
    if (!label) return ICON_NONE;
    if (!strcmp(label, "HORN")) return ICON_HORN;
    if (!strcmp(label, "SPEED")) return ICON_SPEED;
    if (!strcmp(label, "TECH")) return ICON_TECH;
    if (!strcmp(label, "RESET")) return ICON_RESET;
    return ICON_NONE;
}

// A racing control, if it presses anything in this game (after the player's
// remapping). It shows an icon and, with tags on, the button in small letters;
// with no icon the button is the label. Returns the slot or -1.
- (int)addRacing:(RGPRacingControl)control rect:(CGRect)rect shape:(int)shape icon:(int)icon text:(int)text
           slide:(int)slide {
    const uint16_t mask = RGPRacingButtonForTitle(_map, _titleID, control);
    if (!mask) return -1;
    if (icon == ICON_NONE && shape != SHAPE_PEDAL) text = TEXT_MAIN;
    const char *tag = RGPButtonTagCString(mask);
    int s = [self add:rect mask:mask label:(_tags || text == TEXT_MAIN) ? tag : NULL
                 name:kRacingNames[control] shape:shape slide:slide];
    if (s < 0) return -1;
    _slot[s].icon = (uint8_t)icon;
    _slot[s].text = (uint8_t)text;
    if (control == RGPRacingControlExtra && _map->extraLabel) _slot[s].speech = _map->extraLabel;
    return s;
}

// An icon with no background (Select and Start), drawn in the middle of rect.
- (void)addBare:(CGRect)rect mask:(uint16_t)mask name:(const char *)name icon:(int)icon {
    int s = [self add:rect mask:mask label:NULL name:name shape:SHAPE_ROUND slide:SLIDE_NONE];
    if (s < 0) return;
    _slot[s].icon = (uint8_t)icon;
    _slot[s].bare = 1;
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
    if (_steering) {
        _steerStyle = RGPRacingSteeringStyleForTitle(_titleID);
        _steerOutput = RGPRacingSteeringForTitle(_map, _titleID);
        _tags = RGPRacingTagsForTitle(_titleID);
        const CGFloat W = CGRectGetWidth(self.bounds), H = CGRectGetHeight(self.bounds);
        const CGFloat sw = CGRectGetWidth(safe), sh = CGRectGetHeight(safe);
        const CGFloat base = self.separatePanel ? fmin(60, fmin(sw / 8.9, sh / 6.1))
                                                : overlayUnit(sw, W, H);
        /* sw / 11: the pedals and the button column beside them stay in the right half */
        const CGFloat rows = isLarge(safe, self.separatePanel) ? kLargeRacingRows : 8.1;
        [self layoutRacing:safe unit:fmin(base * RGPRacingSizeForTitle(_titleID), fmin(sw / 11, sh / rows))];
    } else if (isLarge(safe, self.separatePanel)) {
        [self layoutColumns:safe compact:NO];
    } else if (self.separatePanel && CGRectGetHeight(safe) / 6.6 < fmin(60, CGRectGetWidth(safe) / 8.9)) {
        [self layoutColumns:safe compact:YES];   /* a short panel, as on the foldable's outer screen */
    } else if (self.separatePanel) {
        [self layoutSeparatePanel:safe];
    } else {
        [self layoutOverlay:safe];
    }
    if (!CGRectEqualToRect(_previousSafe, safe)) {
        _previousSafe = safe;
        [self resetTouches];
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _controls.frame = self.bounds;
    _controls.opacity = _steering ? (float)RGPRacingOpacityForTitle(_titleID) : 1;
    for (int i = 0; i < _count; i++) {
        if (_steering) [self drawRacingSlot:i];
        else [self drawSlot:i];
    }
    /* the menu: the same pill as Select and Start; racing draws only the icon */
    if (!_steering) assignPath(_menuShape, pill(_menuRect));
    _menuShape.hidden = _steering;
    drawTopIcon(_menuIcon, ICON_MENU, _menuRect, _unit);
    for (int s = 0; s < 2; s++) {
        _stickBase[s].fillColor = [PadColor colorWithWhite:1 alpha:_steering ? 0.14 : 0.08].CGColor;
        _stickBase[s].strokeColor = _steering ? NULL : [PadColor colorWithWhite:1 alpha:0.35].CGColor;
        _stickKnob[s].fillColor = [PadColor colorWithWhite:1 alpha:_steering ? 0.55 : 0.30].CGColor;
    }
    const CGFloat ws = _stickRadius / 64;   /* the wheel drawing's rim radius is 64 */
    _wheelPart[0].lineWidth = 9 * ws;
    _wheelPart[1].lineWidth = 7 * ws;
    _wheelPart[3].lineWidth = 4 * ws;
    [self applyHidden];
    [CATransaction commit];
    for (int s = 0; s < 2; s++)
        if (![self stickHeld:s]) { _stickOrigin[s] = _stickPos[s] = _stickHome[s]; }
    [self redraw];
#if TARGET_OS_OSX
    _accessibleMenu.accessibilityFrame = [self.window convertRectToScreen:[self convertRect:_menuRect toView:nil]];
#elif TARGET_OS_IOS
    [self updateAccessibility];
#endif
}

// A D-pad arrow in a round button.
static CGPathRef arrowPath(CGRect r, int arrow) {
    const CGPoint d = kDirections[arrow - 1];
    const CGFloat x = CGRectGetMidX(r), y = CGRectGetMidY(r), a = r.size.width * 0.22;
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, x+a*d.x, y+a*d.y);
    CGPathAddLineToPoint(path, NULL, x-a*(0.65*d.x+d.y), y+a*(d.x-0.65*d.y));
    CGPathAddLineToPoint(path, NULL, x+a*(d.y-0.65*d.x), y-a*(d.x+0.65*d.y));
    CGPathCloseSubpath(path);
    return path;
}

// Select, the menu and Start: three icons in one row, all the same white.
static void drawTopIcon(CAShapeLayer *layer, int icon, CGRect r, CGFloat u) {
    const Icon *ic = &kIcons[icon];
    const CGFloat w = MIN(ic->size * u, 0.6 * r.size.width);
    const CGColorRef white = [PadColor colorWithWhite:1 alpha:0.9].CGColor;
    assignPath(layer, iconPath(icon, centered(CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)), w, w * ic->h / ic->w)));
    layer.fillColor = ic->fill ? white : NULL;
    layer.strokeColor = ic->fill ? NULL : white;
    layer.lineWidth = ic->line * w / ic->w;
    layer.lineCap = kCALineCapRound;
}

// The classic look: outlined buttons with their PlayStation label.
- (void)drawSlot:(int)i {
    const Slot *slot = &_slot[i];
    const CGRect r = slot->rect;
    _shape[i].strokeColor = [PadColor colorWithWhite:1 alpha:0.45].CGColor;
    _shape[i].lineWidth = 1.5;
    _decor[i].fillColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
    _decor[i].strokeColor = NULL;
    _text[i].font = labelFont();
    _text[i].foregroundColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
    assignPath(_shape[i], slot->shape == SHAPE_ROUND ? oval(r) : pill(r));
    if (slot->arrow) {
        assignPath(_decor[i], arrowPath(r, slot->arrow));
        return;
    }
    if (slot->icon) {
        drawTopIcon(_decor[i], slot->icon, r, _unit);
        return;
    }
    if (!slot->label) return;
    NSString *label = [NSString stringWithUTF8String:slot->label];
    CGFloat fs = slot->shape == SHAPE_ROUND ? r.size.height * 0.45 : r.size.height * 0.42;
    // A circle is narrower than its box away from the middle, so round
    // buttons get less of their width.
    const CGFloat fit = slot->shape == SHAPE_ROUND ? 0.68 : 0.86;
    fs = fmin(fs, r.size.width * fit / (0.62 * MAX(1, (CGFloat)label.length)));
    _text[i].string = label;
    _text[i].fontSize = fs;
    _text[i].frame = CGRectMake(r.origin.x, r.origin.y + (r.size.height - fs * 1.2) / 2, r.size.width, fs * 1.25);
}

// The racing look: a soft background, no border, an icon and the button's
// tag in small letters.
- (void)drawRacingSlot:(int)i {
    const Slot *slot = &_slot[i];
    const CGRect r = slot->rect;
    const CGFloat u = _unit;
    CAShapeLayer *decor = _decor[i];
    CATextLayer *text = _text[i];
    _shape[i].lineWidth = 0;
    _shape[i].strokeColor = NULL;
    const CGFloat corner = slot->shape == SHAPE_PEDAL ? 0.22 * r.size.width : 0.3 * r.size.height;
    assignPath(_shape[i], slot->shape == SHAPE_PEDAL || slot->shape == SHAPE_KEY
                              ? CGPathCreateWithRoundedRect(r, corner, corner, NULL) : oval(r));
    decor.strokeColor = NULL;
    decor.fillColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
    decor.lineCap = kCALineCapRound;
    decor.lineJoin = kCALineJoinRound;
    if (slot->arrow) {
        assignPath(decor, arrowPath(r, slot->arrow));
    } else if (slot->shape == SHAPE_PEDAL) {
        /* grip ribs */
        CGMutablePathRef ribs = CGPathCreateMutable();
        const CGFloat x = r.origin.x + 0.3 * u, w = r.size.width - 0.6 * u, h = 0.075 * u;
        for (CGFloat y = r.origin.y + 0.8 * u; y + h <= CGRectGetMaxY(r) - 0.3 * u; y += 0.375 * u)
            CGPathAddRect(ribs, NULL, CGRectMake(x, y, w, h));
        assignPath(decor, ribs);
        decor.fillColor = [PadColor colorWithWhite:1 alpha:0.3].CGColor;
    }

    NSString *label = slot->label ? [NSString stringWithUTF8String:slot->label] : nil;
    const Icon *ic = &kIcons[slot->icon];
    const CGFloat iw = ic->size * u, ih = slot->icon ? iw * ic->h / ic->w : 0;
    CGFloat fs = 0.24 * u;
    CGFloat alpha = 0.75;
    CGRect iconRect = centered(CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)), iw, ih);
    CGRect textRect = CGRectNull;
    switch (label ? slot->text : -1) {
        case TEXT_TOP:   /* pedals: the tag near the top */
            fs = 0.275 * u;
            alpha = 0.8;
            textRect = CGRectMake(r.origin.x, r.origin.y + 0.225 * u - 0.1 * fs, r.size.width, fs * 1.25);
            break;
        case TEXT_UNDER: {   /* the icon with the tag under it */
            const CGFloat gap = 0.025 * u, top = CGRectGetMidY(r) - (ih + gap + fs) / 2;
            iconRect.origin.y = top;
            textRect = CGRectMake(r.origin.x, top + ih + gap - 0.1 * fs, r.size.width, fs * 1.25);
            break;
        }
        case TEXT_RIGHT: {   /* paddles: the icon and the tag in a row */
            const CGFloat gap = 0.2 * u;
            const CGFloat tw = ceil([label sizeWithAttributes:@{NSFontAttributeName: [PadFont boldSystemFontOfSize:fs]}].width);
            const CGFloat left = CGRectGetMidX(r) - (iw + gap + tw) / 2;
            iconRect.origin.x = left;
            textRect = CGRectMake(left + iw + gap, CGRectGetMidY(r) - fs * 0.6, tw + 2, fs * 1.25);
            break;
        }
        case TEXT_MAIN:   /* the button's own symbol, large */
            fs = fmin(r.size.height * 0.45, r.size.width * 0.68 / (0.62 * MAX(1, (CGFloat)label.length)));
            alpha = 0.9;
            textRect = CGRectMake(r.origin.x, CGRectGetMidY(r) - fs * 0.6, r.size.width, fs * 1.25);
            break;
    }
    if (slot->bare) {
        drawTopIcon(decor, slot->icon, r, u);
    } else if (slot->icon) {
        assignPath(decor, iconPath(slot->icon, iconRect));
        if (ic->fill) {
            decor.fillColor = [PadColor colorWithWhite:1 alpha:0.55].CGColor;
        } else {
            decor.fillColor = NULL;
            decor.strokeColor = [PadColor colorWithWhite:1 alpha:0.9].CGColor;
            decor.lineWidth = ic->line * iw / ic->w;
        }
    }
    if (!CGRectIsNull(textRect)) {
        text.string = label;
        text.font = (__bridge CFTypeRef)[PadFont boldSystemFontOfSize:fs];
        text.fontSize = fs;
        text.foregroundColor = [PadColor colorWithWhite:1 alpha:alpha].CGColor;
        text.frame = textRect;
    }
}

// Shows the layers the current layout uses; only the menu in menu-only mode.
- (void)applyHidden {
    const BOOL off = _menuOnly;
    for (int i = 0; i < MAX_SLOTS; i++) {
        const BOOL used = i < _count && !off;
        const Slot *slot = &_slot[i];
        _shape[i].hidden = !used;
        _decor[i].hidden = !used || !(slot->arrow || slot->shape == SHAPE_PEDAL || slot->icon);
        _fill[i].hidden = !used || slot->shape != SHAPE_PEDAL;
        _text[i].hidden = !used || !slot->label;
    }
    const BOOL wheel = _steering && _steerStyle == RGPSteeringStyleWheel;
    for (int s = 0; s < 2; s++)
        _stickBase[s].hidden = _stickKnob[s].hidden = off || !_stickOn[s] || (s == 0 && wheel);
    for (int k = 0; k < 4; k++) _wheelPart[k].hidden = off || !wheel;
    _steerMark.hidden = off || !(_steering && _steerStyle == RGPSteeringStyleSlider);
}

// The size of a face button over the game: 40 points on a phone, growing with the
// screen up to 58. Thumbs do not grow with the screen, so an iPad stops there.
static CGFloat overlayUnit(CGFloat safeWidth, CGFloat W, CGFloat H) {
    return fmin(safeWidth / 12.5, fmin(58, fmax(40.0, fmin(W, H) * 0.085)));
}

// iPads and the open iPhone Duo (669 points across), never an outer or a plain
// phone screen. A panel under the game counts by its width alone.
static BOOL isLarge(CGRect safe, BOOL panel) {
    const CGFloat w = CGRectGetWidth(safe);
    return (panel ? w : fmin(w, CGRectGetHeight(safe))) >= 600;
}

// Large screens: the height of each layout in buttons, with its margins.
static const CGFloat kLargeRows = 8.2, kLargeRacingRows = 8.5, kLargeMargin = 0.5;

// Where two hands holding a large screen can reach: a band at the sides with the
// same margin to the left, right and bottom edges, raised a little on taller screens.
static CGRect largeArea(CGRect safe, CGFloat u, CGFloat rows, CGFloat margin) {
    const CGFloat m = margin * u, need = rows * u;
    const CGFloat lift = 0.15 * fmax(0, CGRectGetHeight(safe) - need);
    return CGRectMake(CGRectGetMinX(safe) + m, CGRectGetMaxY(safe) - lift - need + m,
                      CGRectGetWidth(safe) - 2 * m, need - 2 * m);
}

// iPad and the open iPhone Duo, over the game or in a panel under it. Each hand
// gets one column, and the two mirror each other: the shoulder pair is exactly as
// wide as the diamond below it, and the stick is centred under that. Xbox-style
// swaps the left column and brings the lower row in, as on that controller.
// Compact is the same with less space between the rows, for a short panel.
- (void)layoutColumns:(CGRect)safe compact:(BOOL)compact {
    const CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    const CGFloat rows = compact ? 7.2 : kLargeRows, margin = compact ? 0.3 : kLargeMargin;
    const CGFloat u = self.separatePanel ? fmin(58, fmin(CGRectGetWidth(safe) / 11, CGRectGetHeight(safe) / rows))
                                         : overlayUnit(CGRectGetWidth(safe), W, H);
    const CGRect area = largeArea(safe, u, rows, margin);
    const CGFloat L = CGRectGetMinX(area), R = CGRectGetMaxX(area), T = CGRectGetMinY(area), B = CGRectGetMaxY(area);
    const CGFloat step = 1.05 * u, half = step + u / 2;   /* half a diamond, so half a column */
    const CGFloat sh = 0.8 * u, gap = 0.16 * u, sw = half - gap / 2;
    const BOOL xbox = _touchLayout == RGPTouchLayoutXbox;
    _unit = u;
    _stickRadius = (compact ? 1.1 : 1.25) * u;

    const CGFloat in = xbox ? 0.7 * u : 0;
    const CGPoint upL = CGPointMake(L + half, T + sh + (compact ? 0.3 : 0.45) * u + half), upR = CGPointMake(R - half, upL.y);
    const CGPoint lowL = CGPointMake(upL.x + in, B - _stickRadius), lowR = CGPointMake(upR.x - in, lowL.y);
    [self addFace:upR step:step size:u];
    if (xbox) {
        const CGFloat du = 0.8 * u;
        [self addDPad:CGPointMake(lowL.x, B - 1.5 * du) step:du size:du];
    } else {
        [self addDPad:upL step:step size:u];
    }
    _stickHome[0] = xbox ? upL : lowL;
    _stickHome[1] = lowR;

    [self add:CGRectMake(L, T, sw, sh) mask:RGPButtonL1 label:"L1" name:"L1" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectMake(L + sw + gap, T, sw, sh) mask:RGPButtonL2 label:"L2" name:"L2" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectMake(R - sw, T, sw, sh) mask:RGPButtonR1 label:"R1" name:"R1" shape:SHAPE_PILL slide:SLIDE_NONE];
    [self add:CGRectMake(R - 2 * sw - gap, T, sw, sh) mask:RGPButtonR2 label:"R2" name:"R2" shape:SHAPE_PILL slide:SLIDE_NONE];

    /* over the game: at the top edge. In a panel: level with the shoulders. */
    const CGFloat ty = self.separatePanel ? T + sh / 2 : CGRectGetMinY(safe) + (margin + 0.32) * u;
    [self addTopRow:CGPointMake(W / 2, ty) size:CGSizeMake(1.05 * u, 0.64 * u) gap:0.16 * u];

    if (!_sticks) return;
    const CGFloat su = 0.7 * u, beside = _stickRadius + 0.25 * u + su / 2;
    [self add:centered(CGPointMake(_stickHome[0].x + beside, _stickHome[0].y), su, su)
         mask:RGPButtonL3 label:"L3" name:"L3" shape:SHAPE_ROUND slide:SLIDE_NONE];
    [self add:centered(CGPointMake(_stickHome[1].x - beside, _stickHome[1].y), su, su)
         mask:RGPButtonR3 label:"R3" name:"R3" shape:SHAPE_ROUND slide:SLIDE_NONE];
}

// Landscape: the controls overlay the game. PlayStation puts the D-pad above
// the left stick; Xbox-style swaps them and moves the right stick in under the
// face buttons. Face buttons, shoulders and the middle row do not move.
- (void)layoutOverlay:(CGRect)safe {
    const CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    const CGFloat u = overlayUnit(CGRectGetWidth(safe), W, H);   /* face button size */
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

    _unit = u;
    /* Select, the menu, Start */
    [self addTopRow:CGPointMake(W / 2, T + 0.3 * u) size:CGSizeMake(1.05 * u, 0.6 * u) gap:0.2 * u];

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
    /* at most three buttons in from the side: a wide iPad panel must not push them out of reach */
    CGFloat reach = MIN(w*0.235, 3*u);
    CGFloat xLeft = left+reach, xRight = right-reach, step = u*0.99;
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
    _unit = u;
    /* Select, the menu, Start: between the shoulders where they fit, else under them */
    const BOOL fits = w - 2*(inset+2*sw+0.16*u) >= 3.7*u;
    [self addTopRow:CGPointMake(middle, top+inset+(fits ? sh/2 : sh+0.55*u)) size:CGSizeMake(1.0*u, 0.64*u) gap:0.15*u];

    if (!_sticks) return;
    CGPoint l3 = xbox ? CGPointMake(_stickHome[0].x+1.52*u, _stickHome[0].y) : CGPointMake(xLeft+1.52*u, sy);
    CGPoint r3 = xbox ? CGPointMake(_stickHome[1].x+1.52*u, _stickHome[1].y) : CGPointMake(xRight-1.52*u, sy);
    [self add:centered(l3, 0.70*u, 0.70*u) mask:RGPButtonL3 label:"L3" name:"L3" shape:SHAPE_ROUND slide:SLIDE_NONE];
    [self add:centered(r3, 0.70*u, 0.70*u) mask:RGPButtonR3 label:"R3" name:"R3" shape:SHAPE_ROUND slide:SLIDE_NONE];
}

// Three equal pills in one row, middle one the menu. Icons, no text.
- (void)addTopRow:(CGPoint)c size:(CGSize)size gap:(CGFloat)gap {
    const CGFloat step = size.width + gap;
    [self add:centered(CGPointMake(c.x - step, c.y), size.width, size.height) mask:RGPButtonSelect label:NULL name:"Select" shape:SHAPE_PILL slide:SLIDE_NONE];
    _slot[_count - 1].icon = ICON_SELECT;
    _menuRect = centered(c, size.width, size.height);
    [self add:centered(CGPointMake(c.x + step, c.y), size.width, size.height) mask:RGPButtonStart label:NULL name:"Start" shape:SHAPE_PILL slide:SLIDE_NONE];
    _slot[_count - 1].icon = ICON_START;
}

// Accept and back sit with the menu D-pad; a held touch slides between them.
static BOOL menuButtonFor(RGPRacingControl control) {
    return control == RGPRacingControlAccept || control == RGPRacingControlBack;
}

// Racing (layout A). Steering bottom left; a long accelerator and a short brake
// bottom right with nitro and e-brake over them; small round buttons in a
// column beside the brake; gear paddles in the top corners; Select, the menu
// and Start in the top middle; a small D-pad for menus at the top left. Shape
// buttons only ever go on the right. u is the layout unit (40 points on a phone).
- (void)layoutRacing:(CGRect)safe unit:(CGFloat)u {
    _unit = u;
    /* a large screen: one margin on every side, and two columns with straight edges */
    const BOOL large = isLarge(safe, self.separatePanel);
    const CGRect area = large ? largeArea(safe, u, kLargeRacingRows, kLargeMargin) : CGRectInset(safe, 0.3 * u, 0.3 * u);
    const CGFloat L = CGRectGetMinX(area), R = CGRectGetMaxX(area), T = CGRectGetMinY(area), B = CGRectGetMaxY(area);
    const CGFloat margin = (large ? kLargeMargin : 0.3) * u;
    const CGFloat M = CGRectGetMidX(safe);

    /* pedals, with nitro over the accelerator and the e-brake over the brake */
    const CGRect gas = CGRectMake(R - 1.6 * u, B - 4.5 * u, 1.6 * u, 4.5 * u);
    const CGRect brake = CGRectMake(CGRectGetMinX(gas) - 0.26 * u - 1.6 * u, B - 2.8 * u, 1.6 * u, 2.8 * u);
    [self addRacing:RGPRacingControlGas rect:gas shape:SHAPE_PEDAL icon:ICON_NONE text:TEXT_TOP slide:SLIDE_PEDALS];
    [self addRacing:RGPRacingControlBrake rect:brake shape:SHAPE_PEDAL icon:ICON_NONE text:TEXT_TOP slide:SLIDE_PEDALS];
    const CGFloat bd = 1.25 * u;
    [self addRacing:RGPRacingControlNitro
               rect:centered(CGPointMake(CGRectGetMidX(gas), CGRectGetMinY(gas) - 0.35 * u - bd / 2), bd, bd)
              shape:SHAPE_ROUND icon:ICON_NITRO text:TEXT_UNDER slide:SLIDE_PEDALS];
    [self addRacing:RGPRacingControlHandbrake
               rect:centered(CGPointMake(CGRectGetMidX(brake), CGRectGetMinY(brake) - 0.35 * u - bd / 2), bd, bd)
              shape:SHAPE_ROUND icon:ICON_EBRAKE text:TEXT_UNDER slide:SLIDE_PEDALS];

    /* gear paddles in the top corners; a shape button never goes on the left,
       so gear down moves to the column if the player maps it to one */
    const uint16_t shapes = RGPButtonCross | RGPButtonCircle | RGPButtonSquare | RGPButtonTriangle;
    const BOOL gearDownLeft = !(RGPRacingButtonForTitle(_map, _titleID, RGPRacingControlGearDown) & shapes);
    const CGFloat pw = (large ? 3.46 : 2.7) * u, ph = 1.0 * u;
    if (gearDownLeft)
        [self addRacing:RGPRacingControlGearDown rect:CGRectMake(L, T, pw, ph) shape:SHAPE_KEY icon:ICON_MINUS
                   text:TEXT_RIGHT slide:SLIDE_NONE];
    [self addRacing:RGPRacingControlGearUp rect:CGRectMake(R - pw, T, pw, ph) shape:SHAPE_KEY icon:ICON_PLUS
               text:TEXT_RIGHT slide:SLIDE_NONE];

    /* Select, menu and Start: always there, top middle */
    const CGFloat tb = 1.1 * u, ty = CGRectGetMinY(safe) + margin + 0.3 * u;
    [self addBare:centered(CGPointMake(M - 1.25 * u, ty), tb, tb) mask:RGPButtonSelect name:"Select" icon:ICON_SELECT];
    _menuRect = centered(CGPointMake(M, ty), tb, tb);
    [self addBare:centered(CGPointMake(M + 1.25 * u, ty), tb, tb) mask:RGPButtonStart name:"Start" icon:ICON_START];

    /* the rest in a column beside the brake, bottom up; extra, accept and back
       only when no other control already presses their button. The column
       wraps to the left before it reaches the top row. */
    const CGFloat sd = 1.0 * u, step = 1.4 * u;
    const CGFloat low = B - (large ? 0.5 : 1.0) * u;
    CGPoint c = CGPointMake(CGRectGetMinX(brake) - 1.05 * u, low);
    const RGPRacingControl column[] = {
        RGPRacingControlCamera, RGPRacingControlLookBack, RGPRacingControlGearDown, RGPRacingControlExtra,
        RGPRacingControlAccept, RGPRacingControlBack,
    };
    BOOL dpadAdded = NO;
    for (size_t k = 0; k < sizeof column / sizeof column[0]; k++) {
        const RGPRacingControl control = column[k];
        if (control == RGPRacingControlAccept && !dpadAdded) {
            /* menus: a small D-pad at the top left, under gear down; on a large
               screen centred over the steering */
            const CGFloat du = (large ? 0.7 : 0.6) * u;
            [self addDPad:large ? CGPointMake(L + 1.73 * u, T + 2.55 * u) : CGPointMake(L + 1.5 * du, T + 1.4 * u + 1.5 * du)
                     step:du size:du];
            dpadAdded = YES;
        }
        if (control == RGPRacingControlGearDown && gearDownLeft) continue;
        const uint16_t mask = RGPRacingButtonForTitle(_map, _titleID, control);
        if (!mask) continue;
        if ((control == RGPRacingControlExtra || menuButtonFor(control)) && [self showsMask:mask]) continue;
        if (c.y - sd / 2 < T + ph + 0.25 * u) c = CGPointMake(c.x - step, low);
        const BOOL menuButton = menuButtonFor(control);
        const int icon = control == RGPRacingControlCamera ? ICON_CAMERA
                       : control == RGPRacingControlLookBack ? ICON_LOOK
                       : control == RGPRacingControlGearDown ? ICON_MINUS
                       : control == RGPRacingControlExtra ? extraIcon(_map->extraLabel) : ICON_NONE;
        [self addRacing:control rect:centered(c, sd, sd) shape:SHAPE_ROUND icon:icon
                   text:menuButton || icon == ICON_NONE ? TEXT_MAIN : TEXT_UNDER
                  slide:menuButton ? SLIDE_PAD : SLIDE_NONE];
        c.y -= step;
    }

    /* steering, bottom left, within the left half */
    const CGFloat room = M - 0.15 * u - L;
    _stickOn[0] = _steerStyle != RGPSteeringStyleArrows;
    switch (_steerStyle) {
        case RGPSteeringStyleSlider:
            _stickRadius = fmin(2.5 * u, room / 2.5);   /* the track is 2.5 r wide */
            _stickHome[0] = CGPointMake(L + 1.25 * _stickRadius, B - 1.1 * u);
            break;
        case RGPSteeringStyleWheel:
            _stickRadius = 1.6 * u;
            _stickHome[0] = CGPointMake(L + 2.0 * u, B - 2.25 * u);
            break;
        case RGPSteeringStyleArrows: {
            const CGFloat ah = 1.5 * u, gap = 0.35 * u, aw = fmin(2.5 * u, (room - gap) / 2);
            for (int k = 0; k < 2; k++) {
                const CGRect r = CGRectMake(L + k * (aw + gap), B - 0.3 * u - ah, aw, ah);
                int s = [self add:r mask:0 label:NULL name:k ? "Steer right" : "Steer left" shape:SHAPE_KEY
                            slide:SLIDE_STEER];
                if (s < 0) continue;
                _slot[s].icon = k ? ICON_RIGHT : ICON_LEFT;
                _slot[s].steer = k ? 1 : -1;
                /* a tall touch area: thumbs land high */
                _slot[s].hit = CGRectMake(r.origin.x, CGRectGetMinY(r) - 0.95 * u, aw, B + margin - CGRectGetMinY(r) + 0.95 * u);
            }
            _stickRadius = 1.7 * u;
            _stickHome[0] = CGPointMake(L + 1.9 * u, B - 2.05 * u);
            break;
        }
        default:
            _stickRadius = 1.7 * u;
            _stickHome[0] = CGPointMake(L + 1.9 * u, B - 2.05 * u);
            break;
    }
    if (large && _steerStyle != RGPSteeringStyleSlider) _stickHome[0] = CGPointMake(L + 1.73 * u, B - 1.73 * u);
    _stickHome[1] = _stickHome[0];
}

// Does a slot already press this button?
- (BOOL)showsMask:(uint16_t)mask {
    uint16_t shown = 0;
    for (int i = 0; i < _count; i++) shown |= _slot[i].mask;
    return (shown & mask) == mask;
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

// A racing setting changed (steering, size, opacity, tags or a button).
- (void)gameSettingsChanged:(NSNotification *)note {
    NSString *key = note.userInfo[RGPGameSettingKeyInfo];
    if (key && ![key hasPrefix:@"RGPRacing"]) return;
    if (!NSThread.isMainThread) {
        __weak RGPControllerView *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf relayout]; });
        return;
    }
    if (_touchLayout == RGPTouchLayoutRacing) [self relayout];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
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
    if ([name isEqualToString:@"Steering"]) {
        if (!_steering) return CGRectNull;
        const CGPoint h = _stickHome[0];
        switch (_steerStyle) {
            case RGPSteeringStyleSlider: {
                const CGFloat kr = 0.25 * r;
                return CGRectMake(h.x - r - kr, h.y - 0.7 * _unit, 2 * (r + kr), 1.4 * _unit);
            }
            case RGPSteeringStyleArrows: {
                CGRect both = CGRectNull;
                for (int i = 0; i < _count; i++) if (_slot[i].steer) both = CGRectUnion(both, _slot[i].rect);
                return both;
            }
            default:
                return CGRectMake(h.x - r, h.y - r, 2 * r, 2 * r);
        }
    }
    for (int s = 0; s < 2; s++)
        if (!_steering && _stickOn[s] && [name isEqualToString:s ? @"RightStick" : @"LeftStick"])
            return CGRectMake(_stickHome[s].x - r, _stickHome[s].y - r, 2 * r, 2 * r);
    const char *key = name.UTF8String;
    for (int i = 0; i < _count; i++)
        if (!strcmp(_slot[i].name, key)) return _slot[i].rect;
    return CGRectNull;
}

#pragma mark - Touches

- (BOOL)wheel { return _steering && _steerStyle == RGPSteeringStyleWheel; }

// The angle of p around the wheel's centre (+ is clockwise), or NAN near the
// hub, where small moves would spin it.
- (CGFloat)wheelAngleAt:(CGPoint)p {
    const CGFloat dx = p.x - _stickHome[0].x, dy = p.y - _stickHome[0].y;
    if (dx * dx + dy * dy < 0.35 * 0.35 * _stickRadius * _stickRadius) return NAN;
    return atan2(dy, dx);   /* y grows downwards here, macOS included */
}

- (BOOL)stickHeld:(int)s
{
    for (id t in _roles) if ([[_roles objectForKey:t] intValue] == (s ? ROLE_RSTICK : ROLE_LSTICK)) return YES;
    return NO;
}

// Where a control can be pressed: larger than its drawing, and the smaller the
// button the more is added, so a small one still gets about 60 points.
static CGRect touchArea(CGRect r) {
    const CGFloat side = fmin(r.size.width, r.size.height);
    const CGFloat m = fmin(20, fmax(10, fmax(0.3 * side, (60 - side) / 2)));
    return CGRectInset(r, -fmax(m, 0.18 * r.size.width), -fmax(m, 0.18 * r.size.height));
}

// How far p is from a drawn control; 0 on it.
static CGFloat distanceTo(CGRect r, CGPoint p) {
    return hypot(fmax(0, fmax(CGRectGetMinX(r) - p.x, p.x - CGRectGetMaxX(r))),
                 fmax(0, fmax(CGRectGetMinY(r) - p.y, p.y - CGRectGetMaxY(r))));
}

// On a drawn stick, beside a button and not on it: that touch is for the stick.
- (BOOL)onStick:(CGPoint)p {
    if (_steering) return NO;
    for (int s = 0; s < 2; s++)
        if (_stickOn[s] && hypot(p.x - _stickHome[s].x, p.y - _stickHome[s].y) <= _stickRadius) return YES;
    return NO;
}

// The control a touch presses: a slot, ROLE_MENU or ROLE_NONE. Touch areas
// overlap, so the nearest drawn control wins, then the nearest centre.
- (int)buttonAt:(CGPoint)p
{
    int best = ROLE_NONE; CGFloat bestd = 1e9, bestc = 1e9;
    const BOOL stick = [self onStick:p];
    for (int i = _menuOnly ? _count : 0; i <= _count; i++) {
        const BOOL menu = i == _count;
        const CGRect r = menu ? _menuRect : _slot[i].rect;
        const CGRect area = !menu && !CGRectIsNull(_slot[i].hit) ? _slot[i].hit : touchArea(r);
        if (!CGRectContainsPoint(area, p)) continue;
        const CGFloat d = distanceTo(r, p), c = hypot(p.x - CGRectGetMidX(r), p.y - CGRectGetMidY(r));
        if (stick && d > 0) continue;
        if (d < bestd || (d == bestd && c < bestc)) { bestd = d; bestc = c; best = menu ? ROLE_MENU : i; }
    }
    return best;
}

- (void)beginContact:(id)contact at:(CGPoint)p {
    int role = [self buttonAt:p];
    if (role == ROLE_MENU) {
        [self resetTouches];
        if (self.onMenu) self.onMenu();
        return;
    }
    if (self.menuOnly) return;
    if (role == ROLE_NONE) {
        int stick = p.x < CGRectGetMidX(self.bounds) ? 0 : 1;
        if (!_stickOn[stick] || (_steering && stick) || [self stickHeld:stick]) return;
        role = stick ? ROLE_RSTICK : ROLE_LSTICK;
        if ([self wheel]) _wheelGrab = [self wheelAngleAt:p];
        else _stickOrigin[stick] = _stickPos[stick] = p;
    }
    [_roles setObject:@(role) forKey:contact];
    [_where setObject:[NSValue valueWithBytes:&p objCType:@encode(CGPoint)] forKey:contact];
}

- (void)moveContact:(id)contact to:(CGPoint)p {
    NSNumber *role = [_roles objectForKey:contact];
    if (!role) return;
    [_where setObject:[NSValue valueWithBytes:&p objCType:@encode(CGPoint)] forKey:contact];
    const int held = role.intValue;
    if (held == ROLE_LSTICK && [self wheel]) {
        const CGFloat a = [self wheelAngleAt:p];
        if (!isnan(a) && !isnan(_wheelGrab)) {
            CGFloat da = a - _wheelGrab;
            if (da > M_PI) da -= 2 * M_PI;
            if (da < -M_PI) da += 2 * M_PI;
            _wheelAngle = fmax(-kWheelLock, fmin(kWheelLock, _wheelAngle + da));
        }
        _wheelGrab = a;
    } else if (held < 0) {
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
        if (!stick) { _wheelAngle = 0; _wheelGrab = NAN; }   /* the wheel springs back */
    }
    [_roles removeObjectForKey:contact];
    [_where removeObjectForKey:contact];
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

// A pedal is a trigger: the higher the finger, the harder the press. The
// bottom edge is a light touch (10 %); the top 15 % is full.
static const CGFloat kPedalLight = 0.1, kPedalFull = 0.85;

- (CGFloat)pedal:(int)i amountAt:(CGPoint)p {
    const CGRect r = _slot[i].rect;
    if (r.size.height <= 0) return 1;
    const CGFloat up = (CGRectGetMaxY(r) - p.y) / r.size.height;   /* 0 at the bottom, 1 at the top */
    return fmax(kPedalLight, fmin(1, kPedalLight + (1 - kPedalLight) * up / kPedalFull));
}

- (void)publish
{
    uint32_t pressed = _accessibilitySlots;
    for (int i = 0; i < _count; i++) _amount[i] = (_accessibilitySlots & (1u << i)) ? 1 : 0;
    for (id t in _roles) {
        const int role = [[_roles objectForKey:t] intValue];
        if (role < 0 || role >= _count) continue;
        pressed |= 1u << role;
        CGFloat amount = 1;
        NSValue *at = [_where objectForKey:t];
        if (at && _slot[role].shape == SHAPE_PEDAL) {
            CGPoint p;
            [at getValue:&p size:sizeof p];
            amount = [self pedal:role amountAt:p];
        }
        _amount[role] = fmax(_amount[role], amount);   /* two fingers on one pedal: the harder one */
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
        if (_steerStyle == RGPSteeringStyleWheel) {
            ax[0] = (int16_t)lround(fmax(-1, fmin(1, _wheelAngle / kWheelLock)) * INT16_MAX);
        } else if (_steerStyle == RGPSteeringStyleArrows) {
            int steer = 0;   /* both held: straight on */
            for (int i = 0; i < _count; i++) if (pressed & (1u << i)) steer += _slot[i].steer;
            ax[0] = (int16_t)(MAX(-1, MIN(1, steer)) * INT16_MAX);
        }
        if (_steerOutput == RGPSteeringDPad) {   /* a third of the way over presses the D-pad */
            if (ax[0] <= -INT16_MAX / 3) btn |= RGPButtonLeft;
            if (ax[0] >= INT16_MAX / 3) btn |= RGPButtonRight;
            ax[0] = 0;
        }
    }
    if (self.onInput) self.onInput((uint16_t)btn, ax[0], ax[1], ax[2], ax[3]);
    if (self.onPressure) {
        uint8_t pressure[16] = {0};
        for (int i = 0; i < _count; i++) {
            if (!(pressed & (1u << i))) continue;
            const uint8_t v = (uint8_t)lround(255 * _amount[i]);
            for (int b = 0; b < 16; b++)
                if ((_slot[i].mask & (1u << b)) && v > pressure[b]) pressure[b] = v;
        }
        for (int b = 0; b < 16; b++) if ((btn & (1u << b)) && !pressure[b]) pressure[b] = 255;   /* D-pad steering */
        self.onPressure(pressure);
    }
    _shown = pressed;
    [self redraw];
}

- (void)redraw
{
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < _count; i++) {
        const BOOL down = (_shown & (1u << i)) != 0;
        const BOOL pedal = _slot[i].shape == SHAPE_PEDAL;
        const CGFloat alpha = !_steering ? (down ? 0.55 : 0.18)
                            : down && !pedal ? (_slot[i].bare ? 0.2 : 0.4) : _slot[i].bare ? 0 : 0.14;
        _shape[i].fillColor = [PadColor colorWithWhite:1 alpha:alpha].CGColor;
        if (pedal) [self drawPedalFill:i amount:!down ? 0 : self.onPressure ? _amount[i] : 1];
    }
    for (int s = 0; s < 2; s++) {
        const CGPoint o = _stickOrigin[s], k = _stickPos[s];
        const CGFloat r = _stickRadius;
        if (_steering && s == 0 && _steerStyle == RGPSteeringStyleSlider) {   /* a bar with a round grip */
            const CGFloat kr = r * 0.25, th = 1.4 * _unit;
            assignPath(_stickBase[s], pill(CGRectMake(o.x - r - kr, o.y - th / 2, 2 * (r + kr), th)));
            assignPath(_stickKnob[s], oval(CGRectMake(k.x - kr, o.y - kr, 2 * kr, 2 * kr)));
            assignPath(_steerMark, CGPathCreateWithRect(centered(o, fmax(2, 0.05 * _unit), 0.8 * _unit), NULL));
            continue;
        }
        if (_steering && s == 0 && _steerStyle == RGPSteeringStyleWheel) {
            CGAffineTransform t = CGAffineTransformMakeTranslation(_stickHome[0].x, _stickHome[0].y);
            t = CGAffineTransformRotate(t, _wheelAngle);
            t = CGAffineTransformScale(t, r / 64, r / 64);
            t = CGAffineTransformTranslate(t, -78, -78);
            for (int part = 0; part < 4; part++) {
                CGMutablePathRef path = CGPathCreateMutable();
                addSVG(path, kWheelParts[part], &t);
                assignPath(_wheelPart[part], path);
            }
            continue;
        }
        const CGFloat kr = r * (_steering ? 0.43 : 0.45);
        assignPath(_stickBase[s], oval(CGRectMake(o.x - r, o.y - r, 2 * r, 2 * r)));
        assignPath(_stickKnob[s], oval(CGRectMake(k.x - kr, k.y - kr, 2 * kr, 2 * kr)));
    }
    [CATransaction commit];
}

// The pedal fills from the bottom as it is pressed. A host without
// pressure gets full presses, so its pedals fill all the way.
- (void)drawPedalFill:(int)i amount:(CGFloat)amount {
    if (amount <= 0) { _fill[i].path = NULL; return; }
    const CGRect r = _slot[i].rect;
    const CGFloat corner = 0.22 * r.size.width, h = r.size.height * amount;
    CGPathRef pedal = CGPathCreateWithRoundedRect(r, corner, corner, NULL);
    CGPathRef level = CGPathCreateWithRect(CGRectMake(r.origin.x, CGRectGetMaxY(r) - h, r.size.width, h), NULL);
    assignPath(_fill[i], CGPathCreateCopyByIntersectingPath(pedal, level, false));
    CGPathRelease(pedal);
    CGPathRelease(level);
}

- (void)resetTouches {
    [_roles removeAllObjects];
    [_where removeAllObjects];
    _accessibilitySlots = 0;
    _wheelAngle = 0;
    _wheelGrab = NAN;
    for (int s = 0; s < 2; s++) _stickOrigin[s] = _stickPos[s] = _stickHome[s];
    [self publish];
}

- (void)setMenuOnly:(BOOL)menuOnly {
    if (_menuOnly == menuOnly) return;
    _menuOnly = menuOnly;
    [self resetTouches];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self applyHidden];
    [CATransaction commit];
#if TARGET_OS_IOS
    [self updateAccessibility];
#endif
}

#if TARGET_OS_IOS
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
