// Local or Online: the choice next to every account, signing in to PSN, the address of the home, and both ways to the PS5 over the internet
#import "AppInternal.h"
#import "PSN.h"
#import "Router.h"
#import "SignIn.h"
#import "Web.h"

enum { ASK_HOME = 10, SIGN_IN, SIGN_OUT };
enum { CALLS = 5 }; // through PSN in a row without a picture, then it is time to say what is wrong
// A PS5 that was called 4 s after a session did not hear it, twice out of two times, and only after 30 s the library gives up. 3 s more go
// by until the call is out
double gCallWait = 8;

static NSString *const kPorts = @"port 9295 (TCP) and ports 9296, 9297 and 9302 (UDP)";
static NSString *const kNoPS5 = @"PSN knows no PS5 with Remote Play for “%@”. On the PS5, sign in with this account and turn on Settings → "
                                @"System → Remote Play → Enable Remote Play.";
static NSString *const kVpn = @"A VPN is on, and it often gets in the way.";

NSString *wayName(Route w) { return w == WAY_PSN ? @"Online: PSN" : w == WAY_ADDRESS ? @"Online: Home Address" : @"Local"; }

static BOOL signedIn(NSDictionary *a) { return [a[@"psn"][@"refresh"] length] > 0; }

// A number such as 203.0.113.5 or a name such as home.example.com, nil if it is neither
NSString *homeName(NSString *s) {
	s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	NSString *part = @"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?", *name = [NSString stringWithFormat:@"^%@(?:\\.%@)+$", part, part];
	if (s.length > 253 || [s rangeOfString:name options:NSRegularExpressionSearch].location == NSNotFound) return nil;
	struct in_addr ip;
	BOOL number = [s rangeOfString:@"[^0-9.]" options:NSRegularExpressionSearch].location == NSNotFound;
	return number && inet_pton(AF_INET, s.UTF8String, &ip) != 1 ? nil : s;
}

// The PS5 is there, but the way to it is not: what to try
static NSString *elsewhere(void) {
	return vpnOn() ? [kVpn stringByAppendingString:@" Turn it off and connect again."]
	               : @"Try another network, for example the hotspot of a phone, or choose Online: Home Address.";
}

static NSString *trouble(PsnEnd e, NSString *name) {
	switch (e) {
		case PSN_SIGNIN: return [NSString stringWithFormat:@"The PSN sign-in for “%@” is over. Click Connect to sign in again.", name];
		case PSN_OFFLINE: return @"PSN doesn't answer. Check the Mac's internet connection.";
		case PSN_NONE: return [NSString stringWithFormat:kNoPS5, name];
		case PSN_ASLEEP:
			return [@"The PS5 didn't answer to a call through PSN. It may be off, or not connected to the internet.\n\n"
			    stringByAppendingString:kWakeHint];
		case PSN_NOWAY:
			return [@"PSN found the PS5, but no direct way leads to it from this network. " stringByAppendingString:elsewhere()];
		default: return @"PSN refused the connection. Try again in a few minutes.";
	}
}

@implementation App (Online)

#pragma mark - The choice in the list

- (NSPopUpButton *)wayMenu:(NSDictionary *)a {
	NSPopUpButton *b = [NSPopUpButton new];
	b.controlSize = NSControlSizeSmall;
	b.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	b.identifier = a[@"uid"];
	b.target = self;
	b.action = @selector(pickWay:);
	b.toolTip = @"Whether you play at home or over the internet";
	b.accessibilityLabel = [@"Local or Online for " stringByAppendingString:a[@"name"]];
	void (^add)(NSString *, NSString *, int) = ^(NSString *t, NSString *sub, int tag) {
		[b addItemWithTitle:t];
		b.lastItem.subtitle = sub;
		b.lastItem.tag = tag;
	};
	NSString *ps5 = a[@"psn"][@"ps5"];
	add(wayName(WAY_LOCAL), @"The Mac and the PS5 are on the same network", WAY_LOCAL);
	add(wayName(WAY_PSN), signedIn(a) && ps5 ? [@"From anywhere, to " stringByAppendingString:ps5] : @"From anywhere, with a PSN sign-in",
	    WAY_PSN);
	add(wayName(WAY_ADDRESS), a[@"home"] ? @"From anywhere, to the address you gave" : @"From anywhere, if you can set up your router",
	    WAY_ADDRESS);
	[b.menu addItem:NSMenuItem.separatorItem];
	add(@"Home Address…", nil, ASK_HOME);
	if (signedIn(a))
		add(@"Sign Out of PSN", nil, SIGN_OUT);
	else
		add(@"Sign In to PSN…", nil, SIGN_IN);
	[b selectItemWithTag:wayOf(a)];
	return b;
}

- (void)pickWay:(NSPopUpButton *)b {
	NSMutableDictionary *a = [self find:b.identifier];
	int tag = (int)b.selectedItem.tag;
	[b selectItemWithTag:wayOf(a)]; // the row is drawn anew once something has really changed
	if (!a || tag == (int)wayOf(a)) return;
	NSMutableDictionary *use = [a mutableCopy];
	if (tag <= WAY_ADDRESS) setWay(use, tag);
	switch (tag) {
		case SIGN_OUT: return [self signOut:a];
		case SIGN_IN: return [self signIn:a then:nil];
		case ASK_HOME: return [self askHome:a then:nil];
	}
	if (![self readyFor:use then:nil]) return;
	setWay(a, tag);
	[self wayChanged:nil];
}

// What was known about the PS5 came over the other way
- (void)wayChanged:(NSString *)msg {
	BOOL kept = saveAccounts(self.accounts);
	if (atomic_load(&gRunning)) return; // connected from the menu bar meanwhile
	_state = _misses = _expect = 0;
	_seenAt = nil;
	[self showHome:kept ? msg : @"Couldn't save the account list."];
}

// NO: something is missing for this way, and the user is asked for it. `then` comes once it is there.
- (BOOL)readyFor:(NSDictionary *)a then:(void (^)(void))then {
	NSMutableDictionary *kept = [self find:a[@"uid"]];
	if (kept && wayOf(a) == WAY_PSN && !signedIn(a)) {
		[self signIn:kept then:then];
		return NO;
	}
	if (kept && wayOf(a) == WAY_ADDRESS && ![a[@"home"] length]) {
		[self askHome:kept then:then];
		return NO;
	}
	return YES;
}

#pragma mark - The address of the home

- (void)askHome:(NSMutableDictionary *)a then:(void (^)(void))then {
	NSAlert *q = [NSAlert new];
	q.messageText = @"The address of your home on the internet";
	q.informativeText = [NSString
	    stringWithFormat:@"A number or a name. The router at home has to pass %@ on to the PS5. Signing in to PSN is "
	                     @"easier and safer: no port has to be open.",
	                     kPorts];
	NSTextField *f = self.farField = [NSTextField textFieldWithString:a[@"home"] ?: @""];
	f.placeholderString = @"203.0.113.5 or home.example.com";
	self.farFind = [NSButton buttonWithTitle:@"Find" target:self action:@selector(findHome:)];
	self.farFind.identifier = a[@"uid"];
	self.farFind.toolTip = @"Asks a public server for the address of the network this Mac is on";
	self.farSay = [self label:@"At home now? Find fills the address in." size:11];
	self.farSay.textColor = NSColor.secondaryLabelColor;
	NSStackView *row = [NSStackView stackViewWithViews:@[ f, self.farFind ]], *all = [NSStackView stackViewWithViews:@[ row, self.farSay ]];
	all.orientation = NSUserInterfaceLayoutOrientationVertical;
	all.alignment = NSLayoutAttributeLeading;
	all.spacing = 6;
	[f.widthAnchor constraintEqualToConstant:216].active = YES;
	[self.farSay.widthAnchor constraintEqualToConstant:290].active = YES;
	all.frame = NSMakeRect(0, 0, 290, 62);
	q.accessoryView = all;
	NSButton *save = [q addButtonWithTitle:@"Save"];
	[q addButtonWithTitle:@"Cancel"];
	q.window.initialFirstResponder = f;
	BOOL had = [a[@"home"] length] > 0;
	void (^check)(void) = ^{ save.enabled = homeName(f.stringValue) || (had && !f.stringValue.length); };
	check();
	id watch = [NSNotificationCenter.defaultCenter addObserverForName:NSControlTextDidChangeNotification
	                                                           object:f
	                                                            queue:nil
	                                                       usingBlock:^(NSNotification *n) { check(); }];
	_farCheck = check;
	[q beginSheetModalForWindow:self.win
	          completionHandler:^(NSModalResponse r) {
		          [NSNotificationCenter.defaultCenter removeObserver:watch];
		          self->_farCheck = nil;
		          self.farField = self.farSay = nil;
		          self.farFind = nil;
		          if (r != NSAlertFirstButtonReturn) return;
		          NSString *home = homeName(f.stringValue);
		          if (!home && f.stringValue.length) return;
		          a[@"home"] = home;
		          if (home)
			          setWay(a, WAY_ADDRESS);
		          else if (wayOf(a) == WAY_ADDRESS)
			          setWay(a, WAY_LOCAL);
		          [self wayChanged:nil];
		          if (home && then) then();
	          }];
}

- (void)findHome:(NSButton *)b {
	NSTextField *f = self.farField, *t = self.farSay;
	NSString *inside = [self find:b.identifier][@"host"];
	b.enabled = NO;
	t.stringValue = @"Asking…";
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		NSString *found = homeAddress(inside);
		dispatch_async(dispatch_get_main_queue(), ^{
			if (self.farField != f) return;
			b.enabled = YES;
			t.stringValue = found ? @"This is where the Mac is now. Many providers change it from time to time."
			                      : @"No answer. Check the internet connection.";
			if (!found) return;
			f.stringValue = found;
			if (self->_farCheck) self->_farCheck();
		});
	});
}

#pragma mark - Signing in

- (void)signIn:(NSMutableDictionary *)a then:(void (^)(void))then {
	if (self.sign) return [self.sign.window makeKeyAndOrderFront:nil];
	SignIn *s = self.sign = [[SignIn alloc] initAs:a[@"name"]];
	__weak App *me = self;
	__weak SignIn *asked = s;
	s.onClose = ^{ me.sign = nil; };
	NSString *uid = a[@"uid"];
	s.onCode = ^(NSString *code) {
		[me.sign wait];
		dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
			NSDictionary *key = nil;
			NSData *who = nil;
			NSArray *list = nil;
			PsnEnd e = psnBegin(code, &key), seen = PSN_OK;
			if (e == PSN_OK) e = psnWho(key[@"token"], &who);
			if (e == PSN_OK) seen = psnConsoles(key[@"token"], &list);
			dispatch_async(dispatch_get_main_queue(), ^{
				if (!asked || me.sign != asked) return; // the user has closed the window
				if (e == PSN_OK)
					[me signed:uid key:key who:who consoles:list seen:seen then:then];
				else
					[asked fail:e == PSN_OFFLINE ? trouble(e, nil) : @"PSN didn't accept the sign-in. Try once more."];
			});
		});
	};
	[s.window makeKeyAndOrderFront:nil];
	[s start];
}

- (void)signed:(NSString *)uid
           key:(NSDictionary *)key
           who:(NSData *)who
      consoles:(NSArray<NSDictionary *> *)list
          seen:(PsnEnd)seen
          then:(void (^)(void))then {
	NSMutableDictionary *a = [self find:uid];
	if (!a) return [self.sign close];
	if (a[@"account"] && ![a[@"account"] isEqual:who])
		return [self.sign
		    fail:[NSString stringWithFormat:@"This was another PSN account, not the one of “%@”. Sign in with the right one.", a[@"name"]]];
	a[@"account"] = who; // missing in accounts from the first version
	NSMutableDictionary *p = [a[@"psn"] mutableCopy] ?: [NSMutableDictionary dictionary];
	[p addEntriesFromDictionary:key];
	a[@"psn"] = p;
	setWay(a, WAY_PSN);
	LogLine(@"PSN sign-in: done");
	[self.sign close];
	self.sign = nil;
	void (^go)(NSDictionary *) = ^(NSDictionary *one) {
		if (one) [p addEntriesFromDictionary:one];
		[self wayChanged:one ? [NSString stringWithFormat:@"Signed in. PSN sees “%@”, so you can play from anywhere now.", one[@"ps5"]]
		                 : seen == PSN_NONE ? [@"Signed in. " stringByAppendingFormat:kNoPS5, a[@"name"]]
		                                    : @"Signed in."];
		if (then && seen != PSN_NONE && (one || list.count < 2)) then(); // nobody goes on after Cancel in “Which PS5?”
	};
	if (list.count > 1)
		[self whichPS5:list then:go];
	else
		go(list.firstObject);
}

- (void)signOut:(NSMutableDictionary *)a {
	a[@"psn"] = nil;
	if (wayOf(a) == WAY_PSN) setWay(a, WAY_LOCAL);
	[self wayChanged:nil];
}

- (void)whichPS5:(NSArray<NSDictionary *> *)list then:(void (^)(NSDictionary *))then {
	NSAlert *q = [NSAlert new];
	q.messageText = @"Which PS5?";
	q.informativeText = @"PSN knows several for this account.";
	NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 240, 26) pullsDown:NO];
	for (NSDictionary *c in list) [b.menu addItemWithTitle:c[@"ps5"] action:nil keyEquivalent:@""]; // two may have the same name
	[b selectItemAtIndex:0];
	q.accessoryView = b;
	[q addButtonWithTitle:@"Choose"];
	[q addButtonWithTitle:@"Cancel"];
	[q beginSheetModalForWindow:self.win
	          completionHandler:^(NSModalResponse r) { then(r == NSAlertFirstButtonReturn ? list[b.indexOfSelectedItem] : nil); }];
}

#pragma mark - The ways, on the ctl queue

// At one address on the internet. NO: it makes no sense to try now, and the screen says why.
- (BOOL)ask:(NSDictionary *)k found:(Found *)f {
	if (!_wakeFailed) [self say:@"Looking for the PS5 at your home…"];
	char ip[INET_ADDRSTRLEN];
	if (!lookUp([k[@"home"] UTF8String], ip)) {
		[self
		    say:[NSString
		            stringWithFormat:@"Couldn't look up “%@”. Check the Mac's internet connection and the home address. I'll keep trying.",
		                             k[@"home"]]];
		return NO;
	}
	if (askPS5(ip, [k[@"console"] UTF8String], f)) return f->code != 620 || [self rouse:k[@"regist_key"] at:f];
	if (f->other) {
		LogLine(@"a PS5 answered, but not the one of this account");
		[self say:@"Another PS5 answers at your home address, not the one the account was added on."];
		return NO;
	}
	// Silence says little: the router may pass on no more than playing needs
	LogLine(@"no answer about the status, connecting anyway");
	strlcpy(f->ip, ip, sizeof f->ip);
	return YES;
}

- (void)sayNoHome {
	[self say:[NSString
	              stringWithFormat:@"The PS5 at your home doesn't answer. It must be on or in rest mode, and the router has to pass %@ on "
	                               @"to it. If you are at home, choose Local. I'll keep trying.%@",
	                               kPorts, vpnOn() ? [@"\n\n" stringByAppendingString:kVpn] : @""]];
}

// Through PSN: Sony calls the PS5, also out of its rest mode, and both sides look for a direct way. NULL: not this time.
- (ChiakiHolepunchSession)call:(NSDictionary *)k found:(Found *)f {
	if (_lastEnd && CACurrentMediaTime() - _lastEnd < gCallWait) {
		[self say:@"The PS5 is still closing the last connection. Wait a few seconds…"];
		while (atomic_load(&gWant) && CACurrentMediaTime() - _lastEnd < gCallWait) usleep(100000);
		if (!atomic_load(&gWant)) return NULL;
	}
	_calls++;
	if (_calls == 1) [self say:@"Asking PSN for your PS5…"];
	PsnEnd end = PSN_OK;
	NSString *token = [self token:k[@"uid"] end:&end];
	NSData *duid = token ? [self console:k[@"uid"] token:token end:&end] : nil;
	ChiakiHolepunchSession way = NULL;
	if (duid)
		way = psnReach(
		    token, duid, ^BOOL { return atomic_load(&gWant); },
		    ^(PsnStep s) {
			    LogLine(@"PSN: %@", s == PSN_WAKING     ? @"calling the console"
			                        : s == PSN_PUNCHING ? @"looking for a way"
			                                            : @"asking for a session");
			    if (s == PSN_WAKING) [self say:@"Calling the PS5 through PSN. If it is in rest mode, this can take a minute…"];
			    if (s == PSN_PUNCHING)
				    [self say:[@"Looking for a direct way to the PS5…"
				                  stringByAppendingString:vpnOn()
				                                              ? [NSString stringWithFormat:@"\n\n%@ If this takes long, turn it off.", kVpn]
				                                              : @""]];
		    },
		    &end);
	if (way) {
		LogLine(@"PSN: there is a way");
		chiaki_get_ps_selected_addr(way, f->ip);
		return way;
	}
	if (!atomic_load(&gWant) || end == PSN_STOPPED) return NULL;
	_newToken = end == PSN_REFUSED;
	if (end == PSN_SIGNIN || end == PSN_NONE || _calls >= CALLS)
		_noUse = trouble(end, k[@"name"]);
	else
		[self say:end == PSN_ASLEEP    ? @"The PS5 hasn't answered yet, calling it again…"
		          : end == PSN_NOWAY   ? @"No direct way to the PS5 yet, trying again…"
		          : end == PSN_OFFLINE ? @"PSN doesn't answer, trying again…"
		                               : @"PSN refused the connection, trying again…"];
	return NULL;
}

// The PS5 let us in or not, but there was no picture: for how long to go on
- (void)noPicture {
	if (_calls >= CALLS && !_noUse)
		_noUse = [@"PSN finds the PS5, but the picture doesn't get through from this network. " stringByAppendingString:elsewhere()];
}

- (void)keep:(NSDictionary *)what for:(NSString *)uid {
	dispatch_sync(dispatch_get_main_queue(), ^{
		NSMutableDictionary *a = [self find:uid], *p = [a[@"psn"] mutableCopy];
		[p addEntriesFromDictionary:what];
		if (!p) return; // signed out meanwhile
		a[@"psn"] = p;
		saveAccounts(self.accounts);
	});
}

// The key for PSN. It lives for about an hour, so one that is about to end is renewed. PSN may give out a new one for renewing with it, and
// the old one is of no use then: it has to be kept at once.
- (NSString *)token:(NSString *)uid end:(PsnEnd *)end {
	__block NSDictionary *old;
	dispatch_sync(dispatch_get_main_queue(), ^{ old = [[self find:uid][@"psn"] copy]; });
	if (!_newToken && [old[@"until"] timeIntervalSinceNow] > 600 && [old[@"token"] length]) return old[@"token"];
	NSDictionary *fresh = nil;
	*end = psnRenew(old, &fresh);
	if (*end == PSN_SIGNIN) [self keep:@{@"token" : @"", @"refresh" : @""} for:uid];
	if (*end != PSN_OK) return nil;
	[self keep:fresh for:uid];
	_newToken = NO;
	return fresh[@"token"];
}

// The console to call. PSN is asked for the list once per connection, the user only if there are several and none was chosen yet.
- (NSData *)console:(NSString *)uid token:(NSString *)token end:(PsnEnd *)end {
	if (_calls > 1 && _duid) return _duid;
	NSArray<NSDictionary *> *list = nil;
	*end = psnConsoles(token, &list);
	if (*end != PSN_OK) return nil;
	__block NSDictionary *one;
	dispatch_sync(dispatch_get_main_queue(), ^{
		for (NSDictionary *c in list)
			if ([c[@"duid"] isEqual:[self find:uid][@"psn"][@"duid"]]) one = c;
	});
	if (!one && list.count == 1) one = list[0];
	if (!one) {
		dispatch_semaphore_t said = dispatch_semaphore_create(0);
		soon(^{
			[self whichPS5:list
			          then:^(NSDictionary *c) {
				          one = c;
				          if (!c) atomic_store(&gWant, false);
				          dispatch_semaphore_signal(said);
			          }];
		});
		while (dispatch_semaphore_wait(said, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10)) && atomic_load(&gWant)) {}
	}
	if (!one) return nil;
	[self keep:one for:uid];
	return _duid = one[@"duid"];
}

@end
