// The menu bar and the quality choice
#import "AppInternal.h"

@implementation App (Menu)

- (void)buildMenu {
	NSMenu *bar = [NSMenu new];
	NSApp.mainMenu = bar;
	NSMenu * (^add)(NSString *) = ^(NSString *t) {
		NSMenuItem *i = [NSMenuItem new];
		[bar addItem:i];
		NSMenu *m = [[NSMenu alloc] initWithTitle:t];
		i.submenu = m;
		return m;
	};
	NSMenu *m = add(@"ConsoleShift");
	[m addItemWithTitle:@"Back to Accounts" action:@selector(disconnect:) keyEquivalent:@"l"].target = self;
	[m addItemWithTitle:@"Add Account…" action:@selector(addAccount:) keyEquivalent:@"n"].target = self;
	[m addItem:NSMenuItem.separatorItem];
	[m addItemWithTitle:@"Turn On PS5" action:@selector(turnOn:) keyEquivalent:@""].target = self;
	[m addItemWithTitle:@"Put PS5 in Rest Mode…" action:@selector(rest:) keyEquivalent:@""].target = self;
	NSMenuItem *en = [m addItemWithTitle:@"When You Finish Playing" action:nil keyEquivalent:@""];
	en.subtitle = @"When you quit or close the window while connected";
	en.submenu = [NSMenu new];
	NSArray *ways = @[ @"Ask About Rest Mode", @"Leave the PS5 On", @"Put the PS5 in Rest Mode" ];
	for (NSString *t in ways) {
		NSMenuItem *i = [en.submenu addItemWithTitle:t action:@selector(pickEnd:) keyEquivalent:@""];
		i.target = self;
		i.tag = [ways indexOfObject:t]; // END_ASK, END_ON, END_REST
	}
	[m addItem:NSMenuItem.separatorItem];
	NSMenuItem *ic = [m addItemWithTitle:@"Show in Menu Bar" action:@selector(toggleIcon:) keyEquivalent:@""];
	ic.target = self;
	ic.subtitle = @"The icon stays when you close the window";
	[m addItem:NSMenuItem.separatorItem];
	[m addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];
	NSMenu *e = add(@"Edit");
	[e addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
	[e addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
	[e addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
	[e addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
	NSMenu *q = add(@"Quality");
	[q addItem:[NSMenuItem sectionHeaderWithTitle:@"Quality and delay"]];
	[self fillPresets:q];
	for (NSString *k in @[ @"picture", @"fps" ]) {
		[q addItem:NSMenuItem.separatorItem];
		for (NSNumber *n in qValues(k)) {
			NSMenuItem *i = [q addItemWithTitle:qName(k, n.intValue) action:@selector(pickQuality:) keyEquivalent:@""];
			i.target = self;
			i.representedObject = @[ k, n ];
		}
	}
	NSMenu *v = add(@"View");
	[v addItemWithTitle:@"Full Screen" action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
	NSMenuItem *fi = [v addItemWithTitle:@"Fill the Screen" action:@selector(toggleFill:) keyEquivalent:@"f"];
	fi.target = self;
	fi.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
	NSMenuItem *mw = [v addItemWithTitle:@"Mini Window" action:@selector(toggleMini:) keyEquivalent:@"p"];
	mw.target = self;
	mw.subtitle = @"Stays on top of other windows";
	NSMenuItem *sp = [v addItemWithTitle:@"Sharper Picture" action:@selector(toggleSharp:) keyEquivalent:@"e"];
	sp.target = self;
	sp.subtitle = @"Clearer letters and edges when the picture is enlarged";
	[v addItem:NSMenuItem.separatorItem];
	[v addItem:[NSMenuItem sectionHeaderWithTitle:@"Delay behind the PS5"]];
	[self fillDelays:v];
	NSStackView *any = [NSStackView stackViewWithViews:@[ [NSTextField labelWithString:@"Custom"], [self makeScale:170] ]];
	any.edgeInsets = NSEdgeInsetsMake(4, 24, 6, 14);
	any.frame = (NSRect){NSZeroPoint, any.fittingSize};
	[v addItemWithTitle:@"Custom" action:nil keyEquivalent:@""].view = any;
	[v addItem:NSMenuItem.separatorItem];
	NSMenuItem *nu = [v addItemWithTitle:@"Connection Numbers" action:@selector(toggleNumbers:) keyEquivalent:@"i"];
	nu.target = self;
	nu.subtitle = @"Frames, speed and losses in the corner of the picture";
	NSMenuItem *de = [v addItemWithTitle:@"Connection Details" action:@selector(toggleDetails:) keyEquivalent:@"i"];
	de.target = self;
	de.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
	de.subtitle = @"The real delay, the network and the buffer, measured all the time";
	NSMenuItem *re = [v addItemWithTitle:@"Save Connection Report…" action:@selector(saveReport:) keyEquivalent:@""];
	re.target = self;
	re.subtitle = @"The same numbers for every second, as a table";
	NSMenuItem *hi = [v addItemWithTitle:@"Connection Hints" action:@selector(toggleHints:) keyEquivalent:@""];
	hi.target = self;
	hi.subtitle = @"Advice when you start to play, and when frames get lost or come late";
	NSMenu *cp = add(@"Capture");
	[cp addItemWithTitle:@"Take Screenshot" action:@selector(screenshot:) keyEquivalent:@"s"].target = self;
	[cp addItemWithTitle:@"Start Recording" action:@selector(toggleRecording:) keyEquivalent:@"r"].target = self;
	NSMenuItem *cl = [cp addItemWithTitle:@"Save the Last Moment" action:@selector(saveClip:) keyEquivalent:@"r"];
	cl.target = self;
	cl.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
	NSMenuItem *sh = [cp addItemWithTitle:@"Share…" action:@selector(share:) keyEquivalent:@"s"];
	sh.target = self;
	sh.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
	sh.subtitle = @"Videos go out as a lighter copy";
	[cp addItem:NSMenuItem.separatorItem];
	NSMenuItem *kp = [cp addItemWithTitle:@"Keep in Memory" action:nil keyEquivalent:@""];
	kp.subtitle = @"Reaches the disk only when you save it";
	kp.submenu = [NSMenu new];
	for (NSNumber *n in @[ @0, @15, @30, @60, @120 ]) {
		NSString *t = n.intValue ? [@"Last " stringByAppendingString:momentName(n.intValue)] : @"Nothing";
		NSMenuItem *i = [kp.submenu addItemWithTitle:t action:@selector(pickMoment:) keyEquivalent:@""];
		i.target = self;
		i.tag = n.intValue;
	}
	[cp addItemWithTitle:@"Show in Finder" action:@selector(showCaptures:) keyEquivalent:@""].target = self;
	NSMenu *gp = add(@"Controller");
	[gp addItemWithTitle:@"No Controller Connected" action:@selector(padInfo:) keyEquivalent:@""].target = self;
	[gp addItem:NSMenuItem.separatorItem];
	[gp addItemWithTitle:@"Play with the Controller" action:@selector(togglePad:) keyEquivalent:@""].target = self;
	[gp addItemWithTitle:@"Vibration and Adaptive Triggers" action:@selector(togglePadFx:) keyEquivalent:@""].target = self;
	[gp addItem:NSMenuItem.separatorItem];
	NSMenuItem *ps = [gp addItemWithTitle:@"Press the PS Button" action:@selector(tapPS:) keyEquivalent:@"h"];
	ps.target = self;
	ps.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
	ps.subtitle = @"If macOS keeps the one on the controller";
	NSMenu *kb = add(@"Keyboard");
	[kb addItemWithTitle:@"Play with Keyboard and Mouse" action:@selector(toggleKeys:) keyEquivalent:@"k"].target = self;
	[kb addItem:NSMenuItem.separatorItem];
	self.gameMenu = [NSMenu new];
	[kb addItemWithTitle:@"Game" action:nil keyEquivalent:@""].submenu = self.gameMenu;
	[kb addItemWithTitle:@"Keyboard and Mouse Settings…" action:@selector(editKeys:) keyEquivalent:@","].target = self;
	NSMenuItem *ck = [kb addItemWithTitle:@"Driving Keys in a Car" action:@selector(toggleCarKeys:) keyEquivalent:@""];
	ck.target = self;
	ck.subtitle = @"Switches the layout by itself in GTA VI";
	[kb addItem:NSMenuItem.separatorItem];
	NSMenuItem *ty = [kb addItemWithTitle:@"Type Text on the PS5" action:@selector(toggleTyping:) keyEquivalent:@""];
	ty.target = self;
	ty.subtitle = @"A text field appears here when the PS5 opens its keyboard";
	[kb addItem:NSMenuItem.separatorItem];
	[kb addItemWithTitle:@"Mouse Faster" action:@selector(mouseFaster:) keyEquivalent:@"="].target = self;
	[kb addItemWithTitle:@"Mouse Slower" action:@selector(mouseSlower:) keyEquivalent:@"-"].target = self;
	NSMenu *a = add(@"Sound");
	NSMenuItem *mu = [a addItemWithTitle:@"Mute" action:@selector(toggleMute:) keyEquivalent:@"m"];
	mu.target = self;
	mu.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
	[a addItemWithTitle:@"Volume Up"
	             action:@selector(volumeUp:)
	      keyEquivalent:[NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey]]
	    .target = self;
	[a addItemWithTitle:@"Volume Down"
	             action:@selector(volumeDown:)
	      keyEquivalent:[NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey]]
	    .target = self;
	self.speakerMenu = [NSMenu new];
	self.earMenu = [NSMenu new];
	[a addItemWithTitle:@"Output" action:nil keyEquivalent:@""].submenu = self.speakerMenu;
	[a addItem:NSMenuItem.separatorItem];
	NSMenuItem *mi = [a addItemWithTitle:@"Microphone" action:@selector(toggleMic:) keyEquivalent:@"t"];
	mi.target = self;
	mi.subtitle = @"Talk in the voice chat on the PS5";
	NSMenuItem *tk = [a addItemWithTitle:@"Hold a Key to Talk…" action:@selector(pickTalkKey:) keyEquivalent:@""];
	tk.target = self;
	[a addItemWithTitle:@"Input" action:nil keyEquivalent:@""].submenu = self.earMenu;
}

- (BOOL)validateMenuItem:(NSMenuItem *)i {
	if (i.action == @selector(disconnect:)) return atomic_load(&gRunning);
	if (i.action == @selector(pickQuality:)) {
		NSString *k = i.representedObject[0];
		int n = [i.representedObject[1] intValue];
		i.title = qName(k, n);
		i.state = qGet(k) == n;
	}
	if (i.action == @selector(pickPreset:)) return [self checkPreset:i];
	if (i.action == @selector(toggleIcon:)) i.state = self.icon != nil;
	if (i.action == @selector(pickEnd:)) i.state = i.tag == [self atEnd];
	if (i.action == @selector(toggleTyping:)) i.state = [self canType];
	if (i.action == @selector(toggleSharp:)) i.state = self.player.sharp;
	if (i.action == @selector(toggleFill:)) {
		i.state = [NSUserDefaults.standardUserDefaults boolForKey:@"fill"];
		i.subtitle = [self fillText:[self wholeScreen]];
	}
	if (i.action == @selector(pickProfile:)) i.state = [i.representedObject isEqual:self.keys.profile];
	if (i.action == @selector(addAccount:)) return !atomic_load(&gRunning);
	if (i.action == @selector(screenshot:)) return [self canCapture];
	if (i.action == @selector(toggleMini:)) {
		i.state = self.mini != nil;
		return self.mini || self.home.hidden;
	}
	if (i.action == @selector(saveClip:)) {
		i.title = [@"Save Last " stringByAppendingString:momentName(self.player.replayLen)];
		i.subtitle = self.player.replay ? nil : @"First choose how much to keep in memory";
		return [self canCapture] && self.player.replay;
	}
	if (i.action == @selector(share:)) {
		i.title = [self shareTitle];
		return _shareFile && !_lighter;
	}
	if (i.action == @selector(padInfo:)) {
		NSString *n = self.pad.name;
		i.title = n ?: @"No Controller Connected";
		i.subtitle = n ? nil : @"Pair a DualSense in System Settings → Bluetooth";
		return NO;
	}
	if (i.action == @selector(toggleKeys:)) {
		i.state = _kb;
		return _kb || [self canCapture];
	}
	if (i.action == @selector(mouseFaster:)) i.title = self.keys.finger ? @"Trackpad Faster" : @"Mouse Faster";
	if (i.action == @selector(mouseSlower:)) i.title = self.keys.finger ? @"Trackpad Slower" : @"Mouse Slower";
	if (i.action == @selector(toggleCarKeys:)) {
		i.state = self.keys.tellsCar && [NSUserDefaults.standardUserDefaults boolForKey:@"carkeys"];
		return self.keys.tellsCar;
	}
	if (i.action == @selector(togglePad:)) i.state = self.pad.on;
	if (i.action == @selector(togglePadFx:)) {
		i.state = self.pad.feedback;
		i.subtitle = [self feelText];
	}
	if (i.action == @selector(tapPS:)) return [self canCapture];
	if (i.action == @selector(toggleNumbers:))
		i.state = [NSUserDefaults.standardUserDefaults boolForKey:@"numbers"] &&
		          ![NSUserDefaults.standardUserDefaults boolForKey:@"details"];
	if (i.action == @selector(saveReport:)) return _lines.count > 0;
	if (i.action == @selector(toggleDetails:)) i.state = [NSUserDefaults.standardUserDefaults boolForKey:@"details"];
	if (i.action == @selector(toggleHints:)) i.state = [NSUserDefaults.standardUserDefaults boolForKey:@"hints"];
	if (i.action == @selector(pickMoment:)) i.state = i.tag == (self.player.replay ? (int)self.player.replayLen : 0);
	if (i.action == @selector(toggleRecording:)) {
		i.title = self.recording ? @"Stop Recording" : @"Start Recording";
		return self.recording || [self canCapture];
	}
	if (i.action == @selector(turnOn:)) return !atomic_load(&gRunning) && _state == 620 && !_expect && self.accounts.count;
	if (i.action == @selector(rest:))
		return atomic_load(&gRunning) ? atomic_load(&gConnected) : _state == 200 && !_expect && self.accounts.count;
	if (i.action == @selector(pickDelay:)) i.state = [self isDelay:i];
	if (i.action == @selector(toggleMic:)) {
		i.state = _talk;
		return _talk || [self canCapture];
	}
	if (i.action == @selector(pickTalkKey:)) {
		int c = [self.keys code:@"mic" slot:0 layout:self.keys.layout], d = [self.keys code:@"mic" slot:1 layout:self.keys.layout];
		i.subtitle = c >= 0 || d >= 0 ? [@"Now it is " stringByAppendingString:[Keys nameOf:c >= 0 ? c : d]]
		             : self.keys.talkKey >= 0
		                 ? [[Keys nameOf:self.keys.talkKey] stringByAppendingString:@" does something else in this game"]
		                 : @"For playing with keyboard and mouse. No key is chosen yet";
	}
	if (i.action == @selector(toggleMute:)) i.state = [NSUserDefaults.standardUserDefaults boolForKey:@"muted"];
	return YES;
}

- (void)toggleSharp:(id)x {
	BOOL on = !self.player.sharp;
	[self useSharp:on];
	[self syncPreset];
	if ([self canCapture]) [self toast:on ? @"Sharper picture on" : @"Sharper picture off"];
}

- (CGSize)wholeScreen { // what the window gets in full screen: not the strip with the camera
	NSScreen *s = self.win.screen ?: NSScreen.mainScreen;
	return CGSizeMake(s.frame.size.width, s.frame.size.height - s.safeAreaInsets.top);
}

- (NSString *)fillText:(CGSize)z {
	double cut = cutOff(z);
	if (cut < 0.01) return @"The picture has the shape of this screen, there are no bars";
	if (cut > CUT) return @"This screen has a very different shape, so the bars stay";
	return [NSString stringWithFormat:@"No black bars in full screen, %.0f%% is cut off %@", cut * 50,
	                                  z.width / z.height > SHAPE ? @"top and bottom" : @"left and right"];
}

- (void)toggleFill:(id)x {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	BOOL on = ![u boolForKey:@"fill"], full = (self.win.styleMask & NSWindowStyleMaskFullScreen) && !self.mini;
	[u setBool:on forKey:@"fill"];
	[self syncPixels];
	LogLine(@"fill the screen: %d, now %d", on, self.player.fill);
	if (![self canCapture]) return;
	if (on && cutOff(full ? self.picture.bounds.size : [self wholeScreen]) > CUT)
		return [self toast:@"The bars stay on a screen of this shape"];
	[self toast:on ? (full ? @"The picture fills the screen" : @"Full screen will have no black bars")
	               : (full ? @"The whole picture" : @"Full screen will show the whole picture")];
}

- (void)useSharp:(BOOL)on {
	[NSUserDefaults.standardUserDefaults setBool:on forKey:@"sharp"];
	self.player.sharp = on;
}

- (void)pickQuality:(NSMenuItem *)i {
	[self set:i.representedObject[0] to:[i.representedObject[1] intValue]];
}

- (void)pickPopup:(NSPopUpButton *)b {
	[self set:b.identifier to:b.selectedItem.tag];
}

- (void)set:(NSString *)k to:(long)v {
	if (qGet(k) == v) return;
	[NSUserDefaults.standardUserDefaults setInteger:v forKey:k];
	LogLine(@"quality: %@, %@", qName(@"picture", qGet(@"picture")), qName(@"fps", qGet(@"fps")));
	[self syncQuality];
	[self forgetNet];
	if (atomic_load(&gRunning)) atomic_store(&gReopen, true); // the console changes quality only with a new connection
}

- (void)syncQuality {
	[self syncPreset];
	for (NSView *x in self.quality.arrangedSubviews) {
		if (![x isKindOfClass:NSPopUpButton.class] || x == self.preset) continue;
		NSPopUpButton *b = (id)x;
		NSString *k = b.identifier;
		[b removeAllItems];
		for (NSNumber *n in qValues(k)) {
			[b addItemWithTitle:qName(k, n.intValue)];
			b.lastItem.tag = n.intValue;
		}
		[b selectItemWithTag:qGet(k)];
	}
}

@end
