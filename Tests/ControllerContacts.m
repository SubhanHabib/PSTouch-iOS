#import "RecompGamepadCore.h"
#import <assert.h>

// Drive the same per-contact entry points used by UIKit and AppKit.
@interface RGPControllerView (TestContacts)
- (void)beginContact:(id)contact at:(CGPoint)position;
- (void)moveContact:(id)contact to:(CGPoint)position;
- (void)endContact:(id)contact;
- (void)publish;
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        RGPControllerView *pad = [[RGPControllerView alloc] initWithFrame:NSMakeRect(0, 0, 874, 402)];
        [pad layout];
        __block uint16_t buttons = 0;
        __block int16_t lx, ly, rx, ry;
        __block int menuCount = 0;
        pad.onInput = ^(uint16_t b, int16_t x, int16_t y, int16_t u, int16_t v) {
            buttons = b; lx = x; ly = y; rx = u; ry = v;
        };
        pad.onMenu = ^{ menuCount++; };

        // At this phone size the reference uses a 40-point face button.
        [pad beginContact:@1 at:CGPointMake(260, 220)];
        [pad moveContact:@1 to:CGPointMake(320, 220)];
        [pad beginContact:@2 at:CGPointMake(786, 360)]; // Cross
        [pad beginContact:@3 at:CGPointMake(46, 27)];   // L1
        [pad beginContact:@4 at:CGPointMake(600, 220)];
        [pad moveContact:@4 to:CGPointMake(600, 190)];
        [pad publish];
        assert(buttons == ((1 << 0) | (1 << 10)));
        assert(lx == INT16_MAX && ly == 0 && rx == 0 && ry < -19000);

        [pad moveContact:@2 to:CGPointMake(832, 314)]; // Slide from Cross to Circle
        [pad endContact:@1];
        [pad publish];
        assert(buttons == ((1 << 8) | (1 << 10)) && lx == 0 && ry < 0);
        [pad resetTouches];
        assert(buttons == 0 && lx == 0 && ly == 0 && rx == 0 && ry == 0);

        [pad beginContact:@1 at:CGPointMake(76, 84)]; // Up
        [pad beginContact:@2 at:CGPointMake(44, 116)]; // Left
        [pad beginContact:@3 at:CGPointMake(188, 378)]; // L3
        [pad beginContact:@4 at:CGPointMake(572, 378)]; // R3
        [pad publish];
        assert(buttons == ((1 << 4) | (1 << 6) | (1 << 14) | (1 << 15)));

        pad.menuOnly = YES;
        [pad beginContact:@1 at:CGPointMake(786, 360)];
        [pad publish];
        assert(buttons == 0);
        [pad beginContact:@2 at:CGPointMake(437, 56)];
        assert(menuCount == 1);

        // A portrait controller panel and the same controls on a wider folded display.
        pad.menuOnly = NO;
        pad.separatePanel = YES;
        [pad setFrameSize:NSMakeSize(402, 437)];
        [pad layout];
        [pad beginContact:@1 at:CGPointMake(50, 197)];  // Left
        [pad beginContact:@2 at:CGPointMake(308, 241)]; // Cross
        [pad publish];
        assert(buttons == ((1 << 6) | (1 << 0)));
        [pad moveContact:@1 to:CGPointMake(139, 197)]; // Right
        [pad publish];
        assert(buttons == ((1 << 7) | (1 << 0)));
        [pad beginContact:@3 at:CGPointMake(94, 384)];
        [pad moveContact:@3 to:CGPointMake(145, 384)];
        [pad publish];
        assert(lx == INT16_MAX);

        [pad setFrameSize:NSMakeSize(669, 456)];
        [pad layout];
        assert(buttons == 0 && lx == 0 && ly == 0 && rx == 0 && ry == 0);
        [pad beginContact:@1 at:CGPointMake(334, 38)]; // Menu
        assert(menuCount == 2);
    }
    return 0;
}
