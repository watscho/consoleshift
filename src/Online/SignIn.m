#import "SignIn.h"
#import "Log.h"
#import "PSN.h"
#import "Web.h"

#ifdef CONSOLESHIFT_TESTS
NSURL *gOpened;
#endif

@implementation SignIn {
	NSTextField *_host;
	NSStackView *_all, *_other;
	NSButton *_switch;
	NSProgressIndicator *_spin;
	BOOL _done;
}

static NSTextField *line(NSString *s, double size, NSColor *c) {
	NSTextField *t = [NSTextField wrappingLabelWithString:s];
	t.font = [NSFont systemFontOfSize:size];
	t.textColor = c;
	t.selectable = NO;
	return t;
}

- (instancetype)initAs:(NSString *)name {
	self = [super init];
	NSTextField *head = line([NSString stringWithFormat:@"Sign in to PSN as “%@”", name], 15, NSColor.labelColor);
	head.font = [NSFont boldSystemFontOfSize:15];
	_text = line(@"", 12, NSColor.secondaryLabelColor);
	_spin = [NSProgressIndicator new];
	_spin.style = NSProgressIndicatorStyleSpinning;
	_spin.controlSize = NSControlSizeSmall;
	_spin.displayedWhenStopped = NO;
	NSImageView *lock = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"lock.fill"
	                                                              accessibilityDescription:@"Secure"]];
	lock.contentTintColor = NSColor.secondaryLabelColor;
	lock.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightRegular];
	_host = [NSTextField labelWithString:@""];
	_host.font = [NSFont systemFontOfSize:12];
	_host.lineBreakMode = NSLineBreakByTruncatingTail;
	NSStackView *where = [NSStackView stackViewWithViews:@[ lock, _host, _spin ]];
	where.spacing = 5;

	WKWebViewConfiguration *c = [WKWebViewConfiguration new];
	c.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore; // nothing of the sign-in stays on the Mac but the key PSN gives out
	_web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 480, 560) configuration:c];
	_web.navigationDelegate = self;
	_web.UIDelegate = self;

	_pasted = [NSTextField textFieldWithString:@""];
	_pasted.placeholderString = @"https://remoteplay.dl.playstation.net/remoteplay/redirect?code=…";
	_pasted.target = self;
	_pasted.action = @selector(paste:);
	_pasted.lineBreakMode = NSLineBreakByTruncatingTail;
	NSButton *go = [NSButton buttonWithTitle:@"Continue" target:self action:@selector(paste:)];
	_other = [NSStackView stackViewWithViews:@[
		line(@"1. Sign in on the page that has opened in your browser.", 13, NSColor.labelColor),
		line(@"2. At the end the browser shows a page with nothing but the word “redirect”. Copy its address from the address bar.", 13,
		     NSColor.labelColor),
		line(@"3. Paste it here within a minute or two, it is valid only for a short time:", 13, NSColor.labelColor), _pasted, go
	]];
	_other.orientation = NSUserInterfaceLayoutOrientationVertical;
	_other.alignment = NSLayoutAttributeLeading;
	_other.spacing = 12;
	_other.hidden = YES;

	_switch = [NSButton buttonWithTitle:@"Use My Browser…" target:self action:@selector(useBrowser:)];
	_switch.toolTip = @"For a passkey, or if the page does not work here";
	NSButton *no = [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(cancel:)];
	no.keyEquivalent = @"\e";
	NSView *gap = [NSView new];
	[gap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
	NSStackView *foot = [NSStackView stackViewWithViews:@[ _switch, gap, no ]];

	_all = [NSStackView stackViewWithViews:@[ head, _text, where, _web, _other, foot ]];
	_all.orientation = NSUserInterfaceLayoutOrientationVertical;
	_all.alignment = NSLayoutAttributeLeading;
	_all.spacing = 10;
	_all.edgeInsets = NSEdgeInsetsMake(18, 20, 16, 20);
	for (NSView *v in @[ head, _text, _web, _other, foot, _pasted ]) [v.widthAnchor constraintEqualToConstant:480].active = YES;
	[_web.heightAnchor constraintEqualToConstant:560].active = YES;
	_window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 520, 700)
	                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
	                                        backing:NSBackingStoreBuffered
	                                          defer:NO];
	_window.title = @"Sign In to PSN";
	_window.releasedWhenClosed = NO;
	_window.delegate = self;
	_window.contentView = _all;
	[self say:nil];
	[self fit];
	[_window center];
	return self;
}

- (void)say:(NSString *)s {
	_text.stringValue =
	    s ?: @"This is Sony's own page. ConsoleShift doesn't read or keep your password, it only gets a key for Remote Play from PSN.";
	_text.textColor = s ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
}

- (void)fit {
	[_all layoutSubtreeIfNeeded];
	[_window setContentSize:NSMakeSize(520, _all.fittingSize.height)];
}

- (void)start {
	_done = NO;
	[_spin startAnimation:nil];
	NSURL *page = psnPage();
	_host.stringValue = page.host ?: @"";
#ifdef CONSOLESHIFT_TESTS
	if (gWebTo) return; // the test brings a page of its own
#endif
	if (page) [_web loadRequest:[NSURLRequest requestWithURL:page]];
}

- (void)wait {
	[self say:nil];
	_text.stringValue = @"Signed in, asking PSN for your PS5…";
	[_spin startAnimation:nil];
}

- (void)fail:(NSString *)why {
	[_spin stopAnimation:nil];
	[self say:why];
	[self fit];
	if (_other.hidden) [self start];
	_done = NO;
}

- (void)close {
	_onClose = nil;
	[_window close];
}

- (void)cancel:(id)x {
	[_window close];
}

- (void)windowWillClose:(NSNotification *)n {
	[_web stopLoading];
	_web.navigationDelegate = nil;
	_web.UIDelegate = nil;
	void (^told)(void) = _onClose;
	_onClose = nil;
	_onCode = nil;
	if (told) told();
}

- (void)took:(NSString *)code {
	if (_done || !_onCode) return;
	_done = YES;
	LogLine(@"PSN sign-in: the page is through");
	_onCode(code);
}

#pragma mark - The page

- (void)webView:(WKWebView *)v
    decidePolicyForNavigationAction:(WKNavigationAction *)a
                    decisionHandler:(void (^)(WKNavigationActionPolicy))ok {
	NSURL *u = a.request.URL;
	if (a.targetFrame && !a.targetFrame.isMainFrame)
		return ok(WKNavigationActionPolicyAllow); // parts of the page, such as its check for robots
	NSString *code = psnCode(u);
	BOOL own = psnOwn(u) || [u.absoluteString isEqual:@"about:blank"];
	ok(own && !code ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
	if (code)
		[self took:code];
	else if (!own && a.navigationType == WKNavigationTypeLinkActivated)
		[self open:u];
}

// Links that want a new window: help, a forgotten password, a new account
- (WKWebView *)webView:(WKWebView *)v
    createWebViewWithConfiguration:(WKWebViewConfiguration *)c
               forNavigationAction:(WKNavigationAction *)a
                    windowFeatures:(WKWindowFeatures *)f {
	[self open:a.request.URL];
	return nil;
}

- (void)open:(NSURL *)u {
	if (![u.scheme isEqual:@"https"]) return;
#ifdef CONSOLESHIFT_TESTS
	if (gWebTo) {
		gOpened = u;
		return;
	}
#endif
	[NSWorkspace.sharedWorkspace openURL:u];
}

- (void)webView:(WKWebView *)v didStartProvisionalNavigation:(WKNavigation *)n {
	[_spin startAnimation:nil];
}

- (void)webView:(WKWebView *)v didCommitNavigation:(WKNavigation *)n {
	_host.stringValue = v.URL.host ?: @"";
}

- (void)webView:(WKWebView *)v didFinishNavigation:(WKNavigation *)n {
	[_spin stopAnimation:nil];
}

- (void)webView:(WKWebView *)v didFailNavigation:(WKNavigation *)n withError:(NSError *)e {
	[_spin stopAnimation:nil];
}

- (void)webView:(WKWebView *)v didFailProvisionalNavigation:(WKNavigation *)n withError:(NSError *)e {
	[_spin stopAnimation:nil];
	if (![e.domain isEqual:NSURLErrorDomain] || e.code == NSURLErrorCancelled) return; // our own stop at the end is no error
	LogLine(@"PSN sign-in: the page does not load, error %ld", (long)e.code);
	[self say:[@"The page doesn't load. " stringByAppendingString:e.localizedDescription]];
	[self fit];
}

#pragma mark - The user's own browser

- (void)useBrowser:(id)x {
	BOOL other = _other.hidden;
	[_web stopLoading];
	_other.hidden = !other;
	_web.hidden = _host.superview.hidden = other;
	_switch.title = other ? @"Sign In Here" : @"Use My Browser…";
	[self say:nil];
	[self fit];
	if (!other) return [self start];
	NSURL *page = psnPage();
	if (page) [self open:page];
	[_window makeFirstResponder:_pasted];
}

- (void)paste:(id)x {
	NSString *s = [_pasted.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet], *code;
	if (!s.length) return;
	if ((code = psnCode([NSURL URLWithString:s]))) return [self took:code];
	[self say:@"This isn't the address from the end of the sign-in. It begins with https://remoteplay.dl.playstation.net and has a code in "
	          @"it."];
	[self fit];
}

@end
