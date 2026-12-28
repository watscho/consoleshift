// How far the picture is behind the console
#import "AppInternal.h"

// how far picture and sound are behind the console: the more, the less Wi-Fi glitches show
NSArray<NSArray *> *delays(void) {
	return @[
		@[ @0, @"None", @"Shows frames as they arrive, stutters on Wi-Fi" ],
		@[ @0.1, @"0.1 seconds", @"Almost live, may stutter on Wi-Fi" ],
		@[ @FIRST_DELAY, @"0.15 seconds (default)", @"Good for playing, hides short Wi-Fi glitches" ],
		@[ @0.3, @"0.3 seconds", @"Hides most Wi-Fi glitches" ], @[ @1, @"1 second", @"Hides nearly all Wi-Fi glitches" ],
		@[ @2, @"2 seconds", @"For weak Wi-Fi" ], @[ @3, @"3 seconds", @"Smoothest, but furthest behind" ]
	];
}

NSString *delayName(double d) {
	for (NSArray *o in delays())
		if (fabs([o[0] doubleValue] - d) < 0.01) return [o[1] componentsSeparatedByString:@" ("][0];
	return [NSString stringWithFormat:@"%g seconds", d];
}

// Any delay from 0.05 to 3 seconds in steps of 0.05. The scale is wider at the short end, where one step can be felt in a game.
#define SHORTEST 0.05
#define LONGEST 3.0
static double secondsAt(double place) { return MAX(round((SHORTEST + (LONGEST - SHORTEST) * place * place) * 20) / 20, SHORTEST); }
static double placeOf(double seconds) { return sqrt(MAX(seconds - SHORTEST, 0) / (LONGEST - SHORTEST)); }

@implementation DelayScale
- (void)show:(double)d {
	self.slider.doubleValue = placeOf(d);
	self.text.stringValue = d ? [NSString stringWithFormat:@"%.2f s", d] : @"None";
}
@end

@implementation App (Delay)

- (DelayScale *)makeScale:(double)width {
	DelayScale *v = [DelayScale new];
	v.slider = [NSSlider sliderWithValue:0 minValue:0 maxValue:1 target:self action:@selector(slideDelay:)];
	v.slider.toolTip = @"Any delay from 0.05 to 3 seconds";
	v.slider.accessibilityLabel = @"Delay";
	v.text = [NSTextField labelWithString:@""];
	v.text.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightRegular];
	v.text.textColor = NSColor.secondaryLabelColor;
	[v.slider.widthAnchor constraintEqualToConstant:width].active = YES;
	[v.text.widthAnchor constraintEqualToConstant:52].active = YES;
	v.spacing = 8;
	[v addArrangedSubview:v.slider];
	[v addArrangedSubview:v.text];
	if (!self.scales) self.scales = [NSMutableArray new];
	[self.scales addObject:v];
	return v;
}

- (void)slideDelay:(NSSlider *)s { // the number follows the finger, the picture moves when the finger rests: every change shifts it once
	double d = secondsAt(s.doubleValue);
	for (DelayScale *v in self.scales) v.text.stringValue = [NSString stringWithFormat:@"%.2f s", d];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(slid:) object:nil];
	_slid = d;
	[self performSelector:@selector(slid:) withObject:nil afterDelay:0.15 inModes:@[ NSRunLoopCommonModes ]];
}

- (void)slid:(id)x {
	if ([self autoOn] || [self ultraOn] || fabs(_slid - self.player.delay) > 0.001) [self useDelay:@(_slid)];
	[self syncDelay];
}

static NSNumber *const AUTO = @-1, *const ULTRA = @-2; // in place of the seconds
- (void)fillDelays:(NSMenu *)m {
	NSArray *first = @[
		@[ AUTO, @"Auto", @"As short as the network allows, changes by itself" ],
		@[ ULTRA, @"Ultra Low", @"The shortest way for picture and sound, best with a cable. 0 to 0.05 seconds by itself" ]
	];
	for (NSArray *o in [first arrayByAddingObjectsFromArray:delays()]) {
		NSMenuItem *i = [m addItemWithTitle:o[1] action:@selector(pickDelay:) keyEquivalent:@""];
		i.subtitle = o[2];
		i.target = self;
		i.representedObject = o[0];
	}
}

- (void)syncDelay {
	double d = self.player.delay;
	NSMenuItem *own = self.delay.lastItem, *on = own; // the last row is there only while the delay is not one of the ready ones
	for (NSMenuItem *x in self.delay.itemArray)
		if (x != own && [self isDelay:x]) on = x;
	own.title = delayName(d); // not seen with Auto and Ultra Low, those have rows of their own
	own.representedObject = @(d);
	own.hidden = on != own;
	[self.delay selectItem:on];
	for (DelayScale *v in self.scales) [v show:d];
	[self syncPreset];
}

- (BOOL)isDelay:(NSMenuItem *)i { // the choice in use
	BOOL on = [self autoOn], ultra = [self ultraOn];
	if ([i.representedObject isEqual:ULTRA]) return ultra;
	return [i.representedObject isEqual:AUTO] ? on : !on && !ultra && fabs([i.representedObject doubleValue] - self.player.delay) < 0.01;
}

- (void)pickDelay:(NSMenuItem *)i {
	id d = i.representedObject;
	[d isEqual:AUTO] ? [self useAuto] : [d isEqual:ULTRA] ? [self useUltra] : [self useDelay:d];
}

- (void)useDelay:(NSNumber *)d {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(slid:) object:nil]; // the last choice wins
	[self keep:d.doubleValue auto:NO ultra:NO];
	[self forgetNet];
	LogLine(@"delay %@ s", d);
}

// ---- Auto. The setting `delay` always holds the delay in use, `auto` says that we may change it. Without it only the user does.
- (BOOL)autoOn {
	return [NSUserDefaults.standardUserDefaults boolForKey:@"auto"];
}

- (void)keep:(double)d auto:(BOOL)on ultra:(BOOL)ultra {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[u setBool:on forKey:@"auto"];
	[u setBool:ultra forKey:@"ultra"];
	[u setDouble:d forKey:@"delay"];
	[self applyDelay];
}

- (void)useAuto { // it begins with the delay there is, if that is not out of its range
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(slid:) object:nil];
	[self keep:MIN(MAX(self.player.delay, AUTO_LEAST), AUTO_MOST) auto:YES ultra:NO];
	[self forgetNet];
	LogLine(@"delay: auto, from %.3f s", self.player.delay);
}

// ---- Ultra Low. The delay is chosen by the app too, but at most 0.05 s, and the player shows and plays everything the shortest way
- (BOOL)ultraOn {
	return [NSUserDefaults.standardUserDefaults boolForKey:@"ultra"];
}

- (void)useUltra {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(slid:) object:nil];
	[self keep:0 auto:NO ultra:YES];
	[self forgetNet];
	LogLine(@"delay: ultra low");
}

- (void)noteNeed:(NetWin)w {                                     // every 5 seconds, also without Auto: the details show it
	if (w.age <= _needAge) _needs = (Needs){0}, _few = (Few){0}; // a new session
	_needAge = w.age;
	addNeed(&_needs, w.need);
	double was = self.player.delay;
	if ([self ultraOn]) {
		addFew(&_few, w.need, w.typical);
		double d = ultraDelay(&_few, was);
		if (fabs(d - was) < 0.0005) return;
		[self keep:d auto:NO ultra:YES];
		LogLine(@"ultra low: %.0f -> %.0f ms, the frames need %.1f, usually %.1f", was * 1000, d * 1000, w.need * 1000, w.typical * 1000);
	}
	if (![self autoOn]) return;
	double d = autoDelay(&_needs, was);
	if (fabs(d - was) < 0.001) return;
	[self keep:d auto:YES ultra:NO];
	LogLine(@"auto delay %.3f -> %.3f s, the network needs %.3f", was, d, enoughDelay(&_needs));
}

- (void)applyDelay { // the same for watching and playing. Without Auto only the user changes it
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	double d = [u objectForKey:@"delay"] ? [u doubleForKey:@"delay"] : _usual;
	BOOL ultra = [self ultraOn];
	d = MIN(MAX(d, 0), ultra ? ULTRA_MOST : 3);
	if (ultra != self.player.ultra) {
		self.player.ultra = self.keys.often = ultra;
		_few = (Few){0};
	}
	if (fabs(d - self.player.delay) > 0.0005) self.player.delay = d;
	[self syncDelay];
}

@end
