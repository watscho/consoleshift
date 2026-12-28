// Ultra Low Latency, Speed, Balanced and Quality: picture, frame rate, delay and Sharper Picture in one choice. Which one is on is not
// saved but seen from the settings themselves, so the two can never disagree. Everything else is Custom, also what somebody chose before
// there were presets.
#import "AppInternal.h"

typedef struct {
	const char *name, *about;
	int picture, fps;
	BOOL sharp;
	double delay;
	BOOL ultra; // then the delay changes by itself
} Preset;
enum { CUSTOM = 4 }; // the row after the ready ones
static const Preset kPreset[CUSTOM] = {
    {"Ultra Low Latency", ", for a cable or very good Wi-Fi", PIC_1080, 60, NO, 0, YES},
    {"Speed", ", best with a cable", PIC_1080, 60, NO, 0.05},
    {"Balanced", "", PIC_1080, 60, NO, FIRST_DELAY},
    {"Quality", "", PIC_HDR, 60, YES, FIRST_DELAY}, // without HDR if the screen cannot show it
};

@implementation App (Presets)

- (BOOL)canHDR {
#ifdef CONSOLESHIFT_TESTS
	if (_testHDR) return _testHDR > 0;
#endif
	return (self.win.screen ?: NSScreen.mainScreen).maximumPotentialExtendedDynamicRangeColorComponentValue > 1;
}

- (int)presetNow { // the one in use
	int pic = qGet(@"picture"), n = 0;
	if ([self autoOn] || qGet(@"fps") != 60) return CUSTOM;
	for (; n < CUSTOM; n++) {
		const Preset *p = kPreset + n;
		BOOL same = pic == p->picture || (p->picture == PIC_HDR && pic == PIC_1080);
		if (same && self.player.sharp == p->sharp && [self ultraOn] == p->ultra && (p->ultra || fabs(self.player.delay - p->delay) < 0.001))
			break;
	}
	return n;
}

- (NSDictionary *)inUse {
	return @{
		@"picture" : @(qGet(@"picture")),
		@"fps" : @(qGet(@"fps")),
		@"sharp" : @(self.player.sharp),
		@"delay" : @(self.player.delay),
		@"auto" : @([self autoOn]),
		@"ultra" : @([self ultraOn])
	};
}

- (NSDictionary *)settingsOf:(int)n { // nil: nothing of one's own was ever chosen
	if (n == CUSTOM) return [self presetNow] == CUSTOM ? [self inUse] : [NSUserDefaults.standardUserDefaults dictionaryForKey:@"custom"];
	const Preset *p = kPreset + n;
	int pic = p->picture == PIC_HDR && ![self canHDR] ? PIC_1080 : p->picture;
	return
	    @{@"picture" : @(pic), @"fps" : @(p->fps), @"sharp" : @(p->sharp), @"delay" : @(p->delay), @"auto" : @NO, @"ultra" : @(p->ultra)};
}

// The console changes these two only with a new connection. Through PSN the picture may still be the one from before
- (BOOL)isNew:(NSDictionary *)d {
	int asked = _byPSN ? atomic_load(&gAsked) : 0;
	if (asked) return picked([d[@"picture"] intValue], [d[@"fps"] intValue]) != asked;
	return [d[@"picture"] intValue] != qGet(@"picture") || [d[@"fps"] intValue] != qGet(@"fps");
}

- (void)fillPresets:(NSMenu *)m {
	for (int n = 0; n <= CUSTOM; n++) {
		NSMenuItem *i = [m addItemWithTitle:n < CUSTOM ? @(kPreset[n].name) : @"Custom" action:@selector(pickPreset:) keyEquivalent:@""];
		i.target = self;
		i.tag = n;
	}
}

- (BOOL)checkPreset:(NSMenuItem *)i { // says what it holds, and before the click that the picture will go for a moment
	int n = (int)i.tag;
	NSDictionary *d = [self settingsOf:n];
	i.state = [self presetNow] == n;
	if (!d) {
		i.subtitle = @"Your own settings, once you change something";
		return NO;
	}
	NSString *late = [d[@"ultra"] boolValue] ? @"Ultra Low" : [d[@"auto"] boolValue] ? @"Auto" : delayName([d[@"delay"] doubleValue]);
	NSMutableString *s = [NSMutableString
	    stringWithFormat:@"%@, %@, delay %@", qName(@"picture", [d[@"picture"] intValue]), qName(@"fps", [d[@"fps"] intValue]), late];
	if ([d[@"sharp"] boolValue]) [s appendString:@", Sharper Picture"];
	if (n < CUSTOM) [s appendString:@(kPreset[n].about)];
	if (atomic_load(&gRunning) && [self isNew:d])
		[s appendString:_byPSN           ? @", asks before it reconnects"
		                : self.recording ? @", reconnects once, the recording goes on in a new file"
		                                 : @", reconnects once"];
	i.subtitle = s;
	return YES;
}

- (void)pickPreset:(NSMenuItem *)i {
	[self usePreset:(int)i.tag];
}

- (void)usePreset:(int)n {
	NSDictionary *d = [self settingsOf:n];
	if (!d) return [self syncPreset];
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	if (n != CUSTOM && [self presetNow] == CUSTOM) [u setObject:[self inUse] forKey:@"custom"]; // to come back to
	BOOL anew = atomic_load(&gRunning) && [self isNew:d];
	for (NSString *k in @[ @"picture", @"fps" ]) [u setInteger:[d[k] intValue] forKey:k];
	[self useSharp:[d[@"sharp"] boolValue]];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(slid:) object:nil];
	[self keep:[d[@"delay"] doubleValue] auto:[d[@"auto"] boolValue] ultra:[d[@"ultra"] boolValue]];
	[self syncQuality];
	[self forgetNet];
	NSString *name = n < CUSTOM ? @(kPreset[n].name) : @"Custom";
	LogLine(@"preset %@: %@, %d fps, sharper %d, delay %.2f s", name, qName(@"picture", qGet(@"picture")), qGet(@"fps"), self.player.sharp,
	        self.player.delay);
	if (anew) [self renew]; // last, so that one connection takes everything
	if ((!anew || _byPSN) && [self canCapture]) [self toast:name];
}

- (void)syncPreset {
	[self.preset selectItemWithTag:[self presetNow]];
}

@end
