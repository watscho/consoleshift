// Screenshots, recording and saving the last moment
#import "AppInternal.h"

@implementation App (Capture)

- (void)buildBadgeIn:(NSView *)c {
	NSVisualEffectView *g = [NSVisualEffectView new];
	g.material = NSVisualEffectMaterialHUDWindow;
	g.blendingMode = NSVisualEffectBlendingModeWithinWindow;
	g.state = NSVisualEffectStateActive;
	g.wantsLayer = YES;
	g.layer.cornerRadius = 10;
	g.layer.masksToBounds = YES;
	g.translatesAutoresizingMaskIntoConstraints = NO;
	g.hidden = YES;
	self.badgeText = [NSTextField labelWithString:@""];
	self.badgeText.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
	self.badgeText.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.badgeText setContentCompressionResistancePriority:480 forOrientation:NSLayoutConstraintOrientationHorizontal];
	self.badgeBtn = [HudButton buttonWithTitle:@"Share" target:self action:@selector(pressBadge:)];
	self.badgeBtn.controlSize = NSControlSizeSmall;
	self.badgeBtn.hidden = YES;
	NSStackView *r = [NSStackView stackViewWithViews:@[ self.badgeText, self.badgeBtn ]];
	r.spacing = 10;
	r.translatesAutoresizingMaskIntoConstraints = NO;
	[g addSubview:r];
	[c addSubview:g];
	self.badge = g;
	[NSLayoutConstraint activateConstraints:@[
		[r.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:12],
		[r.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-12],
		[r.topAnchor constraintEqualToAnchor:g.topAnchor constant:7], [r.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-7],
		[g.widthAnchor constraintLessThanOrEqualToAnchor:c.widthAnchor constant:-32],
		[g.topAnchor constraintEqualToAnchor:c.topAnchor constant:16],
		[g.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-16]
	]];
}

- (BOOL)canCapture {
	return self.home.hidden && self.player.lastVideo > 0;
}

- (void)toast:(NSString *)t {
	[self toast:t share:NO];
}

- (void)toast:(NSString *)t share:(BOOL)share { // short message in the corner; while recording, the counter comes back afterwards
	double sec = share ? 8 : 3;
	_toastEnd = CACurrentMediaTime() + sec;
	self.badgeBtn.title = @"Share";
	self.badgeBtn.hidden = !share;
	self.badgeText.stringValue = t;
	self.badgeText.textColor = NSColor.labelColor;
	self.badge.hidden = NO;
	[self placeHint];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (sec + 0.05) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self showRec]; });
}

- (void)showRec {
	self.recBtn.image = [NSImage imageWithSystemSymbolName:self.recording ? @"stop.circle.fill" : @"record.circle"
	                              accessibilityDescription:self.recording ? @"Stop Recording" : @"Start Recording"];
	self.recBtn.contentTintColor = self.recording ? NSColor.systemRedColor : nil;
	self.recBtn.toolTip = self.recording ? @"Stop Recording (⌘R)" : @"Start Recording (⌘R)";
	if (CACurrentMediaTime() < _toastEnd) return;
	NSString *talk = self.talkSign;
	self.badgeBtn.hidden = !_lighter || talk;
	if (talk) {
		self.badge.hidden = NO;
		self.badgeText.textColor = NSColor.labelColor;
		self.badgeText.stringValue = talk;
		[self placeHint];
		return;
	}
	if (_lighter) {
		self.badge.hidden = NO;
		self.badgeBtn.title = @"Cancel";
		self.badgeText.textColor = NSColor.labelColor;
		self.badgeText.stringValue = [NSString stringWithFormat:@"Preparing… %.0f%%", _lighter.progress * 100];
		return;
	}
	double t = self.player.recorded;
	int s = (int)t;
	self.badge.hidden = !self.recording;
	self.badgeText.textColor = NSColor.systemRedColor;
	self.badgeText.stringValue = t < 0      ? @"● Starting…"
	                             : s < 3600 ? [NSString stringWithFormat:@"● REC %d:%02d", s / 60, s % 60]
	                                        : [NSString stringWithFormat:@"● REC %d:%02d:%02d", s / 3600, s / 60 % 60, s % 60];
}

- (void)pressBadge:(id)x {
	_lighter ? [self stopShare] : [self share:x];
}

- (void)screenshot:(id)x {
	if (![self canCapture]) return;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		NSString *p = captureName(@"PS5 ", @"png");
		BOOL ok = [self.player snapshot:p];
		LogLine(@"screenshot: %@", ok ? p.lastPathComponent : @"failed");
		dispatch_async(dispatch_get_main_queue(), ^{
			if (ok) [self keepForShare:p];
			[self toast:ok ? @"Screenshot saved" : @"Couldn't save the screenshot" share:ok];
		});
	});
}

- (void)toggleRecording:(id)x {
	if (self.recording) {
		[self stopRecording];
		return;
	}
	if (![self canCapture]) return;
	if (freeGB() < 2) {
		[self toast:@"Not enough disk space to record"];
		return;
	}
	self.recording = YES;
	_toastEnd = 0;
	[self.player record:YES];
	[self showRec];
	self.recTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
	                                                repeats:YES
	                                                  block:^(NSTimer *t) {
		                                                  [self showRec];
		                                                  if (++self->_recTick % 20 == 0 && freeGB() < 1) {
			                                                  [self stopRecording];
			                                                  self->_lowDisk = YES;
		                                                  }
	                                                  }];
}

- (void)stopRecording {
	if (!self.recording) return;
	self.recording = NO;
	[self.recTimer invalidate];
	self.recTimer = nil;
	[self.player record:NO];
	[self showRec];
}

- (void)saved:(NSString *)path error:(NSError *)e {
	if (e) {
		LogLine(@"recording not saved: %@", e);
		[self stopRecording];
	}
	if (!e) [self keepForShare:path];
	[self toast:e          ? @"The recording couldn't be saved"
	            : _lowDisk ? @"Recording saved: the disk is almost full"
	                       : @"Recording saved"
	      share:!e];
	_lowDisk = NO;
}

- (void)saveClip:(id)x {
	if (![self canCapture] || !self.player.replay || _clipping) return;
	if (freeGB() < 1) {
		[self toast:@"Not enough disk space to save"];
		return;
	}
	_clipping = YES;
	[self.player saveClip];
}

- (void)clip:(NSString *)path sec:(double)sec error:(NSError *)e {
	_clipping = NO;
	BOOL ok = path && !e;
	if (ok) [self keepForShare:path];
	[self toast:e       ? @"The clip couldn't be saved"
	            : !path ? @"Nothing to save yet, try again in a moment"
	                    : [NSString stringWithFormat:@"Clip saved, %d:%02d", (int)round(sec) / 60, (int)round(sec) % 60]
	      share:ok];
}

NSString *momentName(int s) {
	return s == 60 ? @"Minute" : s > 60 ? [NSString stringWithFormat:@"%d Minutes", s / 60] : [NSString stringWithFormat:@"%d Seconds", s];
}

- (void)pickMoment:(NSMenuItem *)i { // 0 keeps nothing, the length chosen before is remembered
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[u setBool:i.tag > 0 forKey:@"replay"];
	if (i.tag) [u setInteger:i.tag forKey:@"moment"];
	[self syncMoment];
	LogLine(@"seconds kept in memory: %ld", (long)i.tag);
}

- (void)syncMoment {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	int s = MIN(MAX((int)[u integerForKey:@"moment"], 15), 120);
	self.player.replayLen = s;
	self.player.replay = [u boolForKey:@"replay"];
	self.clipBtn.hidden = !self.player.replay;
	self.clipBtn.toolTip = [NSString stringWithFormat:@"Save Last %@ (⇧⌘R)", momentName(s)];
	NSString *sym = [NSString stringWithFormat:@"gobackward.%d", s]; // there is no symbol for two minutes
	self.clipBtn.image = [NSImage imageWithSystemSymbolName:sym accessibilityDescription:self.clipBtn.toolTip]
	                         ?: [NSImage imageWithSystemSymbolName:@"gobackward" accessibilityDescription:self.clipBtn.toolTip];
}

- (void)showCaptures:(id)x {
	[NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:captureDir() isDirectory:YES]];
}

@end
