#import "Trackpad.h"
#import <AppKit/AppKit.h>

// System Settings writes the same values for a built-in and for a Bluetooth trackpad. There is no public call for them.
static int value(NSString *key, int usual) {
	CFStringRef app = CFSTR("com.apple.AppleMultitouchTrackpad");
	CFPreferencesAppSynchronize(app); // it may have been changed a moment ago
	id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, app));
	return [v isKindOfClass:NSNumber.class] ? [v intValue] : usual;
}

NSString *trackpadWords(BOOL tap, BOOL fingers, int corner) {
	NSString *right = corner == 2 ? @"in the bottom right corner"
	                  : corner    ? @"in the bottom left corner"
	                  : fingers   ? @"with two fingers"
	                              : @"off";
	return
	    [NSString stringWithFormat:@"As set in macOS: left click – press%@, right click – %@", tap ? @" or tap" : @", taps are off", right];
}

NSString *trackpadNow(void) {
	return trackpadWords(value(@"Clicking", 0), value(@"TrackpadRightClick", 1), value(@"TrackpadCornerSecondaryClick", 0));
}

void openTrackpad(void) {
	[NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.Trackpad-Settings.extension"]];
}
