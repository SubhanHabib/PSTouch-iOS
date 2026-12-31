// The "Signing certificate" screen. See PSTouchSigningCertificate.h.
#import "PSTouchSigningCertificate.h"
#include "nfs_codesign.h"

@implementation PSTouchSigningCertificate

+ (PSTouchSigningState)state
{
    switch (nfs_codesign_check_install()) {
    case 2: return PSTouchSigningStateReady;
    case 1: return PSTouchSigningStateWrongCertificate;
    case -1: return PSTouchSigningStateWrongAccount;
    case -2: return PSTouchSigningStateUnchecked;
    default: return PSTouchSigningStateNotSetUp;
    }
}

+ (NSString*)statusText
{
    switch (self.state) {
    case PSTouchSigningStateReady: return @"Ready";
    case PSTouchSigningStateUnchecked: return @"Saved";
    case PSTouchSigningStateWrongCertificate: return @"Wrong certificate";
    case PSTouchSigningStateWrongAccount: return @"Wrong Apple account";
    default: return @"Not set up";
    }
}

+ (BOOL)canSign
{
    const PSTouchSigningState s = self.state;
    return s == PSTouchSigningStateReady || s == PSTouchSigningStateUnchecked;
}

#if TARGET_OS_IOS
+ (UIViewController*)makeViewController
{
    return [NSClassFromString(@"PSTouchSigningCertificateController") new];
}

+ (void)presentFrom:(UIViewController*)presenter completion:(void (^)(BOOL))completion
{
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController* top = presenter;
        if (!top) {
            for (UIScene* scene in UIApplication.sharedApplication.connectedScenes) {
                if (![scene isKindOfClass:UIWindowScene.class]) continue;
                for (UIWindow* w in ((UIWindowScene*)scene).windows)
                    if (w.isKeyWindow) top = w.rootViewController;
            }
            while (top.presentedViewController) top = top.presentedViewController;
        }
        if (!top) { if (completion) completion(NO); return; }
        UIViewController* screen = [self makeViewController];
        [screen setValue:completion forKey:@"done"];
        UINavigationController* nav = [[UINavigationController alloc] initWithRootViewController:screen];
        nav.modalPresentationStyle = UIModalPresentationFormSheet;
        [top presentViewController:nav animated:YES completion:nil];
    });
}
#endif
@end

#if TARGET_OS_IOS
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface PSTouchSigningCertificateController : UIViewController <UIDocumentPickerDelegate, UITextFieldDelegate>
@property(nonatomic, copy, nullable) void (^done)(BOOL changed);
@end

@implementation PSTouchSigningCertificateController {
    UILabel* _status;
    UILabel* _detail;
    UIButton* _choose;
    UILabel* _file;
    UITextField* _password;
    UIButton* _save;
    UIButton* _remove;
    UILabel* _message;
    NSData* _p12;
    BOOL _changed;
}

static UILabel* Label(NSString* text, UIFontTextStyle style, UIColor* color)
{
    UILabel* l = [UILabel new];
    l.text = text;
    l.font = [UIFont preferredFontForTextStyle:style];
    l.adjustsFontForContentSizeCategory = YES;
    l.textColor = color;
    l.numberOfLines = 0;
    return l;
}

static UIButton* Button(NSString* title, BOOL filled, UIColor* tint)
{
    UIButtonConfiguration* c = filled ? UIButtonConfiguration.filledButtonConfiguration
                                      : UIButtonConfiguration.borderedButtonConfiguration;
    c.title = title;
    c.baseBackgroundColor = filled ? tint : nil;
    c.baseForegroundColor = filled ? UIColor.whiteColor : tint;
    c.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    c.contentInsets = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    return [UIButton buttonWithConfiguration:c primaryAction:nil];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = @"Signing certificate";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];

    UILabel* intro = Label(@"This app turns your game into code for this device. iOS only runs that code if it is "
                           @"signed with the same certificate this app was installed with. You only need to set this up once.",
                           UIFontTextStyleBody, UIColor.labelColor);
    _status = Label(@"", UIFontTextStyleHeadline, UIColor.labelColor);
    _detail = Label(@"", UIFontTextStyleSubheadline, UIColor.secondaryLabelColor);
    UIStackView* card = [[UIStackView alloc] initWithArrangedSubviews:@[ _status, _detail ]];
    card.axis = UILayoutConstraintAxisVertical;
    card.spacing = 4;
    card.layoutMargins = UIEdgeInsetsMake(14, 16, 14, 16);
    card.layoutMarginsRelativeArrangement = YES;
    card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 12;

    UILabel* step1 = Label(@"1. Choose your certificate file (.p12)", UIFontTextStyleHeadline, UIColor.labelColor);
    _choose = Button(@"Choose file", NO, self.view.tintColor);
    [_choose addTarget:self action:@selector(choose) forControlEvents:UIControlEventTouchUpInside];
    _file = Label(@"No file chosen.", UIFontTextStyleFootnote, UIColor.secondaryLabelColor);

    UILabel* step2 = Label(@"2. Type the file's password", UIFontTextStyleHeadline, UIColor.labelColor);
    _password = [UITextField new];
    _password.placeholder = @"Password";
    _password.secureTextEntry = YES;
    _password.borderStyle = UITextBorderStyleRoundedRect;
    _password.autocorrectionType = UITextAutocorrectionTypeNo;
    _password.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _password.textContentType = UITextContentTypeOneTimeCode;   // not offered to password autofill or saved
    _password.returnKeyType = UIReturnKeyDone;
    _password.delegate = self;
    [_password.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    UILabel* note = Label(@"The password is only used to open the file. It is not saved.", UIFontTextStyleFootnote,
                          UIColor.secondaryLabelColor);

    _save = Button(@"Save", YES, self.view.tintColor);
    [_save addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
    _message = Label(@"", UIFontTextStyleSubheadline, UIColor.systemRedColor);
    _message.hidden = YES;

    UILabel* helpTitle = Label(@"Where do I get the file?", UIFontTextStyleHeadline, UIColor.labelColor);
    UILabel* help = Label(@"• SideStore or AltStore: open it, go to Settings, tap Export Signing Certificate, "
                          @"choose a password, and save the file.\n"
                          @"• Xcode on a Mac: open Keychain Access, find your \"Apple Development\" certificate under "
                          @"My Certificates, right-click it, choose Export, and save it as .p12. Then send it to this "
                          @"device (AirDrop or Files).\n"
                          @"• It has to be the certificate this app was installed with. Free Apple accounts get a new "
                          @"one when the app is refreshed, so you may need to do this again after a refresh.",
                          UIFontTextStyleSubheadline, UIColor.secondaryLabelColor);

    _remove = Button(@"Remove certificate", NO, UIColor.systemRedColor);
    [_remove addTarget:self action:@selector(confirmRemove) forControlEvents:UIControlEventTouchUpInside];

    UIStackView* stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        intro, card, step1, _choose, _file, step2, _password, note, _save, _message, helpTitle, help, _remove ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    [stack setCustomSpacing:24 afterView:card];
    [stack setCustomSpacing:24 afterView:_file];
    [stack setCustomSpacing:20 afterView:note];
    [stack setCustomSpacing:28 afterView:_message];
    [stack setCustomSpacing:24 afterView:help];
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    UIScrollView* scroll = [UIScrollView new];
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [self.view addSubview:scroll];
    UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide* content = scroll.contentLayoutGuide;
    UILayoutGuide* frame = scroll.frameLayoutGuide;
    // As wide as the screen less a margin, but no wider than 620 points (iPad), whatever the text wants.
    NSLayoutConstraint* wide = [stack.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-40];
    wide.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],   // stays above the keyboard
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [stack.centerXAnchor constraintEqualToAnchor:frame.centerXAnchor],
        [stack.widthAnchor constraintLessThanOrEqualToConstant:620],
        [stack.widthAnchor constraintLessThanOrEqualToAnchor:frame.widthAnchor constant:-40],
        wide,
    ]];
    [self refresh];
}

- (void)refresh
{
    char name[256] = "";
    const BOOL saved = nfs_codesign_status(name, sizeof name, NULL, 0);
    NSString* who = [NSString stringWithUTF8String:name] ?: @"";
    switch (PSTouchSigningCertificate.state) {
    case PSTouchSigningStateReady:
        _status.text = @"✓ Ready";
        _status.textColor = UIColor.systemGreenColor;
        _detail.text = [NSString stringWithFormat:@"Using %@. Games can start.", who];
        break;
    case PSTouchSigningStateUnchecked:
        _status.text = @"Saved";
        _status.textColor = UIColor.labelColor;
        _detail.text = [NSString stringWithFormat:@"Using %@. This copy of the app can't check it matches, "
                                                  @"so if a game does not start, choose the certificate the app was installed with.", who];
        break;
    case PSTouchSigningStateWrongCertificate:
        _status.text = @"Wrong certificate";
        _status.textColor = UIColor.systemOrangeColor;
        _detail.text = [NSString stringWithFormat:@"%@ is from the right Apple account, but it is not the certificate "
                                                  @"this app was installed with. Games may not start. Export the current one and choose it below.", who];
        break;
    case PSTouchSigningStateWrongAccount:
        _status.text = @"Wrong Apple account";
        _status.textColor = UIColor.systemRedColor;
        _detail.text = [NSString stringWithFormat:@"%@ is from a different Apple account than the one this app was "
                                                  @"installed with. Games will not start. Choose the right certificate below.", who];
        break;
    default:
        _status.text = @"Not set up yet";
        _status.textColor = UIColor.labelColor;
        _detail.text = @"Follow steps 1 and 2 below.";
        break;
    }
    _remove.hidden = !saved;
    _save.enabled = _p12 != nil;
}

- (void)showMessage:(NSString*)text good:(BOOL)good
{
    _message.text = text;
    _message.textColor = good ? UIColor.systemGreenColor : UIColor.systemRedColor;
    _message.hidden = text.length == 0;
}

- (void)choose
{
    NSMutableArray<UTType*>* types = [NSMutableArray array];
    for (NSString* ext in @[ @"p12", @"pfx" ]) {
        UTType* t = [UTType typeWithFilenameExtension:ext];
        if (t) [types addObject:t];
    }
    [types addObject:UTTypeData];   // some apps save it with no extension
    UIDocumentPickerViewController* picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls
{
    NSURL* url = urls.firstObject;
    NSData* data = url ? [NSData dataWithContentsOfURL:url] : nil;
    if (url) [NSFileManager.defaultManager removeItemAtURL:url error:nil];   // the picker's private copy
    if (data.length == 0 || data.length > 64 * 1024) {
        _p12 = nil;
        _file.text = @"No file chosen.";
        [self showMessage:@"That file can't be a certificate. Choose the .p12 file you exported." good:NO];
    } else {
        _p12 = data;
        _file.text = [NSString stringWithFormat:@"Chosen: %@", url.lastPathComponent];
        [self showMessage:@"" good:YES];
        [_password becomeFirstResponder];
    }
    [self refresh];
}

- (BOOL)textFieldShouldReturn:(UITextField*)field
{
    if (_p12) [self save];
    else [field resignFirstResponder];
    return YES;
}

- (void)save
{
    if (!_p12) { [self showMessage:@"Choose the certificate file first." good:NO]; return; }
    [_password resignFirstResponder];
    char err[256] = "";
    const int rc = nfs_codesign_import_p12(_p12.bytes, _p12.length, (_password.text ?: @"").UTF8String, err, sizeof err);
    _password.text = @"";
    if (rc != 0) {
        [self showMessage:[NSString stringWithUTF8String:err] ?: @"That did not work." good:NO];
        [self refresh];
        return;
    }
    _p12 = nil;
    _file.text = @"No file chosen.";
    _changed = YES;
    [self refresh];
    const PSTouchSigningState s = PSTouchSigningCertificate.state;
    if (s == PSTouchSigningStateReady || s == PSTouchSigningStateUnchecked)
        [self showMessage:@"Saved. You can delete the file now." good:YES];
    else
        [self showMessage:@"Saved, but see the warning at the top." good:NO];
}

- (void)confirmRemove
{
    UIAlertController* a = [UIAlertController alertControllerWithTitle:@"Remove the certificate?"
        message:@"Games that need new code will not start until you choose a certificate again."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Remove" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* _) {
        nfs_codesign_forget();
        self->_changed = YES;
        [self showMessage:@"" good:YES];
        [self refresh];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)close
{
    void (^done)(BOOL) = self.done;
    const BOOL changed = _changed;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(changed); }];
}
@end
#endif
