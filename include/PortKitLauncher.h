#pragma once
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
NS_ASSUME_NONNULL_BEGIN
// Creation transfers ownership of a UIViewController or NSViewController.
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
NS_ASSUME_NONNULL_END
#ifdef __cplusplus
}
#endif
