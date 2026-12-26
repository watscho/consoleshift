// Suggests a longer delay or a lighter picture when frames get lost or come late
#import "AppInternal.h"

@implementation App (Hints)

// No delay brings lost frames back, a lighter stream helps there. Late frames, on the contrary, only need a longer delay.
- (void)buildHintIn:(NSView *)c {
	NSVisualEffectView *g = [NSVisualEffectView new];
	g.material = NSVisualEffectMaterialHUDWindow;
	g.blendingMode = NSVisualEffectBlendingModeWithinWindow;
	g.state = NSVisualEffectStateActive;
	g.wantsLayer = YES;
	g.layer.cornerRadius = 12;
	g.layer.masksToBounds = YES;
	g.hidden = YES;
	g.translatesAutoresizingMaskIntoConstraints = NO;
	self.hintTitle = [NSTextField labelWithString:@""];
	self.hintTitle.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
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
	NSStackView *b = [NSStackView stackViewWithViews:@[ self.hintYes, self.hintNo ]];
	b.spacing = 8;
	NSStackView *v = [NSStackView stackViewWithViews:@[ self.hintTitle, self.hintText, b ]];
	v.orientation = NSUserInterfaceLayoutOrientationVertical;
	v.spacing = 4;
	[v setCustomSpacing:8 afterView:self.hintText];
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
		[v.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:14],
		[v.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-14],
		[v.topAnchor constraintEqualToAnchor:g.topAnchor constant:9], [v.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-10],
		[g.centerXAnchor constraintEqualToAnchor:c.centerXAnchor],
		(self.hintTop = [g.topAnchor constraintEqualToAnchor:c.topAnchor constant:16]),
		[g.widthAnchor constraintLessThanOrEqualToAnchor:c.widthAnchor constant:-20]
	]];
}

- (void)net:(NetWin)w {
	if (w.age < 8 || !self.home.hidden || atomic_load(&gRest) || atomic_load(&gRestSent))
		return; // the first seconds after connecting do not count
	BOOL lost = w.lost >= 3 && w.lost * 100 >= w.frames + w.lost, live = w.delay < 0.05,
	     late = live ? w.jerks >= 3 : w.late >= 3; // without a delay nothing can be late, but pauses show
	[self noteLost:lost late:late need:live ? w.gap + 0.1 : w.delay - w.lead + 0.1];
}

- (void)noteLost:(BOOL)lost late:(BOOL)late need:(double)need {
	if (!_net) _net = [NSMutableArray new];
	[_net addObject:@[ @(lost), @(late), @(late ? need : 0) ]];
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
		if ((calm >= 3 && _hintKind != 3) || now > _hintEnd) {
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
			if (_hintDelay >= most || [self noDelay]) break;
		}
	if ([self noDelay] && _hintDelay > 0.11) dn = nil; // while playing, a long delay is worse than rare stutters
	_hintKind = nl < 3 && dn ? 2 : _hintPic >= 0 ? 1 : 0;
	NSString *t, *d, *y;
	if (_hintKind == 2) {
		t = @"Frames are arriving late";
		d = @"A longer delay gives them time to get here.";
		y = [@"Use " stringByAppendingString:[[dn componentsSeparatedByString:@" ("][0] capitalizedString]];
	} else if (_hintKind == 1) {
		t = nl < 3 ? @"Frames are arriving late" : @"The network is losing frames";
		d = self.recording ? @"A lower quality may help. The recording will go on in a new file."
		                   : @"A lower quality may help. The picture will reconnect.";
		y = [NSString stringWithFormat:@"Use %s", kPic[_hintPic].name];
	} else {
		t = @"The network is too weak right now";
		d = @"Try moving the Mac or the PS5 closer to the router.";
		y = nil;
	}
	if (_locked && y) d = [d stringByAppendingString:@" Press ⌘↩ to accept."]; // the game has the mouse
	self.hintTitle.stringValue = t;
	self.hintText.stringValue = d;
	self.hintYes.title = y ?: @"";
	self.hintYes.hidden = !y;
	self.hintNo.title = y ? @"Not Now" : @"OK";
	self.hint.hidden = NO;
	_hintEnd = now + 30;
	LogLine(@"hint: %@, %@ (bad windows: lost %d, late %d, needs %.2f s)", t, y ?: @"-", nl, nd, most);
}

- (void)takeHint:(id)x {
	int k = _hintKind;
	LogLine(@"hint accepted: %@", self.hintYes.title);
	if (k == 3) {
		[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"padlive"];
		self.hint.hidden = YES;
		[self applyDelay];
		[self toast:@"No delay"];
		[self grabMouse];
		return;
	}
	if (k == 2) {
		[self useDelay:@(_hintDelay)];
		[self toast:@"Delay changed"];
	} else if (k == 1)
		[self set:@"picture" to:_hintPic];
}

- (void)dropHint:(id)x {
	if (_hintKind == 3) {
		[NSUserDefaults.standardUserDefaults setBool:NO forKey:@"padlive"];
		self.hint.hidden = YES;
		[self grabMouse];
		return;
	}
	LogLine(@"hint declined");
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
	if (on) _hintMuted = NO;
	[self forgetNet];
	LogLine(@"connection hints: %d", on);
}

@end
