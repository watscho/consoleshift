// Which speakers or headphones the game plays on, and which microphone the voice chat hears: two lists in the menu Sound
#import "AppInternal.h"
#import "Devices.h"

@implementation App (Devices)

static NSString *key(BOOL in) { return in ? @"input" : @"output"; }

- (NSDictionary *)choice:(BOOL)in { // what the user chose, nil: whatever macOS uses
	NSDictionary *d = [NSUserDefaults.standardUserDefaults dictionaryForKey:key(in)];
	return [d[@"uid"] isKindOfClass:NSString.class] && [d[@"name"] isKindOfClass:NSString.class] ? d : nil;
}

- (NSString *)connected:(BOOL)in { // the UID of the chosen one while it can be used
	NSString *uid = [self choice:in][@"uid"];
	if (!in && [uid isEqual:_silent]) return nil;
	for (Device *d in uid ? soundDevices(in) : nil)
		if ([d.uid isEqual:uid]) return uid;
	return nil;
}

// Where the sound goes if the user has not chosen, nil: wherever macOS sends it. When a controller is plugged in, macOS may move all sound
// to its small speaker. Nobody asked for that, so the game stays where it was. In the menu the user can choose the controller all the same.
- (NSString *)usualSpeaker {
	AudioObjectID now = usualDevice(NO);
	if (!now || !inPad(now)) {
		if (now) _before = uidOfDevice(now);
		return nil;
	}
	Device *best = nil;
	for (Device *d in soundDevices(NO)) {
		if (inPad(d.number) || [d.uid isEqual:_silent]) continue;
		if ([d.uid isEqual:_before]) return d.uid;
		if (!best || [kindOfDevice(d.number) isEqual:@"built-in"]) best = d;
	}
	return best.uid;
}
- (NSString *)speaker {
	return [self connected:NO] ?: [self usualSpeaker];
}

- (void)startDevices {
	__weak App *me = self;
	self.player.onNoSound = ^{ dispatch_async(dispatch_get_main_queue(), ^{ [me noSound]; }); };
	watchDevices(^{ [me devicesChanged]; });
	for (int in = 0; in < 2; in++) _plugged[in] = [self connected:in] != nil;
	[self useDevices];
}

- (void)useDevices {
	NSString *out = [self speaker];
	[self.player playOn:out];
	[self.mic listenWith:[self connected:YES] over:out];
	[self fillDevices];
}

- (void)devicesChanged {
	_silent = nil; // maybe it plays now
	[self tellDevices];
	[self.pad plugged];
}

- (void)noSound { // the device is there, but nothing comes out of it. The player already uses the one of macOS
	_silent = [self speaker];
	[self tellDevices];
}

- (void)tellDevices { // says so only if the user's own choice came or went. What macOS changes, it shows by itself
	NSMutableArray *say = [NSMutableArray new];
	for (int in = 0; in < 2; in++) {
		BOOL is = [self connected:in] != nil, was = _plugged[in];
		_plugged[in] = is;
		if (is == was || ![self choice:in]) continue;
		AudioObjectID d = soundDevice(in ? [self connected:YES] : [self speaker], in);
		LogLine(@"%@: the chosen one %@, now %@", key(in), is ? @"is back" : @"is gone", kindOfDevice(d));
		if (!in || self.talking)
			[say addObject:[NSString stringWithFormat:in ? @"Microphone: %@" : @"Sound: %@", nameOfDevice(d) ?: @"none"]];
	}
	[self useDevices];
	if (say.count && self.home.hidden) [self toast:[say componentsJoinedByString:@" · "]];
}

- (void)pickDevice:(NSMenuItem *)i {
	BOOL in = i.tag;
	Device *d = i.representedObject;
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	if (d)
		[u setObject:@{@"uid" : d.uid, @"name" : d.name} forKey:key(in)];
	else
		[u removeObjectForKey:key(in)];
	_silent = nil;
	_plugged[in] = d != nil;
	LogLine(@"%@: %@", key(in), d ? kindOfDevice(d.number) : @"as in macOS");
	[self useDevices];
}

- (void)fillDevices {
	for (int in = 0; in < 2; in++) {
		NSMenu *m = in ? self.earMenu : self.speakerMenu;
		NSDictionary *mine = [self choice:in];
		NSString *uid = [self connected:in];
		[m removeAllItems];
		NSMenuItem * (^add)(NSString *, NSString *, BOOL) = ^(NSString *t, NSString *sub, BOOL on) {
			NSMenuItem *i = [m addItemWithTitle:t action:@selector(pickDevice:) keyEquivalent:@""];
			i.target = self;
			i.subtitle = sub;
			i.state = on;
			i.tag = in;
			return i;
		};
		NSString *other = in ? nil : [self usualSpeaker], *now = nameOfDevice(soundDevice(other, in)) ?: @"Nothing is connected";
		add(@"System Setting", other ? [now stringByAppendingString:@", not the controller"] : now, !mine);
		[m addItem:NSMenuItem.separatorItem];
		for (Device *d in soundDevices(in))
			if (uid || ![d.uid isEqual:mine[@"uid"]]) add(d.name, nil, [d.uid isEqual:uid]).representedObject = d;
		if (mine && !uid)
			add(mine[@"name"],
			    !in && [mine[@"uid"] isEqual:_silent] ? @"Doesn't play, the system setting is used"
			                                          : @"Not connected, the system setting is used",
			    YES)
			    .action = nil;
	}
}

@end
