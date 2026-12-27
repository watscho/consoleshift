// Launch, the main window and quitting
#import "AppInternal.h"

App *gApp;

@implementation App

- (void)say:(NSString *)s {
	if (s.length && (atomic_load(&gRest) || atomic_load(&gRestSent)))
		s = @"Putting the PS5 in rest mode…"; // while going to rest mode, connection steps are not shown
	dispatch_async(dispatch_get_main_queue(), ^{
		self.status.stringValue = s ?: @"";
		self.status.hidden = self.cancelBtn.hidden = !s.length;
		[self syncIcon];
	});
}

- (NSTextField *)label:(NSString *)s size:(CGFloat)sz {
	NSTextField *l = [NSTextField wrappingLabelWithString:s];
	l.font = [NSFont systemFontOfSize:sz];
	l.selectable = NO;
	return l;
}

// The part of a 16:9 picture that is lost when it fills a place of this size, 0 to 1. The same on both sides, so half of it on each
double cutOff(CGSize z) {
	if (z.width <= 0 || z.height <= 0) return 1;
	double a = z.width / z.height;
	return a > SHAPE ? 1 - SHAPE / a : 1 - a / SHAPE;
}

- (void)syncPixels { // how big the picture is on screen, for the sharper picture, and whether it fills its place
	NSView *v = self.picture;
	CGSize z = [v convertRectToBacking:v.bounds].size;
	BOOL fill = [NSUserDefaults.standardUserDefaults boolForKey:@"fill"] && cutOff(z) <= CUT;
	if (fill) z = CGSizeMake(MAX(z.width, z.height * SHAPE), MAX(z.height, z.width / SHAPE));
	if (fill != self.player.fill) self.player.fill = fill;
	if (!CGSizeEqualToSize(z, self.player.pixels)) self.player.pixels = z;
}

- (void)buildWindow {
	NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1280, 720)
	                                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
	                                                      NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
	                                              backing:NSBackingStoreBuffered
	                                                defer:NO];
	win.title = @"ConsoleShift";
	win.releasedWhenClosed = NO;
	win.delegate = self;
	win.contentAspectRatio = NSMakeSize(16, 9);
	win.minSize = NSMakeSize(640, 390);
	win.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
	win.backgroundColor = NSColor.blackColor;
	win.acceptsMouseMovedEvents = YES;
	NSView *c = win.contentView;
	c.wantsLayer = YES;
	c.layer.backgroundColor = NSColor.blackColor.CGColor;
	NSView *vv = [[NSView alloc] initWithFrame:c.bounds];
	vv.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
	vv.layer = self.player.layer;
	vv.wantsLayer = YES;
	[c addSubview:vv];
	self.picture = vv;
	vv.postsFrameChangedNotifications = YES;
	__weak App *me = self;
	for (NSNotificationName n in @[ NSViewFrameDidChangeNotification, NSWindowDidChangeBackingPropertiesNotification ])
		[NSNotificationCenter.defaultCenter addObserverForName:n
		                                                object:n == NSViewFrameDidChangeNotification ? vv : nil
		                                                 queue:nil
		                                            usingBlock:^(NSNotification *x) { [me syncPixels]; }];
	self.status = [self label:@"" size:18];
	self.status.textColor = NSColor.whiteColor;
	self.status.alignment = NSTextAlignmentCenter;
	self.status.translatesAutoresizingMaskIntoConstraints = NO;
	[self.status setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
	[c addSubview:self.status];
	[NSLayoutConstraint activateConstraints:@[
		[self.status.centerXAnchor constraintEqualToAnchor:c.centerXAnchor],
		[self.status.centerYAnchor constraintEqualToAnchor:c.centerYAnchor],
		[self.status.widthAnchor constraintLessThanOrEqualToConstant:620],
		[self.status.widthAnchor constraintLessThanOrEqualToAnchor:c.widthAnchor constant:-24]
	]];
	self.cancelBtn = [NSButton buttonWithTitle:@"Back to Accounts" target:self action:@selector(disconnect:)];
	self.cancelBtn.hidden = YES;
	self.cancelBtn.translatesAutoresizingMaskIntoConstraints = NO;
	[c addSubview:self.cancelBtn];
	[NSLayoutConstraint activateConstraints:@[
		[self.cancelBtn.centerXAnchor constraintEqualToAnchor:c.centerXAnchor],
		[self.cancelBtn.topAnchor constraintEqualToAnchor:self.status.bottomAnchor constant:18]
	]];
	win.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
	[self buildSoundIn:c];
	[self buildHomeIn:c];
	[self buildBadgeIn:c];
	[self buildNumbersIn:c];
	[self buildHintIn:c];
	[self buildTypingIn:c];
	[self.pad start];
	[self syncPad];
	[win center];
	self.win = win;
	[self syncPixels];
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
	NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
	[ud registerDefaults:@{
		@"picture" : @(PIC_1080),
		@"fps" : @60,
		@"volume" : @1.0,
		@"replay" : @YES,
		@"moment" : @30,
		@"hints" : @YES,
		@"menubar" : @YES,
		@"typing" : @YES,
		@"pad" : @YES,
		@"padfx" : @YES,
		@"carkeys" : @YES
	}];
	if ([ud objectForKey:@"pic"]) { // setting from a version that had 4K first in the list
		long old = [ud integerForKey:@"pic"];
		[ud removeObjectForKey:@"pic"];
		[ud setInteger:MAX(old - 1, 0) forKey:@"picture"]; // 1080p HDR instead of 4K
	}
	[ud removeObjectForKey:@"rate"]; // the bitrate choice was removed
	self.player = [Player new];
	__weak App *me = self;
	self.player.onFormat = ^(int w, int h, BOOL hdr) {
		dispatch_async(dispatch_get_main_queue(), ^{
			App *a = me;
			if (!a) return;
			a->_format = [NSString stringWithFormat:@"%d×%d%@", w, h, hdr ? @" HDR" : @""];
			a->_tall = h;
			a->_isHDR = hdr;
			if (atomic_load(&gRunning)) a.win.title = [NSString stringWithFormat:@"ConsoleShift: %@, %@", a.watching, a->_format];
		});
	};
	self.pad = [Gamepad new];
	self.pad.on = [ud boolForKey:@"pad"];
	self.pad.feedback = [ud boolForKey:@"padfx"];
	self.pad.log = ^(NSString *t) { LogLine(@"%@", t); };
	self.pad.send = ^(ChiakiControllerState *st) { chiaki_session_set_controller_state(&gSession, st); };
	self.pad.onChange = ^(BOOL came) { [me padCame:came]; };
	self.pad.onCar = ^(BOOL in) { [me car:in]; };
	self.pad.behind = ^{ return me.player.delay; };
	self.pad.onCable = ^{ [me cableCame]; };
	[NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceActiveSpaceDidChangeNotification
	                                                            object:nil
	                                                             queue:NSOperationQueue.mainQueue
	                                                        usingBlock:^(NSNotification *n) {
		                                                        if (!me.win.onActiveSpace) [me freeMouse];
	                                                        }]; // switched to another desktop: the cursor must come back
	self.keys = [Keys new];
	self.keys.send = ^(ChiakiControllerState st) { [me.pad setKeys:st]; };
	self.keys.onLayout = ^{
		if (!me.keys.layout) [me.pad leaveCar];
		LogLine(@"layout: %@", me.keys.layouts[me.keys.layout]);
		[me tellLayout];
	};
	self.keys.onProfiles = ^{
		[me syncProfiles];
		if (me.home.hidden) [me toast:me.keys.title];
	};
	self.keys.onTalk = ^(BOOL down) { [me talkKey:down]; };
	[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown | NSEventMaskKeyUp | NSEventMaskFlagsChanged | NSEventMaskMouseMoved |
	                                              NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged |
	                                              NSEventMaskRightMouseDown | NSEventMaskRightMouseUp | NSEventMaskRightMouseDragged |
	                                              NSEventMaskOtherMouseDown | NSEventMaskOtherMouseUp | NSEventMaskOtherMouseDragged |
	                                              NSEventMaskScrollWheel
	                                      handler:^NSEvent *(NSEvent *e) { return [me keysEvent:e]; }];
	self.router = [Router new];
	self.player.readWay = ^(Echoes *e) { [me.router read:e]; };
	self.player.onNet = ^(NetWin w) { dispatch_async(dispatch_get_main_queue(), ^{ [me net:w]; }); };
	self.player.onSpeed = ^(double mbit, double fps) {
		dispatch_async(dispatch_get_main_queue(), ^{
			App *a = me;
			if (!a || !atomic_load(&gRunning)) return;
			a.win.title = [NSString
			    stringWithFormat:@"ConsoleShift: %@, %@, %.0f fps, %.0f Mbit/s", a.watching, a->_format ?: @"", fps, mbit];
		});
	};
	_usual = self.player.delay;
	self.player.needKeyframe = ^{
		if (atomic_load(&gLive)) chiaki_session_request_idr(&gSession);
	};
	[self syncMoment];
	self.player.sharp = [ud boolForKey:@"sharp"];
	self.player.onClip = ^(NSString *path, double sec, NSError *e) {
		dispatch_async(dispatch_get_main_queue(), ^{ [me clip:path sec:sec error:e]; });
	};
	self.player.onSaved = ^(NSString *path, NSError *e) { dispatch_async(dispatch_get_main_queue(), ^{ [me saved:path error:e]; }); };
	self.ctl = dispatch_queue_create("ctl", DISPATCH_QUEUE_SERIAL);
	gQuit = dispatch_semaphore_create(0);
	[self buildMenu];
	[self buildWindow];
	[self buildMic];
	[self startDevices];
	[self syncProfiles];
	[self applyDelay];

#ifdef CONSOLESHIFT_TESTS
	if ([self selfTestBeforeHome]) return;
#endif
	self.accounts = loadAccounts();
	[self showHome:nil];
	[self.win makeKeyAndOrderFront:nil];
#ifdef CONSOLESHIFT_TESTS
	if ([self selfTestWithHome]) return;
#endif
	[self startIcon];
	[NSApp activateIgnoringOtherApps:YES];
	if (_toOpen) [self application:NSApp openURLs:_toOpen];
}

- (BOOL)windowShouldClose:(NSWindow *)w {
	if (w != self.win) return YES;
	if (!self.icon) {
		[NSApp terminate:nil];
		return NO;
	}
	if ([self mayRest] && [self atEnd] != END_ON) {
		[self endPlay:^(BOOL rest) {
			rest ? [self restNow] : [self disconnect:nil];
			[self leaveWindow];
			[self.win close];
		}];
		return NO;
	}
	if (!atomic_load(&gRest) && !atomic_load(&gRestSent)) [self disconnect:nil]; // going to rest mode continues without the window
	[self leaveWindow];
	return YES;
}

- (void)leaveWindow {
	_read = self.homeMsg.stringValue;
	[self tellIcon];
}

- (void)windowWillClose:(NSNotification *)n {
	if (n.object == self.pairWin) {
		[self endLookup:nil];
		self.pairWin = nil;
		if (_registActive) chiaki_regist_stop(&_regist);
	}
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)a {
	BOOL told = _leaveOn, mac = macLeaves(NSAppleEventManager.sharedAppleEventManager.currentAppleEvent);
	_leaveOn = NO;
	if (!atomic_load(&gRunning)) return NSTerminateNow;
	if (!mac && [self slip:@"Press ⌘Q again to quit"]) return NSTerminateCancel;
	if (!told && [self mayRest] && [self atEnd] != END_ON) {
		if (!mac) {
			soon(^{
				[self endPlay:^(BOOL rest) {
					if (rest) return [self restAndQuit];
					self->_leaveOn = YES;
					[NSApp terminate:nil];
				}];
			});
			return NSTerminateCancel;
		}
		if ([self atEnd] == END_REST) atomic_store(&gRest, true); // the command still goes out before the connection ends
	}
	atomic_store(&gStopping, true);
	atomic_store(&gWant, false);
	[self say:@"Disconnecting…"];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (self.recording ? 18 : 4) * NSEC_PER_SEC), dispatch_get_global_queue(0, 0),
	               ^{ _exit(0); }); // the recording gets time to finish
	return NSTerminateLater;
}

@end
