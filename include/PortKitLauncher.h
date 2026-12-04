#pragma once
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Creation transfers ownership of a UIViewController or NSViewController.
void *RGPCreateLauncher(NSDictionary *model, void (^action)(NSString *));
void RGPUpdateLauncher(void *controller, NSDictionary *model, void (^action)(NSString *));
#ifdef __cplusplus
}
#endif
