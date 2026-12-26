// Small view classes used by the app window
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

// Invisible page: does not take the keyboard and mouse from the app's window
@interface QuietWeb : WKWebView
@end

// A small window above all apps. It never takes focus: you can type in another app with the game in the corner.
@interface MiniPanel : NSPanel
@property (copy) void (^onDouble)(void);
@end

// Buttons over the picture react to the first click even when the app is not active
@interface HudButton : NSButton
@end

// Something to look at only: clicks go to the picture behind it
@interface GhostView : NSView
@end
