#import "RecompGamepadCore.h"

NSString *const RGPTouchLayoutKey = @"RGPTouchLayout";
NSNotificationName const RGPTouchLayoutDidChangeNotification = @"RGPTouchLayoutDidChange";
NSString *const RGPTouchLayoutMenuTitle = @"Touch controls";
NSString *const RGPTouchLayoutMenuIcon = @"gamecontroller";
static NSString *const kValues[RGPTouchLayoutCount] = {@"playstation", @"xbox", @"racing"};
static NSString *const kNames[RGPTouchLayoutCount] = {@"PlayStation", @"Xbox-style", @"Racing"};

static NSInteger parse(id value) {
    if (![value isKindOfClass:NSString.class]) return -1;
    for (NSInteger i = 0; i < RGPTouchLayoutCount; i++)
        if ([value isEqualToString:kValues[i]]) return i;
    return -1;
}

static BOOL valid(NSInteger layout) { return layout >= 0 && layout < RGPTouchLayoutCount; }

NSString *RGPTouchLayoutTitleKey(NSString *title) {
    return [RGPTouchLayoutKey stringByAppendingFormat:@".%@", title];
}

NSString *RGPTouchLayoutName(RGPTouchLayout layout) {
    return kNames[valid(layout) ? layout : 0];
}

RGPTouchLayout RGPTouchLayoutDefault(void) {
    NSInteger layout = parse([NSUserDefaults.standardUserDefaults objectForKey:RGPTouchLayoutKey]);
    return valid(layout) ? (RGPTouchLayout)layout : RGPTouchLayoutPlayStation;
}

static void changed(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:RGPTouchLayoutDidChangeNotification object:nil];
}

void RGPSetTouchLayoutDefault(RGPTouchLayout layout) {
    [NSUserDefaults.standardUserDefaults setObject:kValues[valid(layout) ? layout : 0] forKey:RGPTouchLayoutKey];
    changed();
}

NSInteger RGPTouchLayoutChoice(NSString *title) {
    if (!title.length) return -1;
    return parse([NSUserDefaults.standardUserDefaults objectForKey:RGPTouchLayoutTitleKey(title)]);
}

void RGPSetTouchLayoutChoice(NSString *title, NSInteger layout) {
    if (!title.length) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (valid(layout)) [defaults setObject:kValues[layout] forKey:RGPTouchLayoutTitleKey(title)];
    else [defaults removeObjectForKey:RGPTouchLayoutTitleKey(title)];
    changed();
}

RGPTouchLayout RGPTouchLayoutForTitle(NSString *title) {
    NSInteger choice = RGPTouchLayoutChoice(title);
    return valid(choice) ? (RGPTouchLayout)choice : RGPTouchLayoutDefault();
}

RGPTouchLayout RGPCycleTouchLayoutDefault(void) {
    RGPTouchLayout next = (RGPTouchLayout)((RGPTouchLayoutDefault() + 1) % RGPTouchLayoutCount);
    RGPSetTouchLayoutDefault(next);
    return next;
}

// Default, then each layout that differs from the default, then Default again.
NSInteger RGPCycleTouchLayoutChoice(NSString *title) {
    if (!title.length) return -1;
    NSInteger order[RGPTouchLayoutCount + 1], count = 0, current = RGPTouchLayoutChoice(title);
    const RGPTouchLayout fallback = RGPTouchLayoutDefault();
    order[count++] = -1;
    for (NSInteger i = 0; i < RGPTouchLayoutCount; i++) if (i != fallback) order[count++] = i;
    NSInteger at = 0;
    for (NSInteger i = 0; i < count; i++) if (order[i] == current) at = i;
    NSInteger next = order[(at + 1) % count];
    RGPSetTouchLayoutChoice(title, next);
    return next;
}

NSString *RGPTouchLayoutDetail(NSString *title) {
    if (!title.length) return RGPTouchLayoutName(RGPTouchLayoutDefault());
    NSInteger choice = RGPTouchLayoutChoice(title);
    if (valid(choice)) return RGPTouchLayoutName((RGPTouchLayout)choice);
    return [NSString stringWithFormat:@"Default (%@)", RGPTouchLayoutName(RGPTouchLayoutDefault())];
}

NSString *RGPTouchLayoutMenuHint(NSString *title) {
    return title.length ? @"This game only. Default follows the launcher setting."
                        : @"The default for every game. Each game can change it from its menu.";
}

void RGPTouchLayoutMenuSelect(NSString *title) {
    if (title.length) RGPCycleTouchLayoutChoice(title);
    else RGPCycleTouchLayoutDefault();
}
