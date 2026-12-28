// The application object: owns the window, the player, the input devices and the session. See AppInternal.h for the parts.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import "Gamepad.h"
#import "Keys.h"
#import "KeysEditor.h"
#import "Mic.h"
#import "Player.h"
#import "Router.h"
#import "Views.h"

@class SignIn;

@interface DelayScale : NSStackView // a slider for any delay, with the number next to it
@property NSSlider *slider;
@property NSTextField *text;
- (void)show:(double)seconds;
@end

@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSTextFieldDelegate, WKNavigationDelegate>
@property Player *player;
@property NSWindow *win;
@property NSView *front;                                   // the picture of Ultra Low, over the usual one
@property dispatch_queue_t ctl;                            // serial queue that runs the watching loop
@property Router *router;                                  // asked while there is a session: on whose side is the trouble
@property NSString *watching;                              // name of the account on screen
@property NSMutableArray<NSMutableDictionary *> *accounts; // see Accounts.h

// Connection messages in the middle of the window
@property NSTextField *status;
@property NSButton *cancelBtn;

@property NSStatusItem *icon; // in the macOS menu bar, nil if it is switched off

// Account screen
@property NSView *home; // hidden while watching
@property NSTextField *homeTitle, *homeMsg, *padText;
@property NSStackView *rows, *quality, *stateRow;
@property NSTextField *statusDot, *statusText;
@property NSButton *powerBtn, *homeMute;
@property NSSlider *homeVolume;
@property NSPopUpButton *delay, *preset;
@property NSMutableArray<DelayScale *> *scales; // on the first screen and in the View menu
@property dispatch_queue_t statusQ;

// Add Account window
@property NSWindow *pairWin;
@property NSTextField *nameField, *idField, *pinField, *pairMsg, *ipField, *ipHint, *nickField, *nickMsg;
@property NSButton *pairBtn, *nickBtn;
@property NSProgressIndicator *nickSpin;
@property NSStackView *nickRow;
@property WKWebView *web; // exists only during an ID lookup
@property NSTimer *webTimer;

// Playing over the internet
@property SignIn *sign; // exists only while the user signs in
@property NSTextField *farField, *farSay;
@property NSButton *farFind;

// Panel over the picture
@property NSView *hud;
@property NSButton *muteBtn, *micBtn, *recBtn, *clipBtn, *shareBtn, *miniBtn, *padBtn, *keyBtn;
@property NSSlider *volume;
@property MiniPanel *mini; // exists only while the mini window is open
@property NSLayoutConstraint *hudBottom, *hintTop;

// Messages over the picture
@property NSVisualEffectView *hint;
@property NSTextField *hintTitle, *hintText, *badgeText;
@property NSButton *hintYes, *hintNo;
@property NSView *badge;
@property NSButton *badgeBtn; // Share, or Cancel while the copy is being made
@property NSView *numbers;
@property NSTextField *numbersText;
@property NSTimer *numbersTimer; // only while the numbers are switched on
@property NSView *typing;        // the text field for the PS5's keyboard
@property NSTextField *typeField;
@property NSLayoutConstraint *typeTop;
@property BOOL recording;
@property NSTimer *recTimer;

// Input
@property Gamepad *pad;
@property Keys *keys;
@property Mic *mic;
@property NSMenu *speakerMenu, *earMenu; // the devices to choose from
@property KeysEditor *keysEditor;
@property NSMenu *gameMenu;
@property NSPopUpButton *homeGame;
@property NSTextField *homeNote, *homeBuild;

- (void)say:(NSString *)s; // connection message, nil hides it; any thread
@end

extern App *gApp;
