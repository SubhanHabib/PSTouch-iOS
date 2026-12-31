// The "Signing certificate" screen, shared by the PS1, PS2 and PS3 apps.
//
// The player picks their .p12 file, types its password and taps Save. The screen shows, in plain
// words, whether games will be able to start. Storage and signing are in nfs_codesign.h.
//
// Add it as a launcher row, for example in Swift:
//   LauncherItem("signing-certificate", "Signing certificate", detail: PSTouchSigningCertificate.statusText,
//                icon: "checkmark.seal", group: "System") { PSTouchSigningCertificate.present(from: nil) { _ in } }
#import <Foundation/Foundation.h>
#include <TargetConditionals.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, PSTouchSigningState) {
    PSTouchSigningStateNotSetUp = 0,      // no certificate saved
    PSTouchSigningStateReady = 1,         // saved, and it is the one this app was installed with
    PSTouchSigningStateUnchecked = 2,     // saved; this copy of the app has no profile to check against
    PSTouchSigningStateWrongCertificate = 3,  // saved, same Apple account, but not the install certificate
    PSTouchSigningStateWrongAccount = 4,  // saved, but from another Apple account: games will not start
};

@interface PSTouchSigningCertificate : NSObject
/// Where things stand now.
@property(class, nonatomic, readonly) PSTouchSigningState state;
/// One short line for a settings row: "Not set up", "Ready", "Wrong certificate"...
@property(class, nonatomic, readonly) NSString* statusText;
/// True when generated code should load (Ready or Unchecked).
@property(class, nonatomic, readonly) BOOL canSign;
#if TARGET_OS_IOS
/// Shows the screen. presenter nil = the top view controller of the key window.
/// completion runs when it closes, with YES if the certificate changed.
+ (void)presentFrom:(nullable UIViewController*)presenter completion:(void (^_Nullable)(BOOL changed))completion
    NS_SWIFT_NAME(present(from:completion:));
/// The screen itself, to push or embed yourself.
+ (UIViewController*)makeViewController;
#endif
@end

NS_ASSUME_NONNULL_END
