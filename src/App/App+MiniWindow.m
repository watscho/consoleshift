// The small window above all apps
#import "AppInternal.h"

@implementation App (MiniWindow)

- (void)toggleMini:(id)x {
	if (self.mini) {
		[self leaveMini];
		return;
	}
	if (!self.home.hidden) return;
	[self stopKeys]; // the mini window does not get the keyboard
	if (self.win.styleMask & NSWindowStyleMaskFullScreen) {
		_miniNext = YES;
		[self.win toggleFullScreen:nil];
		return;
	} // leave full screen first
	NSRect vis = (self.win.screen ?: NSScreen.mainScreen).visibleFrame, f = NSMakeRect(NSMaxX(vis) - 500, NSMinY(vis) + 20, 480, 270);
	NSString *was = [NSUserDefaults.standardUserDefaults
	    stringForKey:@"mini"]; // place and size from last time, if that screen is still connected
	if (was) {
		NSRect o = NSRectFromString(was);
		for (NSScreen *sc in NSScreen.screens)
			if (o.size.width >= 288 && NSContainsRect(NSInsetRect(sc.frame, -40, -40), o)) f = o;
	}
	MiniPanel *m = [[MiniPanel alloc] initWithContentRect:f
	                                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView |
	                                                      NSWindowStyleMaskResizable | NSWindowStyleMaskNonactivatingPanel
	                                              backing:NSBackingStoreBuffered
	                                                defer:NO];
	m.title = @"ConsoleShift Mini";
	m.titleVisibility = NSWindowTitleHidden;
	m.titlebarAppearsTransparent = YES;
	for (NSNumber *b in @[ @(NSWindowCloseButton), @(NSWindowMiniaturizeButton), @(NSWindowZoomButton) ])
		[m standardWindowButton:b.integerValue].hidden = YES;
	m.level = NSFloatingWindowLevel;
	m.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
	m.hidesOnDeactivate = NO;
	m.releasedWhenClosed = NO;
	m.movableByWindowBackground = YES;
	m.backgroundColor = NSColor.blackColor;
	m.appearance = self.win.appearance;
	m.contentAspectRatio = NSMakeSize(16, 9);
	m.contentMinSize = NSMakeSize(288, 162);
	__weak App *me = self;
	m.onDouble = ^{ dispatch_async(dispatch_get_main_queue(), ^{ [me leaveMini]; }); };
	NSView *c = self.win.contentView;
	NSUInteger at = [c.subviews indexOfObject:self.home];
	_homeNext = at + 1 < c.subviews.count ? c.subviews[at + 1] : nil;
	[self.home removeFromSuperview]; // the hidden account screen would keep the window from getting small
	self.win.contentView = [NSView new];
	m.contentView = c;
	self.mini = m;
	[m setFrame:f display:YES];
	[self miniLook];
	[m orderFrontRegardless];
	[self.win orderOut:nil];
	LogLine(@"mini window %@", NSStringFromRect(f));
	[self syncPad];
}

- (void)leaveMini {
	[self leaveMini:YES];
}

- (void)leaveMini:(BOOL)focus {
	MiniPanel *m = self.mini;
	if (!m) return;
	[NSUserDefaults.standardUserDefaults setObject:NSStringFromRect(m.frame) forKey:@"mini"];
	NSView *c = m.contentView;
	m.contentView = [NSView new];
	self.win.contentView = c;
	self.front.layer = [self.player newFront]; // it has been in this window before, see `renew`
	self.home.frame = c.bounds;
	[c addSubview:self.home positioned:_homeNext ? NSWindowBelow : NSWindowAbove relativeTo:_homeNext];
	self.mini = nil;
	[self miniLook];
	focus = focus || NSApp.active;
	if (focus)
		[self.win makeKeyAndOrderFront:nil];
	else
		[self.win orderFront:nil]; // the connection ended while the user types in another app: do not steal the input
	[m orderOut:nil];
	if (focus) [NSApp activateIgnoringOtherApps:YES];
	[self syncPad];
}

- (void)miniLook { // no room for the slider in a small window: only the buttons stay
	BOOL on = self.mini != nil;
	self.volume.hidden = on;
	NSStackView *r = (id)self.muteBtn.superview;
	r.spacing = on ? 5 : 10;
	[r setCustomSpacing:on ? 5 : 20 afterView:self.micBtn];
	self.hudBottom.constant = on ? -10 : -28;
	((NSStackView *)self.hintTitle.superview).orientation = on ? NSUserInterfaceLayoutOrientationVertical
	                                                           : NSUserInterfaceLayoutOrientationHorizontal;
	self.hintText.hidden = on || !self.hintText.stringValue.length;
	[self placeHint];
	self.hud.hidden = YES;
	[self syncShare];
	[self countNumbers];
	if (_typeOpen) [self showTyping];
	self.status.font = [NSFont systemFontOfSize:on ? 13 : 18];
	self.miniBtn.image = [NSImage imageWithSystemSymbolName:on ? @"pip.exit" : @"pip.enter"
	                               accessibilityDescription:on ? @"Back to the Big Window" : @"Mini Window"];
	self.miniBtn.toolTip = on ? @"Back to the Big Window (⌘P)" : @"Mini Window (⌘P)";
}

- (void)windowDidExitFullScreen:(NSNotification *)n {
	if (_miniNext) {
		_miniNext = NO;
		[self toggleMini:nil];
	}
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)a hasVisibleWindows:(BOOL)v {
	if (!self.mini && self.win.visible) return YES;
	[self openWindow:nil];
	return NO;
} // click on the Dock icon

@end
