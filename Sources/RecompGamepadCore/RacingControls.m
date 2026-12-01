#import "RecompGamepadCore.h"
#import <ctype.h>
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
