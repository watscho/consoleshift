// Adding an account: ID lookup and linking with the code from the PS5
#import "AppInternal.h"

static void onRegist(ChiakiRegistEvent *e, void *user) {
	NSDictionary *key = nil;
	if (e->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS) {
		ChiakiRegisteredHost *h = e->registered_host;
		key = @{
			@"target" : @(h->target),
			@"regist_key" : [NSData dataWithBytes:h->rp_regist_key length:sizeof h->rp_regist_key],
			@"rp_key" : [NSData dataWithBytes:h->rp_key length:sizeof h->rp_key],
			@"host" : (__bridge NSString *)user
		};
	}
	LogLine(@"pairing: %@", key ? @"done" : @"failed");
	dispatch_async(dispatch_get_main_queue(), ^{ [gApp paired:key]; });
}

// Finds the ID by nickname at psntools.com: only the ID, only on the button. The site's owners allowed this app's author to do so.
// The page loads inside the app and is not shown. The app does not get around the site's "are you human" check:
// if the site wants it done by hand, the lookup simply ends with nothing and the ID can be typed in.
NSURL *nickURL(NSString *nick) {
	nick = [nick stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	if ([nick rangeOfString:@"^[A-Za-z0-9_-]{3,16}$" options:NSRegularExpressionSearch].location == NSNotFound) return nil;
	return [NSURL URLWithString:[@"https://www.psntools.com/psn/checker/" stringByAppendingString:nick]];
}

// Take the number only if the page has this nickname and says Account ID next to the number
static NSString *const kReadID =
    @"(nick=>{const t=document.body?document.body.innerText:'';if(!t.toLowerCase().includes(nick.toLowerCase()))return '';"
     "for(const m of t.matchAll(/(?<!\\d)\\d{16,20}(?!\\d)/g))if(/account\\s*id/i.test(t.slice(Math.max(0,m.index-160),m.index)))return "
     "m[0];"
     "const "
     "b=[...document.querySelectorAll('[role=tab]')].find(e=>/^account$/"
     "i.test(e.innerText.trim()));if(b&&b.getAttribute('aria-selected')!=='true')b.click();return ''})";

@implementation App (Pairing)

- (void)showPair {
	NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 460, 400)
	                                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
	                                            backing:NSBackingStoreBuffered
	                                              defer:NO];
	w.title = @"Add Account";
	w.releasedWhenClosed = NO;
	w.delegate = self;
	NSTextField *z = [self label:@"1. Name in the list" size:13];
	z.font = [NSFont boldSystemFontOfSize:13];
	self.nameField = [NSTextField textFieldWithString:@""];
	self.nameField.placeholderString = @"Anything, such as your nickname";
	NSTextField *a = [self label:@"2. PlayStation account" size:13];
	a.font = [NSFont boldSystemFontOfSize:13];
	NSTextField *a2 = [self label:@"Enter the PSN nickname and the account ID will be found on psntools.com. No sign-in is needed."
	                         size:12];
	a2.textColor = NSColor.secondaryLabelColor;
	self.nickField = [NSTextField textFieldWithString:@""];
	self.nickField.placeholderString = @"PSN nickname";
	self.nickBtn = [NSButton buttonWithTitle:@"Find by Nickname" target:self action:@selector(byNick:)];
	NSStackView *how = [NSStackView stackViewWithViews:@[ self.nickField, self.nickBtn ]];
	how.spacing = 8;
	self.nickSpin = [NSProgressIndicator new];
	self.nickSpin.style = NSProgressIndicatorStyleSpinning;
	self.nickSpin.controlSize = NSControlSizeSmall;
	self.nickSpin.hidden = YES;
	self.nickMsg = [self label:@"" size:12];
	self.nickRow = [NSStackView stackViewWithViews:@[ self.nickSpin, self.nickMsg ]];
	self.nickRow.spacing = 8;
	self.nickRow.hidden = YES;
	self.idField = [NSTextField textFieldWithString:@""];
	self.idField.placeholderString = @"Account ID (filled in for you, or paste it)";
	NSTextField *b = [self label:@"3. Code from the PS5" size:13];
	b.font = [NSFont boldSystemFontOfSize:13];
	NSTextField *b2 = [self label:@"On the PS5: Settings → System → Remote Play. Turn it on and choose Link Device. The PS5 must be signed "
	                              @"in to this same account. Keep that screen open until the account is added."
	                         size:12];
	b2.textColor = NSColor.secondaryLabelColor;
	self.pinField = [NSTextField textFieldWithString:@""];
	self.pinField.placeholderString = @"8 digits";
	self.pairMsg = [self label:@"" size:12];
	self.ipHint = [self label:@"PS5 address, in case the app can't find it. It is shown in the PS5 network settings as IPv4." size:12];
	self.ipHint.textColor = NSColor.secondaryLabelColor;
	self.ipField = [NSTextField textFieldWithString:@""];
	self.ipField.placeholderString = @"192.168.…";
	self.ipHint.hidden = self.ipField.hidden = YES; // appear only if the PS5 was not found
	self.pairBtn = [NSButton buttonWithTitle:@"Add" target:self action:@selector(pair:)];
	self.pairBtn.keyEquivalent = @"\r";
	NSStackView *s = [NSStackView stackViewWithViews:@[
		z, self.nameField, a, a2, how, self.nickRow, self.idField, b, b2, self.pinField, self.ipHint, self.ipField, self.pairBtn,
		self.pairMsg
	]];
	s.orientation = NSUserInterfaceLayoutOrientationVertical;
	s.alignment = NSLayoutAttributeLeading;
	s.spacing = 8;
	s.edgeInsets = NSEdgeInsetsMake(20, 20, 20, 20);
	[s setCustomSpacing:18 afterView:self.nameField];
	[s setCustomSpacing:18 afterView:self.idField];
	[s setCustomSpacing:14 afterView:self.pinField];
	for (NSView *f in @[ a2, b2, how, self.nickRow, self.nameField, self.idField, self.pairMsg, self.ipHint ])
		[f.widthAnchor constraintEqualToConstant:420].active = YES;
	[self.pinField.widthAnchor constraintEqualToConstant:140].active = YES;
	[self.ipField.widthAnchor constraintEqualToConstant:140].active = YES;
	w.contentView = s;
	[s.widthAnchor constraintEqualToConstant:460].active = YES;
	[w setContentSize:NSMakeSize(460, s.fittingSize.height)];
	[w center];
	self.pairWin = w;
	[w makeKeyAndOrderFront:nil];
	[w makeFirstResponder:self.nameField];
}

- (void)fitPair {
	NSView *v = self.pairWin.contentView;
	[v layoutSubtreeIfNeeded];
	[self.pairWin setContentSize:NSMakeSize(460, v.fittingSize.height)];
}

- (void)byNick:(id)x {
	if (self.web) {
		[self endLookup:nil];
		return;
	} // during a lookup the same button cancels it
	if (!self.pairBtn.enabled) return;
	NSURL *u = nickURL(self.nickField.stringValue);
	if (!u) {
		[self nickSay:@"A PSN nickname has 3–16 letters, digits, hyphens or underscores."];
		return;
	}
	WKWebViewConfiguration *cf = [WKWebViewConfiguration new];
	cf.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;          // do not keep the site's cookies
	cf.preferences.inactiveSchedulingPolicy = WKInactiveSchedulingPolicyNone; // do not fall asleep when another window covers the app
	NSView *clip = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)];
	clip.wantsLayer = YES;
	clip.layer.masksToBounds = YES;
	clip.accessibilityHidden = YES;
	self.web = [[QuietWeb alloc] initWithFrame:NSMakeRect(0, 0, 720, 640) configuration:cf];
	self.web.navigationDelegate = self;
	[clip addSubview:self.web];
	[self.pairWin.contentView addSubview:clip];
	self.nickBtn.title = @"Cancel";
	self.nickField.enabled = self.idField.enabled = self.pairBtn.enabled = NO;
	self.nickSpin.hidden = NO;
	[self.nickSpin startAnimation:nil];
	[self nickSay:[NSString stringWithFormat:@"Looking up “%@”… This can take up to a minute.", u.lastPathComponent]];
	_webTick = 0;
#ifdef CONSOLESHIFT_TESTS
	if (![NSProcessInfo.processInfo.arguments containsObject:@"--nicktest"]) // this test must not bother the site
#endif
		[self.web loadRequest:[NSURLRequest requestWithURL:u]];
	self.webTimer = [NSTimer scheduledTimerWithTimeInterval:0.7
	                                                 target:self
	                                               selector:@selector(readWeb)
	                                               userInfo:u.lastPathComponent
	                                                repeats:YES];
}

- (void)nickSay:(NSString *)t {
	self.nickMsg.stringValue = t ?: @"";
	self.nickRow.hidden = !t.length;
	[self fitPair];
}

- (void)endLookup:(NSString *)t {
	if (!self.web) return;
	[self.webTimer invalidate];
	self.webTimer = nil;
	[self.web stopLoading];
	self.web.navigationDelegate = nil;
	[self.web.superview removeFromSuperview];
	self.web = nil;
	[self.nickSpin stopAnimation:nil];
	self.nickSpin.hidden = YES;
	self.nickBtn.title = @"Find by Nickname";
	self.nickField.enabled = self.idField.enabled = self.pairBtn.enabled = YES;
	[self nickSay:t];
}

// Never leave the lookup page: the site's sign-in and paid features are not needed here
- (void)webView:(WKWebView *)v
    decidePolicyForNavigationAction:(WKNavigationAction *)a
                    decisionHandler:(void (^)(WKNavigationActionPolicy))ok {
	NSURL *u = a.request.URL;
	BOOL frame = a.targetFrame && !a.targetFrame.isMainFrame;
	ok(frame || ([@[ @"www.psntools.com", @"psntools.com" ] containsObject:u.host ?: @""] && [u.path hasPrefix:@"/psn/checker"])
	       ? WKNavigationActionPolicyAllow
	       : WKNavigationActionPolicyCancel);
}

- (void)webView:(WKWebView *)v didFailProvisionalNavigation:(WKNavigation *)n withError:(NSError *)e {
	if (![e.domain isEqual:NSURLErrorDomain] || e.code == NSURLErrorCancelled) return; // a cancelled load is not an error
	[self endLookup:[NSString stringWithFormat:@"Couldn't reach psntools.com: %@", e.localizedDescription]];
}

- (void)readWeb {
	NSString *nick = self.webTimer.userInfo;
	if (!nick || !self.web) return;
	// The site hangs sometimes: reload once after 20 seconds, give up after a minute
	if (++_webTick == 30)
		[self.web reload];
	else if (_webTick > 88) {
		[self
		    endLookup:[NSString stringWithFormat:@"Couldn't find the ID of “%@”. Check the nickname and try again, or paste the ID below.",
		                                         nick]];
		return;
	}
	WKWebView *me = self.web;
	[me evaluateJavaScript:[NSString stringWithFormat:@"%@('%@')", kReadID, nick]
	     completionHandler:^(id v, NSError *e) {
		     uint8_t id8[8];
		     if (self.web != me || ![v isKindOfClass:NSString.class] || !parseAccount(v, id8)) return;
		     self.idField.stringValue = v;
		     if (!self.nameField.stringValue.length) self.nameField.stringValue = nick;
		     [self endLookup:[NSString stringWithFormat:@"Found the ID of “%@”. Now enter the code from the PS5.", nick]];
		     if (!self.pinField.stringValue.length) [self.pairWin makeFirstResponder:self.pinField];
	     }];
}

- (void)pair:(id)x {
	if (!self.idField.stringValue.length && self.nickField.stringValue.length) {
		[self byNick:nil];
		return;
	} // Enter after the nickname starts the lookup
	if (_registActive) {
		self.pairMsg.stringValue = @"The previous attempt is still finishing. Wait a couple of seconds.";
		return;
	}
	uint8_t acc[8];
	NSString *pin = [[self.pinField.stringValue componentsSeparatedByCharactersInSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet]
	    componentsJoinedByString:@""];
	if (!parseAccount(self.idField.stringValue, acc)) {
		self.pairMsg.stringValue = @"This doesn't look like an account ID. It should be 15–20 digits, or 12 characters ending in “=”.";
		return;
	}
	if (pin.length != 8) {
		self.pairMsg.stringValue = @"The code must have 8 digits.";
		return;
	}
	self.pairBtn.enabled = NO;
	self.pairMsg.stringValue = @"Looking for the PS5…";
	NSString *ip = [self.ipField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
	if (!ip.length) ip = self.accounts.firstObject[@"host"] ?: @"";
	NSData *accD = _pairAcc = [NSData dataWithBytes:acc length:8];
	_pairName = [self.nameField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	dispatch_async(self.ctl, ^{
		Found f = {0};
		BOOL ok = findPS5(ip.UTF8String, NULL, YES, &f);
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!self.pairWin) return;
			if (!ok) {
				self.pairBtn.enabled = YES;
				self.ipHint.hidden = self.ipField.hidden = NO;
				self.pairMsg.stringValue = @"PS5 not found. Make sure it is on, on the same network as this Mac, and that you allowed "
				                           @"local network access. Try again or enter the PS5 address.";
				[self fitPair];
				return;
			}
			self.pairMsg.stringValue = @"PS5 found, connecting…";
			self->_registHost = @(f.ip);
			self->_registConsole = @(f.id);
			ChiakiRegistInfo info = {.target = CHIAKI_TARGET_PS5_1,
			                         .host = self->_registHost.UTF8String,
			                         .broadcast = false,
			                         .pin = (uint32_t)strtoul(pin.UTF8String, NULL, 10)};
			memcpy(info.psn_account_id, accD.bytes, 8);
			self->_registActive = chiaki_regist_start(&self->_regist, &gCLog, &info, onRegist, (__bridge void *)self->_registHost) ==
			                      CHIAKI_ERR_SUCCESS;
			if (!self->_registActive) [self paired:nil];
		});
	});
}

- (void)paired:(NSDictionary *)key {
	if (_registActive) {
		chiaki_regist_stop(&_regist);
		chiaki_regist_fini(&_regist);
		_registActive = NO;
	}
	self.pairBtn.enabled = YES;
	if (!key) {
		self.pairMsg.stringValue =
		    @"That didn't work. Check that the ID belongs to the account showing the code on the PS5, and that the code hasn't changed.";
		[self fitPair];
		return;
	}
	NSMutableDictionary *k = [key mutableCopy];
	k[@"account"] = _pairAcc;
	k[@"console"] = _registConsole ?: @""; // also when it is empty: the number of an earlier PS5 must not stay
	NSDictionary *acc = putAccount(self.accounts, k, _pairName);
	BOOL ok = saveAccounts(self.accounts);
	NSWindow *p = self.pairWin;
	self.pairWin = nil;
	[p close];
	[self showHome:ok ? [NSString stringWithFormat:@"“%@” added. Close the code screen on the PS5 and click Connect.", acc[@"name"]]
	                  : @"The account was added, but the list couldn't be saved to disk."];
}

- (void)addAccount:(id)x {
	if (atomic_load(&gRunning)) return;
	if (!self.pairWin)
		[self showPair];
	else
		[self.pairWin makeKeyAndOrderFront:nil];
}

- (void)askLoginPin:(BOOL)wrong {
	dispatch_async(dispatch_get_main_queue(), ^{
		NSAlert *a = [NSAlert new];
		a.messageText = wrong ? @"Wrong passcode" : @"The PS5 asks for a login passcode";
		a.informativeText = @"These are the 4 digits you enter when you log in to your profile on the PS5.";
		NSTextField *f = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 120, 24)];
		a.accessoryView = f;
		[a addButtonWithTitle:@"Done"];
		[a addButtonWithTitle:@"Cancel"];
		if ([a runModal] == NSAlertFirstButtonReturn && atomic_load(&gLive)) {
			const char *p = f.stringValue.UTF8String;
			chiaki_session_set_login_pin(&gSession, (const uint8_t *)p, strlen(p));
		}
	});
}

@end
