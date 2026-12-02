#import "RecompGamepadCore.h"
#import <ctype.h>
#import <math.h>
#import <string.h>

// What the racing layout presses in each game, from that game's default
// controls (manuals and FAQs; sources in README.md). One row per title. To
// change a control, edit its column; 0 leaves the control off the screen.
// Columns follow RGPRacingControl:
//   gas, brake, handbrake, nitro, camera, look back, gear up, gear down, extra, pause, accept, back
enum {
    X = RGPButtonCross, SQ = RGPButtonSquare, O = RGPButtonCircle, TRI = RGPButtonTriangle,
    L1 = RGPButtonL1, L2 = RGPButtonL2, L3 = RGPButtonL3, R1 = RGPButtonR1, R2 = RGPButtonR2, R3 = RGPButtonR3,
    UP = RGPButtonUp, SELECT = RGPButtonSelect, ST = RGPButtonStart,
};

static const RGPRacingMap kMaps[] = {
    // PS1: gas and brake are Cross and Square. High Stakes runs with the
    // DualShock, so the steering bar is analog. Horn is D-pad Up.
    {"high-stakes", "Need for Speed: High Stakes", RGPSteeringStick,
        {X, SQ, O, 0, TRI, L2, R1, R2, UP, ST, X, TRI}, "HORN"},

    // PS2: Cross and Square too. Gear up R2, gear down L2.
    {"SLUS_203.62", "Need for Speed: Hot Pursuit 2", RGPSteeringStick,
        {X, SQ, R1, 0, TRI, L1, R2, L2, O, ST, X, TRI}, "HORN"},
    {"SLES_519.67", "Need for Speed: Underground", RGPSteeringStick,
        {X, SQ, R1, L1, TRI, O, R2, L2, SELECT, ST, X, TRI}, "RESET"},
    {"SLES_527.25", "Need for Speed: Underground 2", RGPSteeringStick,
        {X, SQ, R1, L1, TRI, O, R2, L2, SELECT, ST, X, TRI}, "RESET"},
    // No camera button: the camera is set in Options. Circle is Speedbreaker.
    {"SLES_535.59", "Need for Speed: Most Wanted", RGPSteeringStick,
        {X, SQ, R1, L1, 0, TRI, R2, L2, O, ST, X, TRI}, "SPEED"},

    // PS3: gas and brake are R2 and L2.
    // ProStreet shifts on the right stick, so it has no gear buttons here.
    {"BLES00175", "Need for Speed: ProStreet", RGPSteeringStick,
        {R2, L2, X, O, SQ, TRI, 0, 0, SELECT, ST, X, TRI}, "RESET"},
    // Carbon and Undercover: only R2 gas is confirmed for PS3 (L2 brake goes
    // with it). Their other buttons are unknown, so they stay off the screen.
    {"BLUS30016", "Need for Speed: Carbon", RGPSteeringStick,
        {R2, L2, 0, 0, 0, 0, 0, 0, 0, ST, X, TRI}, NULL},
    {"BLES00449", "Need for Speed: Undercover", RGPSteeringStick,
        {R2, L2, 0, 0, 0, 0, 0, 0, 0, ST, X, TRI}, NULL},
    {"BLES00682", "Need for Speed: Shift", RGPSteeringStick,
        {R2, L2, X, O, SQ, TRI, R1, L1, SELECT, ST, X, O}, "RESET"},
    // Hot Pursuit, Most Wanted 2012 and Rivals: no gears or look back.
    // Hot Pursuit's pursuit tech is on the D-pad, which the layout keeps.
    {"BLES00950", "Need for Speed: Hot Pursuit", RGPSteeringStick,
        {R2, L2, SQ, X, R1, 0, 0, 0, 0, ST, X, O}, NULL},
    {"BLES01660", "Need for Speed: Most Wanted (2012)", RGPSteeringStick,
        {R2, L2, SQ, X, L1, 0, 0, 0, O, ST, X, O}, "HORN"},
    {"BLES01894", "Need for Speed: Rivals", RGPSteeringStick,
        {R2, L2, SQ, X, R1, 0, 0, 0, TRI, ST, X, O}, "TECH"},
};

// Titles without a row: the PlayStation racing defaults.
static const RGPRacingMap kGeneric = {"", "Generic", RGPSteeringDPad,
    {X, SQ, O, 0, TRI, 0, 0, 0, 0, ST, X, TRI}, NULL};

static void squash(const char *in, char *out, size_t size) {
    size_t n = 0;
    for (; *in && n + 1 < size; in++)
        if (isalnum((unsigned char)*in)) out[n++] = (char)toupper((unsigned char)*in);
    out[n] = 0;
}

const RGPRacingMap *RGPRacingMapForTitle(NSString *title) {
    if (!title.length) return &kGeneric;
    char want[64], have[64];
    squash(title.UTF8String, want, sizeof want);
    for (size_t i = 0; i < sizeof kMaps / sizeof kMaps[0]; i++) {
        squash(kMaps[i].title, have, sizeof have);
        if (!strcmp(want, have)) return &kMaps[i];
    }
    return &kGeneric;
}

const RGPRacingMap *RGPRacingMaps(NSUInteger *count) {
    if (count) *count = sizeof kMaps / sizeof kMaps[0];
    return kMaps;
}

uint16_t RGPRacingButton(const RGPRacingMap *map, RGPRacingControl control) {
    return map && control >= 0 && control < RGPRacingControlCount ? map->buttons[control] : 0;
}

static NSString *symbol(uint16_t mask) {
    switch (mask) {
        case X: return @"✕";
        case O: return @"○";
        case SQ: return @"□";
        case TRI: return @"△";
        default: return @"OK";
    }
}

NSString *RGPRacingControlLabel(const RGPRacingMap *map, RGPRacingControl control) {
    switch (control) {
        case RGPRacingControlGas: return @"GAS";
        case RGPRacingControlBrake: return @"BRAKE";
        case RGPRacingControlHandbrake: return @"E-BRAKE";
        case RGPRacingControlNitro: return @"NOS";
        case RGPRacingControlCamera: return @"CAM";
        case RGPRacingControlLookBack: return @"LOOK";
        case RGPRacingControlGearUp: return @"GEAR+";
        case RGPRacingControlGearDown: return @"GEAR−";
        case RGPRacingControlExtra: return map && map->extraLabel ? @(map->extraLabel) : @"EXTRA";
        case RGPRacingControlPause: return @"PAUSE";
        case RGPRacingControlAccept:
        case RGPRacingControlBack: return symbol(RGPRacingButton(map, control));
    }
    return @"";
}

const char *RGPButtonTagCString(uint16_t mask) {
    switch (mask) {
        case X: return "✕";
        case O: return "○";
        case SQ: return "□";
        case TRI: return "△";
        case L1: return "L1";
        case L2: return "L2";
        case L3: return "L3";
        case R1: return "R1";
        case R2: return "R2";
        case R3: return "R3";
        case SELECT: return "SELECT";
        case ST: return "START";
        case UP: return "↑";
        case RGPButtonDown: return "↓";
        case RGPButtonLeft: return "←";
        case RGPButtonRight: return "→";
        default: return "";
    }
}

NSString *RGPButtonTag(uint16_t mask) { return @(RGPButtonTagCString(mask)); }

#pragma mark - Player settings

NSString *const RGPRacingSteeringKey = @"RGPRacingSteering";
NSString *const RGPRacingSizeKey = @"RGPRacingSize";
NSString *const RGPRacingOpacityKey = @"RGPRacingOpacity";
NSString *const RGPRacingTagsKey = @"RGPRacingTags";
NSString *const RGPRacingSteerOutputKey = @"RGPRacingSteerOutput";

static NSString *const kStyles[RGPSteeringStyleCount] = {@"stick", @"slider", @"wheel", @"arrows"};
static NSString *const kStyleNames[RGPSteeringStyleCount] = {@"Stick", @"Slider", @"Wheel", @"Arrows"};
static NSString *const kControlKeys[RGPRacingControlCount] = {
    @"gas", @"brake", @"handbrake", @"nitro", @"camera", @"lookBack", @"gearUp", @"gearDown", @"extra",
    @"pause", @"accept", @"back",
};
static NSString *const kControlTitles[RGPRacingControlExtra + 1] = {
    @"Accelerator", @"Brake", @"E-brake", @"Nitro", @"Camera", @"Look back", @"Gear up", @"Gear down", @"Extra button",
};

// What the remap rows offer, in menu order.
typedef struct { __unsafe_unretained NSString *value, *label; uint16_t mask; } NamedButton;
static const NamedButton kButtons[] = {
    {@"cross", @"✕", X}, {@"circle", @"○", O}, {@"square", @"□", SQ}, {@"triangle", @"△", TRI},
    {@"l1", @"L1", L1}, {@"r1", @"R1", R1}, {@"l2", @"L2", L2}, {@"r2", @"R2", R2},
    {@"l3", @"L3", L3}, {@"r3", @"R3", R3}, {@"select", @"Select", SELECT}, {@"start", @"Start", ST},
    {@"up", @"D-pad ↑", UP}, {@"down", @"D-pad ↓", RGPButtonDown},
    {@"left", @"D-pad ←", RGPButtonLeft}, {@"right", @"D-pad →", RGPButtonRight},
};
enum { BUTTON_COUNT = sizeof kButtons / sizeof kButtons[0] };

NSString *RGPRacingButtonKey(RGPRacingControl control) {
    if (control < 0 || control >= RGPRacingControlCount) control = RGPRacingControlGas;
    return [@"RGPRacingButton." stringByAppendingString:kControlKeys[control]];
}

// The saved value, as GameSettings stores it: the game's own choice under
// "key.title", else the value for every game under "key". nil if neither is valid.
static id savedValue(NSString *key, NSString *title, BOOL (^ok)(id value)) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (title.length) {
        id own = [defaults objectForKey:[key stringByAppendingFormat:@".%@", title]];
        if (own && ok(own)) return own;
    }
    id shared = [defaults objectForKey:key];
    return shared && ok(shared) ? shared : nil;
}

static BOOL isString(id value) { return [value isKindOfClass:NSString.class]; }
static BOOL isNumber(id value) { return [value isKindOfClass:NSNumber.class]; }

RGPSteeringStyle RGPRacingSteeringStyleForTitle(NSString *title) {
    NSString *value = savedValue(RGPRacingSteeringKey, title, ^BOOL(id v) { return isString(v); });
    for (NSInteger i = 0; i < RGPSteeringStyleCount; i++)
        if ([value isEqualToString:kStyles[i]]) return (RGPSteeringStyle)i;
    return RGPSteeringStyleStick;
}

CGFloat RGPRacingSizeForTitle(NSString *title) {
    NSNumber *value = savedValue(RGPRacingSizeKey, title, ^BOOL(id v) { return isNumber(v); });
    return value ? fmin(1.5, fmax(0.6, value.doubleValue / 100)) : 1.0;
}

CGFloat RGPRacingOpacityForTitle(NSString *title) {
    NSNumber *value = savedValue(RGPRacingOpacityKey, title, ^BOOL(id v) { return isNumber(v); });
    return value ? fmin(1.0, fmax(0.2, value.doubleValue / 100)) : 0.85;
}

BOOL RGPRacingTagsForTitle(NSString *title) {
    NSNumber *value = savedValue(RGPRacingTagsKey, title, ^BOOL(id v) { return isNumber(v); });
    return value ? value.boolValue : YES;
}

uint16_t RGPRacingButtonForTitle(const RGPRacingMap *map, NSString *title, RGPRacingControl control) {
    const uint16_t game = RGPRacingButton(map, control);
    if (control < 0 || control > RGPRacingControlExtra) return game;   // pause, accept and back follow the game
    NSString *value = savedValue(RGPRacingButtonKey(control), title, ^BOOL(id v) { return isString(v); });
    if ([value isEqualToString:@"off"]) return 0;
    for (int i = 0; i < BUTTON_COUNT; i++)
        if ([value isEqualToString:kButtons[i].value]) return kButtons[i].mask;
    return game;
}

RGPSteering RGPRacingSteeringForTitle(const RGPRacingMap *map, NSString *title) {
    NSString *value = savedValue(RGPRacingSteerOutputKey, title, ^BOOL(id v) { return isString(v); });
    if ([value isEqualToString:@"stick"]) return RGPSteeringStick;
    if ([value isEqualToString:@"dpad"]) return RGPSteeringDPad;
    return map ? map->steering : RGPSteeringStick;
}

#pragma mark - Settings rows

// Shown in the launcher, and in a game's menu while that game uses the racing layout.
static BOOL showsRacing(NSString *title) {
    return !title.length || RGPTouchLayoutForTitle(title) == RGPTouchLayoutRacing;
}

static RGPGameSetting *racingRow(NSString *key, NSString *title, NSArray *values, NSArray<NSString *> *labels,
                                 id defaultValue, NSString *icon, NSString *group) {
    RGPGameSetting *s = [[RGPGameSetting alloc] initWithKey:key title:title values:values labels:labels
                                               defaultValue:defaultValue];
    s.icon = icon;
    s.group = group;
    s.perGame = YES;
    s.visible = ^BOOL(NSString *forGame) { return showsRacing(forGame); };
    return s;
}

// The Racing and Racing buttons rows. GameSettings adds them on iOS.
NSArray<RGPGameSetting *> *RGPRacingSettingRows(void);
NSArray<RGPGameSetting *> *RGPRacingSettingRows(void) {
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:racingRow(RGPRacingSteeringKey, @"Steering", [NSArray arrayWithObjects:kStyles count:RGPSteeringStyleCount],
                              [NSArray arrayWithObjects:kStyleNames count:RGPSteeringStyleCount], kStyles[0],
                              @"steeringwheel", @"Racing")];
    [rows addObject:racingRow(RGPRacingSizeKey, @"Control size", @[@90, @100, @115], @[@"Small", @"Normal", @"Large"],
                              @100, @"arrow.up.left.and.arrow.down.right", @"Racing")];
    [rows addObject:racingRow(RGPRacingOpacityKey, @"Control opacity", @[@50, @70, @85, @100],
                              @[@"50%", @"70%", @"85%", @"100%"], @85, @"circle.lefthalf.filled", @"Racing")];
    [rows addObject:racingRow(RGPRacingTagsKey, @"Button tags", @[@YES, @NO], @[@"On", @"Off"], @YES, @"tag", @"Racing")];

    // Remapping is for one game: the buttons differ from game to game.
    NSMutableArray *values = [NSMutableArray arrayWithObject:@"game"], *labels = [NSMutableArray arrayWithObject:@"Game"];
    for (int i = 0; i < BUTTON_COUNT; i++) { [values addObject:kButtons[i].value]; [labels addObject:kButtons[i].label]; }
    [values addObject:@"off"];
    [labels addObject:@"Off"];
    for (NSInteger c = 0; c <= RGPRacingControlExtra; c++) {
        RGPGameSetting *s = racingRow(RGPRacingButtonKey((RGPRacingControl)c), kControlTitles[c], values, labels, @"game",
                                      @"gamecontroller", @"Racing buttons");
        s.inLauncher = NO;
        s.visible = ^BOOL(NSString *forGame) { return forGame.length && showsRacing(forGame); };
        s.note = ^NSString *(id value, NSString *forGame) {
            if (![value isEqual:@"game"]) return nil;
            const uint16_t mask = RGPRacingButton(RGPRacingMapForTitle(forGame), (RGPRacingControl)c);
            return mask ? RGPButtonTag(mask) : @"not used";
        };
        [rows addObject:s];
    }
    RGPGameSetting *steer = racingRow(RGPRacingSteerOutputKey, @"Steering sends", @[@"game", @"stick", @"dpad"],
                                      @[@"Game", @"Left stick", @"D-pad"], @"game", @"steeringwheel", @"Racing buttons");
    steer.inLauncher = NO;
    steer.visible = ^BOOL(NSString *forGame) { return forGame.length && showsRacing(forGame); };
    steer.note = ^NSString *(id value, NSString *forGame) {
        if (![value isEqual:@"game"]) return nil;
        return RGPRacingMapForTitle(forGame)->steering == RGPSteeringDPad ? @"D-pad" : @"Left stick";
    };
    [rows addObject:steer];
    return rows;
}
