#pragma once
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
NS_ASSUME_NONNULL_BEGIN
// Creation transfers ownership of a UIViewController or NSViewController.
// A game's row can carry "disc", the path of its image file or folder: the menu then shows the picture on the disc.
void *RGPCreateLauncher(NSDictionary *model, void (^action)(NSString *));
void RGPUpdateLauncher(void *controller, NSDictionary *model, void (^action)(NSString *));

// "Storage" rows: each game's size and a Delete button that asks first (GameStorage.swift).
// games: dictionaries with id, title, folders (paths), keep (paths kept, such as saves) and playable (NSNumber BOOL).
// freeSpaceRoot adds a "Free space" row for that volume (nil for none).
NSArray<NSDictionary *> *RGPStorageRows(NSArray<NSDictionary *> *games, NSString *_Nullable freeSpaceRoot);
// Runs a Storage row's action (confirm, then delete). Returns NO for other row ids.
BOOL RGPStorageHandle(NSString *rowID);
// Called on the main thread when a size arrives or a delete ends: rebuild the rows then.
void RGPStorageSetObserver(void (^_Nullable changed)(void));

// The picture on the player's own disc (an image file or an unpacked folder), drawn in this console's
// menu style. `console` is 1, 2 or 3. Calls back on the main thread; NULL when the disc holds none.
// Most hosts give the row a "disc" instead. This is for a host that shows the picture elsewhere, or passes it on as "artwork".
void RGPDiscArt(NSInteger console, NSString *identifier, NSString *disc, void (^done)(CGImageRef _Nullable image));
NS_ASSUME_NONNULL_END
#ifdef __cplusplus
}
#endif
