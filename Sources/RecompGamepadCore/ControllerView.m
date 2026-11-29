// Based on the UIKit pad used by NFSPS3Recomp (inFAMOUSreborn, 7da6c1e).
#import "RecompGamepadCore.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#if TARGET_OS_OSX
#define PadColor NSColor
#else
#define PadColor UIColor
#endif

// libretro joypad bit positions used by the PS1 player.
enum {
    B_CROSS=1u<<0, B_SQUARE=1u<<1, B_SELECT=1u<<2, B_START=1u<<3,
    B_UP=1u<<4, B_DOWN=1u<<5, B_LEFT=1u<<6, B_RIGHT=1u<<7,
    B_CIRCLE=1u<<8, B_TRIANGLE=1u<<9, B_L1=1u<<10, B_R1=1u<<11,
    B_L2=1u<<12, B_R2=1u<<13, B_L3=1u<<14, B_R3=1u<<15,
};

static CGPathRef oval(CGRect rect) { return CGPathCreateWithEllipseInRect(rect, NULL); }
static CGPathRef pill(CGRect rect) {
    CGFloat radius = rect.size.height / 2;
    return CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
}
static void assignPath(CAShapeLayer *layer, CGPathRef path) {
    layer.path = path;
    CGPathRelease(path);
}

typedef struct { const char* label; unsigned mask; int round; } PadButtonDef;
static const CGPoint kDirections[] = {{0, -1}, {1, 0}, {0, 1}, {-1, 0}};
static const PadButtonDef kButtons[] = {
    { "△", B_TRIANGLE, 1 }, { "○", B_CIRCLE, 1 }, { "✕", B_CROSS, 1 }, { "□", B_SQUARE, 1 },
    { NULL, B_UP, 1 }, { NULL, B_RIGHT, 1 }, { NULL, B_DOWN, 1 }, { NULL, B_LEFT, 1 },
    { "L1", B_L1, 0 }, { "L2", B_L2, 0 }, { "R1", B_R1, 0 }, { "R2", B_R2, 0 },
    { "SELECT", B_SELECT, 0 }, { "START", B_START, 0 }, { "L3", B_L3, 1 }, { "R3", B_R3, 1 },
};
enum { NBUTTONS = sizeof kButtons / sizeof kButtons[0] };
enum { ROLE_LSTICK = -2, ROLE_RSTICK = -1 };   /* >= 0: a button index */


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
    CGRect        _rect[NBUTTONS];
    CAShapeLayer* _shape[NBUTTONS];
    CATextLayer*  _text[NBUTTONS];
    CAShapeLayer* _arrows[4];
    CGRect        _previousSafe;
    CAShapeLayer* _stickBase[2];
    CAShapeLayer* _stickKnob[2];
    CGPoint       _stickOrigin[2];
    CGPoint       _stickPos[2];
    CGPoint       _stickHome[2];
    CGFloat       _stickRadius;
    NSMapTable*   _roles;            /* UITouch -> NSNumber role */
    unsigned      _shown;            /* last published buttons */
    unsigned      _accessibilityMask;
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
    _roles = [NSMapTable strongToStrongObjectsMapTable];
    for (int i = 0; i < NBUTTONS; i++) {
        _shape[i] = [CAShapeLayer layer];
        _shape[i].fillColor = [PadColor colorWithWhite:1 alpha:0.18].CGColor;
        _shape[i].strokeColor = [PadColor colorWithWhite:1 alpha:0.45].CGColor;
        _shape[i].lineWidth = 1.5;
        [self.layer addSublayer:_shape[i]];
        if (!kButtons[i].label) {
            CAShapeLayer *arrow = [CAShapeLayer layer];
            arrow.fillColor = [PadColor colorWithWhite:1 alpha:0.75].CGColor;
            _arrows[i-4] = arrow;
            [self.layer addSublayer:arrow];
            continue;
        }
        _text[i] = [CATextLayer layer];
        _text[i].string = [NSString stringWithUTF8String:kButtons[i].label];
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
    if (self.separatePanel) [self layoutSeparatePanel:safe];
    else [self layoutOverlay:safe];
    if (!CGRectEqualToRect(_previousSafe, safe)) {
        _previousSafe = safe;
        [self resetTouches];
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < NBUTTONS; i++) {
        const CGRect r = _rect[i];
        assignPath(_shape[i], kButtons[i].round ? oval(r) : pill(r));
        if (i >= 4 && i < 8) {
            CGPoint d = kDirections[i - 4];
            CGFloat x = CGRectGetMidX(r), y = CGRectGetMidY(r), a = r.size.width * 0.22;
            CGMutablePathRef path = CGPathCreateMutable();
            CGPathMoveToPoint(path, NULL, x+a*d.x, y+a*d.y);
            CGPathAddLineToPoint(path, NULL, x-a*(0.65*d.x+d.y), y+a*(d.x-0.65*d.y));
            CGPathAddLineToPoint(path, NULL, x+a*(d.y-0.65*d.x), y-a*(d.x+0.65*d.y));
            CGPathCloseSubpath(path);
            assignPath(_arrows[i-4], path);
            continue;
        }
        const CGFloat fs = kButtons[i].round ? r.size.height * 0.45 : r.size.height * 0.42;
        _text[i].fontSize = fs;
        _text[i].frame = CGRectMake(r.origin.x, r.origin.y + (r.size.height - fs * 1.2) / 2, r.size.width, fs * 1.25);
    }
    assignPath(_menuShape, pill(_menuRect));
    const CGFloat mfs = _menuRect.size.height * 0.42;
    _menuText.fontSize = mfs;
    _menuText.frame = CGRectMake(_menuRect.origin.x, _menuRect.origin.y + (_menuRect.size.height - mfs * 1.2) / 2,
                                 _menuRect.size.width, mfs * 1.25);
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

- (void)layoutOverlay:(CGRect)safe {
    const CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    const CGFloat u = fmin(CGRectGetWidth(safe) / 12.5, fmax(40.0, fmin(W, H) * 0.085));   /* face button size */
    const CGFloat L = CGRectGetMinX(safe) + 0.3 * u, R = CGRectGetMaxX(safe) - 0.3 * u;
    const CGFloat T = CGRectGetMinY(safe) + 0.3 * u, B = CGRectGetMaxY(safe) - 0.3 * u;

    /* face buttons: a diamond in the bottom right */
    const CGPoint fc = CGPointMake(R - 1.9 * u, B - 1.9 * u);
    const CGFloat fd = 1.15 * u;
    const CGPoint face[4] = { {fc.x, fc.y - fd}, {fc.x + fd, fc.y}, {fc.x, fc.y + fd}, {fc.x - fd, fc.y} };
    for (int i = 0; i < 4; i++)
        _rect[i] = CGRectMake(face[i].x - 0.5 * u, face[i].y - 0.5 * u, u, u);

    /* D-pad on the left, under the shoulders */
    const CGFloat du = 0.8 * u;
    const CGPoint dc = CGPointMake(L + 1.6 * u, T + 1.4 * u + 1.5 * du);
    const CGPoint dp[4] = { {dc.x, dc.y - du}, {dc.x + du, dc.y}, {dc.x, dc.y + du}, {dc.x - du, dc.y} };
    for (int i = 0; i < 4; i++)
        _rect[4 + i] = CGRectMake(dp[i].x - 0.5 * du, dp[i].y - 0.5 * du, du, du);

    /* shoulders */
    const CGFloat sw = 1.7 * u, sh = 0.75 * u;
    _rect[8]  = CGRectMake(L, T, sw, sh);                       /* L1 */
    _rect[9]  = CGRectMake(L + sw + 0.3 * u, T, sw, sh);        /* L2 */
    _rect[10] = CGRectMake(R - sw, T, sw, sh);                  /* R1 */
    _rect[11] = CGRectMake(R - 2 * sw - 0.3 * u, T, sw, sh);    /* R2 */

    /* SELECT / START */
    const CGFloat pw = 1.6 * u, ph = 0.55 * u;
    _rect[12] = CGRectMake(W / 2 - pw - 0.25 * u, T, pw, ph);
    _rect[13] = CGRectMake(W / 2 + 0.25 * u, T, pw, ph);
    /* MENU: centred under them */
    _menuRect = CGRectMake(W / 2 - 0.6 * u, T + ph + 0.3 * u, 1.2 * u, 0.5 * u);

    /* L3 / R3: small, beside the stick homes */
    _stickRadius = 1.25 * u;
    _stickHome[0] = CGPointMake(L + 1.9 * u + _stickRadius * 0.6, B - _stickRadius - 0.2 * u);
    _stickHome[1] = CGPointMake(fc.x - 3.6 * u, B - _stickRadius - 0.2 * u);
    const CGFloat su = 0.6 * u;
    _rect[14] = CGRectMake(_stickHome[0].x + _stickRadius + 0.2 * u, B - su, su, su);
    _rect[15] = CGRectMake(_stickHome[1].x - _stickRadius - 0.2 * u - su, B - su, su, su);
}

// A dedicated controller has room for aligned D-pad and face-button diamonds
// and a lower row of sticks. All coordinates use the panel's own safe area.
static CGRect centered(CGPoint center, CGFloat w, CGFloat h) {
    return CGRectMake(center.x-w/2, center.y-h/2, w, h);
}

- (void)layoutSeparatePanel:(CGRect)safe {
    CGFloat w = CGRectGetWidth(safe), h = CGRectGetHeight(safe);
    CGFloat u = MIN(60, MIN(w/8.9, h/6.1));
    CGFloat left = CGRectGetMinX(safe), top = CGRectGetMinY(safe), middle = CGRectGetMidX(safe);
    CGFloat inset = MIN(18, u*0.25), sw = u*1.36, sh = u*0.78;
    CGFloat right = CGRectGetMaxX(safe);
    _rect[8]  = CGRectMake(left+inset, top+inset, sw, sh);
    _rect[9]  = CGRectOffset(_rect[8], sw+0.16*u, 0);
    _rect[10] = CGRectMake(right-inset-sw, top+inset, sw, sh);
    _rect[11] = CGRectOffset(_rect[10], -sw-0.16*u, 0);
    _menuRect = centered(CGPointMake(middle, top+inset+sh/2), 1.40*u, 0.65*u);
    CGFloat y = top+h*0.45;
    CGFloat xLeft = left+w*0.235, xRight = right-w*0.235, step = u*0.99;

    for (int i=0; i<4; i++) {
        _rect[i] = centered(CGPointMake(xRight+kDirections[i].x*step, y+kDirections[i].y*step), u, u);
        _rect[i+4] = centered(CGPointMake(xLeft+kDirections[i].x*step, y+kDirections[i].y*step), u, u);
    }
    CGFloat cy = top+inset+sh+0.55*u;
    _rect[12] = centered(CGPointMake(middle-0.87*u,cy), 1.55*u, 0.64*u);
    _rect[13] = centered(CGPointMake(middle+0.87*u,cy), 1.55*u, 0.64*u);
    _stickRadius = u*0.92;
    CGFloat sy = CGRectGetMaxY(safe)-_stickRadius-inset;
    _stickHome[0] = CGPointMake(xLeft,sy);
    _stickHome[1] = CGPointMake(xRight,sy);
    _rect[14] = centered(CGPointMake(xLeft+1.52*u,sy), 0.70*u, 0.70*u);
    _rect[15] = centered(CGPointMake(xRight-1.52*u,sy), 0.70*u, 0.70*u);
}

- (void)setSeparatePanel:(BOOL)separatePanel {
    if (_separatePanel == separatePanel) return;
    _separatePanel = separatePanel;
    [self resetTouches];
#if TARGET_OS_OSX
    self.needsLayout = YES;
#else
    [self setNeedsLayout];
#endif
}

- (BOOL)stickHeld:(int)s
{
    for (id t in _roles) if ([[_roles objectForKey:t] intValue] == (s ? ROLE_RSTICK : ROLE_LSTICK)) return YES;
    return NO;
}

- (int)buttonAt:(CGPoint)p
{
    int best = -1; CGFloat bestd = 1e9;
    for (int i = 0; i < NBUTTONS; i++) {
        const CGRect r = CGRectInset(_rect[i], -0.18 * _rect[i].size.width, -0.18 * _rect[i].size.height);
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
        if ([self stickHeld:stick]) return;
        role = stick ? ROLE_RSTICK : ROLE_LSTICK;
        _stickOrigin[stick] = _stickPos[stick] = p;
    }
    [_roles setObject:@(role) forKey:contact];
}

- (void)moveContact:(id)contact to:(CGPoint)p {
    NSNumber *role = [_roles objectForKey:contact];
    if (!role) return;
    if (role.intValue < 0) {
        _stickPos[role.intValue == ROLE_RSTICK] = p;
    } else if (role.intValue < 8) {
        int button = [self buttonAt:p];
        if (button >= 0 && button < 8) [_roles setObject:@(button) forKey:contact];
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
    unsigned btn = _accessibilityMask;
    for (id t in _roles) {
        const int role = [[_roles objectForKey:t] intValue];
        if (role >= 0) btn |= kButtons[role].mask;
    }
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
    if (self.onInput) self.onInput(btn, ax[0], ax[1], ax[2], ax[3]);
    _shown = btn;
    [self redraw];
}

- (void)redraw
{
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < NBUTTONS; i++)
        _shape[i].fillColor = [PadColor colorWithWhite:1 alpha:(_shown & kButtons[i].mask) ? 0.55 : 0.18].CGColor;
    for (int s = 0; s < 2; s++) {
        const CGPoint o = _stickOrigin[s], k = _stickPos[s];
        const CGFloat r = _stickRadius, kr = r * 0.45;
        assignPath(_stickBase[s], oval(CGRectMake(o.x - r, o.y - r, 2 * r, 2 * r)));
        assignPath(_stickKnob[s], oval(CGRectMake(k.x - kr, k.y - kr, 2 * kr, 2 * kr)));
    }
    [CATransaction commit];
}

- (void)resetTouches {
    [_roles removeAllObjects];
    _accessibilityMask = 0;
    for (int s = 0; s < 2; s++) _stickOrigin[s] = _stickPos[s] = _stickHome[s];
    [self publish];
}

- (void)setMenuOnly:(BOOL)menuOnly {
    if (_menuOnly == menuOnly) return;
    _menuOnly = menuOnly;
    [self resetTouches];
    for (int i = 0; i < NBUTTONS; i++) { _shape[i].hidden = menuOnly; _text[i].hidden = menuOnly; }
    for (int d = 0; d < 4; d++) _arrows[d].hidden = menuOnly;
    for (int s = 0; s < 2; s++) _stickBase[s].hidden = _stickKnob[s].hidden = menuOnly;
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
    NSArray *names = @[@"Triangle", @"Circle", @"Cross", @"Square", @"Up", @"Right", @"Down", @"Left",
                       @"L1", @"L2", @"R1", @"R2", @"Select", @"Start", @"L3", @"R3", @"Menu"];
    NSMutableArray *items = [NSMutableArray array];
    __weak RGPControllerView *owner = self;
    for (int i = self.menuOnly ? NBUTTONS : 0; i <= NBUTTONS; i++) {
        PadAccessibilityButton *button = [[PadAccessibilityButton alloc] initWithAccessibilityContainer:self];
        button.accessibilityLabel = self.buttonLabels[names[i]] ?: names[i];
        button.accessibilityTraits = UIAccessibilityTraitButton;
        button.accessibilityFrameInContainerSpace = i == NBUTTONS ? _menuRect : _rect[i];
        button.press = ^{
            RGPControllerView *pad = owner;
            if (!pad) return;
            if (i == NBUTTONS) { if (pad.onMenu) pad.onMenu(); return; }
            unsigned mask = kButtons[i].mask;
            pad->_accessibilityMask |= mask;
            [pad publish];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                pad->_accessibilityMask &= ~mask;
                [pad publish];
            });
        };
        [items addObject:button];
    }
    self.accessibilityElements = items;
}
#endif
@end
