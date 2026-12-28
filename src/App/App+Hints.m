// Advice about the delay when the user starts to play, and a longer delay or a lighter picture when frames get lost or come late
#import "AppInternal.h"
#import "Devices.h"

static NSString *const kSlow = @"Reconnecting through PSN takes about a minute.";

@implementation App (Hints)

// No delay brings lost frames back, a lighter stream helps there. Late frames, on the contrary, only need a longer delay.
- (void)buildHintIn:(NSView *)c {
	NSVisualEffectView *g = [NSVisualEffectView new];
	g.material = NSVisualEffectMaterialHUDWindow;
	g.blendingMode = NSVisualEffectBlendingModeWithinWindow;
	g.state = NSVisualEffectStateActive;
	g.wantsLayer = YES;
	g.layer.cornerRadius = 9;
	g.layer.masksToBounds = YES;
	g.hidden = YES;
	g.translatesAutoresizingMaskIntoConstraints = NO;
	self.hintTitle = [NSTextField labelWithString:@""];
	self.hintTitle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
	self.hintText = [NSTextField labelWithString:@""];
	self.hintText.font = [NSFont systemFontOfSize:12];
	for (NSTextField *l in @[ self.hintTitle, self.hintText ]) {
		l.lineBreakMode = NSLineBreakByTruncatingTail;
		l.textColor = l == self.hintTitle ? NSColor.whiteColor : [NSColor colorWithWhite:1 alpha:0.8];
		[l setContentCompressionResistancePriority:480 forOrientation:NSLayoutConstraintOrientationHorizontal];
	}
	self.hintYes = [HudButton buttonWithTitle:@"" target:self action:@selector(takeHint:)];
	self.hintYes.bezelColor = NSColor.controlAccentColor;
	self.hintYes.keyEquivalent = @"\r";
	self.hintYes.keyEquivalentModifierMask = NSEventModifierFlagCommand;
	self.hintNo = [HudButton buttonWithTitle:@"Not Now" target:self action:@selector(dropHint:)];
	self.hintYes.controlSize = self.hintNo.controlSize = NSControlSizeSmall;
	NSStackView *b = [NSStackView stackViewWithViews:@[ self.hintYes, self.hintNo ]];
	b.spacing = 6;
	NSStackView *v = [NSStackView stackViewWithViews:@[ self.hintTitle, self.hintText, b ]]; // in the mini window one under the other
	v.spacing = 8;
	v.translatesAutoresizingMaskIntoConstraints = NO;
	NSView *dim = [NSView new];
	dim.wantsLayer = YES;
	dim.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.5].CGColor;
	dim.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
	[g addSubview:dim];
	[g addSubview:v];
	[c addSubview:g];
	self.hint = g; // darker, so that the text is readable on a bright picture too
	[NSLayoutConstraint activateConstraints:@[
		[v.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:10],
		[v.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-10],
		[v.topAnchor constraintEqualToAnchor:g.topAnchor constant:5], [v.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-5],
		[g.centerXAnchor constraintEqualToAnchor:c.centerXAnchor],
		(self.hintTop = [g.topAnchor constraintEqualToAnchor:c.topAnchor constant:6]),
		[g.widthAnchor constraintLessThanOrEqualToAnchor:c.widthAnchor constant:-20]
	]];
}

// One line at the very top, out of the game's way. In a narrow window it goes under the message in the corner or the numbers.
- (void)show:(NSString *)title text:(NSString *)text yes:(NSString *)yes no:(NSString *)no {
	self.hintTitle.stringValue = title;
	self.hintText.stringValue = text;
	self.hintText.hidden = !text.length || self.mini;
	self.hintYes.title = !yes ? @"" : _locked ? [yes stringByAppendingString:@"  ⌘↩"] : yes; // the game has the mouse, only the keys work
	self.hintYes.hidden = !yes;
	self.hintNo.title = no ?: @"";
	self.hintNo.hidden = !no || _locked;
	self.hint.hidden = NO;
	[self placeHint];
}

- (void)placeHint {
	if (self.hint.hidden || !self.typing.hidden) return;
	NSView *c = self.hint.superview;
	[c layoutSubtreeIfNeeded];
	NSRect h = NSInsetRect(self.hint.frame, -8, 0);
	double top = self.mini ? 48 : 6;
	for (NSView *v in @[ self.badge, self.numbers ])
		if (!self.mini && !v.hidden && NSMinX(v.frame) < NSMaxX(h) && NSMaxX(v.frame) > NSMinX(h))
			top = MAX(top, NSHeight(c.bounds) - NSMinY(v.frame) + 6);
	self.hintTop.constant = top;
}

// Once per connection, for 5 seconds, and only if the delay is longer than it has to be at home. It does not stop the game.
- (void)showTip {
	double d = self.player.delay;
	if (_tipSeen || _far || [self autoOn] || d < FIRST_DELAY + 0.01 || ![self playing] || !self.player.lastVideo || self.mini ||
	    !self.hint.hidden || !self.typing.hidden || ![NSUserDefaults.standardUserDefaults boolForKey:@"hints"])
		return;
	_tipSeen = YES;
	_hintKind = 3;
	_hintDelay = FIRST_DELAY;
	[self show:@"A shorter delay plays better, best with a cable"
	      text:@""
	       yes:[@"Use " stringByAppendingString:delayName(FIRST_DELAY).capitalizedString]
	        no:nil];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endTip) object:nil];
	[self performSelector:@selector(endTip) withObject:nil afterDelay:5];
	LogLine(@"playing tip, delay %.2f s", d);
}

- (void)endTip {
	if (_hintKind >= 3) self.hint.hidden = YES;
}

// The console changes the picture only with a new connection. Through PSN that takes about a minute, and the game has no controller for so
// long. So there the user says when. Later: the next connection brings it.
- (void)renew {
	if (!atomic_load(&gRunning)) return;
	if (!_byPSN) {
		atomic_store(&gReopen, true);
		return;
	}
	int pic = qGet(@"picture"), fps = qGet(@"fps"), asked = atomic_load(&gAsked);
	if (!asked || asked == picked(pic, fps)) return;
	_hintKind = 5;
	[self show:[NSString stringWithFormat:@"%@, %@ needs a new connection", qName(@"picture", pic), qName(@"fps", fps)]
	      text:kSlow
	       yes:@"Reconnect Now"
	        no:@"Later"];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endTip) object:nil];
	[self performSelector:@selector(endTip) withObject:nil afterDelay:15];
}

- (void)net:(NetWin)w {
	if (w.age < 8 || !self.home.hidden || atomic_load(&gRest) || atomic_load(&gRestSent))
		return; // the first seconds after connecting do not count
	[self noteNeed:w];
	BOOL lost = w.lost >= 3 && w.lost * 100 >= w.frames + w.lost, live = w.delay < 0.05 && ![self ultraOn],
	     late = live ? w.jerks >= 3 : w.late >= 3;                         // without a delay nothing can be late, but pauses show
	if ([self autoOn] && self.player.delay < AUTO_MOST - 0.001) late = NO; // Auto deals with that itself
	[self noteLost:lost late:late need:live ? w.gap + 0.1 : w.delay - w.lead + 0.1 by:lost ? w.lostBy : w.lateBy];
}

// What helps on this side of the router
- (NSString *)cure:(Side)s {
	if (s == SIDE_MAC) return self.router.wifi ? @"Turning AirDrop off or a cable to the Mac helps." : @"Check the Mac's cable.";
	if (s == SIDE_PS5 && _far) return @"A lighter picture helps most.";
	return s == SIDE_PS5 ? @"A cable to the PS5 helps most." : @"";
}

- (void)noteLost:(BOOL)lost late:(BOOL)late need:(double)need by:(Blame)b {
	if (!_net) _net = [NSMutableArray new];
	[_net addObject:@[ @(lost), @(late), @(late ? need : 0), @(b.all), @(b.mac) ]];
	if (_net.count > 8) [_net removeObjectAtIndex:0];
	double now = CACurrentMediaTime();
	int nl = 0, nd = 0, calm = 0;
	double most = 0;
	for (NSArray *x in _net) {
		nl += [x[0] boolValue];
		nd += [x[1] boolValue];
		most = MAX(most, [x[2] doubleValue]);
		calm = [x[0] boolValue] || [x[1] boolValue] ? 0 : calm + 1;
	}
	if (!self.hint.hidden) {
		if (_hintKind >= 3) return; // these go by themselves
		if (calm >= 3 || now > _hintEnd) {
			LogLine(@"hint removed: %@", calm >= 3 ? @"the connection recovered" : @"no answer");
			self.hint.hidden = YES;
			_hintOff = now + (calm >= 3 ? 60 : 300);
		}
		return;
	}
	if ((nl < 3 && nd < 3) || !(lost || late) || _hintMuted || !self.typing.hidden || now < _hintOff ||
	    (!self.status.hidden && self.status.stringValue.length) || ![NSUserDefaults.standardUserDefaults boolForKey:@"hints"])
		return; // one hiccup is no reason: three bad windows out of eight are needed
	int pic = qGet(@"picture");
	_hintPic = pic < 2 ? 2 : pic + 1 < PICS ? pic + 1 : -1;
	NSString *dn = nil;
	_hintDelay = -1;
	for (NSArray *o in delays())
		if ([o[0] doubleValue] > self.player.delay + 0.01) {
			_hintDelay = [o[0] doubleValue];
			dn = o[1];
			if (_hintDelay >= most || [self playing]) break;
		}
	if ([self playing] && _hintDelay > 0.31) dn = nil; // while playing, a long delay is worse than rare stutters
	_hintKind = nl < 3 && dn ? 2 : _hintPic >= 0 ? 1 : 0;
	Blame by = {0};
	for (NSArray *x in _net)
		if (nl < 3 || [x[0] boolValue]) by.all += [x[3] intValue], by.mac += [x[4] intValue];
	Side side = sideOf(by);
	NSString *where = side == SIDE_PS5   ? _far ? @" on the way from home" : @" on the PS5's side"
	                  : side == SIDE_MAC ? @" on the Mac's side"
	                                     : nil,
	         *t, *d, *y;
	NSString *held = where ? [@"Frames are held up" stringByAppendingString:where] : @"Frames are arriving late";
	if (_hintKind == 2) {
		t = held;
		d = [self cure:side];
		y = [@"Use " stringByAppendingString:[[dn componentsSeparatedByString:@" ("][0] capitalizedString]];
	} else if (_hintKind == 1) {
		t = nl < 3 ? held : [@"The network is losing frames" stringByAppendingString:where ?: @""];
		d = _byPSN ? kSlow : self.recording ? @"The recording will go on in a new file." : @"The picture will reconnect.";
		if (where) d = [NSString stringWithFormat:@"%@ %@", d, [self cure:side]]; // first what the button does
		y = [NSString stringWithFormat:@"Use %s", kPic[_hintPic].name];
	} else {
		t = [@"The network is too weak" stringByAppendingString:where ?: @" right now"];
		d = [self cure:side == SIDE_MAC ? SIDE_MAC : SIDE_PS5];
		y = nil;
	}
	[self show:t text:d yes:y no:y ? @"Not Now" : @"Hide"];
	_hintEnd = now + ([self playing] ? 10 : 30);
	LogLine(@"hint: %@, %@ (bad windows: lost %d, late %d, needs %.2f s; frames %d, on the Mac's side %d)", t, y ?: @"-", nl, nd, most,
	        by.all, by.mac);
}

- (void)takeHint:(id)x {
	int k = _hintKind;
	LogLine(@"hint accepted: %@", self.hintYes.title);
	if (k == 4) {
		turnUp(padSound(), 3);
		turnUp(padSound(), 4);
		[self endTip];
		[self toast:@"Vibration turned up"];
	} else if (k == 5) {
		[self endTip];
		if (atomic_load(&gAsked)) atomic_store(&gReopen, true);
	} else if (k >= 2) {
		[self useDelay:@(_hintDelay)];
		[self toast:@"Delay changed"];
	} else if (k == 1) {
		[self set:@"picture" to:_hintPic];
		self.hint.hidden = YES; // it has said what a new connection means
		if (atomic_load(&gAsked)) atomic_store(&gReopen, true);
	}
}

- (void)dropHint:(id)x {
	LogLine(@"hint declined");
	if (_hintKind == 4)
		[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"quietpad"]; // it is meant to be so, never ask again
	else if (_hintKind != 5)
		_hintMuted = YES;
	[self forgetNet];
} // not shown again until the next connection

- (void)forgetNet {
	self.hint.hidden = YES;
	[_net removeAllObjects];
}

- (void)toggleHints:(id)x {
	BOOL on = ![NSUserDefaults.standardUserDefaults boolForKey:@"hints"];
	[NSUserDefaults.standardUserDefaults setBool:on forKey:@"hints"];
	if (on) {
		_hintMuted = NO;
		[NSUserDefaults.standardUserDefaults removeObjectForKey:@"quietpad"];
	}
	[self forgetNet];
	LogLine(@"connection hints: %d", on);
}

@end
