// Sound and buttons over the picture
#import "AppInternal.h"

@implementation App (Panel)

// Sound panel over the picture: appears when the mouse moves, hides after 2.5 s
- (NSButton *)makeMute {
	NSButton *b = [HudButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"speaker.wave.2.fill" accessibilityDescription:@"Mute"]
	                                  target:self
	                                  action:@selector(toggleMute:)];
	b.bordered = NO;
	b.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
	[b.widthAnchor constraintEqualToConstant:28].active = YES;
	return b;
}

- (NSSlider *)makeVolume {
	NSSlider *v = [NSSlider sliderWithValue:1 minValue:0 maxValue:1 target:self action:@selector(slideVolume:)];
	v.toolTip = @"Volume";
	[v.widthAnchor constraintEqualToConstant:170].active = YES;
	return v;
}

- (void)buildSoundIn:(NSView *)c {
	NSVisualEffectView *h = [NSVisualEffectView new];
	h.material = NSVisualEffectMaterialHUDWindow;
	h.blendingMode = NSVisualEffectBlendingModeWithinWindow;
	h.state = NSVisualEffectStateActive;
	h.wantsLayer = YES;
	h.layer.cornerRadius = 12;
	h.layer.masksToBounds = YES;
	h.translatesAutoresizingMaskIntoConstraints = NO;
	h.hidden = YES;
	self.muteBtn = [self makeMute];
	self.volume = [self makeVolume];
	NSButton * (^tool)(NSString *, NSString *, SEL) = ^(NSString *img, NSString *tip, SEL sel) {
		NSButton *b = [HudButton buttonWithImage:[NSImage imageWithSystemSymbolName:img accessibilityDescription:tip]
		                                  target:self
		                                  action:sel];
		b.bordered = NO;
		b.toolTip = tip;
		b.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
		[b.widthAnchor constraintEqualToConstant:28].active = YES;
		return b;
	};
	self.micBtn = tool(@"mic.slash.fill", @"", @selector(toggleMic:));
	NSButton *cam = tool(@"camera.fill", @"Take Screenshot (⌘S)", @selector(screenshot:));
	self.recBtn = tool(@"record.circle", @"Start Recording (⌘R)", @selector(toggleRecording:));
	self.clipBtn = tool(@"gobackward", @"", @selector(saveClip:));
	[self syncMoment];
	self.shareBtn = tool(@"square.and.arrow.up", @"Share", @selector(share:));
	[self syncShare];
	self.miniBtn = tool(@"pip.enter", @"Mini Window (⌘P)", @selector(toggleMini:));
	self.padBtn = tool(@"gamecontroller.fill", @"Controller", @selector(togglePad:));
	self.padBtn.hidden = YES;
	self.keyBtn = tool(@"keyboard", @"Keyboard and Mouse", @selector(toggleKeys:));
	NSStackView *r = [NSStackView stackViewWithViews:@[
		self.muteBtn, self.volume, self.micBtn, cam, self.recBtn, self.clipBtn, self.shareBtn, self.padBtn, self.keyBtn, self.miniBtn
	]];
	r.spacing = 10;
	[r setCustomSpacing:20 afterView:self.volume];
	[r setCustomSpacing:20 afterView:self.micBtn];
	r.translatesAutoresizingMaskIntoConstraints = NO;
	[h addSubview:r];
	[c addSubview:h];
	self.hud = h;
	[NSLayoutConstraint activateConstraints:@[
		[r.leadingAnchor constraintEqualToAnchor:h.leadingAnchor constant:14],
		[r.trailingAnchor constraintEqualToAnchor:h.trailingAnchor constant:-16], [r.centerYAnchor constraintEqualToAnchor:h.centerYAnchor],
		[h.heightAnchor constraintEqualToConstant:44], [h.centerXAnchor constraintEqualToAnchor:c.centerXAnchor],
		(self.hudBottom = [h.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-28])
	]];
	[c addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
	                                                options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
	                                                        NSTrackingActiveAlways | NSTrackingInVisibleRect
	                                                  owner:self
	                                               userInfo:nil]];
	[self applySound];
}

- (void)applySound {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	float v = MIN(MAX([u floatForKey:@"volume"], 0), 1);
	BOOL m = [u boolForKey:@"muted"];
	[self.player setVolume:v muted:m];
	NSString *tip = m ? @"Unmute" : @"Mute";
	self.volume.floatValue = self.homeVolume.floatValue = m ? 0 : v;
	self.muteBtn.toolTip = self.homeMute.toolTip = tip;
	self.muteBtn.image = self.homeMute.image = [NSImage imageWithSystemSymbolName:m || v == 0 ? @"speaker.slash.fill"
	                                                                              : v < 0.5   ? @"speaker.wave.1.fill"
	                                                                                          : @"speaker.wave.2.fill"
	                                                     accessibilityDescription:tip];
}

- (void)setVolume:(float)v muted:(BOOL)m {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[u setFloat:MIN(MAX(v, 0), 1) forKey:@"volume"];
	[u setBool:m forKey:@"muted"];
	[self applySound];
	[self showSound];
}

- (void)toggleMute:(id)x {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	float v = [u floatForKey:@"volume"];
	BOOL off = [u boolForKey:@"muted"] || v == 0;
	[self setVolume:off && v < 0.05 ? 0.5 : v muted:!off]; // the slider was at zero: turn on at half volume
}

- (void)slideVolume:(NSSlider *)s {
	[self setVolume:s.floatValue muted:NO];
}

- (void)stepVolume:(float)d {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[self setVolume:[u floatForKey:@"volume"] + ([u boolForKey:@"muted"] && d > 0 ? 0 : d) muted:NO];
}

- (void)volumeUp:(id)x {
	[self stepVolume:0.1];
}

- (void)volumeDown:(id)x {
	[self stepVolume:-0.1];
}

- (void)showSound {
	if (!self.home.hidden || _locked) return;
	self.hud.hidden = NO;
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideSound) object:nil];
	[self performSelector:@selector(hideSound) withObject:nil afterDelay:2.5];
}

- (void)hideSound {
	NSPoint p = [self.hud convertPoint:self.hud.window.mouseLocationOutsideOfEventStream fromView:nil];
	if (self.home.hidden && (self.mini || self.win.isKeyWindow) && NSPointInRect(p, self.hud.bounds)) {
		[self performSelector:@selector(hideSound) withObject:nil afterDelay:1];
		return;
	} // the mouse is over the panel
	self.hud.hidden = YES;
}

- (void)mouseMoved:(NSEvent *)e {
	[self showSound];
}

- (void)mouseEntered:(NSEvent *)e {
	[self showSound];
}

- (void)mouseExited:(NSEvent *)e {
}

@end
