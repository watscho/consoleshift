// Connection numbers in the corner of the picture: one short line, or a panel with the details
#import "AppInternal.h"

#define DETAILS_WIDE 238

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
	_numbersWide = [self.numbersText.widthAnchor constraintGreaterThanOrEqualToConstant:DETAILS_WIDE]; // or it jumps with every number
	[NSLayoutConstraint activateConstraints:@[
		[self.numbersText.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:9],
		[self.numbersText.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-9],
		[self.numbersText.topAnchor constraintEqualToAnchor:g.topAnchor constant:4],
		[self.numbersText.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-4],
		[g.topAnchor constraintEqualToAnchor:c.topAnchor constant:16], [g.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:16]
	]];
	[self countNumbers];
}

static BOOL isOn(NSString *k) { return [NSUserDefaults.standardUserDefaults boolForKey:k]; }

- (void)toggleNumbers:(id)x { // from the details it goes back to the short line
	[NSUserDefaults.standardUserDefaults setBool:!isOn(@"numbers") || isOn(@"details") forKey:@"numbers"];
	[NSUserDefaults.standardUserDefaults setBool:NO forKey:@"details"];
	[self countNumbers];
}

- (void)toggleDetails:(id)x {
	[NSUserDefaults.standardUserDefaults setBool:!isOn(@"details") forKey:@"details"];
	[self countNumbers];
}

- (BOOL)numbersFit { // the mini window has no room for them
	return (isOn(@"numbers") || isOn(@"details")) && self.home.hidden && !self.mini && self.player.lastVideo > 0;
}

- (void)countNumbers { // once a second, also when no frames arrive: a frozen picture must not keep showing 60 fps
	BOOL on = isOn(@"numbers") || isOn(@"details");
	__weak App *me = self;
	if (on && !self.numbersTimer) {
		self.numbersTimer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { [me countNumbers]; }];
		[NSRunLoop.mainRunLoop addTimer:self.numbersTimer forMode:NSRunLoopCommonModes]; // goes on while a menu is open
	} else if (!on) {
		[self.numbersTimer invalidate];
		self.numbersTimer = nil;
	}
	if ([self numbersFit])
		[self.player totals:^(Totals t) { [me.player timing:SUMS - 1 then:^(Timing w) { [me showNumbers:t timing:w]; }]; }];
	else {
		self.numbers.hidden = YES;
		_sumsN = 0;
	}
}

- (void)showNumbers:(Totals)t timing:(Timing)w {
	if (![self numbersFit]) return;
	if (_sumsN && t.frames < _sums[_sumsN - 1].frames) _sumsN = 0; // a new session counts from zero
	if (_sumsN && t.at - _sums[_sumsN - 1].at < 0.5) _sumsN--;     // switched between two ticks: one entry stays one second
	if (_sumsN == SUMS) memmove(_sums, _sums + 1, --_sumsN * sizeof *_sums);
	_sums[_sumsN++] = t;
	if (_sumsN < 2) return;
	Totals was = _sums[MAX(_sumsN - 3, 0)], old = _sums[0]; // frames and speed over 2 seconds, losses over 10
	double sec = MAX(t.at - was.at, 0.1), fps = (t.frames - was.frames) / sec, mbit = (t.bytes - was.bytes) * 8 / 1e6 / sec;
	int lost = t.lost - old.lost, late = t.late - old.late;
	NSString *speed = [NSString stringWithFormat:mbit < 9.95 ? @"%.1f Mbit/s" : @"%.0f Mbit/s", mbit];
	BOOL all = isOn(@"details");
	_numbersWide.active = all;
	self.numbersText.attributedStringValue = all ? [self details:w fps:fps speed:speed lost:lost late:late]
	                                             : [self line:fps speed:speed lost:lost late:late];
	self.numbers.hidden = NO;
}

- (NSAttributedString *)line:(double)fps speed:(NSString *)speed lost:(int)lost late:(int)late {
	NSMutableAttributedString *s = [NSMutableAttributedString new];
	void (^put)(NSString *, BOOL) = ^(NSString *x, BOOL bad) {
		[s appendAttributedString:[[NSAttributedString alloc]
		                              initWithString:s.length ? [@"   " stringByAppendingString:x] : x
		                                  attributes:@{
			                                  NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],
			                                  NSForegroundColorAttributeName : bad ? NSColor.systemOrangeColor : NSColor.whiteColor
		                                  }]];
	};
	put([NSString stringWithFormat:@"%.0f fps", fps], NO);
	put(speed, NO);
	put([NSString stringWithFormat:@"lost %d", lost], lost > 0);
	put([NSString stringWithFormat:@"late %d", late], late > 0);
	return s;
}

static NSString *ms(double sec) {
	if (isnan(sec)) return @"–";
	sec = MAX(sec, 0);
	return [NSString stringWithFormat:sec < 0.00995 ? @"%.1f ms" : @"%.0f ms", sec * 1000];
}

// Orange is what can be seen on the picture. A dash: nothing to measure, or too few frames so far.
- (NSAttributedString *)details:(Timing)w fps:(double)fps speed:(NSString *)speed lost:(int)lost late:(int)late {
	NSMutableAttributedString *s = [NSMutableAttributedString new];
	NSMutableParagraphStyle *row = [NSMutableParagraphStyle new], *head = [NSMutableParagraphStyle new];
	row.tabStops = @[ [[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentLeft location:100 options:@{}] ];
	head.paragraphSpacingBefore = 7;
	void (^add)(NSString *, NSColor *, NSFont *, NSParagraphStyle *) = ^(NSString *x, NSColor *c, NSFont *f, NSParagraphStyle *p) {
		[s appendAttributedString:[[NSAttributedString alloc] initWithString:x
		                                                          attributes:@{
			                                                          NSFontAttributeName : f,
			                                                          NSForegroundColorAttributeName : c,
			                                                          NSParagraphStyleAttributeName : p
		                                                          }]];
	};
	NSColor *dim = [NSColor colorWithWhite:1 alpha:0.7];
	NSFont *thin = [NSFont systemFontOfSize:12], *digits = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
	void (^group)(NSString *) = ^(NSString *x) {
		add([x stringByAppendingString:@"\n"], NSColor.whiteColor, [NSFont systemFontOfSize:12 weight:NSFontWeightBold], head);
	};
	void (^put)(NSString *, NSString *, BOOL) = ^(NSString *name, NSString *x, BOOL bad) {
		add([name stringByAppendingString:@"\t"], dim, thin, row);
		add([x stringByAppendingString:@"\n"], bad ? NSColor.systemOrangeColor : NSColor.whiteColor, digits, row);
	};
	BOOL stopped = w.idle > 0.5;
	double delay = self.player.delay;
	double most = stopped ? w.idle : w.gapMax;
	NSString *longest = most >= 1 ? [NSString stringWithFormat:@"%.1f s", most] : ms(most);
	group(@"Video");
	put(@"Picture", _format ?: @"–", NO);
	put(@"Frames", stopped ? @"paused" : [NSString stringWithFormat:@"%.0f fps", fps], stopped);
	put(@"Lost, late", [NSString stringWithFormat:@"%d, %d", lost, late], lost || late); // one row, or the smallest window is too small
	put(@"Decode, draw", isnan(w.decode95) ? @"macOS does it" : [NSString stringWithFormat:@"%@, %@", ms(w.decode95), ms(w.draw95)], NO);
	group(@"Network");
	put(@"Speed", speed, NO);
	put(@"Between frames", [NSString stringWithFormat:@"%@, longest %@", ms(w.gap95), longest], NO);
	put(@"Jitter", ms(w.slip95), NO);
	put(@"Lost packets", isnan(w.loss) ? @"–" : [NSString stringWithFormat:@"%.1f%%", w.loss * 100], NO);
	put(@"Mac to router",
	    isnan(w.way) ? @"–"
	    : w.wayLost  ? [NSString stringWithFormat:@"%@, %d lost", ms(w.way), w.wayLost]
	                 : [NSString stringWithFormat:@"%@, longest %@", ms(w.way), ms(w.wayMax)],
	    NO);
	Side side = troubleIn(w);
	put(@"Trouble", @[ @"–", @"on the PS5's side", @"on the Mac's side", @"on both sides" ][side], side != SIDE_UNKNOWN);
	put(@"Round trip", _rtt > 0 ? ms(_rtt) : @"–", NO);
	group(@"Buffer");
	BOOL ultra = [self ultraOn];
	put(@"Chosen delay",
	    ultra           ? [NSString stringWithFormat:@"%.0f ms, Ultra Low", delay * 1000]
	    : delay < 0.05  ? @"none"
	    : [self autoOn] ? [ms(delay) stringByAppendingString:@", Auto"]
	                    : ms(delay),
	    NO);
	double enough = _needs.seen < NEEDS ? NAN : enoughDelay(&_needs);
	put(@"Needed here", enough <= AUTO_LEAST && !ultra ? [ms(AUTO_LEAST) stringByAppendingString:@" or less"] : ms(enough), NO);
	put(@"Real delay", ms(w.shown), NO);
	put(@"To spare", ms(w.left95), NO);
	put(@"In the queue", ms(w.wait95), NO);
	add(@"Over 10 seconds, frames and speed over 2.\u2028Times: 95 of 100 frames do no worse.", dim, [NSFont systemFontOfSize:10], head);
	return s;
}

@end
