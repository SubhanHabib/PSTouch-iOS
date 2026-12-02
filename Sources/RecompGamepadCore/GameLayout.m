#import "RecompGamepadCore.h"

RGPLayout RGPLayoutForBounds(CGRect bounds, CGRect division) {
    CGRect hinge = CGRectIntersection(bounds, division);
    BOOL horizontalFold = !CGRectIsEmpty(hinge) && hinge.size.width > hinge.size.height &&
        CGRectGetMinY(hinge) > CGRectGetMinY(bounds) && CGRectGetMaxY(hinge) < CGRectGetMaxY(bounds);
    if (!horizontalFold && bounds.size.width >= bounds.size.height) {
        return (RGPLayout){bounds, bounds, NO};
    }

    CGFloat gameBottom = horizontalFold ? CGRectGetMinY(hinge) : CGRectGetMidY(bounds);
    CGFloat padTop = horizontalFold ? CGRectGetMaxY(hinge) : gameBottom;
    CGRect game = bounds;
    game.size.height = gameBottom - CGRectGetMinY(bounds);
    CGRect controls = CGRectMake(bounds.origin.x, padTop, bounds.size.width, CGRectGetMaxY(bounds) - padTop);
    return (RGPLayout){game, controls, YES};
}

#if TARGET_OS_IOS
RGPLayout RGPLayoutForView(UIView *view) {
    if (@available(iOS 27.1, *)) {
        for (UIViewReservedRegion *region in [view reservedRegionsOfKind:UIViewReservedRegionKind.divisionRegionKind]) {
            CGRect frame = region.frame;
            if (frame.size.width > frame.size.height) return RGPLayoutForBounds(view.bounds, frame);
        }
    }
    return RGPLayoutForBounds(view.bounds, CGRectNull);
}
#endif

// Destination bit for each source bit, in libretro joypad order.
static const uint8_t kPlayStationBits[] = {14, 15, 0, 3, 4, 6, 7, 5, 13, 12, 10, 11, 8, 9, 1, 2};

uint16_t RGPPlayStationButtons(uint16_t buttons) {
    uint16_t result = 0;
    for (unsigned i = 0; i < 16; ++i) {
        if (buttons & (1u << i)) result |= 1u << kPlayStationBits[i];
    }
    return result;
}

void RGPPlayStationPressure(const uint8_t *in, uint8_t *out) {
    for (unsigned i = 0; i < 16; ++i) out[kPlayStationBits[i]] = in[i];
}

uint8_t RGPPlayStationAxis(int16_t axis) {
    return ((int32_t)axis + 32768) >> 8;
}
