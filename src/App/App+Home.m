// The account list
#import "AppInternal.h"

@implementation App (Home)

- (void)buildHomeIn:(NSView *)c {
	NSView *h = [[NSView alloc] initWithFrame:c.bounds];
	h.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
	h.wantsLayer = YES;
	h.layer.backgroundColor = [NSColor colorWithWhite:0.08 alpha:1].CGColor;
	[c addSubview:h];
	self.home = h;
	self.homeTitle = [self label:@"" size:24];
	self.homeTitle.font = [NSFont boldSystemFontOfSize:24];
	self.homeMsg = [self label:@"" size:13];
	self.homeMsg.textColor = NSColor.systemOrangeColor;
	self.homeNote = [self label:@"To play, choose the account that the game is running under. The game ignores the others." size:13];
	self.homeNote.textColor = NSColor.secondaryLabelColor;
	self.rows = [NSStackView new];
	self.rows.orientation = NSUserInterfaceLayoutOrientationVertical;
	self.rows.spacing = 8;
	self.rows.alignment = NSLayoutAttributeLeading;
	self.rows.translatesAutoresizingMaskIntoConstraints = NO;
	self.statusDot = [NSTextField labelWithString:@"●"];
	self.statusDot.font = [NSFont systemFontOfSize:11];
	self.statusText = [NSTextField labelWithString:@""];
	self.statusText.textColor = NSColor.secondaryLabelColor;
	self.statusText.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.statusText setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
	self.powerBtn = [NSButton buttonWithTitle:@"Turn On" target:self action:@selector(turnOn:)];
	self.stateRow = [NSStackView stackViewWithViews:@[ self.statusDot, self.statusText, self.powerBtn ]];
	self.stateRow.spacing = 8;
	[self.stateRow.heightAnchor constraintEqualToConstant:26].active = YES;
	self.statusQ = dispatch_queue_create("status", DISPATCH_QUEUE_SERIAL);
	NSTimer *t = [NSTimer timerWithTimeInterval:4 target:self selector:@selector(poll) userInfo:nil repeats:YES];
	t.tolerance = 1;
	[NSRunLoop.mainRunLoop addTimer:t forMode:NSRunLoopCommonModes]; // also while a menu is open
	NSScrollView *sc = [NSScrollView new];
	sc.drawsBackground = NO;
	sc.hasVerticalScroller = YES;
	sc.documentView = self.rows;
	NSButton *add = [NSButton buttonWithTitle:@"Add Account…" target:self action:@selector(addAccount:)];
	add.controlSize = NSControlSizeLarge;
	NSStackView * (^line)(NSString *) = ^(NSString *t) {
		NSTextField *l = [NSTextField labelWithString:t];
		l.textColor = NSColor.secondaryLabelColor;
		[l.widthAnchor constraintEqualToConstant:68].active = YES;
		NSStackView *x = [NSStackView stackViewWithViews:@[ l ]];
		x.spacing = 8;
		[x.heightAnchor constraintEqualToConstant:26].active = YES;
		return x;
	};
	self.quality = line(@"Quality:");
	NSStackView *late = line(@"Delay:"), *snd = line(@"Sound:"), *gpl = line(@"Controller:"), *kbl = line(@"Keyboard:");
	self.padText = [NSTextField labelWithString:@""];
	self.padText.textColor = NSColor.secondaryLabelColor;
	[gpl addArrangedSubview:self.padText];
	self.homeGame = [NSPopUpButton new];
	self.homeGame.toolTip = @"Keys and mouse speed for this game";
	[kbl addArrangedSubview:self.homeGame];
	[kbl addArrangedSubview:[NSButton buttonWithTitle:@"Set Keys…" target:self action:@selector(editKeys:)]];
	self.delay = [NSPopUpButton new];
	self.delay.toolTip = @"Delay behind the PS5";
	[self fillDelays:self.delay.menu];
	[self.delay.menu addItemWithTitle:@"" action:@selector(pickDelay:) keyEquivalent:@""].target = self; // for a delay set on the scale
	[late addArrangedSubview:self.delay];
	[late addArrangedSubview:[self makeScale:160]];
	self.homeMute = [self makeMute];
	self.homeVolume = [self makeVolume];
	[snd addArrangedSubview:self.homeMute];
	[snd addArrangedSubview:self.homeVolume];
	self.preset = [NSPopUpButton new];
	self.preset.toolTip = @"Sets quality, delay and Sharper Picture at once";
	self.preset.accessibilityLabel = @"Preset";
	[self fillPresets:self.preset.menu];
	[self.quality addArrangedSubview:self.preset];
	for (NSString *k in @[ @"picture", @"fps" ]) {
		NSPopUpButton *b = [NSPopUpButton new];
		b.identifier = k;
		b.target = self;
		b.action = @selector(pickPopup:);
		[self.quality addArrangedSubview:b];
	}
	NSStackView *s = [NSStackView
	    stackViewWithViews:@[ self.homeTitle, self.stateRow, self.homeMsg, self.homeNote, sc, add, self.quality, late, snd, gpl, kbl ]];
	[s setCustomSpacing:10 afterView:gpl];
	[s setCustomSpacing:10 afterView:snd];
	[s setCustomSpacing:26 afterView:add];
	[s setCustomSpacing:10 afterView:self.quality];
	[s setCustomSpacing:10 afterView:late];
	s.orientation = NSUserInterfaceLayoutOrientationVertical;
	s.alignment = NSLayoutAttributeLeading;
	s.spacing = 14;
	[self.stateRow.widthAnchor constraintLessThanOrEqualToConstant:580].active = YES;
	s.translatesAutoresizingMaskIntoConstraints = NO;
	[h addSubview:s];
	NSTextField *v = self.homeBuild = [NSTextField labelWithString:[@"ConsoleShift " stringByAppendingString:thisBuild()]];
	v.font = [NSFont systemFontOfSize:11];
	v.textColor = NSColor.secondaryLabelColor;
	v.selectable = YES;
	v.translatesAutoresizingMaskIntoConstraints = NO;
	[h addSubview:v];
	NSLayoutConstraint *low = [v.bottomAnchor constraintEqualToAnchor:h.bottomAnchor constant:-12];
	low.priority = 490; // in the smallest window it moves down instead of covering the last line
	NSLayoutConstraint *fit = [sc.heightAnchor constraintEqualToAnchor:self.rows.heightAnchor];
	fit.priority = 490; // below 500: a long list scrolls instead of stretching the window
	[NSLayoutConstraint activateConstraints:@[
		[s.centerXAnchor constraintEqualToAnchor:h.centerXAnchor], [s.centerYAnchor constraintEqualToAnchor:h.centerYAnchor],
		[s.widthAnchor constraintEqualToConstant:580], [s.heightAnchor constraintLessThanOrEqualToAnchor:h.heightAnchor constant:-32],
		[sc.widthAnchor constraintEqualToConstant:580], fit, [self.rows.topAnchor constraintEqualToAnchor:sc.contentView.topAnchor],
		[self.rows.leadingAnchor constraintEqualToAnchor:sc.contentView.leadingAnchor],
		[self.rows.widthAnchor constraintEqualToConstant:580], [self.homeMsg.widthAnchor constraintEqualToConstant:580],
		[v.trailingAnchor constraintEqualToAnchor:h.trailingAnchor constant:-16],
		[v.topAnchor constraintGreaterThanOrEqualToAnchor:s.bottomAnchor constant:2], low
	]];
}

- (NSButton *)rowButton:(NSString *)t action:(SEL)sel uid:(NSString *)uid {
	NSButton *b = [NSButton buttonWithTitle:t target:self action:sel];
	b.identifier = uid;
	return b;
}

- (NSView *)row:(NSDictionary *)a {
	NSTextField *n = [NSTextField labelWithString:a[@"name"]];
	n.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
	n.lineBreakMode = NSLineBreakByTruncatingTail;
	NSString *num = accountNumber(a), *seen = @"Not watched yet";
	if (a[@"last"]) {
		NSDateFormatter *f = [NSDateFormatter new];
		f.locale = [NSLocale localeWithLocaleIdentifier:@"en_GB"];
		f.doesRelativeDateFormatting = YES;
		f.dateStyle = NSDateFormatterMediumStyle;
		f.timeStyle = NSDateFormatterShortStyle;
		seen = [@"Last watched: " stringByAppendingString:[f stringFromDate:a[@"last"]]];
	}
	NSTextField *d = [NSTextField labelWithString:seen];
	d.font = [NSFont systemFontOfSize:12];
	d.textColor = NSColor.secondaryLabelColor;
	// the whole ID: it is hard to find, so keep it at hand. It can be selected or copied with the button
	NSTextField *i = [NSTextField labelWithString:num ? [@"ID " stringByAppendingString:num] : @"ID not saved"];
	i.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
	i.textColor = NSColor.secondaryLabelColor;
	i.selectable = num != nil;
	NSButton *cp = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"doc.on.doc" accessibilityDescription:@"Copy ID"]
	                                  target:self
	                                  action:@selector(copyID:)];
	cp.identifier = a[@"uid"];
	cp.bordered = NO;
	cp.toolTip = @"Copy ID";
	cp.contentTintColor = NSColor.secondaryLabelColor;
	cp.hidden = !num;
	cp.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightRegular];
	NSStackView *idr = [NSStackView stackViewWithViews:@[ i, cp ]];
	idr.spacing = 6;
	NSStackView *top = [NSStackView stackViewWithViews:@[ n, [self wayMenu:a] ]];
	top.spacing = 8;
	NSStackView *t = [NSStackView stackViewWithViews:@[ top, idr, d ]];
	t.orientation = NSUserInterfaceLayoutOrientationVertical;
	t.alignment = NSLayoutAttributeLeading;
	t.spacing = 2;
	NSButton *go = [self rowButton:@"Connect" action:@selector(connectRow:) uid:a[@"uid"]];
	go.bezelColor = NSColor.controlAccentColor;
	NSStackView *r = [NSStackView stackViewWithViews:@[
		t, go, [self rowButton:@"Rename…" action:@selector(renameRow:) uid:a[@"uid"]],
		[self rowButton:@"Delete" action:@selector(deleteRow:) uid:a[@"uid"]]
	]];
	r.spacing = 8;
	r.edgeInsets = NSEdgeInsetsMake(10, 14, 10, 14);
	r.wantsLayer = YES;
	r.layer.cornerRadius = 10;
	r.layer.backgroundColor = [NSColor colorWithWhite:0.16 alpha:1].CGColor;
	r.distribution = NSStackViewDistributionFill;
	[t setHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
	[d setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
	[n setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
	[r.widthAnchor constraintEqualToConstant:580].active = YES;
	[r.heightAnchor constraintGreaterThanOrEqualToAnchor:t.heightAnchor constant:20].active = YES;
	return r;
}

- (void)showHome:(NSString *)msg {
	[self forgetNet];
	[self stopKeys];
	[self leaveMini:NO];
	dispatch_async(dispatch_get_main_queue(), ^{ [self syncPad]; });
	for (NSView *v in self.rows.arrangedSubviews.copy) [v removeFromSuperview];
	for (NSDictionary *a in self.accounts) [self.rows addArrangedSubview:[self row:a]];
	self.homeTitle.stringValue = self.accounts.count ? @"Choose an account" : @"Add the account you play on";
	self.homeMsg.stringValue = msg ?: @"";
	self.homeMsg.hidden = !msg.length;
	self.homeNote.hidden = self.accounts.count < 2;
	[self syncQuality];
	[self syncDelay];
	[self applySound];
	self.win.title = @"ConsoleShift";
	self.home.hidden = NO;
	[self countNumbers];
	[self showState:nil];
	[self poll];
}

- (NSMutableDictionary *)find:(NSString *)uid {
	for (NSMutableDictionary *a in self.accounts)
		if ([a[@"uid"] isEqual:uid]) return a;
	return nil;
}

- (void)connectRow:(NSButton *)b {
	[self view:[self find:b.identifier]];
}

- (void)copyID:(NSButton *)b {
	NSString *num = accountNumber([self find:b.identifier]);
	if (!num) return;
	[NSPasteboard.generalPasteboard clearContents];
	[NSPasteboard.generalPasteboard setString:num forType:NSPasteboardTypeString];
	b.image = [NSImage imageWithSystemSymbolName:@"checkmark" accessibilityDescription:@"Copied"];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(),
	               ^{ b.image = [NSImage imageWithSystemSymbolName:@"doc.on.doc" accessibilityDescription:@"Copy ID"]; });
}

- (void)renameRow:(NSButton *)b {
	NSMutableDictionary *acc = [self find:b.identifier];
	if (!acc) return;
	NSAlert *a = [NSAlert new];
	a.messageText = @"Account name in the list";
	NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
	f.stringValue = acc[@"name"];
	a.accessoryView = f;
	[a addButtonWithTitle:@"Save"];
	[a addButtonWithTitle:@"Cancel"];
	a.window.initialFirstResponder = f;
	[a beginSheetModalForWindow:self.win
	          completionHandler:^(NSModalResponse r) {
		          NSString *n = [f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
		          if (r != NSAlertFirstButtonReturn || !n.length) return;
		          acc[@"name"] = n;
		          [self showHome:saveAccounts(self.accounts) ? nil : @"Couldn't save the account list."];
	          }];
}

- (void)deleteRow:(NSButton *)b {
	NSMutableDictionary *acc = [self find:b.identifier];
	if (!acc) return;
	NSAlert *a = [NSAlert new];
	a.messageText = [NSString stringWithFormat:@"Delete “%@” from the list?", acc[@"name"]];
	a.informativeText = @"The PlayStation account itself won't change. To add it again you'll need a new code from the PS5.";
	[a addButtonWithTitle:@"Delete"].hasDestructiveAction = YES;
	[a addButtonWithTitle:@"Cancel"];
	[a beginSheetModalForWindow:self.win
	          completionHandler:^(NSModalResponse r) {
		          if (r != NSAlertFirstButtonReturn) return;
		          [self.accounts removeObjectIdenticalTo:acc];
		          [self showHome:saveAccounts(self.accounts) ? nil : @"Couldn't save the account list."];
	          }];
}

@end
