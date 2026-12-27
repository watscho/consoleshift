// Playing with the keyboard and mouse: capturing and releasing the cursor
#import "AppInternal.h"
#import "Shortcuts.h"

@implementation App (Keyboard)

- (void)toggleKeys:(id)x {
	if (_kb) {
		[self stopKeys];
		[self toast:@"Keyboard and mouse off"];
		return;
	}
	if (![self canCapture]) return;
	[self leaveMini];
	_kb = YES;
	[self syncPad];
	Keys *k = self.keys;
	LogLine(@"keyboard play: 1, mouse %.2f, dead zone %.2f, trackpad %.2f, dead zone %.2f, aiming %.2f, up and down %.2f, layout: %@",
	        k.speed, k.dead, k.trackSpeed, k.trackDead, k.aimSpeed, k.upSpeed, k.layouts[k.layout]);
	[self grabMouse];
	[self showTip];
}

- (void)stopKeys {
	if (!_kb) return;
	_kb = NO;
	[self endTip];
	[self freeMouse];
	[self syncPad];
	LogLine(@"keyboard play: 0");
}

- (void)tellLayout {
	Keys *k = self.keys;
	int c = [k code:@"layout" slot:0 layout:k.layout];
	[self toast:c < 0 ? k.title : [NSString stringWithFormat:@"%@ · %@ switches back", k.title, [Keys nameOf:c]]];
}

// Only getting in and out changes the layout, so what the user chooses with T in between stays
- (void)car:(BOOL)in {
	BOOL on = self.keys.tellsCar && [NSUserDefaults.standardUserDefaults boolForKey:@"carkeys"] && !self.keysEditor.window.visible;
	LogLine(@"the triggers say: %@%@", in ? @"in a car" : @"on foot", on ? @"" : @", ignored");
	if (!on || self.keys.layout == in) return;
	self.keys.layout = in;
	if (_kb && self.home.hidden) [self tellLayout];
}

- (void)toggleCarKeys:(id)x {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[u setBool:![u boolForKey:@"carkeys"] forKey:@"carkeys"];
}

- (void)grabMouse { // the cursor is hidden and stands still, its movement goes to the right stick
	if (!_kb || _locked || !self.typing.hidden || !self.home.hidden || self.mini || (!self.win.isKeyWindow && !_noLock)) return;
	_locked = YES;
	self.hud.hidden = YES;
	self.keys.captured = YES;
	NSString *who = self.accounts.count > 1 && self.watching ? [self.watching stringByAppendingString:@" · "] : @"";
	[self toast:[NSString stringWithFormat:@"%@%@ · ⌘K frees the mouse", who, self.keys.title]]; // a game hears only its own account
	if (_noLock) return;
	NSRect r = [self.win
	    convertRectToScreen:[self.win.contentView
	                            convertRect:self.win.contentView.bounds
	                                 toView:nil]]; // cursor to the middle of the window, or a click could land in another app's window
	CGWarpMouseCursorPosition(CGPointMake(NSMidX(r), NSMaxY(NSScreen.screens.firstObject.frame) - NSMidY(r)));
	CGAssociateMouseAndMouseCursorPosition(false);
	[NSCursor hide];
	NSEvent.mouseCoalescingEnabled = NO;
	BOOL cmd = (NSApp.currentEvent.modifierFlags & NSEventModifierFlagCommand) != 0;
	macShortcuts(cmd); // after ⌘K it may still be down, and ⌘Tab comes next
}

- (void)freeMouse {
	if (!_locked) return;
	_locked = NO;
	self.keys.captured = NO;
	[self leaveMic];
	LogLine(@"mouse freed, up to %d reports a second from a mouse, %d from a trackpad", [self.keys reports:NO], [self.keys reports:YES]);
	if (_noLock) return;
	CGAssociateMouseAndMouseCursorPosition(true);
	[NSCursor unhide];
	NSEvent.mouseCoalescingEnabled = YES;
	macShortcuts(YES);
}

// With a thumb on Space, Command is one key away, and Q belongs to the game. So a slip must not end it: the first time only asks.
- (BOOL)slip:(NSString *)question {
	NSEvent *e = NSApp.currentEvent;
	if (!_locked || e.type != NSEventTypeKeyDown || !(e.modifierFlags & NSEventModifierFlagCommand)) return NO;
	if (e.isARepeat) return YES; // the first press is still down
	if ([question isEqual:_slip] && CACurrentMediaTime() < _slipEnd) return NO;
	_slip = question;
	_slipEnd = CACurrentMediaTime() + 3;
	[self toast:question];
	return YES;
}

- (NSEvent *)keysEvent:(NSEvent *)e {
	if (!_noLock) [self.keys notice:e];        // a test builds its own events
	if (!_kb || !self.typing.hidden) return e; // a text for the PS5 is being typed
	if (_locked) {
		if (!_noLock && e.type == NSEventTypeFlagsChanged) // ⌘Tab, ⌘Space and screenshots work in the game too
			macShortcuts((e.modifierFlags & NSEventModifierFlagCommand) != 0);
		return [self.keys handle:e] ? nil : e;
	}
	if (e.type != NSEventTypeLeftMouseDown || e.window != self.win || !self.home.hidden || (!self.win.isKeyWindow && !_noLock)) return e;
	NSView *c = self.win.contentView, *h = [c hitTest:[c.superview convertPoint:e.locationInWindow fromView:nil]];
	if (!h || [h isDescendantOf:self.hud] || [h isDescendantOf:self.hint] || [h isKindOfClass:NSControl.class])
		return e; // a click on the picture gives the mouse back to the game
	[self grabMouse];
	return nil;
}

- (void)windowDidResignKey:(NSNotification *)n {
	if (n.object == self.win) [self freeMouse];
}

- (void)editKeys:(id)x {
	if (!self.keysEditor) self.keysEditor = [[KeysEditor alloc] initWithKeys:self.keys];
	[self.keysEditor show];
}

// A file with keys was opened in the Finder or dropped on the icon. When that starts the app, it comes before the windows are there.
- (void)application:(NSApplication *)a openURLs:(NSArray<NSURL *> *)urls {
	NSMutableArray *files = [NSMutableArray new];
	for (NSURL *u in urls)
		if (u.fileURL && [@[ KEYS_FILE, OLD_KEYS_FILE ] containsObject:u.pathExtension.lowercaseString ?: @""]) [files addObject:u];
	if (!files.count) return;
	if (!self.keys) {
		_toOpen = files;
		return;
	}
	[self editKeys:nil];
	[self.keysEditor open:files];
}

- (void)pickProfile:(NSMenuItem *)i {
	[self.keys choose:i.representedObject];
}

- (void)syncProfiles { // the same list is in the menu, on the first screen and in the settings window
	fillProfiles(self.gameMenu, self.keys, self, @selector(pickProfile:), YES);
	fillProfiles(self.homeGame.menu, self.keys, self, @selector(pickProfile:), NO);
	for (NSMenuItem *i in self.homeGame.itemArray)
		if ([i.representedObject isEqual:self.keys.profile]) [self.homeGame selectItem:i];
	[self.keysEditor sync];
}

- (void)mouseFaster:(id)x {
	[self mouseSpeed:1.15];
}

- (void)mouseSlower:(id)x {
	[self mouseSpeed:1 / 1.15];
}

- (void)mouseSpeed:(double)k { // of the one that was moved last
	Keys *y = self.keys;
	if (y.finger)
		y.trackSpeed *= k;
	else
		y.speed *= k;
	[self
	    toast:[NSString stringWithFormat:@"%@ speed %.0f%%", y.finger ? @"Trackpad" : @"Mouse", (y.finger ? y.trackSpeed : y.speed) * 100]];
}

@end
