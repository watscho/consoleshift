// Typing on the PS5 with the Mac's keyboard: when the console opens its on-screen keyboard, a text field appears over the picture
#import "AppInternal.h"

@implementation App (Typing)

- (void)buildTypingIn:(NSView *)c {
	NSVisualEffectView *g = [NSVisualEffectView new];
	g.material = NSVisualEffectMaterialHUDWindow;
	g.blendingMode = NSVisualEffectBlendingModeWithinWindow;
	g.state = NSVisualEffectStateActive;
	g.wantsLayer = YES;
	g.layer.cornerRadius = 12;
	g.layer.masksToBounds = YES;
	g.hidden = YES;
	g.translatesAutoresizingMaskIntoConstraints = NO;
	self.typeField = [NSTextField textFieldWithString:@""];
	self.typeField.placeholderString = @"Type here, it appears on the PS5";
	self.typeField.font = [NSFont systemFontOfSize:15];
	self.typeField.bezelStyle = NSTextFieldRoundedBezel;
	self.typeField.controlSize = NSControlSizeLarge;
	self.typeField.automaticTextCompletionEnabled = NO;
	self.typeField.delegate = self;
	self.typeField.usesSingleLineMode = YES;
	NSButton *done = [HudButton buttonWithTitle:@"Done" target:self action:@selector(acceptText:)];
	done.bezelColor = NSColor.controlAccentColor;
	done.toolTip = @"Done (Return)";
	NSButton *no = [HudButton buttonWithTitle:@"Use Controller" target:self action:@selector(rejectText:)];
	no.toolTip = @"Type with the PS5's own keyboard (Esc)";
	NSStackView *r = [NSStackView stackViewWithViews:@[ self.typeField, done, no ]];
	r.spacing = 8;
	r.translatesAutoresizingMaskIntoConstraints = NO;
	NSView *dim = [NSView new];
	dim.wantsLayer = YES;
	dim.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.5].CGColor;
	dim.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
	[g addSubview:dim];
	[g addSubview:r];
	[c addSubview:g];
	self.typing = g;
	NSLayoutConstraint *w = [self.typeField.widthAnchor constraintEqualToConstant:380];
	w.priority = 490; // a narrow window makes the field shorter
	[NSLayoutConstraint activateConstraints:@[
		w, [r.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:12],
		[r.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-12],
		[r.topAnchor constraintEqualToAnchor:g.topAnchor constant:10], [r.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-10],
		[g.centerXAnchor constraintEqualToAnchor:c.centerXAnchor],
		(self.typeTop = [g.topAnchor constraintEqualToAnchor:c.topAnchor constant:60]),
		[g.widthAnchor constraintLessThanOrEqualToAnchor:c.widthAnchor constant:-20]
	]];
}

- (BOOL)canType {
	return [NSUserDefaults.standardUserDefaults boolForKey:@"typing"];
}

// What the PS5 says about its keyboard. Called on the library's thread, and the text is gone after the call.
- (void)keyboardEvent:(ChiakiEvent *)e {
	ChiakiEventType t = e->type;
	const char *p = t == CHIAKI_EVENT_KEYBOARD_REMOTE_CLOSE ? NULL : e->keyboard.text_str;
	NSString *s = p ? [NSString stringWithUTF8String:p] : @""; // nil if it is not UTF-8
	dispatch_async(dispatch_get_main_queue(), ^{
		if (t == CHIAKI_EVENT_KEYBOARD_REMOTE_CLOSE)
			[self endTyping:@"closed on the PS5"];
		else if (t == CHIAKI_EVENT_KEYBOARD_OPEN)
			[self startTyping:s ?: @""];
		else if (s)
			[self textFromPS5:s];
	});
}

- (void)startTyping:(NSString *)s {
	if (![self canType] || !self.home.hidden) return;
	LogLine(@"the PS5 asks for text"); // the text itself never gets into the log: it may be a password
	_typeOpen = YES;
	_typeWait = 0;
	self.typeField.stringValue = s;
	[self showTyping];
}

- (void)showTyping { // the mini window never gets the keyboard, there the field waits until the big one is back
	BOOL on = _typeOpen && !self.mini, was = !self.typing.hidden;
	self.typing.hidden = !on;
	if (!on) {
		if (_typeOpen) [self toast:@"Double-click to type on the PS5"];
		return;
	}
	[self freeMouse];
	self.typeTop.constant = self.hint.hidden ? 60 : MAX(60, self.hintTop.constant + NSHeight(self.hint.frame) + 8);
	if (was && self.typeField.currentEditor) return;
	[self.win makeFirstResponder:self.typeField];
	NSTextView *ed = (id)self.typeField.currentEditor;
	ed.selectedRange = NSMakeRange(self.typeField.stringValue.length, 0);
	ed.automaticSpellingCorrectionEnabled = ed.automaticQuoteSubstitutionEnabled = ed.automaticDashSubstitutionEnabled =
	    ed.automaticTextReplacementEnabled = ed.continuousSpellCheckingEnabled = NO; // names and passwords go as typed
	ed.inlinePredictionType = NSTextInputTraitTypeNo;
}

- (void)endTyping:(NSString *)why {
	if (!_typeOpen) return;
	LogLine(@"typing ended: %@", why);
	_typeOpen = NO;
	BOOL had = self.typeField.currentEditor != nil;
	self.typeField.stringValue = @"";
	self.typing.hidden = YES;
	if (had) [self.win makeFirstResponder:nil];
	[self grabMouse]; // back to the game, if it had the mouse
}

// The console answers every change with the text it has now, which may be shorter than ours
- (void)textFromPS5:(NSString *)s {
	if (!_typeOpen) return;
	if (_typeWait > 0) _typeWait--;
	if (_typeWait && CACurrentMediaTime() - _typeSent < 1) return; // an answer to an older change, the newer one is on its way
	_typeWait = 0;
	NSTextView *ed = (id)self.typeField.currentEditor;
	if (ed.hasMarkedText || [self.typeField.stringValue isEqual:s]) return;
	NSUInteger at = ed.selectedRange.location;
	self.typeField.stringValue = s;
	ed.selectedRange = NSMakeRange(MIN(at, s.length), 0);
}

- (void)sendText:(NSString *)what { // "text", "accept" or "reject"
	NSString *s = self.typeField.stringValue;
	[_typeLog addObject:[what isEqual:@"text"] ? [@"text " stringByAppendingString:s] : what];
	if (!atomic_load(&gLive)) return;
	ChiakiErrorCode e = [what isEqual:@"text"]     ? chiaki_session_keyboard_set_text(&gSession, s.UTF8String)
	                    : [what isEqual:@"accept"] ? chiaki_session_keyboard_accept(&gSession)
	                                               : chiaki_session_keyboard_reject(&gSession);
	if (e != CHIAKI_ERR_SUCCESS) LogLine(@"the PS5's keyboard: %@ not sent, %s", what, chiaki_error_string(e));
}

- (void)controlTextDidChange:(NSNotification *)n {
	if (n.object != self.typeField || !_typeOpen || ((NSTextView *)self.typeField.currentEditor).hasMarkedText) return;
	_typeWait++;
	_typeSent = CACurrentMediaTime();
	[self sendText:@"text"];
}

- (BOOL)control:(NSControl *)c textView:(NSTextView *)v doCommandBySelector:(SEL)s {
	if (c != self.typeField) return NO;
	if (s == @selector(insertNewline:))
		[self acceptText:nil];
	else if (s == @selector(cancelOperation:))
		[self rejectText:nil];
	else
		return s == @selector(insertTab:) || s == @selector(insertBacktab:); // Tab would take the focus away from the field
	return YES;
}

- (void)acceptText:(id)x {
	[self sendText:@"accept"];
	[self endTyping:@"done"];
}

- (void)rejectText:(id)x { // the PS5 keeps the text and shows its own keyboard instead
	[self sendText:@"reject"];
	[self endTyping:@"left to the controller"];
}

- (void)toggleTyping:(id)x {
	BOOL on = ![self canType];
	[NSUserDefaults.standardUserDefaults setBool:on forKey:@"typing"];
	if (!on) [self endTyping:@"switched off"];
	if (on && atomic_load(&gLive) && !gSession.connect_info.enable_keyboard)
		[self toast:gSession.holepunch_session ? @"Not with Online: PSN yet" : @"Works from the next connection"];
	LogLine(@"typing on the PS5: %d", on);
}

@end
