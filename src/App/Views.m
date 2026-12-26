#import "Views.h"

@implementation QuietWeb
- (BOOL)acceptsFirstResponder {
	return NO;
}
- (NSView *)hitTest:(NSPoint)p {
	return nil;
}
@end

@implementation MiniPanel
- (BOOL)canBecomeKeyWindow {
	return NO;
}
- (void)sendEvent:(NSEvent *)e {
	if (e.type == NSEventTypeLeftMouseDown && e.clickCount == 2 &&
	    ![[self.contentView hitTest:e.locationInWindow] isKindOfClass:NSControl.class]) {
		if (self.onDouble) self.onDouble();
		return;
	}
	[super sendEvent:e];
}
@end

@implementation HudButton
- (BOOL)acceptsFirstMouse:(NSEvent *)e {
	return YES;
}
@end

@implementation GhostView
- (NSView *)hitTest:(NSPoint)p {
	return nil;
}
@end
