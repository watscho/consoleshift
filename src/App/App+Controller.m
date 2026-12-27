// A DualSense or another controller connected to the Mac
#import "AppInternal.h"
#import "Devices.h"

@implementation App (Controller)

- (BOOL)playing {
	return self.home.hidden && (_kb || (self.pad.current && self.pad.on));
}

- (void)syncPad {
	self.pad.front = self.home.hidden && (NSApp.active || self.mini);
	GCController.shouldMonitorBackgroundEvents = self.mini != nil; // you can play in the mini window while another app is in front
	NSString *n = self.pad.name;
	self.padText.stringValue = n ?: @"DualSense not connected";
	self.padBtn.hidden = !n;
	self.padBtn.image = [NSImage imageWithSystemSymbolName:self.pad.on ? @"gamecontroller.fill" : @"gamecontroller"
	                              accessibilityDescription:@"Controller"];
	self.padBtn.toolTip = self.pad.on ? @"The controller plays on the PS5. Click to turn it off"
	                                  : @"The controller is off. Click to play on the PS5";
	self.keyBtn.hidden = self.mini != nil;
	self.keyBtn.contentTintColor = _kb ? NSColor.controlAccentColor : nil;
	self.keyBtn.toolTip = _kb ? @"Stop playing with the keyboard and mouse (⌘K)" : @"Play with the keyboard and mouse (⌘K)";
}

- (void)padCame:(BOOL)came {
	[self syncPad];
	if (!came) [self endTip];
	if (![self canCapture]) return;
	// the PS5 sends trigger effects only if the session began with a DualSense
	BOOL late = came && self.pad.isDualSense && self.pad.on && self.pad.feedback && atomic_load(&gLive) &&
	            !gSession.connect_info.enable_dualsense;
	[self toast:late   ? @"Controller connected · reconnect to feel the triggers"
	            : came ? @"Controller connected"
	                   : @"Controller disconnected"];
	[self showTip];
}

- (void)togglePad:(id)x {
	self.pad.on = !self.pad.on;
	[NSUserDefaults.standardUserDefaults setBool:self.pad.on forKey:@"pad"];
	[self.pad refresh];
	[self syncPad];
	if ([self canCapture]) [self toast:self.pad.on ? @"Controller on" : @"Controller off"];
	[self showTip];
	LogLine(@"controller input: %d", self.pad.on);
}

- (void)togglePadFx:(id)x {
	self.pad.feedback = !self.pad.feedback;
	[NSUserDefaults.standardUserDefaults setBool:self.pad.feedback forKey:@"padfx"];
	[self.pad refresh];
}

- (NSString *)feelText { // under the switch in the menu
	AudioObjectID d = padSound();
	if (!self.pad.isDualSense || !self.pad.feedback) return nil;
	if (self.pad.air) return @"Over Bluetooth, as the PS5 sends it";
	if (!d) return @"Finer in full screen or with a USB cable";
	if (atomic_load(&gLive) && !self.pad.cable) return nil; // it did not work, the log tells why
	return quieter(d, 3) < -6 ? @"Over the cable. The controller's volume in macOS is low" : @"Over the cable, as the PS5 sends it";
}

- (void)cableCame {
	if ([self canCapture] && ![self tellQuiet]) [self toast:@"Vibration over the cable"];
}

// For macOS the controller is also a speaker with a volume of its own, and that counts for the handles too. Nobody would look for it there
- (BOOL)tellQuiet {
	AudioObjectID d = padSound();
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	if (!self.pad.cable || quieter(d, 3) > -6 || [u boolForKey:@"quietpad"] || ![u boolForKey:@"hints"]) return NO;
	if ([[self connected:NO] isEqual:uidOfDevice(d)]) return NO; // the user plays through it, maybe with headphones on
	if (!self.hint.hidden || !self.typing.hidden || self.mini) return NO;
	_hintKind = 4;
	[self show:@"The vibration is turned down" text:@"The controller has a volume of its own in macOS." yes:@"Turn Up" no:@"Keep It"];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endTip) object:nil];
	[self performSelector:@selector(endTip) withObject:nil afterDelay:20];
	LogLine(@"hint: the vibration is turned down by %.0f dB", -quieter(d, 3));
	return YES;
}

- (void)tapPS:(id)x {
	[self.pad tap:CHIAKI_CONTROLLER_BUTTON_PS];
}

- (void)padInfo:(id)x {
}

- (void)applicationDidBecomeActive:(NSNotification *)n {
	[self syncPad];
}

- (void)applicationDidResignActive:(NSNotification *)n {
	[self freeMouse];
	[self syncPad];
}

@end
