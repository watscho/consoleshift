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
	if (fabs(_slid - self.player.delay) > 0.001) [self useDelay:@(_slid)];
	[self syncDelay];
}

- (void)fillDelays:(NSMenu *)m {
	for (NSArray *o in delays()) {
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
		if (x != own && fabs([x.representedObject doubleValue] - d) < 0.01) on = x;
	own.title = delayName(d);
	own.representedObject = @(d);
	own.hidden = on != own;
	[self.delay selectItem:on];
	for (DelayScale *v in self.scales) [v show:d];
}

- (void)pickDelay:(NSMenuItem *)i {
	[self useDelay:i.representedObject];
}

- (void)useDelay:(NSNumber *)d {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(slid:) object:nil]; // the last choice wins
	[NSUserDefaults.standardUserDefaults setObject:d forKey:@"delay"];
	[self applyDelay];
	[self forgetNet];
	LogLine(@"delay %@ s", d);
}

- (void)applyDelay { // the same for watching and playing: it changes only when the user changes it
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	double d = [u objectForKey:@"delay"] ? [u doubleForKey:@"delay"] : _usual;
	d = MIN(MAX(d, 0), 3);
	if (fabs(d - self.player.delay) > 0.001) self.player.delay = d;
	[self syncDelay];
}

@end
