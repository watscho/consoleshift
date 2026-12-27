// A DualSense or another controller connected to the Mac
#import "AppInternal.h"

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
