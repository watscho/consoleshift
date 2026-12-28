// The window with Sony's own sign-in page. The app takes only the code at its end and does not read what is typed there.
#import <WebKit/WebKit.h>

@interface SignIn : NSObject <WKNavigationDelegate, WKUIDelegate, NSWindowDelegate>
@property (readonly) NSWindow *window;
@property (readonly) WKWebView *web;
@property (copy) void (^onCode)(NSString *code);
@property (copy) void (^onClose)(void); // the user does not want to
- (instancetype)initAs:(NSString *)name;
- (void)start; // loads the page
- (void)wait;  // the code is being checked
- (void)fail:(NSString *)why;
- (void)close; // without `onClose`
- (void)useBrowser:(id)x;
- (void)paste:(id)x;
@property (readonly) NSTextField *text, *pasted;
@end

#ifdef CONSOLESHIFT_TESTS
extern NSURL *gOpened; // what would have opened in the user's browser
#endif
