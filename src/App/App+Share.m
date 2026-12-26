// The macOS share menu for the last screenshot, recording or clip. Videos go out as a lighter copy.
#import "AppInternal.h"

@implementation App (Share)

// Copies live in the temporary folder: the app that receives one may still be reading it long after the share menu has closed
static NSString *copyFor(NSString *path) {
	NSFileManager *fm = NSFileManager.defaultManager;
	NSString *d = [NSTemporaryDirectory()
	    stringByAppendingPathComponent:[NSBundle.mainBundle.bundleIdentifier ?: @"consoleshift" stringByAppendingString:@".share"]];
	[fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
	for (NSString *old in [fm contentsOfDirectoryAtPath:d error:nil]) {
		NSString *p = [d stringByAppendingPathComponent:old];
		if ([fm attributesOfItemAtPath:p error:nil].fileModificationDate.timeIntervalSinceNow < -3600) [fm removeItemAtPath:p error:nil];
	}
	return [d stringByAppendingPathComponent:path.lastPathComponent];
}

- (void)keepForShare:(NSString *)path {
	_shareFile = path;
	[self syncShare];
}

- (NSString *)shareTitle {
	NSString *n = _shareFile.lastPathComponent;
	return !n                                 ? @"Share…"
	       : [n.pathExtension isEqual:@"png"] ? @"Share Last Screenshot…"
	       : [n hasPrefix:@"PS5 Clip "]       ? @"Share Last Clip…"
	                                          : @"Share Last Recording…";
}

- (void)syncShare { // no room for one more button in the mini window, the one in the message is enough there
	self.shareBtn.hidden = !_shareFile || self.mini;
	self.shareBtn.toolTip = [[self shareTitle] stringByReplacingOccurrencesOfString:@"…" withString:@" (⇧⌘S)"];
}

- (void)share:(id)x {
	if (!_shareFile || _lighter) return;
	NSFileManager *fm = NSFileManager.defaultManager;
	if (![fm fileExistsAtPath:_shareFile]) {
		[self keepForShare:nil];
		[self toast:@"The file is no longer there"];
		return;
	}
	[self freeMouse];
	if (self.mini) [NSApp activateIgnoringOtherApps:YES];
	NSString *from = _shareFile, *to = copyFor(from);
	if ([from.pathExtension isEqual:@"png"]) {
		[self offer:from];
		return;
	}
	if ([to isEqual:_shareCopy] && [fm fileExistsAtPath:to]) {
		[self offer:to];
		return;
	}
	double t0 = CACurrentMediaTime();
	_lighter = [Lighter new];
	_toastEnd = 0;
	NSTimer *tick = [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *t) { [self showRec]; }];
	[self showRec];
	[_lighter copy:from
	            to:to
	          done:^(BOOL ok, NSError *e) {
		          [tick invalidate];
		          self->_lighter = nil;
		          double was = [fm attributesOfItemAtPath:from error:nil].fileSize / 1e6,
		                 now = [fm attributesOfItemAtPath:to error:nil].fileSize / 1e6;
		          LogLine(@"copy for sharing: %@, %.1f of %.1f MB, %.1f s", ok ? @"ready" : e ?: @"cancelled", now, was,
		                  CACurrentMediaTime() - t0);
		          if (!ok) {
			          self->_toastEnd = 0;
			          e ? [self toast:@"The copy for sharing couldn't be made"] : [self showRec];
			          return;
		          }
		          self->_shareCopy = to;
		          [self toast:[NSString stringWithFormat:@"Ready to share, %.0f MB", MAX(now, 1)] share:YES];
		          if (!self->_locked && NSApp.active) [self offer:to]; // do not interrupt a game or another app
	          }];
}

- (void)stopShare {
	[_lighter cancel];
}

- (void)offer:(NSString *)path {
	_offered = path;
	if (_noPicker) return;
	NSView *c = self.badge.superview;
	NSRect r = NSMakeRect(NSMaxX(c.bounds) - 60, NSMaxY(c.bounds) - 46, 30, 30); // where the message is, and it may be gone already
	NSSharingServicePicker *p = [[NSSharingServicePicker alloc] initWithItems:@[ [NSURL fileURLWithPath:path] ]];
	[p showRelativeToRect:r ofView:c preferredEdge:NSRectEdgeMinY];
}

@end
