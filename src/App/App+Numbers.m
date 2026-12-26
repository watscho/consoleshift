// Connection numbers in the corner of the picture: frames, speed, losses
#import "AppInternal.h"

@implementation App (Numbers)

- (void)buildNumbersIn:(NSView *)c {
	NSView *g = [GhostView new];
	g.wantsLayer = YES;
	g.layer.cornerRadius = 7;
	g.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.6].CGColor; // readable on snow too
	g.translatesAutoresizingMaskIntoConstraints = NO;
	g.hidden = YES;
	self.numbersText = [NSTextField labelWithString:@""];
	self.numbersText.translatesAutoresizingMaskIntoConstraints = NO;
	[g addSubview:self.numbersText];
	[c addSubview:g];
	self.numbers = g;
	[NSLayoutConstraint activateConstraints:@[
		[self.numbersText.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:9],
		[self.numbersText.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-9],
		[self.numbersText.topAnchor constraintEqualToAnchor:g.topAnchor constant:4],
		[self.numbersText.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-4],
		[g.topAnchor constraintEqualToAnchor:c.topAnchor constant:16], [g.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:16]
	]];
	[self countNumbers];
}

- (void)toggleNumbers:(id)x {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[u setBool:![u boolForKey:@"numbers"] forKey:@"numbers"];
	[self countNumbers];
}

- (BOOL)numbersFit { // the mini window has no room for them
	return [NSUserDefaults.standardUserDefaults boolForKey:@"numbers"] && self.home.hidden && !self.mini && self.player.lastVideo > 0;
}

- (void)countNumbers { // once a second, also when no frames arrive: a frozen picture must not keep showing 60 fps
	BOOL on = [NSUserDefaults.standardUserDefaults boolForKey:@"numbers"];
	__weak App *me = self;
	if (on && !self.numbersTimer) {
		self.numbersTimer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { [me countNumbers]; }];
		[NSRunLoop.mainRunLoop addTimer:self.numbersTimer forMode:NSRunLoopCommonModes]; // goes on while a menu is open
	} else if (!on) {
		[self.numbersTimer invalidate];
		self.numbersTimer = nil;
	}
	if ([self numbersFit])
		[self.player totals:^(Totals t) { [me showNumbers:t]; }];
	else {
		self.numbers.hidden = YES;
		_sumsN = 0;
	}
}

- (void)showNumbers:(Totals)t {
	if (![self numbersFit]) return;
	if (_sumsN && t.frames < _sums[_sumsN - 1].frames) _sumsN = 0; // a new session counts from zero
	if (_sumsN == SUMS) memmove(_sums, _sums + 1, --_sumsN * sizeof *_sums);
	_sums[_sumsN++] = t;
	if (_sumsN < 2) return;
	Totals was = _sums[MAX(_sumsN - 3, 0)], old = _sums[0]; // frames and speed over 2 seconds, losses over 10
	double sec = MAX(t.at - was.at, 0.1);
	NSMutableAttributedString *s = [NSMutableAttributedString new];
	void (^put)(NSString *, BOOL) = ^(NSString *x, BOOL bad) {
		[s appendAttributedString:[[NSAttributedString alloc]
		                              initWithString:s.length ? [@"   " stringByAppendingString:x] : x
		                                  attributes:@{
			                                  NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],
			                                  NSForegroundColorAttributeName : bad ? NSColor.systemOrangeColor : NSColor.whiteColor
		                                  }]];
	};
	double mbit = (t.bytes - was.bytes) * 8 / 1e6 / sec;
	put([NSString stringWithFormat:@"%.0f fps", (t.frames - was.frames) / sec], NO);
	put([NSString stringWithFormat:mbit < 9.95 ? @"%.1f Mbit/s" : @"%.0f Mbit/s", mbit], NO);
	put([NSString stringWithFormat:@"lost %d", t.lost - old.lost], t.lost > old.lost);
	put([NSString stringWithFormat:@"late %d", t.late - old.late], t.late > old.late);
	self.numbersText.attributedStringValue = s;
	self.numbers.hidden = NO;
}

@end
