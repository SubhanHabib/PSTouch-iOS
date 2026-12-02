#import "RecompGamepadCore.h"

NSNotificationName const RGPGameSettingsDidChangeNotification = @"RGPGameSettingsDidChange";
NSString *const RGPGameSettingKeyInfo = @"key";
NSString *const RGPGameSettingTitleInfo = @"title";

NSArray<RGPGameSetting *> *RGPRacingSettingRows(void);   // RacingControls.m

@implementation RGPGameSetting
- (instancetype)initWithKey:(NSString *)key title:(NSString *)title values:(NSArray *)values
                     labels:(NSArray<NSString *> *)labels defaultValue:(id)defaultValue {
    if ((self = [super init])) {
        _key = [key copy];
        _title = [title copy];
        _values = [values copy];
        _labels = [labels copy];
        _defaultValue = defaultValue;
        _icon = @"slider.horizontal.3";
        _group = @"Graphics";
        _inLauncher = YES;
        _inGame = YES;
    }
    return self;
}
@end

@implementation RGPGameSettings {
    NSMutableArray<RGPGameSetting *> *_added;     // the host's settings
    NSMutableArray<RGPGameSetting *> *_builtIn;   // touch controls, performance stats
}

+ (RGPGameSettings *)shared {
    static RGPGameSettings *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[RGPGameSettings alloc] initShared]; });
    return shared;
}

- (instancetype)initShared {
    if ((self = [super init])) {
        _added = [NSMutableArray array];
        _builtIn = [NSMutableArray array];
        RGPGameSetting *stats = [[RGPGameSetting alloc] initWithKey:RGPPerformanceStatsKey title:@"Performance stats"
                                                             values:@[@NO, @YES] labels:@[@"Off", @"On"] defaultValue:@NO];
        stats.icon = @"chart.bar.xaxis";
        stats.note = ^NSString *(id value, NSString *title) { return [value boolValue] ? @"Top-left corner" : nil; };
        [_builtIn addObject:stats];
#if TARGET_OS_IOS
        NSMutableArray *names = [NSMutableArray array];
        for (NSInteger i = 0; i < RGPTouchLayoutCount; i++) [names addObject:RGPTouchLayoutName((RGPTouchLayout)i)];
        // Same strings and keys as TouchLayoutSettings.m, so both read one saved choice.
        RGPGameSetting *touch = [[RGPGameSetting alloc] initWithKey:RGPTouchLayoutKey title:RGPTouchLayoutMenuTitle
                                                             values:@[@"playstation", @"xbox", @"racing"]
                                                             labels:names defaultValue:@"playstation"];
        touch.icon = RGPTouchLayoutMenuIcon;
        touch.group = @"Controls";
        touch.perGame = YES;
        touch.note = ^NSString *(id value, NSString *title) { return RGPTouchLayoutMenuHint(title); };
        touch.didChange = ^(id value, NSString *title) {
            [NSNotificationCenter.defaultCenter postNotificationName:RGPTouchLayoutDidChangeNotification object:nil];
        };
        [_builtIn addObject:touch];
        [_builtIn addObjectsFromArray:RGPRacingSettingRows()];
#endif
    }
    return self;
}

static NSUInteger indexForKey(NSArray<RGPGameSetting *> *list, NSString *key) {
    return [list indexOfObjectPassingTest:^BOOL(RGPGameSetting *s, NSUInteger i, BOOL *stop) { return [s.key isEqualToString:key]; }];
}

- (void)addSetting:(RGPGameSetting *)setting {
    NSAssert(setting.values.count && setting.values.count == setting.labels.count, @"one label for each value");
    for (NSMutableArray *list in @[_added, _builtIn]) {
        NSUInteger at = indexForKey(list, setting.key);
        if (at != NSNotFound) { list[at] = setting; return; }
    }
    [_added addObject:setting];
}

- (void)removeSettingForKey:(NSString *)key {
    for (NSMutableArray *list in @[_added, _builtIn]) {
        NSUInteger at = indexForKey(list, key);
        if (at != NSNotFound) [list removeObjectAtIndex:at];
    }
}

// Groups in the order of their first setting; host settings before built-in ones.
- (NSArray<RGPGameSetting *> *)settings {
    NSArray *all = [_added arrayByAddingObjectsFromArray:_builtIn];
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    for (RGPGameSetting *s in all) if (![groups containsObject:s.group]) [groups addObject:s.group];
    NSMutableArray *ordered = [NSMutableArray array];
    for (NSString *group in groups)
        for (RGPGameSetting *s in all) if ([s.group isEqualToString:group]) [ordered addObject:s];
    return ordered;
}

- (RGPGameSetting *)settingForKey:(NSString *)key {
    for (RGPGameSetting *s in self.settings) if ([s.key isEqualToString:key]) return s;
    return nil;
}

static NSString *gameKey(RGPGameSetting *s, NSString *title) {
    return [s.key stringByAppendingFormat:@".%@", title];
}

static BOOL ownChoice(RGPGameSetting *s, NSString *title) { return s.perGame && title.length > 0; }
// A game's own choice can go back to the launcher value, unless the launcher
// does not show the setting (then there is nothing to go back to).
static BOOL hasDefault(RGPGameSetting *s, NSString *title) { return ownChoice(s, title) && s.inLauncher; }

static NSInteger indexOf(RGPGameSetting *s, id value) {
    if (!value) return NSNotFound;
    return [s.values indexOfObject:value];  // NSNumber @1 matches a saved YES
}

static NSString *labelFor(RGPGameSetting *s, id value) {
    NSInteger i = indexOf(s, value);
    return i != NSNotFound ? s.labels[i] : [value description];
}

- (id)sharedValue:(RGPGameSetting *)s {
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:s.key];
    return indexOf(s, saved) != NSNotFound ? saved : s.defaultValue;
}

- (id)ownValue:(RGPGameSetting *)s title:(NSString *)title {
    if (!ownChoice(s, title)) return nil;
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:gameKey(s, title)];
    return indexOf(s, saved) != NSNotFound ? saved : nil;
}

- (id)valueForKey:(NSString *)key title:(NSString *)title {
    RGPGameSetting *s = [self settingForKey:key];
    if (!s) return [NSUserDefaults.standardUserDefaults objectForKey:key];
    return [self ownValue:s title:title] ?: [self sharedValue:s];
}

- (void)setValue:(id)value forKey:(NSString *)key title:(NSString *)title {
    RGPGameSetting *s = [self settingForKey:key];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL own = s ? ownChoice(s, title) : NO;
    NSString *storeKey = own ? gameKey(s, title) : key;
    if (value) [defaults setObject:value forKey:storeKey];
    else [defaults removeObjectForKey:storeKey];
    id now = s ? [self valueForKey:key title:title] : value;
    NSString *changedTitle = own ? title : nil;
    if (s.didChange) s.didChange(now, changedTitle);
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:key forKey:RGPGameSettingKeyInfo];
    if (changedTitle) info[RGPGameSettingTitleInfo] = changedTitle;
    [NSNotificationCenter.defaultCenter postNotificationName:RGPGameSettingsDidChangeNotification object:self userInfo:info];
}

- (NSString *)labelForKey:(NSString *)key title:(NSString *)title {
    RGPGameSetting *s = [self settingForKey:key];
    if (!s) return [[NSUserDefaults.standardUserDefaults objectForKey:key] description] ?: @"";
    id own = [self ownValue:s title:title];
    if (own || !hasDefault(s, title)) return labelFor(s, own ?: [self sharedValue:s]);
    return [NSString stringWithFormat:@"Default (%@)", labelFor(s, [self sharedValue:s])];
}

- (BOOL)shows:(RGPGameSetting *)s title:(NSString *)title inGame:(BOOL)inGame {
    if (inGame ? !s.inGame : !s.inLauncher) return NO;
    return !s.visible || s.visible(title);
}

// What a tap or a list offers. A game's own choice starts with NSNull (Default).
- (NSArray *)choices:(RGPGameSetting *)s title:(NSString *)title inGame:(BOOL)inGame {
    if (!(inGame && hasDefault(s, title))) return s.values;
    return [@[NSNull.null] arrayByAddingObjectsFromArray:s.values];
}

- (NSArray *)rowsForTitle:(NSString *)title inGame:(BOOL)inGame {
    NSString *forGame = inGame ? title : nil;
    NSMutableArray *rows = [NSMutableArray array];
    for (RGPGameSetting *s in self.settings) {
        if (![self shows:s title:forGame inGame:inGame]) continue;
        id value = [self valueForKey:s.key title:forGame];
        NSString *shown = [self labelForKey:s.key title:forGame];
        NSString *note = s.note ? s.note(value, forGame) : nil;
        NSArray *choices = [self choices:s title:forGame inGame:inGame];
        NSMutableArray *labels = [NSMutableArray array];
        for (id choice in choices)
            [labels addObject:choice == NSNull.null
                ? [NSString stringWithFormat:@"Default (%@)", labelFor(s, [self sharedValue:s])] : labelFor(s, choice)];
        NSInteger at = [choices indexOfObject:[self ownValue:s title:forGame] ?: (choices.firstObject == NSNull.null ? NSNull.null : value)];
        [rows addObject:@{
            @"id": s.key, @"title": s.title,
            @"detail": note.length ? [NSString stringWithFormat:@"%@ · %@", shown, note] : shown,
            @"icon": s.icon, @"group": s.group, @"values": labels,
            @"value": @(at == NSNotFound ? -1 : at), @"perGame": @(inGame && ownChoice(s, forGame)),
        }];
    }
    return rows;
}

- (BOOL)choose:(id)choice setting:(RGPGameSetting *)s title:(NSString *)title {
    [self setValue:choice == NSNull.null ? nil : choice forKey:s.key title:title];
    return YES;
}

- (BOOL)selectNextForRow:(NSString *)rowID title:(NSString *)title inGame:(BOOL)inGame {
    RGPGameSetting *s = [self settingForKey:rowID];
    if (!s) return NO;
    NSString *forGame = inGame ? title : nil;
    NSMutableArray *order = [[self choices:s title:forGame inGame:inGame] mutableCopy];
    id current;
    if (order.firstObject == NSNull.null) {
        // Default, then each value that differs from what Default gives.
        [order removeObject:[self sharedValue:s]];
        current = [self ownValue:s title:forGame] ?: NSNull.null;
    } else current = [self ownValue:s title:forGame] ?: [self sharedValue:s];
    NSInteger at = [order indexOfObject:current];
    id next = order[at == NSNotFound ? 0 : (at + 1) % order.count];
    return [self choose:next setting:s title:forGame];
}

- (BOOL)chooseIndex:(NSInteger)index forRow:(NSString *)rowID title:(NSString *)title inGame:(BOOL)inGame {
    RGPGameSetting *s = [self settingForKey:rowID];
    if (!s) return NO;
    NSString *forGame = inGame ? title : nil;
    NSArray *choices = [self choices:s title:forGame inGame:inGame];
    if (index < 0 || index >= (NSInteger)choices.count) return NO;
    return [self choose:choices[index] setting:s title:forGame];
}

- (BOOL)handleAction:(NSString *)action title:(NSString *)title inGame:(BOOL)inGame {
    NSRange equals = [action rangeOfString:@"=" options:NSBackwardsSearch];
    if (equals.location != NSNotFound) {
        NSString *index = [action substringFromIndex:NSMaxRange(equals)];
        NSString *row = [action substringToIndex:equals.location];
        if ([self settingForKey:row] && index.length && [index rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound)
            return [self chooseIndex:index.integerValue forRow:row title:title inGame:inGame];
    }
    return [self selectNextForRow:action title:title inGame:inGame];
}
@end
