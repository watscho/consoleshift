// The icon in the macOS menu bar: the PS5 status, turning on, rest mode and connecting while the window is closed
#import "AppInternal.h"

@implementation App (MenuBar)

- (void)startIcon { // as the setting says
	if (![NSUserDefaults.standardUserDefaults boolForKey:@"menubar"]) {
		if (self.icon) [NSStatusBar.systemStatusBar removeStatusItem:self.icon];
		self.icon = nil;
		return;
	}
	if (self.icon) return;
	self.icon = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
	self.icon.menu = [NSMenu new];
	self.icon.menu.delegate = self;
	self.icon.menu.minimumWidth = 210; // an open menu does not get wider by itself
	[self syncIcon];
}

- (void)toggleIcon:(id)x {
	NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
	[ud setBool:![ud boolForKey:@"menubar"] forKey:@"menubar"];
	[self startIcon];
	if (!self.icon && !self.win.visible && !self.mini) [self openWindow:nil]; // nothing else would be left on screen
}

// One line about the PS5: the first sentence of what the window says
- (NSString *)iconState {
	BOOL run = atomic_load(&gRunning);
	if (!run && !self.accounts.count) return @"No account yet";
	if (run && self.status.hidden) return [@"Connected as " stringByAppendingString:self.watching ?: @"-"];
	return firstSentence(run ? self.status.stringValue : self.statusText.stringValue);
}

NSString *firstSentence(NSString *s) {
	NSRange r = [s rangeOfString:@"\n"], p = [s rangeOfString:@". "];
	NSUInteger end = MIN(MIN(r.location, p.location), s.length);
	s = [s substringToIndex:end];
	return [s hasSuffix:@"."] ? [s substringToIndex:s.length - 1] : s;
}

- (void)syncIcon {
	NSStatusBarButton *b = self.icon.button;
	if (!b) return;
	BOOL run = atomic_load(&gRunning), pic = run && self.status.hidden, on = !run && _state == 200 && !_expect;
	NSString *t = self.iconState;
	b.image = [NSImage imageWithSystemSymbolName:pic  ? @"gamecontroller.circle.fill"
	                                             : on ? @"gamecontroller.fill"
	                                                  : @"gamecontroller"
	                    accessibilityDescription:[@"ConsoleShift: " stringByAppendingString:t]];
	b.appearsDisabled = !run && !_expect && _state != 200 && _state != 620; // pale: no PS5
	b.toolTip = t;
	if (_iconOpen) [self menuNeedsUpdate:self.icon.menu]; // the answer came while the menu is open
}

- (void)menuWillOpen:(NSMenu *)m {
	_iconOpen = YES;
	[self stayAwake];
	[self poll]; // what we know may be half a minute old
}

- (void)menuDidClose:(NSMenu *)m {
	_iconOpen = NO;
	[self stayAwake];
}

- (void)menuNeedsUpdate:(NSMenu *)m {
	NSMutableArray<NSMenuItem *> *l = [NSMutableArray new];
	NSMenuItem * (^add)(NSString *, SEL, NSString *) = ^(NSString *t, SEL s, NSString *sub) {
		NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:t action:s keyEquivalent:@""];
		i.target = self;
		i.subtitle = sub;
		[l addObject:i];
		return i;
	};
	BOOL run = atomic_load(&gRunning), rest = !run && _state == 620;
	NSColor *c = run || _expect ? (run && self.status.hidden ? NSColor.systemGreenColor : NSColor.systemYellowColor)
	                            : self.statusDot.textColor;
	NSString *msg = self.homeMsg.hidden ? @"" : self.homeMsg.stringValue;
	if (!run && msg.length && !self.win.visible && ![msg isEqual:_read])
		add(firstSentence(msg), @selector(openWindow:), @"Click to read more");
	[l addObject:NSMenuItem.separatorItem];
	if (run)
		add(@"Disconnect", @selector(disconnect:), nil);
	else if (!self.accounts.count)
		add(@"Add Account…", @selector(iconAdd:), nil);
	else
		for (NSDictionary *a in self.recent) {
			NSString *t = self.accounts.count == 1 ? @"Connect" : [@"Connect as " stringByAppendingString:a[@"name"]];
			NSString *how = wayOf(a) == WAY_LOCAL ? nil : wayName(wayOf(a));
			if (rest && wayOf(a) != WAY_PSN)
				how = how ? [how stringByAppendingString:@", turns the PS5 on first"] : @"Turns the PS5 on first";
			add(t, @selector(iconConnect:), how).representedObject = a[@"uid"];
		}
	if (self.accounts.count) {
		[l addObject:NSMenuItem.separatorItem];
		if (rest)
			add(@"Turn On PS5", @selector(turnOn:), nil);
		else
			add(@"Put PS5 in Rest Mode…", @selector(rest:), nil);
	}
	[l addObject:NSMenuItem.separatorItem];
	add(@"Open ConsoleShift", @selector(openWindow:), nil);
	add(@"Quit ConsoleShift", @selector(terminate:), nil).target = NSApp;
	[self iconTop:c];
	if (m.numberOfItems && [m itemAtIndex:0] != _iconTop) [m removeAllItems];
	if (!m.numberOfItems) [m addItem:_iconTop];
	BOOL same = (NSInteger)l.count + 1 ==
	            m.numberOfItems; // an open menu is not redrawn without need: the choice under the cursor would jump
	for (NSUInteger i = 0; same && i < l.count; i++) {
		NSMenuItem *o = [m itemAtIndex:i + 1], *n = l[i];
		same = o.action == n.action && [o.title isEqual:n.title] && (o.subtitle ?: @"").length == (n.subtitle ?: @"").length &&
		       o.representedObject == n.representedObject;
	}
	if (!same) {
		while (m.numberOfItems > 1) [m removeItemAtIndex:1];
		for (NSMenuItem *i in l) [m addItem:i];
	}
	[m update]; // an open menu does not check by itself what can be chosen
}

// The first line, with a coloured light. It is a view of its own, because macOS makes lines that cannot be chosen pale. The same view stays
// for good: taking it out of an open menu is an exception in AppKit.
- (void)iconTop:(NSColor *)light {
	if (!_iconTop) {
		_iconTop = [NSMenuItem new];
		NSTextField *dot = [NSTextField labelWithString:@"●"], *say = [NSTextField labelWithString:@""];
		dot.font = [NSFont systemFontOfSize:9];
		say.font = [NSFont menuFontOfSize:0];
		_iconTop.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 26)];
		_iconTop.view.subviews = @[ dot, say ];
	}
	NSTextField *dot = _iconTop.view.subviews[0], *say = _iconTop.view.subviews[1];
	_iconTop.title = say.stringValue = self.iconState;
	dot.textColor = light;
	[dot sizeToFit];
	[say sizeToFit];
	[dot setFrameOrigin:NSMakePoint(13, 13 - dot.frame.size.height / 2)];
	[say setFrameOrigin:NSMakePoint(NSMaxX(dot.frame) + 4, 13 - say.frame.size.height / 2)];
	[_iconTop.view setFrameSize:NSMakeSize(NSMaxX(say.frame) + 14, 26)];
}

- (void)iconConnect:(NSMenuItem *)i {
	NSDictionary *a = [self find:i.representedObject];
	if (!a || atomic_load(&gRunning)) return;
	[self openWindow:nil];
	[self view:a];
}

- (void)iconAdd:(id)x {
	[self openWindow:nil];
	[self addAccount:x];
}

- (void)openWindow:(id)x {
	if (self.mini) {
		[self leaveMini];
		return;
	}
	if (self.win.miniaturized) [self.win deminiaturize:nil];
	[self.win makeKeyAndOrderFront:nil];
	[NSApp activateIgnoringOtherApps:YES];
}

// The first time the window closes: before the icon existed, closing it meant quitting
- (void)tellIcon {
	NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
	if ([ud boolForKey:@"iconTold"] || !self.icon.button.window) return;
	[ud setBool:YES forKey:@"iconTold"];
	NSTextField *t = [self label:@"ConsoleShift stays here" size:13],
	            *d = [self label:@"The icon shows whether the PS5 is on. Click it to connect, "
	                             @"turn the PS5 on or put it in rest mode. To quit, choose Quit "
	                             @"ConsoleShift there. If you don't see the icon, look behind « in the menu bar."
	                        size:12];
	t.font = [NSFont boldSystemFontOfSize:13];
	d.textColor = NSColor.secondaryLabelColor;
	[d.widthAnchor constraintEqualToConstant:250].active = YES;
	NSStackView *s = [NSStackView stackViewWithViews:@[ t, d ]];
	s.orientation = NSUserInterfaceLayoutOrientationVertical;
	s.alignment = NSLayoutAttributeLeading;
	s.spacing = 4;
	s.translatesAutoresizingMaskIntoConstraints = NO;
	NSView *box = [NSView new];
	[box addSubview:s];
	[NSLayoutConstraint activateConstraints:@[
		[s.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:16],
		[s.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-16],
		[s.topAnchor constraintEqualToAnchor:box.topAnchor constant:14],
		[s.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-14]
	]];
	NSPopover *p = [NSPopover new];
	p.contentViewController = [NSViewController new];
	p.contentViewController.view = box;
	p.contentSize = box.fittingSize;
	p.behavior = NSPopoverBehaviorTransient;
	[p showRelativeToRect:self.icon.button.bounds ofView:self.icon.button preferredEdge:NSRectEdgeMinY];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [p close]; });
}

@end
