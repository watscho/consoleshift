// Console status, turning on and rest mode
#import "AppInternal.h"

NSString *const kWakeHint = @"To let this Mac turn it on, open Settings → System → Power Saving → Features Available in Rest Mode on the "
                            @"PS5 and turn on Stay Connected to the Internet and Enable Turning On PS5 from Network.";

@implementation App (Power)

// The account used last: its key wakes the console and puts it to rest
- (NSArray<NSDictionary *> *)recent {
	return [self.accounts sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		return [b[@"last"] ?: NSDate.distantPast compare:a[@"last"] ?: NSDate.distantPast];
	}];
}

// A short question to the console that does not affect its sleep: every 4 seconds while somebody looks at the answer. For the icon alone
// every 30 seconds, and up to 5 minutes apart when there is no PS5 around, for example at work.
- (void)poll {
	if (_polling || self.home.hidden || !self.accounts.count || atomic_load(&gRunning)) return;
	BOOL seen = _pollHidden || self.win.occlusionState & NSWindowOcclusionStateVisible || _iconOpen;
	if (!seen && !(self.icon && (_expect || CACurrentMediaTime() >= _nextPoll))) return;
	_polling = YES;
	NSString *host = self.recent.firstObject[@"host"] ?: @"", *mine = self.recent.firstObject[@"console"];
	BOOL walk = seen && _misses % 12 == 2; // gone: search the whole network about once a minute in case the address changed
	dispatch_async(self.statusQ, ^{
		Found f = {0};
		BOOL ok = findPS5(host.UTF8String, mine.UTF8String, walk, &f);
		NSString *app = @(f.app), *ip = @(f.ip);
		dispatch_async(dispatch_get_main_queue(), ^{
			self->_polling = NO;
			self->_misses = ok ? 0 : self->_misses + 1;
			self->_nextPoll = CACurrentMediaTime() + MIN(30 * MAX(self->_misses, 1), 300);
			[self state:ok ? f.code : 0 app:app ip:ip];
		});
	});
}

- (void)windowDidChangeOcclusionState:(NSNotification *)n {
	if (n.object == self.win) [self poll];
} // the window is visible again: fresh status at once

- (void)state:(int)code app:(NSString *)app ip:(NSString *)ip {
	double now = CACurrentMediaTime();
	if (!code && _misses < 2 && _state) return; // one missing answer means nothing yet
	_state = code ?: -1;
	if (code == 200 && [self.homeMsg.stringValue hasSuffix:kWakeHint]) self.homeMsg.hidden = YES; // it is on after all
	if (_expect && (code == _expect || now > _expectEnd)) {
		if (_expect == 200 && code != 200) {
			self.homeMsg.stringValue = [@"The PS5 didn't turn on. " stringByAppendingString:kWakeHint];
			self.homeMsg.hidden = NO;
		}
		_expect = 0;
	}
	if (_expect == 200 && code == 620 && now - _lastWake > 4) {
		_lastWake = now;
		wakePS5(ip.UTF8String, self.recent.firstObject[@"regist_key"]);
	}
	[self showState:app];
}

- (void)showState:(NSString *)app {
	self.stateRow.hidden = !self.accounts.count;
	BOOL on = _state == 200, rest = _state == 620;
	self.statusDot.textColor = _expect ? NSColor.systemYellowColor
	                           : on    ? NSColor.systemGreenColor
	                           : rest  ? NSColor.systemOrangeColor
	                                   : NSColor.tertiaryLabelColor;
	self.statusText.stringValue = _expect == 200   ? @"Turning the PS5 on…"
	                              : _expect == 620 ? @"The PS5 is going into rest mode…"
	                              : on             ? (app.length ? [@"PS5 is on: " stringByAppendingString:app] : @"PS5 is on")
	                              : rest           ? @"PS5 is in rest mode"
	                              : _state         ? @"PS5 not found: it is off or on another network"
	                                               : @"Looking for the PS5…";
	self.powerBtn.hidden = _expect || !(on || rest);
	self.powerBtn.title = rest ? @"Turn On" : @"Rest Mode…";
	self.powerBtn.action = rest ? @selector(turnOn:) : @selector(rest:);
	[self stayAwake];
	[self syncIcon];
}

// macOS slows down apps without windows, and then the next question could come a minute late
- (void)stayAwake {
	BOOL need = _expect || _iconOpen;
	if (need && !_waiting)
		_waiting = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
		                                                        reason:@"Waiting for the PS5"];
	if (!need && _waiting) {
		[NSProcessInfo.processInfo endActivity:_waiting];
		_waiting = nil;
	}
}

- (void)expect:(int)code {
	_expect = code;
	_expectEnd = CACurrentMediaTime() + (code == 200 ? gWakeWait : 60);
	[self showState:nil];
}

- (void)turnOn:(id)x {
	NSDictionary *k = self.recent.firstObject;
	if (!k || atomic_load(&gRunning)) return;
	self.homeMsg.hidden = YES;
	LogLine(@"turning the console on");
	_lastWake = CACurrentMediaTime();
	wakePS5([k[@"host"] UTF8String], k[@"regist_key"]);
	[self expect:200];
}

- (void)rest:(id)x {
	BOOL alone = !self.win.visible || (self.icon && [x respondsToSelector:@selector(menu)] && [x menu] == self.icon.menu);
	NSAlert *a = [NSAlert new];
	a.messageText = @"Put the PS5 in rest mode?";
	a.informativeText = @"The game will stop for whoever is playing now. Save your progress first if the PS5 isn't set to keep games "
	                    @"suspended in rest mode.";
	[a addButtonWithTitle:@"Rest Mode"];
	[a addButtonWithTitle:@"Cancel"];
	if (alone) { // asked from the menu bar: the window stays as it is
		[NSApp activateIgnoringOtherApps:YES];
		if ([a runModal] == NSAlertFirstButtonReturn) [self restNow];
		return;
	}
	[a beginSheetModalForWindow:self.win
	          completionHandler:^(NSModalResponse r) {
		          if (r == NSAlertFirstButtonReturn) [self restNow];
	          }];
}

// The PS5 can only be put to rest from inside a session. If the picture is on, a command is enough, otherwise we connect for a couple of
// seconds.
- (void)restNow {
	atomic_store(&gRest, true);
	LogLine(@"putting the console to rest");
	if (atomic_exchange(&gRunning, true)) {
		[self say:@"Putting the PS5 in rest mode…"];
		return;
	}
	atomic_store(&gWant, true);
	atomic_store(&gRestSent, false);
	[self.pairWin close];
	self.home.hidden = YES;
	NSMutableArray *list = [NSMutableArray new];
	for (NSDictionary *k in self.recent) [list addObject:[k copy]];
	dispatch_async(self.ctl, ^{
		NSString *msg = nil;
		int busy = 0;
		self->_tries = 0;
		self->_mayWake = NO;
		for (NSUInteger i = 0; i < list.count && atomic_load(&gWant);) {
			atomic_store(&gAppReason, 0);
			[self oneSession:list[i]];
			if (atomic_load(&gRestSent) || !atomic_load(&gWant)) break;
			uint32_t r = atomic_load(&gAppReason);
			if (r == CHIAKI_RP_APPLICATION_REASON_IN_USE && ++busy < ([self ours] ? 12 : 3)) {
				usleep(2000000);
				continue;
			}
			msg = r ? refusal(r, list[i][@"name"]) : @"Couldn't put the PS5 in rest mode: no connection to it.";
			i++; // another account may have been active: try the next one
		}
		[self finish:atomic_load(&gRestSent) || !atomic_load(&gWant) ? nil : msg];
	});
}

@end
