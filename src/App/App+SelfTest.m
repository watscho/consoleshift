#ifdef CONSOLESHIFT_TESTS
// Self-tests without a console, compiled only into the test build (make test)
#import "AppInternal.h"
#import "Games.h"
#import <GameController/GameController.h>
#import <AVFoundation/AVFoundation.h>
#include <arpa/inet.h>
#include <chiaki/gkcrypt.h>
#include <chiaki/regist.h>
#include <chiaki/takion.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <sys/socket.h>

// Stands in front of the system's connect for the whole test app: every UDP socket has to have a port by then, or a VPN may cut it off
static atomic_int gUDP, gBare;
int connect(int s, const struct sockaddr *to, socklen_t len) {
	static int (*real)(int, const struct sockaddr *, socklen_t);
	if (!real) real = dlsym(RTLD_NEXT, "connect");
	int kind = 0;
	socklen_t kl = sizeof kind, al = sizeof(struct sockaddr_in);
	struct sockaddr_in at = {0};
	if (to->sa_family == AF_INET && !getsockopt(s, SOL_SOCKET, SO_TYPE, &kind, &kl) && kind == SOCK_DGRAM) {
		gUDP++;
		if (getsockname(s, (void *)&at, &al) || !at.sin_port) gBare++;
	}
	return real(s, to, len);
}

static void noEvent(ChiakiTakionEvent *e, void *u) {}
static void noRegist(ChiakiRegistEvent *e, void *u) {}

// How the library opens the stream and the linking of an account, with a stand-in on this Mac: --connecttest
static void connectTest(void) {
	ChiakiLog quiet;
	chiaki_log_init(&quiet, 0, NULL, NULL);
	for (int link = 0; link < 2; link++) {
		struct sockaddr_in at = {.sin_family = AF_INET, .sin_port = htons(link ? 9295 : 0), .sin_addr = {htonl(INADDR_LOOPBACK)}};
		socklen_t len = sizeof at;
		int s = socket(AF_INET, SOCK_DGRAM, 0);
		setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &(struct timeval){.tv_sec = 2}, sizeof(struct timeval));
		if (bind(s, (void *)&at, len) || getsockname(s, (void *)&at, &len)) printf("FAIL no stand-in, port %d\n", ntohs(at.sin_port));
		gUDP = gBare = 0;
		char got[512] = {0};
		ssize_t n = -1;
		if (link) {
			ChiakiRegist r;
			ChiakiRegistInfo i = {.target = CHIAKI_TARGET_PS5_1, .host = "127.0.0.1", .pin = 12345678};
			if (chiaki_regist_start(&r, &quiet, &i, noRegist, NULL) == CHIAKI_ERR_SUCCESS) {
				n = recv(s, got, sizeof got, 0);
				chiaki_regist_stop(&r);
				chiaki_regist_fini(&r);
			}
		} else {
			ChiakiTakion t = {0};
			ChiakiTakionConnectInfo i = {.log = &quiet, .sa = (void *)&at, .sa_len = len, .ip_dontfrag = true, .cb = noEvent};
			i.protocol_version = 7;
			i.close_socket = true;
			if (chiaki_takion_connect(&t, &i, NULL) == CHIAKI_ERR_SUCCESS) {
				n = recv(s, got, sizeof got, 0);
				chiaki_takion_close(&t);
			}
		}
		BOOL ok = n > 0 && (!link || !strcmp(got, "SRC3")) && gUDP == 1 && !gBare;
		printf("%s %s: %zd bytes arrived, sockets %d, without a port %d\n", ok ? "ok  " : "FAIL", link ? "linking" : "stream", n, gUDP,
		       gBare);
		close(s);
	}
	printf("connect done\n");
}

// Accounts without a window: --acc <id>, --listtest
int selfTestCommand(int argc, const char **argv) {
	if (argc == 2 && !strcmp(argv[1], "--connecttest")) {
		connectTest();
		return 0;
	}
	if (argc == 3 && !strcmp(argv[1], "--acc")) {
		uint8_t a[8] = {0};
		BOOL ok = parseAccount(@(argv[2]), a);
		printf("%d %s\n", ok, [[NSData dataWithBytes:a length:8] base64EncodedStringWithOptions:0].UTF8String);
		return 0;
	}
	if (argc == 2 && !strcmp(argv[1], "--listtest")) {
		NSMutableArray *l = loadAccounts();
		printf("start %lu: %s\n", (unsigned long)l.count, [[l valueForKey:@"name"] componentsJoinedByString:@", "].UTF8String);
		uint8_t a1[8], a2[8];
		parseAccount(@"111111111111111111", a1);
		parseAccount(@"222222222222222222", a2);
		NSDictionary * (^k)(uint8_t *, char) = ^(uint8_t *a, char c) {
			char b[16];
			memset(b, c, 16);
			return @{
				@"account" : [NSData dataWithBytes:a length:8],
				@"regist_key" : [NSData dataWithBytes:b length:16],
				@"rp_key" : [NSData dataWithBytes:b length:16],
				@"host" : @"127.0.0.1",
				@"target" : @1000100
			};
		};
		putAccount(l, k(a1, 1), @"Main");
		putAccount(l, k(a2, 2), @"");
		NSUInteger before = l.count;
		NSDictionary *again = putAccount(l, k(a1, 9), @"");
		printf("same ID updated, not doubled: %d %s\n", l.count == before && ((char *)[again[@"regist_key"] bytes])[0] == 9,
		       [again[@"name"] UTF8String]);
		printf("saved %d, read back the same %d\n", saveAccounts(l), [loadAccounts() isEqual:l]);
		[l removeObjectAtIndex:0];
		saveAccounts(l);
		l = loadAccounts();
		printf("after deleting: %s\n", [[l valueForKey:@"name"] componentsJoinedByString:@", "].UTF8String);
		return 0;
	}
	return -1;
}

@implementation App (SelfTest)

// Tests that need the window but not the accounts
- (BOOL)selfTestBeforeHome {
	NSWindow *win = self.win;
	if (getenv("CONSOLESHIFT_QUIET")) { // an invisible window that never takes the focus: for running a test while somebody uses the Mac
		win.alphaValue = 0;
		win.ignoresMouseEvents = YES;
		NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
	}
	NSArray *args = NSProcessInfo.processInfo.arguments;
	for (NSString *a in
	     @[ @"--selftest", @"--keytest", @"--padtest", @"--hinttest" ]) // these need a delay long enough to hide what they do
		if ([args containsObject:a]) self.player.delay = _usual = 1;
	NSUInteger t = [args indexOfObject:@"--selftest"];
	if (t != NSNotFound) {
		self.home.hidden = YES;
		win.level = NSFloatingWindowLevel; // see --sharptest
		[win orderFrontRegardless];
		[self selftest:args[t + 1] jitter:[args[t + 2] doubleValue] out:args[t + 3]];
		return YES;
	}
	if ([args containsObject:@"--keytest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[NSTimer scheduledTimerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *t) { [self keytest:args[2] out:args[3]]; }];
		return YES;
	}
	if ([args containsObject:@"--padtest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self padtest:args[2] out:args[3]];
		return YES;
	}
	if ([args containsObject:@"--typetest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self typetest:args[2] out:args[3]];
		return YES;
	}
	if ([args containsObject:@"--mictest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self mictest:args[2] out:args[3]];
		return YES;
	}
	if ([args containsObject:@"--numbertest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self numbertest:args[2] out:args[3]];
		return YES;
	}
	if ([args containsObject:@"--sharptest"]) {
		self.home.hidden = YES;
		win.level = NSFloatingWindowLevel; // macOS draws no frames in a window that is covered
		[win orderFrontRegardless];
		[self sharptest:args[2] out:args[3]];
		return YES;
	}
	if ([args containsObject:@"--sharetest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self sharetest:args[2] out:args[3]];
		return YES;
	}
	if ([args containsObject:@"--hinttest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self hinttest:args[2] net:args[3] press:args[4] out:args[5]];
		return YES;
	}
	if ([args containsObject:@"--rectest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self rectest:args[2] out:args[3]];
		return YES;
	}
	NSUInteger dt = [args indexOfObject:@"--delaytest"];
	if (dt != NSNotFound) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self delaytest:args[dt + 1] plan:[args[dt + 2] componentsSeparatedByString:@","]];
		return YES;
	}
	if ([args containsObject:@"--webtest"]) { // real lookup: --webtest nickname loading_image result_image [behind]
		[self showPair];
		self.nickField.stringValue = args[2];
		if ([args containsObject:@"behind"]) [self.pairWin orderBack:nil];
		[self byNick:nil];
		NSDate *t0 = [NSDate date];
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(),
		               ^{ [self shot:self.pairWin.contentView to:args[3]]; });
		[NSTimer
		    scheduledTimerWithTimeInterval:0.5
		                           repeats:YES
		                             block:^(NSTimer *t) {
			                             if (self.web && -t0.timeIntervalSinceNow < 75) return;
			                             [t invalidate];
			                             NSString *v = self.idField.stringValue;
			                             printf("%.0f s, windows on screen: %lu, ID %lu digits, ends %s, \"%s\", focus on the code: %d, "
			                                    "Add enabled: %d\n",
			                                    -t0.timeIntervalSinceNow,
			                                    [[NSApp.windows
			                                        filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"visible == YES"]] count],
			                                    v.length, v.length > 4 ? [v substringFromIndex:v.length - 4].UTF8String : "-",
			                                    self.nickMsg.stringValue.UTF8String,
			                                    self.pairWin.firstResponder == self.pinField.currentEditor, self.pairBtn.enabled);
			                             [self shot:self.pairWin.contentView to:args[4]];
			                             exit(0);
		                             }];
		return YES;
	}
	if ([args containsObject:@"--nicktest"]) { // nickname lookup without the site: nickname check, cancelling, errors
		for (NSString *q in @[ @"player_one", @" My_Nick-1 ", @"ab", @"a/../b", @"\u0438\u043c\u044f", @"way_too_long_nickname" ])
			printf("%s -> %s\n", q.UTF8String, nickURL(q).absoluteString.UTF8String ?: "refused");
		[self showPair];
		void (^st)(const char *) = ^(const char *w) {
			printf("%s: searching %d, button \"%s\", Add %d, name \"%s\", \"%s\"\n", w, self.web != nil, self.nickBtn.title.UTF8String,
			       self.pairBtn.enabled, self.nameField.stringValue.UTF8String, self.nickMsg.stringValue.UTF8String);
		};
		self.nickField.stringValue = @"ab";
		[self byNick:nil];
		st("bad nickname");
		self.nickField.stringValue = @"player_one";
		[self pair:nil];
		st("Enter");
		[self byNick:nil];
		st("cancel");
		[self byNick:nil];
		[self webView:self.web
		    didFailProvisionalNavigation:nil
		                       withError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
		st("cancelled load");
		[self webView:self.web
		    didFailProvisionalNavigation:nil
		                       withError:[NSError errorWithDomain:NSURLErrorDomain
		                                                     code:NSURLErrorNotConnectedToInternet
		                                                 userInfo:@{
			                                                 NSLocalizedDescriptionKey : @"The Internet connection appears to be offline."
		                                                 }]];
		st("offline");
		[self byNick:nil];
		[self.pairWin close];
		printf("window closed: searching %d\n", self.web != nil);
		exit(0);
	}
	if ([args containsObject:@"--pairshot"]) {
		[self showPair];
		if ([args containsObject:@"notfound"]) {
			self.ipHint.hidden = self.ipField.hidden = NO;
			self.pairMsg.stringValue = @"PS5 not found. Make sure it is on, on the same network as this Mac, and that you allowed local "
			                           @"network access. Try again or enter the PS5 address.";
			[self fitPair];
		}
		[self shot:self.pairWin.contentView to:args.lastObject];
		[NSApp terminate:nil];
		return YES;
	}
	return NO;
}

// Tests on the account screen
- (BOOL)selfTestWithHome {
	NSWindow *win = self.win;
	NSArray *args = NSProcessInfo.processInfo.arguments;
	if ([args containsObject:@"--soundtest"]) { // menu, mute and volume without a console
		for (NSMenuItem *b in NSApp.mainMenu.itemArray) {
			printf("[%s]\n", b.submenu.title.UTF8String);
			for (NSMenuItem *x in b.submenu.itemArray)
				if (!x.separatorItem) printf("  %s%s%s\n", x.title.UTF8String, x.subtitle.length ? " | " : "", x.subtitle.UTF8String ?: "");
		}
		self.home.hidden = YES;
		NSMenu *a = [NSApp.mainMenu.itemArray.lastObject submenu];
		printf("start %s\n", self.player.soundState.UTF8String);
		for (NSNumber *n in @[ @0, @0, @2, @2, @0, @1 ]) {
			[a performActionForItemAtIndex:n.intValue];
			printf("%s -> %s, slider %.2f\n", [a itemAtIndex:n.intValue].title.UTF8String, self.player.soundState.UTF8String,
			       self.volume.floatValue);
		}
		self.volume.floatValue = 0;
		[self slideVolume:self.volume];
		printf("slider 0 -> %s\n", self.player.soundState.UTF8String);
		[self.muteBtn performClick:nil];
		printf("button -> %s\n", self.player.soundState.UTF8String);
		self.volume.floatValue = 0.35;
		[self slideVolume:self.volume];
		printf("slider 0.35 -> %s, panel %s\n", self.player.soundState.UTF8String, self.hud.hidden ? "hidden" : "visible");
		[self shot:win.contentView to:args.lastObject];
		[NSApp terminate:nil];
		return YES;
	}
	if ([args containsObject:@"--icontest"]) {
		[self icontest:args[2]];
		return YES;
	}
	if ([args containsObject:@"--waketest"]) { // --waketest home|connect wait_seconds image: a fake console at 127.0.0.1
		BOOL home = [args[2] isEqual:@"home"];
		_pollHidden = YES;
		[self poll];
		gWakeWait = [args[3] doubleValue];
		double t0 = CACurrentMediaTime();
		__block NSString *was = nil;
		__block BOOL pressed = NO;
		[win makeKeyAndOrderFront:nil];
		if (!home) [self view:self.accounts.firstObject];
		[NSTimer
		    scheduledTimerWithTimeInterval:0.1
		                           repeats:YES
		                             block:^(NSTimer *t) {
			                             double sec = CACurrentMediaTime() - t0;
			                             NSString *now =
			                                 self.home.hidden
			                                     ? [@"screen: " stringByAppendingString:self.status.stringValue]
			                                     : [NSString
			                                           stringWithFormat:@"home: %@%@%@", self.statusText.stringValue,
			                                                            self.powerBtn.hidden
			                                                                ? @""
			                                                                : [NSString stringWithFormat:@" [%@]", self.powerBtn.title],
			                                                            self.homeMsg.hidden
			                                                                ? @""
			                                                                : [@" | " stringByAppendingString:self.homeMsg.stringValue]];
			                             if (![now isEqual:was]) {
				                             was = now;
				                             printf("%4.1f %s\n", sec, now.UTF8String);
				                             fflush(stdout);
			                             }
			                             if (home && !pressed && _state == 620) {
				                             pressed = YES;
				                             [self shot:win.contentView to:args[4]];
				                             [self.powerBtn performClick:nil];
			                             }
			                             if (sec > gWakeWait + 9) {
				                             if (!home) [self shot:win.contentView to:args[4]];
				                             exit(0);
			                             }
		                             }];
		return YES;
	}
	if ([args containsObject:@"--consoletest"]) {
		_asDualSense = [args containsObject:@"pad"]; // REAL console: wake it with Connect, watch for 5 s, go back to the list, put it to
		                                             // rest with the button
		_pollHidden = YES;
		[win makeKeyAndOrderFront:nil];
		double t0 = CACurrentMediaTime();
		__block NSString *was = nil;
		__block int step = 0;
		__block double at = 0;
		[self view:self.recent.firstObject];
		[NSTimer
		    scheduledTimerWithTimeInterval:0.2
		                           repeats:YES
		                             block:^(NSTimer *t) {
			                             double sec = CACurrentMediaTime() - t0;
			                             BOOL pic = atomic_load(&gConnected) && self.player.lastVideo && self.status.hidden;
			                             NSString *now =
			                                 self.home.hidden
			                                     ? pic ? @"picture is on" : [@"screen: " stringByAppendingString:self.status.stringValue]
			                                     : [NSString
			                                           stringWithFormat:@"home: %@%@%@", self.statusText.stringValue,
			                                                            self.powerBtn.hidden
			                                                                ? @""
			                                                                : [NSString stringWithFormat:@" [%@]", self.powerBtn.title],
			                                                            self.homeMsg.hidden
			                                                                ? @""
			                                                                : [@" | " stringByAppendingString:self.homeMsg.stringValue]];
			                             if (![now isEqual:was]) {
				                             was = now;
				                             printf("%5.1f %s\n", sec, now.UTF8String);
				                             fflush(stdout);
			                             }
			                             if ([args containsObject:@"pad"]) { // input: snapshot, Right three times on the home screen,
				                                                             // snapshot, Left once, snapshot, rest mode. Launches nothing
				                             static int n = 0;
				                             NSString * (^name)(NSString *) = ^(NSString *x) {
					                             return [args.lastObject stringByReplacingOccurrencesOfString:@".png" withString:x];
				                             };
				                             if (step == 0 && pic) {
					                             step = 21;
					                             at = sec;
				                             } else if (step == 21 && sec - at > 5) {
					                             step = 22;
					                             at = sec;
					                             [self.player snapshot:name(@"-0.png")];
				                             } else if (step == 22 && sec - at > 1) {
					                             at = sec;
					                             if (n++ < 3)
						                             [self.pad tap:CHIAKI_CONTROLLER_BUTTON_DPAD_RIGHT];
					                             else {
						                             step = 23;
						                             [self.player snapshot:name(@"-1.png")];
						                             [self.pad tap:CHIAKI_CONTROLLER_BUTTON_DPAD_LEFT];
					                             }
				                             } else if (step == 23 && sec - at > 2.5) {
					                             step = 3;
					                             [self.player snapshot:name(@"-2.png")];
					                             [self restNow];
				                             }
			                             } else if ([args containsObject:@"rec"]) { // the same with recording: watch 3 s, record 12 s with
				                                                                    // a screenshot, rest mode right while watching
				                             static double asked = 0;
				                             if (asked && self.player.recorded >= 0) {
					                             printf("%5.1f recording started %.2f s after the button\n", sec,
					                                    CACurrentMediaTime() - asked);
					                             asked = 0;
				                             }
				                             if (step == 0 && pic) {
					                             step = 11;
					                             at = sec;
				                             } else if (step == 11 && sec - at > 3) {
					                             step = 12;
					                             at = sec;
					                             asked = CACurrentMediaTime();
					                             [self toggleRecording:nil];
				                             } else if (step == 12 && sec - at > 6) {
					                             step = 13;
					                             [self screenshot:nil];
				                             } else if (step == 13 && sec - at > 13) {
					                             step = 14;
					                             at = sec;
					                             printf("%5.1f badge: %s\n", sec, self.badgeText.stringValue.UTF8String);
					                             [self toggleRecording:nil];
				                             } else if (step == 14 && sec - at > 2) {
					                             step = 3;
					                             printf("%5.1f badge: %s\n", sec, self.badgeText.stringValue.UTF8String);
					                             [self restNow];
				                             }
			                             } else if (step == 0 && pic) {
				                             step = 1;
				                             at = sec;
			                             } else if (step == 1 && sec - at > 5) {
				                             step = 2;
				                             [self shot:win.contentView to:args.lastObject];
				                             [self disconnect:nil];
			                             }
			                             if (step == 2 && !self.home.hidden && _state == 200 && !self.powerBtn.hidden) {
				                             step = 3;
				                             [self shot:win.contentView to:args.lastObject];
				                             [self restNow];
			                             } else if ((step == 3 && !self.home.hidden && _state == 620 && !_expect) || sec > 200) {
				                             printf("%5.1f done, step %d, state %d\n", sec, step, _state);
				                             exit(0);
			                             }
		                             }];
		return YES;
	}
	if ([args containsObject:@"--hometest"]) { // delay and sound on the account screen
		void (^st)(const char *) = ^(const char *w) {
			NSMenuItem *on = nil;
			NSMenu *view = nil;
			for (NSMenuItem *x in NSApp.mainMenu.itemArray)
				if ([x.submenu.title isEqual:@"View"]) view = x.submenu;
			for (NSMenuItem *x in view.itemArray)
				if (x.action == @selector(pickDelay:)) {
					[self validateMenuItem:x];
					if (x.state) on = x;
				}
			printf("%s: delay %.1f, list \"%s\", menu \"%s\", saved %s | %s, sliders %.2f %.2f, button \"%s\", panel %s\n", w,
			       self.player.delay, self.delay.titleOfSelectedItem.UTF8String, on.title.UTF8String ?: "-",
			       [[NSUserDefaults.standardUserDefaults objectForKey:@"delay"] description].UTF8String ?: "-",
			       self.player.soundState.UTF8String, self.homeVolume.floatValue, self.volume.floatValue, self.homeMute.toolTip.UTF8String,
			       self.hud.hidden ? "hidden" : "visible");
		};
		st("start");
		BOOL first = self.player.delay == 0.15 && [self.delay.titleOfSelectedItem isEqual:@"0.15 seconds (default)"] &&
		             self.delay.lastItem.hidden;
		printf("%s 0.15 seconds until something else is chosen\n", first ? "ok  " : "FAIL");
		[self.delay.menu performActionForItemAtIndex:1];
		st("list 0.1");
		for (NSMenuItem *x in NSApp.mainMenu.itemArray)
			if ([x.submenu.title isEqual:@"View"]) [self pickDelay:[x.submenu itemWithTitle:@"2 seconds"]];
		st("menu 2");
		[self.delay.menu performActionForItemAtIndex:0];
		st("list None");
		__block NSMenuItem *custom = nil;
		for (NSMenuItem *x in NSApp.mainMenu.itemArray)
			if ([x.submenu.title isEqual:@"View"]) custom = [x.submenu itemWithTitle:@"Custom"];
		DelayScale *here = self.scales[0], *menu = self.scales[1];
		if (![menu isDescendantOf:custom.view]) here = self.scales[1], menu = self.scales[0];
		void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String); };
		void (^slide)(DelayScale *, double) = ^(DelayScale *v, double place) {
			v.slider.doubleValue = place;
			[v.slider sendAction:v.slider.action to:v.slider.target];
		};
		void (^rest)(void) = ^{ [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]]; };
		want(@"delay None: the scale says so", [here.text.stringValue isEqual:@"None"] && self.delay.lastItem.hidden);
		slide(here, 0.3);
		slide(here, 0.2255);
		want(@"the number follows at once, the picture waits until the slider rests",
		     [here.text.stringValue isEqual:@"0.20 s"] && [menu.text.stringValue isEqual:@"0.20 s"] && !self.player.delay);
		rest();
		st("scale 0.2");
		want(@"0.2: set, saved, shown in the list and on both scales",
		     self.player.delay == 0.2 && [NSUserDefaults.standardUserDefaults doubleForKey:@"delay"] == 0.2 &&
		         [self.delay.titleOfSelectedItem isEqual:@"0.2 seconds"] && !self.delay.lastItem.hidden &&
		         fabs(menu.slider.doubleValue - here.slider.doubleValue) < 0.001);
		[self shot:win.contentView to:[args.lastObject stringByReplacingOccurrencesOfString:@".png" withString:@"-scale.png"]];
		slide(menu, 0);
		rest();
		want(@"the shortest is 0.05", self.player.delay == 0.05 && [self.delay.titleOfSelectedItem isEqual:@"0.05 seconds"]);
		slide(menu, 1);
		rest();
		want(@"the longest is 3 seconds, which is a ready one",
		     self.player.delay == 3 && [self.delay.titleOfSelectedItem isEqual:@"3 seconds"] && self.delay.lastItem.hidden);
		NSMutableSet *steps = [NSMutableSet new];
		for (int i = 0; i <= 160; i++) {
			slide(here, i / 160.0);
			[steps addObject:here.text.stringValue];
		}
		rest();
		want([NSString stringWithFormat:@"%d steps can be reached on the short scale", (int)steps.count],
		     steps.count > 45 &&
		         [[NSSet setWithObjects:@"0.05 s", @"0.10 s", @"0.15 s", @"0.20 s", @"0.25 s", @"0.30 s", nil] isSubsetOfSet:steps]);
		[self.delay.menu performActionForItemAtIndex:0];
		want(@"a ready one after the scale",
		     !self.player.delay && [self.delay.titleOfSelectedItem isEqual:@"None"] && self.delay.lastItem.hidden);
		self.homeVolume.floatValue = 0.4;
		[self slideVolume:self.homeVolume];
		st("slider 0.4");
		[self.homeMute performClick:nil];
		st("mute");
		[self.homeMute performClick:nil];
		st("unmute");
		[self volumeUp:nil];
		st("volume up");
		[self shot:custom.view to:[args.lastObject stringByReplacingOccurrencesOfString:@".png" withString:@"-menu.png"]];
		[win setFrame:NSMakeRect(0, 0, win.minSize.width, win.minSize.height) display:YES];
		[self shot:win.contentView to:args.lastObject];
		exit(0);
	}
	if ([args containsObject:@"--homeshot"]) {
		[self shot:win.contentView to:args.lastObject];
		[NSApp terminate:nil];
		return YES;
	}
	if ([args containsObject:@"--connectshot"]) {
		_testShot = args.lastObject;
		[self view:self.accounts.firstObject];
		return YES;
	}
	return NO;
}

- (void)shot:(NSView *)v to:(NSString *)path {
	[v layoutSubtreeIfNeeded];
	NSBitmapImageRep *r = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
	NSGraphicsContext *was = NSGraphicsContext.currentContext;
	NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:r];
	[v.effectiveAppearance performAsCurrentDrawingAppearance:^{
		[NSColor.windowBackgroundColor setFill];
		NSRectFill(v.bounds);
	}];
	NSGraphicsContext.currentContext = was;
	[v cacheDisplayInRect:v.bounds toBitmapImageRep:r];
	[[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}

// Real delay from a frame's arrival to the screen for each setting. Frames are late roughly as on home Wi-Fi.
- (void)delaytest:(NSString *)file plan:(NSArray<NSString *> *)plan {
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	int per = 240, total = MIN((int)aus.count, per * (int)plan.count);
	double *sent = calloc(total, sizeof(double)), *seen = calloc(total, sizeof(double));
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	[self.player setChannels:2 rate:48000];
	self.player.delay = plan[0].doubleValue;
	double t0 = CACurrentMediaTime() + 0.2;
	[NSThread detachNewThreadWithBlock:^{
		int16_t pcm[960] = {0};
		double due = 0;
		srand(7);
		for (int i = 0; i < total; i++) {
			sent[i] = t0 + i / FPS;
			due = MAX(due, i / FPS + (i % 45 == 0 ? 0.03 + rand() % 70 / 1000.0 : rand() % 4 / 1000.0));
			double w = t0 + due - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			if (i && i % per == 0) dispatch_async(dispatch_get_main_queue(), ^{ self.player.delay = plan[i / per].doubleValue; });
			[self.player pushVideo:aus[i].bytes size:aus[i].length index:i & 0xffff];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [self.player pushPCM:pcm samples:480];
		}
	}];
	[NSThread detachNewThreadWithBlock:^{
		while (CACurrentMediaTime() < t0 + total / FPS + 0.3) {
			@autoreleasepool {
				int n = [self.player shownNumber];
				double t = CACurrentMediaTime();
				if (n >= 0 && n < total && sent[n] && !seen[n]) seen[n] = t;
			}
			usleep(2000);
		}
		for (int k = 0; k < (int)plan.count; k++) {
			double sw = t0 + k * per / FPS, settled = 0, sum = 0, mx = 0, gap = 0, pt = 0;
			int cnt = 0;
			for (int i = 0; i < total; i++)
				if (seen[i] >= sw + 1.5 && seen[i] < sw + per / FPS) {
					double l = seen[i] - sent[i];
					sum += l;
					mx = MAX(mx, l);
					cnt++;
					if (pt) gap = MAX(gap, seen[i] - pt);
					pt = seen[i];
				}
			double avg = cnt ? sum / cnt : 0;
			for (int i = 0; i < total; i++)
				if (seen[i] >= sw && fabs(seen[i] - sent[i] - avg) < 0.06) {
					settled = seen[i] - sw;
					break;
				}
			printf("delay %s: real %.0f ms avg, %.0f max | shown %d of %d | longest freeze %.0f ms | switched in %.0f ms\n",
			       plan[k].UTF8String, avg * 1000, mx * 1000, cnt, (int)(per - 1.5 * FPS), gap * 1000, settled * 1000);
		}
		fflush(stdout);
		exit(0);
	}];
}

// Recording and screenshot without a console: frames from a clip, a click every second, lost frames at second 10 and a broken session at
// second 15
- (void)miniReport:(const char *)when png:(NSString *)png {
	NSWindow *w = self.mini ?: self.win;
	printf("%-22s mini %d visible %d, big visible %d, level %ld, frame %s, video %s, slider hidden %d, active %d\n", when, self.mini != nil,
	       self.mini.visible, self.win.visible, (long)w.level, NSStringFromRect(w.frame).UTF8String,
	       NSStringFromSize(w.contentView.frame.size).UTF8String, self.volume.hidden, NSApp.active);
	fflush(stdout);
	CGImageRef (*grab)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
	if (!png || !grab) return; // an app may capture its own window without any permission
	CGImageRef im = grab(CGRectNull, 1 << 3, (uint32_t)w.windowNumber, 1);
	if (!im) {
		printf("no window image\n");
		return;
	}
	[[[[NSBitmapImageRep alloc] initWithCGImage:im] representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:png
	                                                                                                                  atomically:YES];
	CGImageRelease(im);
}

// Keyboard and mouse without a console: we build the events ourselves and never touch the user's cursor
- (void)keytest:(NSString *)file out:(NSString *)png {
	_noLock = YES;
	Keys *k = self.keys;
	__block ChiakiControllerState st;
	chiaki_controller_state_set_idle(&st);
	__block BOOL bad = NO;
	k.send = ^(ChiakiControllerState x) { st = x; };
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		if (!ok) bad = YES;
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	void (^spin)(double) = ^(double t) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:t]]; };
	NSEvent * (^key)(int, BOOL, NSUInteger, BOOL) = ^(int c, BOOL d, NSUInteger fl, BOOL rep) {
		return [NSEvent keyEventWithType:d ? NSEventTypeKeyDown : NSEventTypeKeyUp
		                        location:NSZeroPoint
		                   modifierFlags:fl
		                       timestamp:0
		                    windowNumber:self.win.windowNumber
		                         context:nil
		                      characters:@"\u0446"
		     charactersIgnoringModifiers:@"\u0446"
		                       isARepeat:rep
		                         keyCode:c];
	};
	NSEvent * (^flag)(int, NSUInteger) = ^(int c, NSUInteger fl) {
		return [NSEvent keyEventWithType:NSEventTypeFlagsChanged
		                        location:NSZeroPoint
		                   modifierFlags:fl
		                       timestamp:0
		                    windowNumber:self.win.windowNumber
		                         context:nil
		                      characters:@""
		     charactersIgnoringModifiers:@""
		                       isARepeat:NO
		                         keyCode:c];
	};
	// 1. keys
	[k press:13 down:YES];
	want(@"nothing happens until the mouse is given to the game", !st.left_y);
	want(@"GTA is the profile of the first start, also on the first screen",
	     [k.title isEqual:@"GTA VI · On Foot"] && [self.homeGame.titleOfSelectedItem isEqual:@"GTA VI"]);
	[k choose:@"gta5"];
	k.captured = YES;
	[k handle:key(13, YES, 0, NO)];
	want(@"W (typed in Russian): stick forward", st.left_y == -32767 && !st.left_x);
	[k handle:key(13, YES, 0, YES)];
	[k handle:key(2, YES, 0, NO)];
	want(@"W + D: diagonal, same strength", abs(st.left_x - 23170) < 2 && abs(st.left_y + 23170) < 2);
	[k handle:flag(58, 0x20 | NSEventModifierFlagOption)];
	[k press:1000 down:YES];
	want(@"+ Left Option + click: aim and shoot on a trackpad", st.l2_state == 255 && st.r2_state == 255);
	spin(.06);
	[k handle:flag(58, 0)];
	[k press:1000 down:NO];
	[k press:6 down:YES];
	want(@"+ Z: walking at half strength", abs(st.left_x - 11585) < 2 && !st.l2_state);
	spin(.06);
	[k press:6 down:NO];
	[k handle:key(0, YES, 0, NO)];
	want(@"A and D together: only forward", !st.left_x && st.left_y == -32767);
	spin(.06);
	for (NSNumber *c in @[ @13, @2, @0 ]) [k handle:key(c.intValue, NO, 0, NO)];
	want(@"all released", !st.left_x && !st.left_y);
	[k handle:flag(56, 0x2 | NSEventModifierFlagShift)];
	[k press:1000 down:YES];
	[k press:1001 down:YES];
	want(@"Shift + both mouse buttons: Cross, R2, L2", st.buttons == 1 && st.r2_state == 255 && st.l2_state == 255);
	spin(.06);
	[k handle:flag(56, 0)];
	[k press:1000 down:NO];
	[k press:1001 down:NO];
	want(@"released", !st.buttons && !st.r2_state && !st.l2_state);
	[k press:49 down:YES];
	[k press:49 down:NO];
	BOOL held = st.buttons == 1 << 2;
	spin(.03);
	held = held && st.buttons == 1 << 2;
	spin(.04);
	want(@"a very short tap is held for 50 ms", held && !st.buttons);
	[k press:49 down:YES];
	[k press:49 down:NO];
	spin(.02);
	[k press:49 down:YES];
	spin(.08);
	want(@"tap, then press again at once: stays pressed", st.buttons == 1 << 2);
	[k press:49 down:NO];
	[k handle:key(13, YES, 0, NO)];
	BOOL own = ![k handle:flag(55, NSEventModifierFlagCommand)], menu = ![k handle:key(40, YES, NSEventModifierFlagCommand, NO)];
	want(@"⌘ goes to the menu and releases everything", own && menu && !st.left_y);
	[k press:13 down:YES];
	[k press:17 down:YES];
	want([NSString stringWithFormat:@"T while W is held: W is the gas (%@)", k.title],
	     [k.title isEqual:@"GTA V · Driving"] && st.r2_state == 255 && !st.left_y);
	want(@"the message tells how to go back", [self.badgeText.stringValue isEqual:@"GTA V · Driving · T switches back"]);
	[k press:49 down:YES];
	want(@"Space is the handbrake", st.buttons == 1 << 9);
	[k press:17 down:NO];
	k.captured = NO;
	want(@"mouse freed: everything released", !st.r2_state && !st.buttons);
	k.captured = YES;
	[k press:17 down:YES];
	want(@"T again: On Foot", k.layout == 0);
	k.captured = YES;
	int dup = 0;
	NSArray *must = @[
		@"x", @"o", @"sq", @"tr", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3", @"du", @"dd", @"dl", @"dr", @"ll", @"lr", @"opt", @"touch"
	];
	NSMutableArray *empty = [NSMutableArray new];
	for (NSString *p in k.profiles) {
		[k choose:p];
		for (int l = 0; l < (int)k.layouts.count; l++) {
			NSMutableSet *u = [NSMutableSet new];
			k.layout = l;
			for (NSString *a in Keys.actions) {
				int c0 = [k code:a slot:0 layout:l], c1 = [k code:a slot:1 layout:l];
				if (c0 < 0 && c1 < 0 && [must containsObject:a]) [empty addObject:[NSString stringWithFormat:@"%@: %@", k.title, a]];
				for (NSNumber *c in @[ @(c0), @(c1) ])
					if (c.intValue >= 0) {
						if ([u containsObject:c]) dup++;
						[u addObject:c];
					}
			}
			if (([k code:@"layout" slot:0 layout:l] >= 0) != (k.layouts.count > 1))
				[empty addObject:[k.title stringByAppendingString:@": T"]];
		}
	}
	want(@"no key is used twice in a layout", !dup);
	want([NSString stringWithFormat:@"%d ready-made profiles have a key for every button %@", (int)k.profiles.count,
	                                [empty componentsJoinedByString:@"; "]],
	     !empty.count);
	int wrong = 0;
	for (int i = 0; i < GAME_COUNT; i++) // a typo in the table would silently leave a button without its key
		for (int l = 0; l < 2 && GAMES[i].layout[l].keys; l++) {
			[k choose:@(GAMES[i].id)];
			for (NSString *part in [@(GAMES[i].layout[l].keys) componentsSeparatedByString:@", "]) {
				NSArray<NSString *> *w = [part componentsSeparatedByString:@" "];
				for (int n = 1; n < (int)w.count; n++) {
					NSString *got = [[Keys nameOf:[k code:w[0] slot:n - 1
					                                  layout:l]] stringByReplacingOccurrencesOfString:@" " withString:@""];
					if ([got isEqual:w[n]]) continue;
					wrong++;
					printf("       %s: \"%s\" became %s\n", GAMES[i].name, part.UTF8String, got.UTF8String);
				}
			}
		}
	want(@"every line of the table is understood", !wrong);
	NSMenuItem *third = [self.gameMenu itemAtIndex:2];
	[NSApp sendAction:third.action to:third.target from:third];
	want([NSString stringWithFormat:@"⌘%@ in the menu: %@", third.keyEquivalent, k.title],
	     [third.keyEquivalent isEqual:@"3"] && [k.title isEqual:third.title] && [self.homeGame.titleOfSelectedItem isEqual:third.title]);
	k.speed = 2;
	[k choose:@"gta5"];
	want(@"mouse speed belongs to the profile, 100% to start with", k.speed == 1);
	[k add:@"My GTA"];
	NSString *mine = k.profile;
	[k set:5 action:@"o" slot:0 layout:0];
	Keys *next = [Keys new];
	want(@"own profile: copied, remembered, the ready-made one is untouched",
	     [next.title isEqual:@"My GTA · On Foot"] && [next code:@"o" slot:0 layout:0] == 5 && [next code:@"l1" slot:0 layout:0] == 48 && ({
		     [next choose:@"gta5"];
		     [next code:@"o" slot:0 layout:0] == 15;
	     }));
	[k rename:@"Night City"];
	want(@"renamed and listed last",
	     [[k nameOf:k.profiles.lastObject] isEqual:@"Night City"] && [self.homeGame.titleOfSelectedItem isEqual:@"Night City"]);
	[k reset:0];
	want(@"reset gives the keys of the game it was made from", [k code:@"o" slot:0 layout:0] == 15);
	[k remove];
	want(@"deleted: back to the game it was made from", [k.profile isEqual:@"gta5"] && ![k.profiles containsObject:mine]);
	NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
	NSDictionary *was = [ud dictionaryForKey:@"profiles"];
	NSMutableArray *old = [NSMutableArray new]; // what version 0.9.0 saved
	for (int l = 0; l < 2; l++) {
		NSMutableDictionary *m = [NSMutableDictionary new];
		for (NSString *a in Keys.actions) m[a] = @[ @([k code:a slot:0 layout:l]), @([k code:a slot:1 layout:l]) ];
		m[@"l3"] = @[ l ? @14 : @7, @-1 ];
		m[@"r3"] = @[ @8, @1002 ];
		m[@"du"] = @[ @126, @-1 ];
		m[@"x"] = @[ @56, @36 ];
		if (l) {
			m[@"sq"] = @[ @7, @-1 ];
			m[@"lu"] = m[@"ld"] = @[ @-1, @-1 ];
		}
		[old addObject:m];
	}
	[ud setObject:old forKey:@"keys"];
	next = [Keys new];
	want(@"untouched keys of 0.9.0 leave nothing behind", [next.profile isEqual:@"gta5"] && ![ud objectForKey:@"keys"]);
	old[0][@"o"] = @[ @5, @-1 ];
	[ud setObject:old forKey:@"keys"];
	next = [Keys new];
	want(@"changed keys of 0.9.0 become the profile My Keys",
	     [next.title isEqual:@"My Keys · On Foot"] && [next code:@"o" slot:0 layout:0] == 5 && ![ud objectForKey:@"keys"]);
	[ud setObject:@{@"gta5" : @{@"keys" : @[ @7, @{@"x" : @"?"} ], @"speed" : @"fast"}, @"junk" : @1} forKey:@"profiles"];
	[ud setObject:@"gone" forKey:@"profile"];
	next = [Keys new];
	[next choose:@"gta5"];
	want(@"damaged settings: the program starts with usable keys", [next code:@"x" slot:0 layout:0] == 56 && next.speed == 1);
	[ud setObject:was forKey:@"profiles"];
	[ud setObject:@"gta5" forKey:@"profile"];
	[k choose:@"gta5"];
	k.captured = YES;
	// 2. mouse
	CGEventRef ce = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, CGPointZero, 0);
	CGEventSetIntegerValueField(ce, kCGMouseEventDeltaX, 30);
	CGEventSetIntegerValueField(ce, kCGMouseEventDeltaY, -15);
	NSEvent *mv = [NSEvent eventWithCGEvent:ce];
	[k handle:mv];
	spin(.01);
	want([NSString stringWithFormat:@"mouse right and up: %d %d", st.right_x, st.right_y], st.right_x > 0 && st.right_y < 0);
	CFRelease(ce);
	spin(.08);
	want(@"mouse stopped: the stick is centred", !st.right_x && !st.right_y);
	double (^run)(double) = ^(double speed) { // the median: on a busy Mac single moments come late
		NSMutableArray *seen = [NSMutableArray new];
		double t0 = CACurrentMediaTime();
		for (int i = 0; i < 60; i++) {
			[k moveX:speed / 120 y:0];
			double w = t0 + (i + 1) / 120.0 - CACurrentMediaTime();
			if (w > 0) spin(w);
			if (i > 10) [seen addObject:@(st.right_x / 32767.0)];
		}
		spin(.08);
		return [[seen sortedArrayUsingSelector:@selector(compare:)][seen.count / 2] doubleValue];
	};
	k.speed = 1;
	double slow = run(160), mid = run(480), fast = run(3000);
	k.speed = 2;
	double twice = run(480);
	k.speed = 100;
	double top = k.speed, most = run(100);
	k.speed = 0;
	double least = k.speed;
	k.speed = 1;
	k.invert = YES;
	[k moveX:0 y:20];
	spin(.01);
	BOOL inv = st.right_y < 0;
	k.invert = NO;
	spin(.08);
	want([NSString stringWithFormat:@"mouse at 160, 480, 3000 points/s: stick %.2f, %.2f, %.2f; speed 200%%: %.2f", slow, mid, fast, twice],
	     slow > .15 && slow < .28 && mid > .33 && mid < .45 && fast > .99 && twice > .55 && twice < .75);
	want([NSString stringWithFormat:@"mouse speed goes from %.0f%% to %.0f%%, stick at 100 points/s %.2f", least * 100, top * 100, most],
	     least == .2 && top == 10 && most > .55 && most < .78);
	want(@"inverted", inv);
	k.dead = 5;
	double big = k.dead, full = run(20);
	k.dead = -1;
	double none = k.dead;
	k.dead = DEAD;
	want([NSString
	         stringWithFormat:@"smallest move goes from %.0f%% to %.0f%%, stick then at 20 points/s %.2f", none * 100, big * 100, full],
	     !none && big == 1 && full > .99);
	k.captured = NO;
	// 3. settings window: the drawn controller
	[self editKeys:nil];
	KeysEditor *ed = self.keysEditor;
	NSSlider *sp = [ed valueForKey:@"_speed"], *sm = [ed valueForKey:@"_dead"];
	NSTextField *spT = [ed valueForKey:@"_speedT"], *smT = [ed valueForKey:@"_deadT"];
	void (^drag)(NSSlider *, double) = ^(NSSlider *s, double v) {
		s.doubleValue = v;
		[s sendAction:s.action to:s.target];
		[ed.window.contentView layoutSubtreeIfNeeded];
	};
	double place = sp.doubleValue / (sp.maxValue - sp.minValue) - sp.minValue / (sp.maxValue - sp.minValue);
	drag(sm, 9);
	BOOL alone = k.dead == 1 && k.speed == 1 && [smT.stringValue isEqual:@"100%"] && NSWidth(smT.frame) >= smT.fittingSize.width;
	drag(sp, 9);
	want([NSString stringWithFormat:@"sliders: 100%% stands at %.0f%% of the way, the ends are %@ and %@", place * 100, spT.stringValue,
	                                smT.stringValue],
	     alone && place > .3 && place < .5 && k.speed == 10 && k.dead == 1 && [spT.stringValue isEqual:@"1000%"] &&
	         NSWidth(spT.frame) >= spT.fittingSize.width);
	drag(sp, 0);
	k.dead = DEAD;
	NSMutableArray<NSButton *> *bs = [NSMutableArray new];
	__block NSView *pad = nil;
	__block __weak void (^weak)(NSView *);
	void (^walk)(NSView *);
	weak = walk = ^(NSView *v) {
		if ([v isKindOfClass:NSButton.class]) [bs addObject:(NSButton *)v];
		if ([v.className isEqual:@"PadView"]) pad = v;
		for (NSView *x in v.subviews) weak(x);
	};
	walk(ed.window.contentView);
	NSButton * (^cap)(NSString *) = ^(NSString *a) {
		for (NSButton *b in bs)
			if ([b.className isEqual:@"KeyCap"] && [b.toolTip hasPrefix:[[Keys titleOf:a] stringByAppendingString:@":"]]) return b;
		return (NSButton *)nil;
	};
	NSButton * (^slot)(int) = ^(int n) {
		for (NSButton *b in bs)
			if (b.action == NSSelectorFromString(@"slot:") && b.tag == n) return b;
		return (NSButton *)nil;
	};
	BOOL (^give)(NSEvent *) = ^(NSEvent *e) {
		NSMethodSignature *g = [ed methodSignatureForSelector:NSSelectorFromString(@"event:")];
		NSInvocation *v = [NSInvocation invocationWithMethodSignature:g];
		v.selector = NSSelectorFromString(@"event:");
		[v setArgument:&e atIndex:2];
		[v invokeWithTarget:ed];
		BOOL ok;
		[v getReturnValue:&ok];
		return ok;
	};
	BOOL (^hit)(int, BOOL) = ^(int c, BOOL d) {
		return give([NSEvent keyEventWithType:d ? NSEventTypeKeyDown : NSEventTypeKeyUp
		                             location:NSZeroPoint
		                        modifierFlags:0
		                            timestamp:0
		                         windowNumber:ed.window.windowNumber
		                              context:nil
		                           characters:@"g"
		          charactersIgnoringModifiers:@"g"
		                            isARepeat:NO
		                              keyCode:c]);
	};
	BOOL (^mouse)(NSEventType, double, double) = ^(NSEventType t, double x, double y) {
		NSEvent *e = [NSEvent mouseEventWithType:t
		                                location:[pad convertPoint:NSMakePoint(x, y - 28) toView:nil]
		                           modifierFlags:0
		                               timestamp:0
		                            windowNumber:ed.window.windowNumber
		                                 context:nil
		                             eventNumber:0
		                              clickCount:1
		                                pressure:1];
		BOOL ate = give(e);
		if (!ate && t == NSEventTypeLeftMouseDown) [pad mouseDown:e];
		return ate;
	};
	BOOL (^flagOf)(NSButton *, NSString *) = ^(NSButton *b, NSString *k) { return [[b valueForKey:k] boolValue]; };
	int found = 0, cross = 0;
	for (NSString *a in Keys.actions)
		if (cap(a))
			found++;
		else
			printf("       not on the picture: %s\n", a.UTF8String);
	want(@"every action is on the picture", found == (int)Keys.actions.count);
	NSString * (^overlaps)(void) = ^{
		NSMutableString *o = [NSMutableString new];
		NSMutableArray<NSButton *> *cs = [NSMutableArray new];
		for (NSButton *b in bs)
			if ([b.className isEqual:@"KeyCap"]) [cs addObject:b];
		for (NSButton *a in cs) {
			if (!NSContainsRect(pad.bounds, a.frame)) [o appendFormat:@"%@ outside; ", a.toolTip];
			for (NSButton *b in cs)
				if (a.tag < b.tag && NSIntersectsRect(a.frame, b.frame)) [o appendFormat:@"%@ × %@; ", a.toolTip, b.toolTip];
		}
		return (NSString *)o;
	};
	want([@"labels do not overlap " stringByAppendingString:overlaps()], !overlaps().length);
	(void)cross;
	mouse(NSEventTypeLeftMouseDown, 787, 251);
	want(@"click on the drawn Circle: waits for a key", [cap(@"o").title isEqual:@"Press…"]);
	[self shot:ed.window.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-wait.png"]];
	BOOL ate = hit(5, YES);
	want([NSString stringWithFormat:@"G is Circle now, Backspace stays (\"%@\")", cap(@"o").title],
	     ate && [k code:@"o" slot:0 layout:0] == 5 && [k code:@"o" slot:1 layout:0] == 51);
	hit(5, NO);
	[cap(@"r1") performClick:nil];
	hit(14, YES);
	want([NSString stringWithFormat:@"click on a label: E is R1 now, D-pad Right keeps only → (\"%@\", \"%@\")", cap(@"r1").title,
	                                cap(@"dr").title],
	     [k code:@"r1" slot:0 layout:0] == 14 && [k code:@"dr" slot:0 layout:0] == -1 && [k code:@"dr" slot:1 layout:0] == 124);
	hit(14, NO);
	mouse(NSEventTypeLeftMouseDown, 470, 390);
	ate = mouse(NSEventTypeLeftMouseDown, 470, 390);
	want(@"second click on the same button assigns Left Click",
	     ate && [k code:@"ps" slot:0 layout:0] == 1000 && [k code:@"r2" slot:0 layout:0] == -1);
	mouse(NSEventTypeLeftMouseDown, 740, 50);
	mouse(NSEventTypeLeftMouseDown, 713, 251);
	want(@"click on another button moves the question there",
	     [cap(@"sq").title isEqual:@"Press…"] && ![cap(@"r2").title isEqual:@"Press…"]);
	mouse(NSEventTypeLeftMouseDown, 470, 300);
	want(@"click past the buttons cancels", ![cap(@"sq").title isEqual:@"Press…"] && [k code:@"sq" slot:0 layout:0] == 49);
	mouse(NSEventTypeLeftMouseDown, 330, 338);
	want(@"arrow on the stick edge", [cap(@"lu").title isEqual:@"Press…"]);
	[slot(1) performClick:nil];
	hit(32, YES);
	hit(32, NO);
	want([NSString stringWithFormat:@"second key (\"%@\")", cap(@"lu").title], [k code:@"lu" slot:0 layout:0] == 13 && [k code:@"lu"
	                                                                                                                         slot:1
	                                                                                                                       layout:0] == 32);
	mouse(NSEventTypeLeftMouseDown, 740, 50);
	ate = mouse(NSEventTypeRightMouseDown, 470, 300);
	mouse(NSEventTypeRightMouseUp, 470, 300);
	want(@"right button assigns Right Click", ate && [k code:@"r2" slot:0 layout:0] == 1001);
	ate = hit(13, YES);
	BOOL on = flagOf(cap(@"lu"), @"lit");
	[self shot:ed.window.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-lit.png"]];
	hit(13, NO);
	want(@"pressing W lights Move Forward up", ate && on && !flagOf(cap(@"lu"), @"lit") && [k code:@"lu" slot:0 layout:0] == 13);
	Keys *again = [Keys new];
	want(@"saved for the next start", [again code:@"r1" slot:0 layout:0] == 14 && [again code:@"ps" slot:0 layout:0] == 1000 &&
	                                      [again code:@"r2" slot:0 layout:1] == 13);
	int longs[] = {61, 60, 51, 121};
	NSArray *acts = Keys.actions;
	for (int n = 0; n < (int)acts.count; n++)
		for (int q = 0; q < 2; q++) [k set:300 + n * 2 + q action:acts[n] slot:q layout:1];
	(void)longs;
	((NSSegmentedControl *)[ed valueForKey:@"_seg"]).selectedSegment = 1;
	[NSApp sendAction:NSSelectorFromString(@"turn:") to:ed from:nil];
	want([@"longest labels do not overlap " stringByAppendingString:overlaps()], !overlaps().length);
	[self shot:ed.window.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-long.png"]];
	[k reset:0];
	[k reset:1];
	want(@"reset", [k code:@"r1" slot:0 layout:0] == 12 && [k code:@"r2" slot:0 layout:0] == 1000 && [k code:@"r2" slot:0 layout:1] == 13);
	// all buttons in a row
	((NSSegmentedControl *)[ed valueForKey:@"_seg"]).selectedSegment = 0;
	[NSApp sendAction:NSSelectorFromString(@"turn:") to:ed from:nil];
	NSDictionary *start = [k keysOf:0];
	void (^push)(NSString *) = ^(NSString *a) {
		for (NSButton *b in bs)
			if (b.action == NSSelectorFromString(a) && !b.hiddenOrHasHiddenAncestor && b.enabled) return [b performClick:nil];
		printf("FAIL no button for %s\n", a.UTF8String);
	};
	NSString * (^asks)(void) = ^{ return [[ed valueForKey:@"_ask"] stringValue]; };
	NSString * (^note)(void) = ^{ return [[ed valueForKey:@"_note"] stringValue]; };
	NSString * (^keep)(void) = ^{ return [[ed valueForKey:@"_skip"] title]; };
	BOOL (^waits)(NSString *) = ^(NSString *a) {
		int n = 0;
		for (NSString *x in Keys.actions) n += [cap(x).title isEqual:@"Press…"];
		return (BOOL)(n == 1 && [cap(a).title isEqual:@"Press…"]);
	};
	void (^tap)(int) = ^(int c) {
		hit(c, YES);
		hit(c, NO);
	};
	push(@"start:");
	want([@"set all keys: " stringByAppendingString:asks()], waits(@"lu") && [asks() hasPrefix:@"1 of 24."] && [keep() isEqual:@"Keep W"]);
	spin(.1);
	[self shot:ed.window.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-row.png"]];
	tap(32);
	want(@"U is Move Forward, the next button is asked", [k code:@"lu" slot:0 layout:0] == 32 && waits(@"ll"));
	tap(32);
	want([@"a key taken before is not moved at once: " stringByAppendingString:asks()],
	     [k code:@"lu" slot:0 layout:0] == 32 && waits(@"ll") && [asks() containsString:@"already"]);
	tap(32);
	want(@"the second press moves it", [k code:@"lu" slot:0 layout:0] == -1 && [k code:@"ll" slot:0 layout:0] == 32 && waits(@"ld"));
	push(@"back:");
	push(@"back:");
	tap(13);
	want([@"back: W is Move Forward again, then " stringByAppendingString:keep()],
	     [k code:@"lu" slot:0 layout:0] == 13 && waits(@"ll") && [keep() isEqual:@"Keep U"]);
	push(@"skip:");
	want(@"skipping keeps the key", [k code:@"ll" slot:0 layout:0] == 32 && waits(@"ld"));
	push(@"clear:");
	want(@"left empty", [k code:@"ld" slot:0 layout:0] == -1 && [k code:@"ld" slot:1 layout:0] == -1 && waits(@"lr"));
	mouse(NSEventTypeLeftMouseDown, 368, 376);
	want(@"a click on the asked button is Left Click", [k code:@"lr" slot:0 layout:0] == 1000 && waits(@"walk"));
	mouse(NSEventTypeLeftMouseDown, 470, 300);
	[NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidResignKeyNotification object:ed.window];
	want(@"a click past the buttons or another window does not end it", waits(@"walk"));
	mouse(NSEventTypeLeftMouseDown, 787, 251);
	want(@"a click on another button goes there", waits(@"o"));
	push(@"stop:");
	want(note(), [note() isEqual:@"Stopped. 4 buttons changed, no key now: Move Back, R2"] && !cap(@"o").hidden &&
	                 ![cap(@"o").title isEqual:@"Press…"]);
	spin(.1);
	[self shot:ed.window.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-row-end.png"]];
	push(@"undo:");
	want(@"undo", [[k keysOf:0] isEqual:start] && [[Keys new] code:@"lu" slot:0 layout:0] == 13);
	push(@"start:");
	for (int i = 0; i < 24; i++) tap(200 + i);
	int filled = 0;
	for (NSString *a in Keys.actions) filled += [k code:a slot:0 layout:0] >= 200 && [k code:a slot:0 layout:0] < 224;
	want([NSString stringWithFormat:@"%@, %d with a new key", note(), filled],
	     filled == 24 && [note() isEqual:@"All done. 24 buttons changed"]);
	push(@"undo:");
	push(@"start:");
	for (int i = 0; i < 24; i++) push(@"skip:");
	want(note(), [note() isEqual:@"All done. Nothing changed"] && [[k keysOf:0] isEqual:start]);
	for (NSString *p in k.profiles)
		if ([[k nameOf:p] isEqual:@"No Mouse"]) [k choose:p];
	push(@"start:");
	want([@"without a mouse the right stick is asked too: " stringByAppendingString:asks()], [asks() hasPrefix:@"1 of 27."]);
	push(@"stop:");
	// keys as a file
	[k choose:@"gta6"];
	[k set:32 action:@"lu" slot:0 layout:0];
	[k set:-1 action:@"ld" slot:0 layout:1];
	k.speed = 1.7;
	NSData *file1 = [k file];
	NSDictionary *inside = [NSJSONSerialization JSONObjectWithData:file1 options:0 error:nil], *foot = [k keysOf:0], *drive = [k keysOf:1];
	want([@"the file holds only: "
	         stringByAppendingString:[[inside.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "]],
	     [[NSSet setWithArray:inside.allKeys]
	         isEqual:[NSSet setWithArray:@[ @"consoleshift-keys", @"name", @"game", @"layouts", @"speed", @"dead", @"invert" ]]]);
	k.speed = 1;
	[k reset:0];
	[k reset:1];
	BOOL (^same)(NSDictionary *, int) = ^(NSDictionary *d, int l) {
		for (NSString *a in Keys.actions)
			for (int i = 0; i < 2; i++) {
				NSArray *v = d[a];
				if ([k code:a slot:i layout:l] != (i < (int)v.count ? [v[i] intValue] : -1)) return NO;
			}
		return YES;
	};
	NSUInteger had = k.profiles.count;
	NSString *why = nil;
	NSDictionary *got = [k read:file1 problem:&why];
	if (got) [k take:got];
	want([NSString stringWithFormat:@"read back as \"%@\", speed %.1f", [k nameOf:k.profile], k.speed],
	     got && !why && [k isOwn:k.profile] && [[k nameOf:k.profile] isEqual:@"GTA VI 2"] && same(foot, 0) && same(drive, 1) &&
	         k.speed == 1.7);
	NSString *added = k.profile;
	[k choose:@"gta6"];
	want(@"the ready-made profile is untouched", [k code:@"lu" slot:0 layout:0] == 13 && k.speed == 1);
	[k take:[[Keys new] read:file1 problem:&why]];
	want(@"the same file twice is one profile", k.profiles.count == had + 1 && [k.profile isEqual:added]);
	NSString *lng = [@"" stringByPaddingToLength:500 withString:@"Long name " startingAtIndex:0];
	NSDictionary<NSString *, NSString *> *broken = @{
		@"empty" : @"",
		@"text" : @"hello",
		@"a list" : @"[]",
		@"another JSON" : @"{\"name\": \"x\"}",
		@"cut off" : [[[NSString alloc] initWithData:file1 encoding:NSUTF8StringEncoding] substringToIndex:200],
		@"newer" : @"{\"consoleshift-keys\": 2, \"game\": \"gta6\", \"layouts\": [{\"lu\": [13]}]}",
		@"unknown game" : @"{\"consoleshift-keys\": 1, \"game\": \"gta9\", \"layouts\": [{\"lu\": [13]}]}",
		@"wrong kinds" : @"{\"consoleshift-keys\": 1, \"game\": 5, \"layouts\": \"x\", \"name\": []}",
		@"no keys" : @"{\"consoleshift-keys\": 1, \"game\": \"gta6\", \"layouts\": [{}, {}]}",
		@"keys of wrong kinds" :
		    @"{\"consoleshift-keys\": 1, \"game\": \"gta6\", \"layouts\": [{\"lu\": \"W\", \"ld\": [\"S\", null]}, 7]}",
		@"too large" : [@"" stringByPaddingToLength:200000 withString:@" " startingAtIndex:0]
	};
	for (NSString *n in broken) {
		NSDictionary *x = [k read:[broken[n] dataUsingEncoding:NSUTF8StringEncoding] problem:&why];
		want([NSString stringWithFormat:@"turned down, %@: %@", n, why], !x && why.length);
	}
	NSString *odd = [NSString
	    stringWithFormat:@"{\"consoleshift-keys\": 1, \"game\": \"gta6\", \"name\": \"\\n\\u202e%@\", \"speed\": 1e300, \"dead\": -5, "
	                     @"\"extra\": {}, \"layouts\": [{\"lu\": [13, 13, 14], \"ld\": [13, 99999], \"ll\": [-7, 500], \"fly\": [3]}]}",
	                     lng];
	got = [k read:[odd dataUsingEncoding:NSUTF8StringEncoding] problem:&why];
	if (got) [k take:got];
	want([NSString stringWithFormat:@"odd values are tamed: speed %.1f, smallest move %.2f, name of %lu", k.speed, k.dead,
	                                [k nameOf:k.profile].length],
	     got && k.speed == 10 && k.dead == 0 && [k nameOf:k.profile].length <= 60 && [[k nameOf:k.profile] hasPrefix:@"Long name"] &&
	         [k code:@"lu" slot:0 layout:0] == 13 && [k code:@"lu" slot:1 layout:0] == -1 && [k code:@"ld" slot:0 layout:0] == -1 &&
	         [k code:@"ll" slot:0 layout:0] == -1 && [k code:@"r2" slot:0 layout:1] == 13);
	[k remove];
	[k choose:added];
	[k remove];
	// the same through the app: opened in the Finder
	NSURL * (^put)(NSString *, NSData *) = ^(NSString *n, NSData *d) {
		NSURL *u = [NSURL
		    fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"%d-%@", getpid(), n]]];
		[d writeToURL:u atomically:YES];
		return u;
	};
	NSURL *good = put(@"Friend.consoleshiftkeys", file1),
	      *junk = put(@"Junk.CONSOLESHIFTKEYS", [@"junk" dataUsingEncoding:NSUTF8StringEncoding]), *other = put(@"notes.txt", file1);
	NSString * (^sheet)(BOOL) = ^(BOOL first) { // answers the question on the window
		spin(.5);
		NSWindow *s = ed.window.attachedSheet;
		NSMutableArray<NSButton *> *b = [NSMutableArray new];
		NSMutableString *t = [NSMutableString new];
		__block __weak void (^again)(NSView *);
		void (^look)(NSView *);
		again = look = ^(NSView *v) {
			if ([v isKindOfClass:NSButton.class] && ((NSButton *)v).title.length) [b addObject:(NSButton *)v];
			if ([v isKindOfClass:NSTextField.class]) [t appendFormat:@"%@ ", ((NSTextField *)v).stringValue];
			for (NSView *x in v.subviews) again(x);
		};
		if (s) look(s.contentView);
		for (NSButton *x in b)
			if ([x.title isEqual:first ? (b.count > 1 ? @"Add" : x.title) : @"Cancel"]) {
				[x performClick:nil];
				break;
			}
		spin(.5);
		return (NSString *)t;
	};
	had = k.profiles.count;
	[self application:NSApp openURLs:@[ other ]];
	want(@"other files are left alone", !ed.window.attachedSheet);
	self.keys = nil; // as it is while the app starts
	[self application:NSApp openURLs:@[ other, good ]];
	self.keys = k;
	want(@"a file that starts the app waits for the windows", _toOpen.count == 1 && !ed.window.attachedSheet);
	// a file from when the app was called L3R3
	NSString *text = [[NSString alloc] initWithData:file1 encoding:NSUTF8StringEncoding];
	NSData *before = [[text stringByReplacingOccurrencesOfString:@"consoleshift-keys"
	                                                  withString:@"l3r3-keys"] dataUsingEncoding:NSUTF8StringEncoding];
	NSURL *oldFile = put(@"Old.l3r3keys", before);
	want(@"a file with the old name of the app reads the same",
	     ![before isEqual:file1] && [[k read:before problem:&why] isEqual:[k read:file1 problem:&why]]);
	[self application:NSApp openURLs:@[ oldFile ]];
	NSString *oldAsked = sheet(NO);
	want([@"it opens: " stringByAppendingString:oldAsked], [oldAsked containsString:@"Add the keys “GTA VI”?"]);
	[NSFileManager.defaultManager removeItemAtURL:oldFile error:nil];
	[self application:NSApp openURLs:@[ junk, good ]];
	NSString *said = sheet(YES), *asked = sheet(NO);
	want([NSString stringWithFormat:@"two files: %@| %@", said, asked],
	     [said containsString:@"Couldn't open"] && [asked containsString:@"Add the keys “GTA VI”?"]);
	want(@"Cancel adds nothing", k.profiles.count == had && !ed.window.attachedSheet);
	[self application:NSApp openURLs:@[ good ]];
	sheet(YES);
	want([@"Add: " stringByAppendingString:note()],
	     k.profiles.count == had + 1 && [k code:@"lu" slot:0 layout:0] == 32 && [note() containsString:@"chosen now"]);
	NSURL *saved = put(@"Saved.consoleshiftkeys", nil);
	[ed saveTo:saved]; // the panel that asks for the place is the system's
	NSData *onDisk = [NSData dataWithContentsOfURL:saved];
	want(note(), onDisk && [onDisk isEqual:[k file]] && [note() hasPrefix:@"Saved as"]);
	[ed saveTo:[NSURL fileURLWithPath:@"/no/such/folder/x.consoleshiftkeys"]];
	NSString *failed = sheet(YES);
	want([@"a place that cannot be written: " stringByAppendingString:failed], [failed containsString:@"Couldn't save"]);
	[NSFileManager.defaultManager removeItemAtURL:saved error:nil];
	[k remove];
	for (NSURL *u in @[ good, junk, other ]) [NSFileManager.defaultManager removeItemAtURL:u error:nil];
	want(@"removed again", k.profiles.count == had && [k.profile isEqual:@"gta6"]);
	NSMutableString *tight = [NSMutableString new];
	for (NSString *p in k.profiles) {
		[k choose:p];
		for (int l = 0; l < (int)k.layouts.count; l++) {
			k.layout = l;
			[ed sync];
			if (overlaps().length) [tight appendFormat:@"%@: %@", k.title, overlaps()];
		}
	}
	want([@"every ready-made profile fits the picture " stringByAppendingString:tight], !tight.length);
	want(@"no switch where there is one layout", [[ed valueForKey:@"_seg"] isHidden] && cap(@"layout").hidden);
	[k choose:@"gta6"];
	[ed.window close];
	self.keysEditor = nil;
	k.speed = SPEED;
	[self editKeys:nil];
	spin(.2);
	[self shot:self.keysEditor.window.contentView to:png];
	printf("editor %s\n", NSStringFromSize(self.keysEditor.window.contentView.frame.size).UTF8String);
	[self.keysEditor.window close];
	printf(bad ? "KEYS FAILED\n" : "keys ok\n");
	// 4. window with the game
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	void (^now)(const char *) = ^(const char *w) {
		printf("%-30s on %d, mouse in game %d, delay %.1f, hint \"%s\", badge \"%s\", panel %s\n", w, self->_kb, self->_locked,
		       self.player.delay, self.hint.hidden ? "" : self.hintTitle.stringValue.UTF8String,
		       self.badge.hidden ? "" : self.badgeText.stringValue.UTF8String, self.hud.hidden ? "hidden" : "shown");
		fflush(stdout);
	};
	NSEvent * (^click)(NSPoint) = ^(NSPoint q) {
		return [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
		                          location:q
		                     modifierFlags:0
		                         timestamp:0
		                      windowNumber:self.win.windowNumber
		                           context:nil
		                       eventNumber:0
		                        clickCount:1
		                          pressure:1];
	};
	self.accounts = [@[ [@{@"uid" : @"A", @"name" : @"Living Room"} mutableCopy], [@{@"uid" : @"B", @"name" : @"Guest"} mutableCopy] ]
	    mutableCopy];
	self.watching = @"Living Room";
	self.home.hidden = YES;
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	[self.player setChannels:2 rate:48000];
	[NSThread detachNewThreadWithBlock:^{
		double t0 = CACurrentMediaTime();
		int16_t q[960] = {0};
		for (int i = 0; i < 900; i++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushVideo:aus[i].bytes size:aus[i].length index:i];
			for (int n = 0; n < (i % 3 ? 2 : 1); n++) [self.player pushPCM:q samples:480];
			dispatch_async(dispatch_get_main_queue(), ^{
				if (i == 60) {
					[self showSound];
					[self toggleKeys:nil];
				}
				if (i == 80) {
					now("⌘K the first time");
					[self miniReport:"window" png:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-win.png"]];
					want(@"the message names the account that plays", [self.badgeText.stringValue hasPrefix:@"Living Room · GTA VI"]);
					want(@"playing starts at once, with a tip and the same delay",
					     self->_locked && !self.hint.hidden && !self.hintYes.hidden && fabs(self.player.delay - 1) < .001);
					[self.hintYes performClick:nil];
				}
				if (i == 110) {
					now("took the shorter delay");
					want(@"the tip sets 0.15 seconds and the game goes on",
					     self->_locked && self.hint.hidden && fabs(self.player.delay - 0.15) < .001);
				}
				if (i == 120) [self showSound];
				if (i == 125) now("mouse moved in game");
				if (i == 130) [self applicationDidResignActive:[NSNotification notificationWithName:@"test" object:nil]];
				if (i == 140) now("another app in front");
				if (i == 150) {
					NSButton *b = self.keyBtn;
					[self showSound];
					NSEvent *e = [self keysEvent:click([b convertPoint:NSMakePoint(5, 5) toView:nil])];
					printf("click on a panel button stays a click: %d\n", e != nil && !self->_locked);
				}
				if (i == 160) {
					NSEvent *e = [self keysEvent:click(NSMakePoint(200, 300))];
					printf("click on the picture is taken: %d\n", e == nil);
					now("clicked the picture");
				}
				if (i == 164) [NSApp postEvent:key(13, YES, 0, NO) atStart:NO];
				if (i == 168) {
					printf("W through the app: %d\n", st.left_y);
					[NSApp postEvent:key(13, NO, 0, NO) atStart:NO];
				}
				if (i == 172) printf("released: %d\n", st.left_y);
				if (i == 174)
					[NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown
					                                        location:NSZeroPoint
					                                   modifierFlags:NSEventModifierFlagCommand
					                                       timestamp:0
					                                    windowNumber:self.win.windowNumber
					                                         context:nil
					                                      characters:@"-"
					                     charactersIgnoringModifiers:@"-"
					                                       isARepeat:NO
					                                         keyCode:27]
					         atStart:NO];
				if (i == 178) now("⌘- through the app");
				if (i == 180) [self mouseFaster:nil];
				if (i == 190) now("⌘=");
				if (i == 200) [self toggleKeys:nil];
				if (i == 210) now("⌘K again");
				if (i == 220) [self toggleKeys:nil];
				if (i == 230) {
					now("⌘K once more");
					want(@"the tip comes once per connection", self->_kb && self.hint.hidden);
				}
				if (i == 235) { // the texts for every kind of delay, in the smallest window
					NSRect big = self.win.frame;
					[self.win setFrame:NSMakeRect(0, 0, self.win.minSize.width, self.win.minSize.height) display:YES];
					for (NSNumber *d in @[ @0, @0.05, @0.15, @0.2, @2.95 ]) {
						BOOL longer = d.doubleValue > 0.16;
						[self endTip];
						[self useDelay:d];
						self->_tipSeen = NO;
						[self showTip];
						[self.win.contentView layoutSubtreeIfNeeded];
						BOOL fits = YES;
						for (NSTextField *l in @[ self.hintTitle, self.hintText ])
							if (NSWidth(l.frame) < l.fittingSize.width - 1 || NSHeight(l.frame) < l.fittingSize.height - 1) fits = NO;
						want([NSString stringWithFormat:@"tip at %@ s: %@", d,
						                                longer ? [NSString stringWithFormat:@"\"%@\" [%@], one line",
						                                                                    self.hintTitle.stringValue, self.hintYes.title]
						                                       : @"none"],
						     self.hint.hidden != longer &&
						         (!longer || (fits && self.hintText.hidden && self.hintNo.hidden && NSHeight(self.hint.frame) < 36 &&
						                      !NSIntersectsRect(self.hint.frame, self.badge.frame))));
						if (d.doubleValue == 0.2)
							[self shot:self.win.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-tip.png"]];
					}
					[self endTip];
					want(@"the tip goes, the delay stays", self.hint.hidden && fabs(self.player.delay - 2.95) < .001);
					[NSUserDefaults.standardUserDefaults setBool:NO forKey:@"hints"];
					self->_tipSeen = NO;
					[self showTip];
					want(@"no tip with Connection Hints off", self.hint.hidden);
					[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"hints"];
					self->_tipSeen = YES;
					[self.win setFrame:big display:YES];
				}
				if (i == 240) [self toggleMini:nil];
				if (i == 260) now("mini window");
				if (i == 280) [self toggleKeys:nil];
				if (i == 300) now("⌘K in the mini window");
				if (i == 305) {
					[self useDelay:@1];
					self->_tipSeen = NO;
					self.badge.hidden = YES;
					[self showTip];
					[self.win.contentView layoutSubtreeIfNeeded];
					want(@"with nothing in the corner the tip is at the very top", !self.hint.hidden && self.hintTop.constant == 6);
				}
				if (i == 545) want(@"the tip is there for a few seconds", !self.hint.hidden);
				if (i == 635) want(@"and goes by itself, the delay stays", self.hint.hidden && fabs(self.player.delay - 1) < .001);
				if (i == 640) {
					[self showHome:nil];
					now("back to accounts");
					want(@"with two accounts the first screen tells which one to choose", !self.homeNote.hidden);
					[self shot:self.win.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-home.png"]];
					printf("end\n");
					fflush(stdout);
					exit(bad);
				}
			});
		}
	}];
}

// Controller without hardware and without a console: a controller snapshot from macOS, printing instead of sending to the PS5
- (void)padtest:(NSString *)file out:(NSString *)png {
	Gamepad *pad = self.pad;
	__block ChiakiControllerState st;
	__block int sent = 0;
	__block BOOL bad = NO;
	chiaki_controller_state_set_idle(&st);
	pad.send = ^(ChiakiControllerState *x) {
		st = *x;
		sent++;
	};
	GCController *c = [GCController controllerWithExtendedGamepad];
	GCExtendedGamepad *g = c.extendedGamepad;
	void (^sync)(void) = ^{
		pad.front = NO;
		pad.front = YES;
		usleep(30000);
	};
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		if (!ok) bad = YES;
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	// 1. triggers and vibration: bytes exactly as the PS5 sends them
	const uint8_t weapon[10] = {0x24, 0x00, 7}, zones[10] = {0x00, 0x03, 0, 0, 0, 0x3f},
	              buzz[10] = {0xf0, 0x03, 0xff, 0xff, 0xff, 0x3f, 0, 0, 51}, zero[10] = {0};
	TriggerFx f = triggerFx(0x25, weapon, 1);
	want(@"trigger: weapon between zones 2 and 5, full force",
	     f.mode == 2 && fabsf(f.start - 2 / 9.f) < .01 && fabsf(f.end - 5 / 9.f) < .01 && f.force == 1);
	f = triggerFx(0x21, zones, 1);
	want(@"trigger: resistance only in zones 8 and 9, full force", f.mode == 1 && !f.zone[7] && f.zone[8] == 1 && f.zone[9] == 1);
	f = triggerFx(0x26, buzz, 0.5);
	want(@"trigger: vibration from zone 4, half strength, 51 Hz",
	     f.mode == 3 && !f.zone[3] && f.zone[4] == 0.5 && fabsf(f.freq - 0.2f) < .01);
	want(@"trigger: off and unknown types",
	     !triggerFx(0x05, zero, 1).mode && !triggerFx(0x00, zero, 1).mode && !triggerFx(0x77, weapon, 1).mode);
	int16_t pcm[60];
	for (int i = 0; i < 30; i++) {
		pcm[i * 2] = i % 2 ? 16384 : -16384;
		pcm[i * 2 + 1] = i % 2 ? 20 : -20;
	}
	NSMutableArray<NSString *> *told = [NSMutableArray new];
	void (^log)(NSString *) = pad.log;
	pad.log = ^(NSString *s) {
		@synchronized(told) {
			[told addObject:s];
		}
	};
	ChiakiEvent te = {.type = CHIAKI_EVENT_TRIGGER_EFFECTS};
	te.trigger_effects.type_left = 0x21;
	te.trigger_effects.type_right = 0x05;
	te.trigger_effects.left[0] = 0xfc;
	for (int i = 0; i < 5; i++) [pad event:&te];
	te.trigger_effects.type_left = 0x05;
	[pad event:&te];
	usleep(300000);
	[pad haptics:(void *)pcm size:120];
	[pad haptics:(void *)pcm size:120];
	[pad haptics:(void *)pcm size:120];
	usleep(50000);
	pad.log = log;
	want([@"the log tells changes of the triggers once: " stringByAppendingString:[told componentsJoinedByString:@" | "]],
	     told.count == 3 && [told[0] isEqual:@"triggers: left 21 fc000000000000000000, right 05 00000000000000000000"] &&
	         [told[1] hasPrefix:@"triggers: left 05 "] && [told[2] isEqual:@"vibration: left 0.750, right 0.000, strongest 0.75"]);
	// The triggers as GTA VI set them on 2026-12-26 in a car and on a jet ski
	ChiakiEvent (^fx)(int, int, int, int) = ^(int lt, int lz, int rt, int rz) {
		ChiakiEvent e = {.type = CHIAKI_EVENT_TRIGGER_EFFECTS};
		e.trigger_effects.type_left = lt;
		e.trigger_effects.type_right = rt;
		e.trigger_effects.left[0] = lz;
		e.trigger_effects.left[1] = lz >> 8;
		e.trigger_effects.right[0] = rz;
		e.trigger_effects.right[1] = rz >> 8;
		return e;
	};
	int (^sign)(ChiakiEvent) = ^(ChiakiEvent e) { return carSign(&e.trigger_effects); };
	want(@"car: the brake from zones 7, 6, 5, 4 or 3 and the gas in zone 7", ({
		     BOOL all = YES;
		     for (NSNumber *z in @[ @0x380, @0x3c0, @0x3e0, @0x3f0, @0x3f8 ]) all = all && sign(fx(0x21, z.intValue, 0x21, 0x80)) == 1;
		     all;
	     }));
	want(@"car: sitting still, and under way with the brake free",
	     sign(fx(0x21, 0x3ff, 0x21, 0x3ff)) == 1 && sign(fx(0x05, 0, 0x21, 0x80)) == 1);
	want(@"no answer: gas free for a moment, an unknown resistance",
	     sign(fx(0x21, 0x380, 0x05, 0)) == -1 && sign(fx(0x21, 0x3fc, 0x21, 0x3fc)) == -1);
	want(@"a gun", sign(fx(0x05, 0, 0x25, 0x104)) == 2 && sign(fx(0x21, 0x3fc, 0x25, 0x104)) == 2);
	ChiakiEvent gun = fx(0x21, 0x3ff, 0x25, 0x0c); // as GTA VI sent it with a gun on foot
	gun.trigger_effects.left[5] = gun.trigger_effects.right[2] = 1;
	want(@"the gun as GTA VI sent it", sign(gun) == 2);
	want(@"on foot: both free", sign(fx(0x05, 0, 0x05, 0)) == 0 && sign(fx(0, 0, 0, 0)) == 0);
	Keys *k = self.keys;
	void (^play)(ChiakiEvent, double) = ^(ChiakiEvent e, double sec) {
		[pad event:&e];
		[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:sec]];
	};
	void (^hold)(uint32_t, uint8_t) = ^(uint32_t buttons, uint8_t r2) {
		ChiakiControllerState s;
		chiaki_controller_state_set_idle(&s);
		s.buttons = buttons;
		s.r2_state = r2;
		[pad setKeys:s];
	};
	void (^triangle)(void) = ^{
		hold(CHIAKI_CONTROLLER_BUTTON_PYRAMID, 0);
		hold(0, 0);
	};
	ChiakiEvent foot = fx(0x05, 0, 0x05, 0), car = fx(0x21, 0x380, 0x21, 0x80), half = fx(0x21, 0x380, 0x05, 0);
	_kb = YES;
	self.home.hidden = YES;
	[k choose:@"gta6"];
	play(foot, .4);
	want(@"on foot from the start: nothing changes", k.layout == 0);
	play(car, .1);
	want(@"not at once", k.layout == 0);
	play(half, .1);
	play(car, .4);
	want([@"in the car: " stringByAppendingString:self.badgeText.stringValue],
	     k.layout == 1 && [self.badgeText.stringValue isEqual:@"GTA VI · Driving · T switches back"]);
	play(half, .4);
	play(fx(0x21, 0x3ff, 0x21, 0x3ff), .4);
	want(@"the gas free, then standing: still Driving", k.layout == 1);
	play(foot, .1);
	play(car, .4);
	want(@"both free for a moment: still Driving", k.layout == 1);
	k.captured = YES;
	[k press:17 down:YES];
	[k press:17 down:NO];
	k.captured = NO;
	play(half, .4);
	play(car, .4);
	want(@"T in the car wins until the player gets out", k.layout == 0);
	triangle();
	play(foot, .4);
	want(@"out of the car: On Foot", k.layout == 0);
	play(fx(0x21, 0x3fc, 0x25, 0x104), .4);
	want(@"aiming on foot: still On Foot", k.layout == 0);
	play(car, .4);
	BOOL again = k.layout == 1;
	triangle();
	play(foot, .4);
	want(@"the next car, and out of it", again && k.layout == 0 && [self.badgeText.stringValue hasPrefix:@"GTA VI · On Foot"]);
	// Off a jet ski and on it again, as in a real game: it stands until the gas is pressed, and the brake can stay free
	ChiakiEvent stands = fx(0x21, 0x3ff, 0x21, 0x3ff), gas = fx(0x05, 0, 0x21, 0x80);
	int got = 0, right = 0;
	for (NSNumber *v in @[ @1, @2, @1, @0, @3, @2, @0, @3, @2, @1, @0, @3 ]) {
		int n = v.intValue;
		if (!n) triangle();
		play(n == 0 ? foot : n == 1 ? car : n == 2 ? gas : stands, .35);
		for (int w = 0; w < 20 && k.layout != (n > 0); w++) // a busy Mac is late
			[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.1]];
		got++;
		right += k.layout == (n > 0);
	}
	want([NSString stringWithFormat:@"a jet ski three times in a row: right after %d of %d changes", right, got], right == got);
	triangle();
	play(foot, .4);
	// A moped, as in the log of 2026-12-26: △ to get on, 1.2 s of starting, then the triggers are free until the gas is pressed
	triangle();
	play(stands, 1.2);
	play(foot, 1.5);
	want(@"a moped with its engine on stands still: Driving stays", k.layout == 1);
	hold(0, 255);
	play(gas, .4);
	hold(0, 0);
	play(foot, .5);
	want(@"it drove and stopped: still Driving", k.layout == 1);
	triangle();
	play(foot, .5);
	want(@"off the standing moped: On Foot, though the triggers did not change", k.layout == 0);
	play(car, .4);
	hold(0, 255);
	play(foot, 1.2);
	BOOL kept = k.layout == 1;
	play(foot, 1.2);
	hold(0, 0);
	want(@"thrown off: On Foot after two seconds of gas that change nothing", kept && k.layout == 0);
	play(car, .4);
	play(gun, .4);
	want(@"thrown off with a gun in hand: On Foot at once", k.layout == 0);
	play(car, .4);
	play(foot, .4);
	k.captured = YES;
	[k press:17 down:YES];
	[k press:17 down:NO];
	k.captured = NO;
	play(foot, .4);
	BOOL t = k.layout == 0;
	play(car, .4);
	want(@"thrown off, T, and the next car", t && k.layout == 1);
	triangle();
	play(foot, .4);
	play(car, .4);
	[pad endSession];
	play(fx(0x77, 0, 0x77, 0), .2);
	want(@"the session ends in a car: On Foot for the next one", k.layout == 0);
	[self toggleCarKeys:nil];
	play(car, .4);
	play(foot, .4);
	play(car, .4);
	want(@"switched off in the menu", k.layout == 0);
	[self toggleCarKeys:nil];
	triangle();
	play(foot, .4);
	[k choose:@"cyberpunk"];
	play(car, .4);
	want(@"only in the game that was measured", !k.tellsCar && k.layout == 0);
	triangle();
	play(foot, .4);
	[k choose:@"gta6"];
	_kb = NO;
	want(@"haptics: left motor 0.75, right one silent", fabsf(hapticLevel(pcm, 30, 0) - 0.75f) < .01 && hapticLevel(pcm, 30, 1) == 0);
	// 2. buttons, sticks, triggers
	[pad attach:c];
	[pad beginSession];
	pad.front = YES;
	usleep(50000);
	struct {
		const char *n;
		GCControllerButtonInput *b;
		uint32_t bit;
	} B[] = {{"cross", g.buttonA, 1 << 0},
	         {"circle", g.buttonB, 1 << 1},
	         {"square", g.buttonX, 1 << 2},
	         {"triangle", g.buttonY, 1 << 3},
	         {"L1", g.leftShoulder, 1 << 8},
	         {"R1", g.rightShoulder, 1 << 9},
	         {"L3", g.leftThumbstickButton, 1 << 10},
	         {"R3", g.rightThumbstickButton, 1 << 11},
	         {"options", g.buttonMenu, 1 << 12},
	         {"create", g.buttonOptions, 1 << 13},
	         {"PS", g.buttonHome, 1 << 15}};
	for (size_t i = 0; i < sizeof B / sizeof *B; i++) {
		if (!B[i].b) {
			printf("--   %s: this snapshot has no such button\n", B[i].n);
			continue;
		}
		[B[i].b setValue:1];
		sync();
		uint32_t down = st.buttons;
		[B[i].b setValue:0];
		sync();
		want([NSString stringWithFormat:@"%s alone, then released", B[i].n], down == B[i].bit && !st.buttons);
	}
	[g.dpad setValueForXAxis:-1 yAxis:1];
	sync();
	want(@"d-pad left + up", st.buttons == (1 << 4 | 1 << 6));
	[g.dpad setValueForXAxis:1 yAxis:-1];
	sync();
	want(@"d-pad right + down", st.buttons == (1 << 5 | 1 << 7));
	[g.dpad setValueForXAxis:0 yAxis:0];
	[g.leftThumbstick setValueForXAxis:1 yAxis:1];
	[g.rightThumbstick setValueForXAxis:-0.5 yAxis:-1];
	[g.leftTrigger setValue:0.5];
	[g.rightTrigger setValue:1];
	sync();
	want([NSString stringWithFormat:@"sticks and triggers: %d %d | %d %d | %d %d", st.left_x, st.left_y, st.right_x, st.right_y,
	                                st.l2_state, st.r2_state],
	     st.left_x == 32767 && st.left_y == -32767 && abs(st.right_x + 16384) < 3 && st.right_y == 32767 && st.l2_state == 128 &&
	         st.r2_state == 255);
	// 3. when input must stay silent
	pad.front = NO;
	usleep(30000);
	want(@"another app in front: everything released", !st.left_x && !st.r2_state);
	pad.front = YES;
	usleep(30000);
	want(@"back: the held stick works again", st.left_x == 32767);
	pad.on = NO;
	[pad refresh];
	usleep(30000);
	want(@"controller turned off in the menu: released", !st.left_x);
	pad.on = YES;
	[pad refresh];
	usleep(30000);
	[pad detach:c];
	usleep(30000);
	want(@"controller disconnected while running: released", !st.left_x && !st.r2_state);
	pad.send = ^(ChiakiControllerState *x) {
		st = *x;
		sent++;
	};
	[pad tap:CHIAKI_CONTROLLER_BUTTON_PS];
	usleep(50000);
	uint32_t mid = st.buttons;
	usleep(150000);
	want(@"PS button from the menu: pressed and released", mid == 1 << 15 && !st.buttons);
	[pad endSession];
	int n = sent;
	[pad tap:1];
	usleep(200000);
	want(@"nothing is sent after the session", sent == n);
	printf(bad ? "MAPPING FAILED\n" : "mapping ok\n");
	// 4. window: the clip plays, the controller comes and goes
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	NSString * (^name)(NSString *) = ^(NSString *x) { return [png stringByReplacingOccurrencesOfString:@".png" withString:x]; };
	void (^menu)(void) = ^{
		for (NSMenuItem *m in NSApp.mainMenu.itemArray)
			if ([m.submenu.title isEqual:@"Controller"])
				for (NSMenuItem *i in m.submenu.itemArray)
					if (!i.separatorItem) {
						BOOL en = [self validateMenuItem:i];
						printf("   [%s] %s%s%s%s\n", i.state ? "x" : " ", i.title.UTF8String, i.subtitle ? " | " : "",
						       i.subtitle.UTF8String ?: "", en ? "" : " (disabled)");
					}
	};
	void (^now)(const char *) = ^(const char *w) {
		printf("%-28s delay %.1f, saved %s, hint \"%s\" [%s] [%s], badge \"%s\", button %s, home \"%s\"\n", w, self.player.delay,
		       [[NSUserDefaults.standardUserDefaults objectForKey:@"delay"] description].UTF8String ?: "-",
		       self.hint.hidden ? "" : self.hintTitle.stringValue.UTF8String, self.hint.hidden ? "" : self.hintYes.title.UTF8String,
		       self.hint.hidden ? "" : self.hintNo.title.UTF8String, self.badge.hidden ? "" : self.badgeText.stringValue.UTF8String,
		       self.padBtn.hidden ? "hidden" : "shown", self.padText.stringValue.UTF8String);
		fflush(stdout);
	};
	self.home.hidden = NO;
	[self showHome:nil];
	[self shot:self.win.contentView to:name(@"-home.png")];
	self.home.hidden = YES;
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	[self.player setChannels:2 rate:48000];
	[NSThread detachNewThreadWithBlock:^{
		double t0 = CACurrentMediaTime();
		int16_t q[960] = {0};
		for (int i = 0; i < 960; i++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushVideo:aus[i].bytes size:aus[i].length index:i];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [self.player pushPCM:q samples:480];
			dispatch_async(dispatch_get_main_queue(), ^{
				if (i == 60) {
					now("no controller");
					menu();
				}
				if (i == 90) {
					[pad attach:c];
					[self showSound];
				}
				if (i == 120) {
					now("connected first time");
					[self miniReport:"window" png:name(@"-win.png")];
					want(@"a tip, and the same delay", !self.hint.hidden && fabs(self.player.delay - 1) < .001);
				}
				if (i == 150) [self.hintYes performClick:nil];
				if (i == 180) {
					now("took the shorter delay");
					menu();
				}
				if (i == 240) [self useDelay:@0.5];
				if (i == 260) now("0.5 picked while playing");
				if (i == 300) [pad detach:c];
				if (i == 330) {
					now("disconnected");
					want(@"the delay is the same without the controller", fabs(self.player.delay - 0.5) < .001);
				}
				if (i == 400) [pad attach:c];
				if (i == 430) {
					now("connected again");
					want(@"and with it again, without another tip", fabs(self.player.delay - 0.5) < .001 && self.hint.hidden);
				}
				if (i == 460) [self togglePad:nil];
				if (i == 480) now("turned off in the menu");
				if (i == 500) [self togglePad:nil];
				if (i == 560) [self showHome:nil];
				if (i == 600) {
					now("back to accounts");
					[self shot:self.win.contentView to:name(@"-home2.png")];
					printf("end\n");
					fflush(stdout);
					exit(bad);
				}
			});
		}
	}];
}

// Connection numbers: a clean stream, six lost frames, a pause, a clean stream again, then the places where the numbers must not be
// Typing on the PS5. The console's messages are made up, everything after them is real, and what would go back is noted down.
// The microphone without a microphone and without a PS5: a whistle goes in, and a socket on this Mac takes the place of the console. What
// arrives there is decrypted and decoded the way the console has to do it.
static int gHeard;
static double gTone[2], gLoud[2];
static void onWhistle(int16_t *pcm, size_t n, void *user) {
	static int16_t all[2][48000];
	if (!n) {
		gHeard = 0;
		return;
	}
	for (size_t i = 0; i < n && gHeard < 48000; i++, gHeard++)
		for (int c = 0; c < 2; c++) all[c][gHeard] = pcm[i * 2 + c];
	int from = 4800; // the codec needs a moment at the start
	if (gHeard < 14400) return;
	for (int c = 0; c < 2; c++) {
		int up = 0;
		double sum = 0;
		for (int i = from; i < gHeard; i++) {
			up += all[c][i - 1] < 0 && all[c][i] >= 0;
			sum += (double)all[c][i] * all[c][i];
		}
		gTone[c] = up * 48000.0 / (gHeard - from);
		gLoud[c] = sqrt(sum / (gHeard - from));
	}
}

struct chiaki_ctrl_message_queue_t { // as in ctrl.c
	ChiakiCtrlMessageQueue *next;
	uint16_t type;
	uint8_t *payload;
	size_t payload_size;
};

- (void)mictest:(NSString *)file out:(NSString *)png {
	self.mic.pretend = @"";
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	static uint8_t hand[16], secret[32];
	for (int i = 0; i < 16; i++) hand[i] = i * 7;
	for (int i = 0; i < 32; i++) secret[i] = 200 - i * 3;
	__block int wire = -1;
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s | on %d, \"%s\"\n", ok ? "ok  " : "FAIL", n.UTF8String, self.talking, self.badgeText.stringValue.UTF8String);
	};
	void (^begin)(void) = ^{ // a session as it is after the PS5 accepted it
		int s[2];
		socketpair(AF_UNIX, SOCK_DGRAM, 0, s);
		fcntl(s[1], F_SETFL, O_NONBLOCK);
		int big = 1 << 20;
		for (int i = 0; i < 2; i++) setsockopt(s[i], SOL_SOCKET, i ? SO_RCVBUF : SO_SNDBUF, &big, sizeof big);
		ChiakiConnectInfo ci = {.ps5 = true, .host = "127.0.0.1"};
		if (chiaki_session_init(&gSession, &ci, &gCLog)) printf("FAIL no session\n");
		ChiakiTakion *t = &gSession.stream_connection.takion;
		t->log = &gCLog;
		t->sock = s[0];
		wire = s[1];
		chiaki_mutex_init(&t->gkcrypt_local_mutex, true);
		t->gkcrypt_local = chiaki_gkcrypt_new(&gCLog, 0, 2, hand, secret);
		openVoice();
		gSession.stream_connection.feedback_sender_active = true;
		atomic_store(&gConnected, true);
		[self tellMic]; // the library says "connected"
	};
	void (^end)(void) = ^{
		ChiakiTakion *t = &gSession.stream_connection.takion;
		chiaki_mutex_lock(&gSession.stream_connection.feedback_sender_mutex);
		gSession.stream_connection.feedback_sender_active = false;
		chiaki_mutex_unlock(&gSession.stream_connection.feedback_sender_mutex);
		chiaki_gkcrypt_free(t->gkcrypt_local);
		chiaki_mutex_fini(&t->gkcrypt_local_mutex);
		close(t->sock);
		close(wire);
		closeVoice();
		chiaki_session_fini(&gSession);
		atomic_store(&gConnected, false);
	};
	NSString * (^orders)(void) = ^{ // messages waiting for the PS5
		NSMutableArray *a = [NSMutableArray new];
		chiaki_mutex_lock(&gSession.ctrl.notif_mutex);
		for (ChiakiCtrlMessageQueue *m = gSession.ctrl.msg_queue; m; m = m->next) {
			NSMutableString *s = [NSMutableString stringWithFormat:@"%x:", m->type];
			for (size_t i = 0; i < m->payload_size; i++) [s appendFormat:@"%02x", m->payload[i]];
			[a addObject:s];
			free(m->payload);
			m->payload = NULL;
		}
		while (gSession.ctrl.msg_queue) {
			ChiakiCtrlMessageQueue *m = gSession.ctrl.msg_queue;
			gSession.ctrl.msg_queue = m->next;
			free(m);
		}
		chiaki_mutex_unlock(&gSession.ctrl.notif_mutex);
		return [a componentsJoinedByString:@" "];
	};
	__block double phase = 0;
	void (^whistle)(double, double) = ^(double hz, double sec) { // in uneven pieces, as a microphone gives them
		int16_t b[1024];
		for (int left = sec * 48000, i = 0; left > 0; i++) {
			int n = MIN(left, i % 4 == 0 ? 512 : i % 4 == 1 ? 471 : i % 4 == 2 ? 1024 : 93);
			for (int k = 0; k < n; k++, phase += 2 * M_PI * hz / 48000) b[k] = 9000 * sin(phase);
			[self.mic feed:b count:n];
			left -= n;
			usleep(n * 1e6 / 48000);
		}
		usleep(60000);
	};
	int (^receive)(int *) = ^(int *wrong) { // packets, and how many of them are not as the PS5 needs them
		ChiakiGKCrypt *key = chiaki_gkcrypt_new(&gCLog, 0, 2, hand, secret);
		ChiakiOpusDecoder dec;
		ChiakiAudioSink sink;
		chiaki_opus_decoder_init(&dec, &gCLog);
		chiaki_opus_decoder_set_cb(&dec, NULL, onWhistle, NULL);
		chiaki_opus_decoder_get_sink(&dec, &sink);
		ChiakiAudioHeader h;
		chiaki_audio_header_set(&h, 2, 16, 48000, 480);
		sink.header_cb(&h, sink.user);
		onWhistle(NULL, 0, NULL);
		uint8_t b[2048], one[40] = {0}, two[40] = {0};
		int n = 0;
		*wrong = 0;
		for (ssize_t len; (len = recv(wire, b, sizeof b, 0)) > 0; n++) {
			uint32_t pos = ntohl(*(uint32_t *)(b + 14));
			uint8_t mac[4], was[4];
			memcpy(was, b + 10, 4);
			memset(b + 10, 0, 4);
			chiaki_gkcrypt_gmac(key, pos, b, len, mac);
			BOOL ok = len == 140 && b[0] == 3 && ntohs(*(uint16_t *)(b + 1)) == n && ntohs(*(uint16_t *)(b + 3)) == n + 1 && b[9] == 5 &&
			          !memcmp(mac, was, 4);
			chiaki_gkcrypt_decrypt(key, pos + 16, b + 20, len - 20);
			if (n > 1) ok = ok && !memcmp(b + 60, one, 40) && !memcmp(b + 100, two, 40); // the two pieces before it, in case one gets lost
			memcpy(one, two, 40);
			memcpy(two, b + 20, 40);
			sink.frame_cb(b + 20, 40, sink.user);
			*wrong += !ok;
		}
		chiaki_opus_decoder_fini(&dec);
		chiaki_gkcrypt_free(key);
		return n;
	};
	[NSThread detachNewThreadWithBlock:^{
		__block int n, wrong;
		main(^{
			[self toggleMic:nil];
			want(@"nothing happens before there is a picture", !self.talking && !self.win.attachedSheet);
		});
		double t0 = CACurrentMediaTime();
		for (int i = 0; i < 60; i++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushVideo:aus[i % aus.count].bytes size:aus[i % aus.count].length index:i];
		}
		begin();
		whistle(440, 0.1);
		main(^{ want(@"off at the start: nothing is sent", !self.talking && !receive(&wrong) && !orders().length); });
		for (NSNumber *may in @[ @(AVAuthorizationStatusDenied), @(AVAuthorizationStatusRestricted) ]) {
			main(^{
				self->_micMay = may.integerValue;
				[self toggleMic:nil];
				NSWindow *sheet = self.win.attachedSheet;
				want(may.integerValue == AVAuthorizationStatusDenied ? @"not allowed by the user: the app says where to change it"
				                                                     : @"not allowed by the rules of the Mac: the app says so",
				     sheet && !self.talking && !orders().length);
				if (sheet) [self.win endSheet:sheet returnCode:NSAlertSecondButtonReturn];
			});
			usleep(500000);
		}
		main(^{
			self->_micMay = AVAuthorizationStatusAuthorized;
			self.mic.pretend = @"The microphone didn't start";
			[self toggleMic:nil];
		});
		usleep(200000);
		main(^{
			want(@"it does not start: off again, with the reason",
			     !self.talking && [self.badgeText.stringValue isEqual:self.mic.pretend] && !orders().length);
			self.mic.pretend = @"";
			[self toggleMic:nil];
		});
		usleep(200000);
		main(^{
			want(@"on: the PS5 is told to listen", self.talking && [orders() isEqual:@"30:0000 36:00010059"]);
			self.hud.hidden = NO;
		});
		whistle(440, 1);
		main(^{
			n = receive(&wrong);
			printf("     %d packets, %d wrong, tone %.0f and %.0f Hz, loudness %.0f and %.0f of 6364\n", n, wrong, gTone[0], gTone[1],
			       gLoud[0], gLoud[1]);
			want(@"a second of a whistle arrives whole", n >= 98 && n <= 100 && !wrong);
			want(@"and sounds the same", fabs(gTone[0] - 440) < 4 && fabs(gTone[1] - 440) < 4 && fabs(gLoud[0] / 6364 - 1) < 0.15);
			[self miniReport:"window" png:png];
			[self toggleMic:nil];
			want(@"off: the PS5 is told to stop listening", !self.talking && [orders() isEqual:@"36:00010159"]);
		});
		whistle(440, 0.3);
		main(^{
			want(@"and nothing goes out", !receive(&wrong));
			[self toggleMic:nil];
		});
		usleep(200000);
		main(^{ want(@"on again: only the switch, no second introduction", [orders() isEqual:@"36:00010059"]); });
		end();
		whistle(440, 0.2); // a session that is gone must not be touched
		begin();
		main(^{ want(@"after a reconnect the talk goes on", self.talking && [orders() isEqual:@"30:0000 36:00010059"]); });
		whistle(1000, 0.5);
		main(^{
			n = receive(&wrong);
			printf("     %d packets, %d wrong, tone %.0f Hz\n", n, wrong, gTone[0]);
			want(@"the voice arrives in the new session", n >= 48 && !wrong && fabs(gTone[0] - 1000) < 10);
			[self micWithout:0.2];
		});
		usleep(400000);
		main(^{ want(@"connected: it stays on", self.talking); });
		// the end of a session in the middle of a word, many times
		for (int i = 0; i < 40; i++) {
			dispatch_group_t g = dispatch_group_create();
			dispatch_group_async(g, dispatch_get_global_queue(0, 0), ^{ whistle(300, 0.05); });
			usleep(i * 1000);
			end();
			begin();
			dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
			orders();
		}
		main(^{ want(@"40 sessions ended in the middle of a word", self.talking); });
		end();
		main(^{ [self micWithout:0.2]; });
		usleep(400000);
		main(^{
			want(@"no connection: off by itself", !self.talking);
			[self toggleMic:nil];
		});
		usleep(200000);
		main(^{ self.mic.onLost(); });
		usleep(200000);
		main(^{
			want(@"unplugged for good: off, with the reason",
			     !self.talking && [self.badgeText.stringValue hasPrefix:@"The microphone stopped"]);
		});
		main(^{ [self toggleMic:nil]; });
		usleep(200000);
		main(^{
			[self toggleMini:nil];
			[self.mini setContentSize:NSMakeSize(288, 162)];
			self.hud.hidden = NO;
			self.padBtn.hidden = NO;
		});
		usleep(400000);
		main(^{
			self.hud.hidden = NO;
			[self.mini.contentView layoutSubtreeIfNeeded];
			NSRect r = [self.hud convertRect:self.hud.bounds toView:self.mini.contentView];
			want(@"the buttons fit into the smallest mini window", NSMinX(r) >= 4 && NSMaxX(r) <= 284);
			[self miniReport:"mini" png:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-mini.png"]];
			printf("mic done\n");
			exit(0);
		});
	}];
}

- (void)typetest:(NSString *)file out:(NSString *)png {
	_noLock = YES;
	_typeLog = [NSMutableArray new];
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	NSTextField *f = self.typeField;
	NSString *hi = @"\u041f\u0440\u0438\u0432\u0435\u0442"; // a Russian word
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s | %s, \"%s\", sent: %s\n", ok ? "ok  " : "FAIL", n.UTF8String, self.typing.hidden ? "hidden" : "shown",
		       f.stringValue.UTF8String, [self->_typeLog componentsJoinedByString:@", "].UTF8String);
		[self->_typeLog removeAllObjects];
	};
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	void (^ps5)(ChiakiEventType, NSString *) = ^(ChiakiEventType t,
	                                             NSString *s) { // like the library: its own thread, the text is freed at once
		char *c = s ? strdup(s.UTF8String) : NULL;
		ChiakiEvent e = {.type = t, .keyboard = {.text_str = c}};
		[self keyboardEvent:&e];
		if (c) memset(c, '#', strlen(c));
		free(c);
		main(^{});
	};
	NSTextView * (^ed)(void) = ^{ return (NSTextView *)f.currentEditor; };
	void (^type)(NSString *) = ^(NSString *s) {
		main(^{
			for (NSUInteger i = 0; i < s.length; i++)
				[ed() insertText:[s substringWithRange:NSMakeRange(i, 1)] replacementRange:NSMakeRange(NSNotFound, 0)];
		});
	};
	NSEvent * (^key)(int, NSString *) = ^(int c, NSString *s) {
		return [NSEvent keyEventWithType:NSEventTypeKeyDown
		                        location:NSZeroPoint
		                   modifierFlags:0
		                       timestamp:0
		                    windowNumber:self.win.windowNumber
		                         context:nil
		                      characters:s
		     charactersIgnoringModifiers:s
		                       isARepeat:NO
		                         keyCode:c];
	};
	BOOL (^sent)(NSArray *) = ^(NSArray *a) { return [self->_typeLog isEqual:a]; };
	const ChiakiEventType OPEN = CHIAKI_EVENT_KEYBOARD_OPEN, TEXT = CHIAKI_EVENT_KEYBOARD_TEXT_CHANGE,
	                      CLOSE = CHIAKI_EVENT_KEYBOARD_REMOTE_CLOSE;
	[NSThread detachNewThreadWithBlock:^{
		double t0 = CACurrentMediaTime();
		for (int i = 0; i < 90; i++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushVideo:aus[i % aus.count].bytes size:aus[i % aus.count].length index:i];
		}
		main(^{ want(@"no field until the PS5 asks", self.typing.hidden && sent(@[])); });
		ps5(OPEN, nil);
		main(^{
			NSTextView *v = ed();
			want(@"the PS5 asks: an empty field with the cursor in it", !self.typing.hidden && v && !f.stringValue.length && sent(@[]));
			want(@"nothing corrects or completes what is typed",
			     !v.automaticSpellingCorrectionEnabled && !v.automaticTextReplacementEnabled && !v.automaticQuoteSubstitutionEnabled &&
			         !v.automaticDashSubstitutionEnabled && !v.continuousSpellCheckingEnabled &&
			         v.inlinePredictionType == NSTextInputTraitTypeNo);
		});
		type([hi substringToIndex:2]);
		main(^{
			want(@"every letter goes out with the whole text", sent(@[
				     [@"text " stringByAppendingString:[hi substringToIndex:1]], [@"text " stringByAppendingString:[hi substringToIndex:2]]
			     ]));
		});
		ps5(TEXT, [hi substringToIndex:1]);
		main(^{
			want(@"a late answer does not take the second letter away", [f.stringValue isEqual:[hi substringToIndex:2]] && sent(@[]));
		});
		ps5(TEXT, [hi substringToIndex:2]);
		type([hi substringFromIndex:2]);
		main(^{
			want(@"the whole word", self->_typeLog.count == 4 && [self->_typeLog.lastObject hasSuffix:hi]);
			ed().selectedRange = NSMakeRange(3, 0);
		});
		for (int i = 0; i < 3; i++) ps5(TEXT, hi);
		ps5(TEXT, [hi substringToIndex:4]);
		main(^{
			want(@"the PS5 takes only four letters: so does the field, the cursor stays",
			     [f.stringValue isEqual:[hi substringToIndex:4]] && ed().selectedRange.location == 3 && sent(@[]));
		});
		ps5(TEXT, @"abc");
		main(^{
			want(@"the PS5 changes the text: the field follows", [f.stringValue isEqual:@"abc"] && sent(@[]));
			ed().selectedRange = NSMakeRange(3, 0);
			[ed() setMarkedText:@"\u00b4" selectedRange:NSMakeRange(1, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
			want(@"half a letter (an accent) stays here", sent(@[]));
			[ed() insertText:@"\u00e9" replacementRange:NSMakeRange(NSNotFound, 0)];
			want(@"the finished one goes out", sent(@[ @"text abc\u00e9" ]));
			[ed() keyDown:key(48, @"\t")];
			want(@"Tab does not leave the field", ed() && sent(@[]));
			NSPasteboard *b = [NSPasteboard pasteboardWithUniqueName];
			[b setString:@" & 100%" forType:NSPasteboardTypeString];
			[ed() readSelectionFromPasteboard:b];
			[b releaseGlobally];
			want(@"pasted text goes out at once", sent(@[ @"text abc\u00e9 & 100%" ]));
		});
		usleep(300000);
		main(^{
			[self miniReport:"window" png:png];
			[ed() keyDown:key(36, @"\r")];
			want(@"Return: done on the PS5, the field is gone",
			     self.typing.hidden && !f.stringValue.length && !ed() && sent(@[ @"accept" ]));
		});
		ps5(TEXT, @"late");
		main(^{ want(@"an answer after that changes nothing", self.typing.hidden && !f.stringValue.length); });
		ps5(OPEN, @"Old name");
		main(^{
			want(@"the text that was there, the cursor at its end",
			     [f.stringValue isEqual:@"Old name"] && ed().selectedRange.location == 8);
			[ed() keyDown:key(53, @"\033")];
			want(@"Esc: the PS5 gets its own keyboard back", self.typing.hidden && sent(@[ @"reject" ]));
		});
		ps5(OPEN, @"x");
		ps5(CLOSE, nil);
		main(^{ want(@"closed on the PS5: nothing is sent", self.typing.hidden && sent(@[])); });
		// together with the game
		main(^{
			[self toggleKeys:nil];
			want(@"the game has the mouse", self->_locked);
		});
		ps5(OPEN, @"");
		main(^{
			NSEvent *w = key(13, @"w");
			want(@"the PS5 asks: the mouse is free, W is a letter and not a step",
			     !self->_locked && !self.keys.captured && [self keysEvent:w] == w);
			[ed() keyDown:w];
			want(@"and it goes out", sent(@[ @"text w" ]));
			[self toggleKeys:nil];
			[self toggleKeys:nil];
			want(@"the game does not get the mouse while the field is open", self->_kb && !self->_locked);
			[self acceptText:nil];
			want(@"done: the game has the mouse again", self->_locked && sent(@[ @"accept" ]));
			[self toggleKeys:nil];
		});
		// the mini window, hints, small windows
		main(^{ [self toggleMini:nil]; });
		ps5(OPEN, @"mini");
		main(^{
			want(@"the mini window only says it",
			     self.typing.hidden && !self.badge.hidden && [self.badgeText.stringValue hasPrefix:@"Double-click to type"]);
			[self.mini setFrame:NSMakeRect(300, 300, 288, 162) display:YES];
			[self.mini.contentView layoutSubtreeIfNeeded];
			want(@"and it fits", NSWidth(self.badgeText.frame) >= self.badgeText.fittingSize.width - 1);
		});
		usleep(400000);
		main(^{
			[self miniReport:"mini" png:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-mini.png"]];
			[self toggleMini:nil];
			want(@"back in the big one: the field", !self.typing.hidden && ed() && [f.stringValue isEqual:@"mini"]);
			[self rejectText:nil];
			[self->_typeLog removeAllObjects];
			self->_hintKind = 0;
			self->_hintEnd = CACurrentMediaTime() + 60;
			[self show:@"The network is losing frames" text:@"The picture will reconnect." yes:@"Use 720p" no:@"Not Now"];
			[self.win setFrame:NSMakeRect(0, 0, self.win.minSize.width, self.win.minSize.height) display:YES];
			[self toast:@"Living Room"];
			[self.win.contentView layoutSubtreeIfNeeded];
		});
		ps5(OPEN, @"");
		main(^{
			NSView *c = self.win.contentView;
			[c layoutSubtreeIfNeeded];
			NSRect a = self.typing.frame;
			want(@"the smallest window: under the hint, inside, clear of the message",
			     !NSIntersectsRect(a, self.hint.frame) && NSContainsRect(c.bounds, a) && !NSIntersectsRect(a, self.badge.frame) &&
			         NSWidth(f.frame) > 250);
			[self shot:c to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-small.png"]];
			self.hint.hidden = YES;
			[self toggleTyping:nil];
			want(@"switched off: the field goes away", self.typing.hidden && ![self canType]);
		});
		ps5(OPEN, @"");
		main(^{
			want(@"and does not come back", self.typing.hidden && sent(@[]));
			[self toggleTyping:nil];
		});
		ps5(OPEN, @"");
		main(^{
			[self endTyping:@"the connection ended"];
			want(@"the connection ended", self.typing.hidden && sent(@[]));
			[self showHome:nil];
		});
		ps5(OPEN, @"");
		main(^{
			want(@"nothing on the account screen", self.typing.hidden);
			printf("typing done\n");
			fflush(stdout);
			exit(0);
		});
	}];
}

- (void)numbertest:(NSString *)file out:(NSString *)png {
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	self.player.delay = 1;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s | %s\n", ok ? "ok  " : "FAIL", n.UTF8String,
		       self.numbers.hidden ? "hidden" : self.numbersText.stringValue.UTF8String);
	};
	NSArray<NSNumber *> * (^read)(void) = ^{ // fps, Mbit/s, lost, late
		double f = -1, m = -1;
		int lost = -1, late = -1;
		if (!self.numbers.hidden)
			sscanf(self.numbersText.stringValue.UTF8String, "%lf fps %lf Mbit/s lost %d late %d", &f, &m, &lost, &late);
		return @[ @(f), @(m), @(lost), @(late) ];
	};
	BOOL (^orange)(NSString *) = ^(NSString *word) {
		NSAttributedString *s = self.numbersText.attributedStringValue;
		NSRange r = [s.string rangeOfString:word];
		return (BOOL)(r.length && [[s attribute:NSForegroundColorAttributeName atIndex:r.location
		                              effectiveRange:nil] isEqual:NSColor.systemOrangeColor]);
	};
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	void (^rest)(double) = ^(double s) { usleep(s * 1e6); };
	[NSThread detachNewThreadWithBlock:^{
		__block int n = 0;
		void (^play)(int, int) = ^(int frames, int drop) { // the first frame starts the clock, the last ones may get lost
			double t0 = CACurrentMediaTime();
			for (int i = 0; i < frames; i++, n++) {
				double w = t0 + i / FPS - CACurrentMediaTime();
				if (w > 0) usleep(w * 1e6);
				if (i >= frames - drop - 30 && i < frames - 30) continue;
				[self.player pushVideo:aus[n % 1260].bytes size:aus[n % 1260].length index:n & 0xffff];
			}
		};
		play(60, 0);
		main(^{ want(@"switched off: nothing in the corner", self.numbers.hidden && !self.numbersTimer); });
		main(^{ [self toggleNumbers:nil]; });
		play(240, 0);
		double bytes = 0;
		for (int i = 170; i < 290; i++) bytes += aus[i].length;
		main(^{
			NSArray<NSNumber *> *r = read();
			want(@"60 fps, nothing lost, nothing late, all white",
			     fabs(r[0].doubleValue - 60) < 6 && !r[2].intValue && !r[3].intValue && !orange(@"lost") && !orange(@"late"));
			want([NSString stringWithFormat:@"the speed is about the %.1f Mbit/s that were sent", bytes * 8 / 1e6 / 2],
			     r[1].doubleValue > 0 && fabs(r[1].doubleValue / (bytes * 8 / 1e6 / 2) - 1) < 0.35);
		});
		play(120, 6);
		rest(1.1);
		main(^{
			want(@"six lost frames, in orange", read()[2].intValue == 6 && orange(@"lost") && !orange(@"fps"));
			[self shot:self.win.contentView to:png];
			NSPoint c = [self.numbers convertPoint:NSMakePoint(5, 5) toView:self.win.contentView.superview];
			want(@"a click goes to the picture", ![[self.win.contentView hitTest:c] isDescendantOf:self.numbers]);
		});
		rest(2.5);
		main(^{ want(@"no frames for three seconds: 0 fps", read()[0].doubleValue == 0); });
		play(690, 0);
		main(^{
			want(@"ten seconds later the losses are forgotten", !read()[2].intValue && !orange(@"lost"));
			[self toggleMini:nil];
			want(@"not in the mini window", self.numbers.hidden);
			[self toggleMini:nil];
		});
		play(150, 0);
		main(^{
			want(@"back in the big window", !self.numbers.hidden);
			[self.win setFrame:NSMakeRect(0, 0, self.win.minSize.width, self.win.minSize.height) display:YES];
			[self toast:@"Living Room · GTA VI · On Foot · ⌘K frees the mouse"];
			[self shot:self.win.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-small.png"]];
			want(@"next to the longest message in the smallest window", NSMaxX(self.numbers.frame) < NSMinX(self.badge.frame));
			[self showHome:nil];
			want(@"not on the account screen", self.numbers.hidden);
			self.home.hidden = YES;
			[self toggleNumbers:nil];
			want(@"switched off again", self.numbers.hidden && !self.numbersTimer);
			printf("numbers done\n");
			fflush(stdout);
			exit(0);
		});
	}];
}

// The menu bar icon with a stand-in for the PS5 at 127.0.0.1: it answers status questions, wakes up on the signal and refuses sessions
- (void)icontest:(NSString *)png {
	static int console = 620; // what the stand-in is now, 0: gone
	static int asked = 0;
	int s = socket(AF_INET, SOCK_DGRAM, 0);
	struct sockaddr_in at = {.sin_len = sizeof at, .sin_family = AF_INET, .sin_port = htons(9302), .sin_addr = {htonl(INADDR_LOOPBACK)}};
	if (bind(s, (void *)&at, sizeof at)) {
		printf("FAIL port 9302 is taken\n");
		exit(1);
	}
	[NSThread detachNewThreadWithBlock:^{
		char b[512];
		for (;;) {
			struct sockaddr_in from;
			socklen_t fl = sizeof from;
			ssize_t n = recvfrom(s, b, sizeof b - 1, 0, (void *)&from, &fl);
			if (n <= 0) continue;
			b[n] = 0;
			if (!strncmp(b, "WAKEUP", 6)) // the signal's socket has to stay open for a moment, see wakePS5
				dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{
					int t = socket(AF_INET, SOCK_DGRAM, 0);
					struct sockaddr_in same = {.sin_len = sizeof same, .sin_family = AF_INET, .sin_port = from.sin_port};
					if (!bind(t, (void *)&same, sizeof same)) {
						printf("FAIL the wake-up socket was closed at once\n");
						fflush(stdout);
					}
					close(t);
				});
			if (!strncmp(b, "WAKEUP", 6) && console == 620)
				dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{ console = 200; });
			if (strncmp(b, "SRCH", 4)) continue;
			asked++;
			if (!console) continue;
			NSString *r = [NSString stringWithFormat:@"HTTP/1.1 %d %@\nhost-type:PS5\nhost-name:Test\n%@", console,
			                                         console == 200 ? @"Ok" : @"Server Standby",
			                                         console == 200 ? @"running-app-name:Test Game\n" : @""];
			sendto(s, r.UTF8String, strlen(r.UTF8String), 0, (void *)&from, fl);
		}
	}];
	NSMutableData *key = [[@"1234abcd" dataUsingEncoding:NSASCIIStringEncoding] mutableCopy];
	key.length = 16;
	NSDictionary * (^acc)(NSString *, double) = ^(NSString *n, double ago) {
		return @{
			@"uid" : n,
			@"name" : n,
			@"host" : @"127.0.0.1",
			@"account" : [NSMutableData dataWithLength:8],
			@"regist_key" : key,
			@"rp_key" : [NSMutableData dataWithLength:16],
			@"last" : [NSDate dateWithTimeIntervalSinceNow:-ago]
		};
	};
	self.accounts = [@[ [acc(@"Second", 900) mutableCopy], [acc(@"Main", 60) mutableCopy] ] mutableCopy];
	[self showHome:nil];
	[self startIcon];
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	NSString * (^menu)(void) = ^{ // the whole menu in one line; what cannot be chosen is in brackets
		__block NSString *r;
		main(^{
			NSMutableArray *l = [NSMutableArray new];
			[self menuNeedsUpdate:self.icon.menu];
			for (NSMenuItem *i in self.icon.menu.itemArray) {
				if (i.separatorItem) continue;
				BOOL can = i.action && (i.target != self || [self validateMenuItem:i]);
				NSString *t = i.subtitle.length ? [NSString stringWithFormat:@"%@ (%@)", i.title, i.subtitle] : i.title;
				[l addObject:can ? t : [NSString stringWithFormat:@"[%@]", t]];
			}
			r = [l componentsJoinedByString:@" / "];
		});
		return r;
	};
	__block BOOL bad = NO;
	NSString * (^icon)(void) = ^{
		__block NSString *r;
		main(^{ r = [NSString stringWithFormat:@"%@%@", self.icon.button.appearsDisabled ? @"pale, " : @"", self.icon.button.toolTip]; });
		return r;
	};
	void (^wait)(NSString *, NSString *, double) = ^(NSString *name, NSString *want, double sec) { // until the menu says so
		double t0 = CACurrentMediaTime();
		NSString *m = menu();
		while (![m containsString:want] && CACurrentMediaTime() - t0 < sec) {
			usleep(100000);
			m = menu();
		}
		BOOL ok = [m containsString:want];
		bad = bad || !ok;
		printf("%s %s, %.1f s | icon: %s | %s\n", ok ? "ok  " : "FAIL", name.UTF8String, CACurrentMediaTime() - t0, icon().UTF8String,
		       m.UTF8String);
		fflush(stdout);
	};
	void (^check)(NSString *, BOOL) = ^(NSString *name, BOOL ok) {
		bad = bad || !ok;
		printf("%s %s\n", ok ? "ok  " : "FAIL", name.UTF8String);
		fflush(stdout);
	};
	void (^choose)(NSString *) = ^(NSString *t) {
		CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ // not on the main queue: a question would block it
			for (NSMenuItem *i in self.icon.menu.itemArray)
				if ([i.title isEqual:t]) [NSApp sendAction:i.action to:i.target from:i];
		});
		CFRunLoopWakeUp(CFRunLoopGetMain());
		usleep(700000);
	};
	void (^shots)(NSString *) = ^(NSString *n) {
		main(^{
			[self shot:self.icon.button
			        to:[png stringByReplacingOccurrencesOfString:@".png" withString:[n stringByAppendingString:@".png"]]];
		});
	};
	BOOL (^visible)(void) = ^{
		__block BOOL v;
		main(^{ v = self.win.visible; });
		return v;
	};
	void (^answer)(NSModalResponse) = ^(NSModalResponse r) {
		__block BOOL open;
		main(^{ open = NSApp.modalWindow != nil; });
		check(@"the question about rest mode is on screen, the window is not", open && !visible());
		main(^{
			if (NSApp.modalWindow) [NSApp stopModalWithCode:r];
		});
		usleep(300000);
	};
	[NSThread detachNewThreadWithBlock:^{
		wait(@"asleep",
		     @"[PS5 is in rest mode] / Connect as Main (Turns the PS5 on first) / Connect as Second (Turns the PS5 on first) / Turn On PS5 "
		     @"/ ",
		     6);
		shots(@"-rest");
		main(^{ [self.win performClose:nil]; });
		usleep(500000);
		check(@"the window is closed, the app is not", !visible());
		int before = asked;
		usleep(9000000);
		check([NSString stringWithFormat:@"with everything closed the PS5 is asked rarely: %d in 9 s", asked - before],
		      asked - before <= 1);
		choose(@"Turn On PS5");
		wait(@"turning on", @"[Turning the PS5 on…] / ", 1);
		wait(
		    @"on",
		    @"[PS5 is on: Test Game] / Connect as Main / Connect as Second / Put PS5 in Rest Mode… / Open ConsoleShift / Quit ConsoleShift",
		    12);
		check(@"the window is still closed", !visible());
		shots(@"-on");
		choose(@"Put PS5 in Rest Mode…");
		answer(NSAlertSecondButtonReturn);
		check(@"Cancel does nothing", !atomic_load(&gRunning));
		choose(@"Put PS5 in Rest Mode…");
		answer(NSAlertFirstButtonReturn);
		wait(@"the reason why it did not work", @"Couldn't put the PS5 in rest mode: no connection to it (Click to read more) / ", 20);
		check(@"the window is still closed", !visible());
		choose(@"Connect as Second");
		check(@"connecting opens the window", visible() && [self.watching isEqual:@"Second"]);
		wait(@"connecting", @"] / Disconnect / [Put PS5 in Rest Mode…] / ", 3);
		main(^{ [self.win performClose:nil]; });
		wait(@"closing the window ends the connection", @"Connect as Second / ", 15);
		check(@"the window is closed", !visible());
		console = 0;
		main(^{ [self menuWillOpen:self.icon.menu]; });
		wait(@"gone", @"[PS5 not found: it is off or on another network] / ", 25);
		main(^{ [self menuDidClose:self.icon.menu]; });
		shots(@"-gone");
		CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ [self.icon.button performClick:nil]; });
		CFRunLoopWakeUp(CFRunLoopGetMain());
		usleep(700000);
		check(@"the menu is open on screen", _iconOpen);
		console = 620;
		wait(@"the open menu changes by itself", @"[PS5 is in rest mode] / ", 8);
		usleep(500000);
		main(^{ [self.icon.menu cancelTracking]; });
		usleep(300000);
		check(@"the menu is closed", !_iconOpen);
		main(^{ [self toggleIcon:nil]; });
		check(@"without the icon the window is back", visible() && !self.icon);
		main(^{ [self toggleIcon:nil]; });
		check(@"the icon is back", self.icon != nil);
		printf("icon done\n");
		fflush(stdout);
		exit(bad);
	}];
}

// Sharper picture: switched on and off while playing, with other delays, window sizes and lost frames. The number drawn in every frame of
// the clip shows whether the right frame is on screen, the size of the frame shows who enlarged it.
- (void)sharptest:(NSString *)file out:(NSString *)png {
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	double zero = CACurrentMediaTime() + 0.2;
	__block int drop = 0; // so many of the next frames get lost
	__block int asked = 0;
	self.player.needKeyframe = ^{ asked++; };
	[NSThread detachNewThreadWithBlock:^{
		for (int i = 0; i < (int)aus.count; i++) {
			double w = zero + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			if (drop > 0 && (drop < 7 || i % 60 == 38)) { // the next keyframe comes a quarter of a second later
				drop--;
				continue;
			}
			[self.player pushVideo:aus[i].bytes size:aus[i].length index:i];
		}
	}];
	__block BOOL bad = NO;
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	CGSize small = CGSizeMake(1920, 1080);
	void (^look)(NSString *, double, BOOL, int) = ^(NSString *name, double sec, BOOL big, int freeze) { // watch the screen for some seconds
		__block CGSize want = small;
		__block double delay = 0;
		main(^{
			CGSize z = self.player.pixels;
			double k = MIN(z.width / small.width, z.height / small.height);
			if (big && k >= 1.05) want = CGSizeMake(lround(small.width * k / 2) * 2, lround(small.height * k / 2) * 2);
			delay = self.player.delay;
		});
		int was = -1, wrong = 0, seen = 0;
		double change = CACurrentMediaTime(), end = change + sec, pause = 0;
		CGSize z = CGSizeZero;
		while (CACurrentMediaTime() < end) {
			@autoreleasepool {
				double now = CACurrentMediaTime();
				int n = [self.player shownNumber];
				if (n != was) {
					pause = MAX(pause, now - change);
					change = now;
					was = n;
					seen++;
					if (fabs(n - (now - zero - delay) * FPS) > 6) wrong++;
				}
			}
			usleep(3000);
		}
		z = [self.player shownSize];
		BOOL ok = CGSizeEqualToSize(z, want) && wrong <= 1 && pause * 1000 < freeze && seen > (sec - freeze / 1000.0) * 60 * 0.8;
		bad = bad || !ok;
		printf("%s %s | %.0fx%.0f, expected %.0fx%.0f | %d frames in %.1f s, %d out of place, longest pause %.0f ms\n",
		       ok ? "ok  " : "FAIL", name.UTF8String, z.width, z.height, want.width, want.height, seen, sec, wrong, pause * 1000);
		fflush(stdout);
	};
	[NSThread detachNewThreadWithBlock:^{
		usleep(1500000);
		look(@"off", 1.5, NO, 70);
		main(^{ drop = 7; });
		look(@"off, seven frames lost", 1.6, NO, 480);
		main(^{ [self toggleSharp:nil]; });
		look(@"switching on does not stop the picture", 1.6, YES, 90);
		look(@"on", 2, YES, 70);
		main(^{ [self miniReport:"sharper" png:png]; });
		asked = 0;
		main(^{ drop = 7; });
		look(@"seven frames lost", 1.6, YES, 480);
		if (!asked) bad = YES, printf("FAIL no keyframe asked for after the loss\n");
		main(^{ self.player.delay = 1; });
		usleep(1300000);
		look(@"delay of a second", 1.5, YES, 70);
		main(^{ self.player.delay = 0.1; });
		usleep(300000);
		main(^{ [self.win setContentSize:NSMakeSize(1000, 562)]; });
		usleep(400000);
		look(@"another window size", 1, YES, 70);
		main(^{ [self toggleMini:nil]; });
		usleep(400000);
		look(@"the mini window needs no enlarging", 1, YES, 70);
		main(^{ [self toggleMini:nil]; });
		usleep(400000);
		main(^{ [self toggleSharp:nil]; });
		look(@"switching off does not stop the picture", 1.6, NO, 90);
		look(@"off again", 1, NO, 70);
		printf("sharp done\n");
		fflush(stdout);
		exit(bad);
	}];
}

// How long a moment is kept, then the way of a clip and a screenshot to the share menu. The menu itself stays closed.
// The clip needs a keyframe every second.
- (void)sharetest:(NSString *)file out:(NSString *)png {
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	BOOL hdr = [NSProcessInfo.processInfo.arguments containsObject:@"hdr"];
	[self.player reset];
	[self.player setHEVC:YES hdr:hdr];
	[self.player setChannels:2 rate:48000];
	_noPicker = YES;
	NSFileManager *fm = NSFileManager.defaultManager;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s | %s%s\n", ok ? "ok  " : "FAIL", n.UTF8String, self.badge.hidden ? "hidden" : self.badgeText.stringValue.UTF8String,
		       self.badgeBtn.hidden || self.badge.hidden ? "" : [NSString stringWithFormat:@" [%@]", self.badgeBtn.title].UTF8String);
	};
	NSMenu *menu = [NSApp.mainMenu itemWithTitle:@"Capture"].submenu ?: [NSMenu new];
	for (NSMenuItem *i in NSApp.mainMenu.itemArray)
		if ([i.submenu.title isEqual:@"Capture"]) menu = i.submenu;
	NSMenuItem * (^item)(NSMenu *, SEL) = ^NSMenuItem *(NSMenu *m, SEL s) {
		for (NSMenuItem *i in m.itemArray)
			if (i.action == s) return i;
		return nil;
	};
	BOOL (^button)(NSString *) = ^BOOL(NSString *t) {
		return !self.badge.hidden && (t ? !self.badgeBtn.hidden && [self.badgeBtn.title isEqual:t] : self.badgeBtn.hidden);
	};
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	void (^until)(BOOL (^)(void)) = ^(BOOL (^b)(void)) {
		__block BOOL ok = NO;
		for (int i = 0; i < 200 && !ok; i++) {
			usleep(50000);
			main(^{ ok = b(); });
		}
	};
	[NSThread detachNewThreadWithBlock:^{
		int16_t *pcm = calloc(960, 2);
		double t0 = CACurrentMediaTime();
		for (int i = 0; i < 300; i++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushVideo:aus[i % aus.count].bytes size:aus[i % aus.count].length index:i];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [self.player pushPCM:pcm samples:480];
		}
		main(^{
			want(@"nothing saved: nothing to share", self.shareBtn.hidden && ![self validateMenuItem:item(menu, @selector(share:))]);
			NSMenuItem *save = item(menu, @selector(saveClip:)), *keep = nil;
			for (NSMenuItem *i in menu.itemArray) keep = i.submenu ? i : keep;
			NSMutableArray *names = [NSMutableArray new];
			for (NSMenuItem *i in keep.submenu.itemArray) {
				[self pickMoment:i];
				BOOL on = [self validateMenuItem:save];
				int marks = 0;
				for (NSMenuItem *o in keep.submenu.itemArray) {
					[self validateMenuItem:o];
					marks += o.state;
				}
				if (!i.tag)
					want(@"Nothing: no button, the command is off and says why",
					     !on && self.clipBtn.hidden && save.subtitle.length && marks == 1 && i.state && !self.player.replay);
				else
					want([@"keeps " stringByAppendingString:i.title],
					     on && self.player.replay && self.player.replayLen == i.tag && marks == 1 && i.state && !self.clipBtn.hidden &&
					         self.clipBtn.image && [save.title isEqual:[@"Save " stringByAppendingString:i.title]] &&
					         [NSUserDefaults.standardUserDefaults integerForKey:@"moment"] == i.tag);
				[names addObject:save.title];
			}
			want([names componentsJoinedByString:@", "], names.count == 5);
		});
		for (int i = 300; i < 660; i++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushVideo:aus[i % aus.count].bytes size:aus[i % aus.count].length index:i];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [self.player pushPCM:pcm samples:480];
		}
		main(^{ [self saveClip:nil]; });
		until(^{ return (BOOL)(self->_shareFile != nil); });
		__block NSString *clip = nil, *copy = nil;
		main(^{
			clip = self->_shareFile;
			want(@"the clip offers to share it",
			     button(@"Share") && !self.shareBtn.hidden && [self.badgeText.stringValue hasPrefix:@"Clip saved, 0:1"]);
			[self showSound];
		});
		usleep(300000);
		main(^{
			[self miniReport:"window" png:png];
			[self.badgeBtn performClick:nil];
			want(@"the copy is being made, it can be cancelled",
			     button(@"Cancel") && self->_lighter && ![self validateMenuItem:item(menu, @selector(share:))]);
			[self.badgeBtn performClick:nil];
		});
		until(^{ return (BOOL)!self->_lighter; });
		main(^{
			want(@"cancelled: no copy, no message", self.badge.hidden && !self->_shareCopy && !self->_offered);
			[self share:nil];
			want(@"it can be made again", self->_lighter != nil);
		});
		until(^{ return (BOOL)!self->_lighter; });
		main(^{
			copy = self->_shareCopy;
			want(@"ready", button(@"Share") && copy && [fm fileExistsAtPath:copy]);
			self->_offered = nil;
			[self share:nil];
			want(@"the second time it is there at once", !self->_lighter && copy && [self->_offered isEqual:copy]);
		});
		AVURLAsset *a = [AVURLAsset assetWithURL:[NSURL fileURLWithPath:clip ?: @"/"]],
		           *b = [AVURLAsset assetWithURL:[NSURL fileURLWithPath:copy ?: @"/"]];
		AVAssetTrack *v = [b tracksWithMediaType:AVMediaTypeVideo].firstObject;
		CMFormatDescriptionRef f = (__bridge CMFormatDescriptionRef)v.formatDescriptions.firstObject;
		double la = CMTimeGetSeconds(a.duration), lb = CMTimeGetSeconds(b.duration);
		printf("clip %.2f s, %.0f KB. Copy %.2f s, %.0f KB, %.0fx%.0f\n", la, [fm attributesOfItemAtPath:clip error:nil].fileSize / 1e3, lb,
		       [fm attributesOfItemAtPath:copy error:nil].fileSize / 1e3, v.naturalSize.width, v.naturalSize.height);
		main(^{
			want(@"as long as the clip, with sound", la > 4 && fabs(la - lb) < 0.1 && [b tracksWithMediaType:AVMediaTypeAudio].count == 1);
			want(@"720p, H.264, ordinary colours",
			     f && v.naturalSize.height == 720 && CMFormatDescriptionGetMediaSubType(f) == kCMVideoCodecType_H264 &&
			         [(__bridge NSString *)CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_TransferFunction)
			             isEqual:(__bridge NSString *)kCMFormatDescriptionTransferFunction_ITU_R_709_2]);
		});
		NSArray<NSNumber *> * (^light)(AVAsset *) = ^(AVAsset *x) { // brightness of every frame
			NSMutableArray *l = [NSMutableArray new];
			AVAssetTrack *v = [x tracksWithMediaType:AVMediaTypeVideo].firstObject;
			AVAssetReader *r = v ? [AVAssetReader assetReaderWithAsset:x error:nil] : nil;
			if (!r) return (NSArray *)l;
			AVAssetReaderTrackOutput *o = [AVAssetReaderTrackOutput
			    assetReaderTrackOutputWithTrack:v
			                     outputSettings:@{
				                     (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
			                     }];
			[r addOutput:o];
			[r startReading];
			for (CMSampleBufferRef s; (s = [o copyNextSampleBuffer]); CFRelease(s)) {
				CVPixelBufferRef x = CMSampleBufferGetImageBuffer(s);
				if (!x) continue;
				CVPixelBufferLockBaseAddress(x, kCVPixelBufferLock_ReadOnly);
				const uint8_t *q = CVPixelBufferGetBaseAddressOfPlane(x, 0);
				size_t n = CVPixelBufferGetBytesPerRowOfPlane(x, 0) * CVPixelBufferGetHeightOfPlane(x, 0), c = 0;
				double sum = 0;
				for (size_t k = 0; k < n; k += 101, c++) sum += q[k];
				CVPixelBufferUnlockBaseAddress(x, kCVPixelBufferLock_ReadOnly);
				[l addObject:@(sum / c)];
			}
			return (NSArray *)l;
		};
		NSArray<NSNumber *> *is = light(b), *was = hdr ? nil : light(a);
		int off = 0; // the HDR clip is one still picture, so all its frames must be the same; otherwise compare with the clip itself
		for (int i = 0; i < (int)is.count; i++) {
			double best = hdr ? fabs(is[i].doubleValue - is[is.count / 2].doubleValue) : 255;
			for (int k = MAX(i - 1, 0); k <= i + 1 && k < (int)was.count; k++)
				best = MIN(best, fabs(is[i].doubleValue - was[k].doubleValue));
			off += best > 5;
		}
		main(^{
			want([NSString stringWithFormat:@"%lu frames, %d black or in other colours, the first is %.0f", is.count, off,
			                                is.firstObject.doubleValue],
			     fabs(is.count - lb * 60) < 3 && !off);
			[self screenshot:nil];
		});
		until(^{ return (BOOL) ![self->_shareFile isEqual:clip]; });
		main(^{
			want(@"a screenshot goes as it is", button(@"Share") && [self.shareTitle isEqual:@"Share Last Screenshot…"]);
			[self share:nil];
			want(@"no copy of a picture", !self->_lighter && [self->_offered isEqual:self->_shareFile]);
			[self toggleMini:nil];
			[self.mini setFrame:NSMakeRect(300, 300, 288, 162) display:YES];
			[self toast:@"Ready to share, 188 MB" share:YES];
			[self.mini.contentView layoutSubtreeIfNeeded];
			want(@"the message fits into the smallest mini window",
			     self.shareBtn.hidden && NSMinX(self.badge.frame) >= 0 &&
			         NSWidth(self.badgeText.frame) >= self.badgeText.fittingSize.width - 1);
		});
		usleep(500000);
		main(^{
			[self miniReport:"mini" png:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-mini.png"]];
			[self toggleMini:nil];
			[fm removeItemAtPath:self->_shareFile error:nil];
			[self share:nil];
			want(@"the file was deleted", button(nil) && self.shareBtn.hidden && !self->_shareFile);
			if (copy) [fm removeItemAtPath:copy.stringByDeletingLastPathComponent error:nil];
			printf("share done\n");
			fflush(stdout);
			exit(0);
		});
	}];
}

// A clip over different "networks": clean, once (3 s dropout), loss, heal (losses stopped), late, live (no delay), weak (nothing lower
// left)
- (void)hinttest:(NSString *)file net:(NSString *)net press:(NSString *)press out:(NSString *)png {
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	[self.player setChannels:2 rate:48000];
	if ([net isEqual:@"late"]) self.player.delay = FIRST_DELAY;
	double begin = CACurrentMediaTime();
	__block BOOL was = NO;
	__block int shown = 0;
	__block double at = 0;
	BOOL loss = [@[ @"loss", @"heal", @"weak" ] containsObject:net], late = [net isEqual:@"late"], live = [net isEqual:@"live"],
	     once = [net isEqual:@"once"], heal = [net isEqual:@"heal"];
	if ([NSProcessInfo.processInfo.arguments containsObject:@"mini"]) [self toggleMini:nil];
	[NSTimer scheduledTimerWithTimeInterval:0.1
	                                repeats:YES
	                                  block:^(NSTimer *t) {
		                                  double now = CACurrentMediaTime();
		                                  BOOL on = !self.hint.hidden;
		                                  if (on != was) {
			                                  was = on;
			                                  if (on) {
				                                  at = now;
				                                  shown++;
				                                  printf("%5.1f shown: %s | %s | [%s] [%s]\n", now - begin,
				                                         self.hintTitle.stringValue.UTF8String, self.hintText.stringValue.UTF8String,
				                                         self.hintYes.hidden ? "-" : self.hintYes.title.UTF8String,
				                                         self.hintNo.title.UTF8String);
			                                  } else
				                                  printf("%5.1f hidden, delay %.1f, picture %s\n", now - begin, self.player.delay,
				                                         kPic[qGet(@"picture")].name);
			                                  fflush(stdout);
		                                  }
		                                  if (on && at && now - at > 1) {
			                                  at = 0;
			                                  if (shown == 1) [self miniReport:"window" png:png];
			                                  if ([press isEqual:@"yes"]) [self.hintYes performClick:nil];
			                                  if ([press isEqual:@"no"]) [self.hintNo performClick:nil];
		                                  }
	                                  }];
	int total = heal ? 2600 : 2460;
	[NSThread detachNewThreadWithBlock:^{
		double t0 = CACurrentMediaTime() + 0.2, due = 0;
		int16_t pcm[960] = {0};
		for (int i = 0; i < total; i++) {
			double hold = i % 45 == 0 ? 0.03 + (i / 45 % 7) / 100.0 : 0;
			if (late && i % 60 == 30) hold = 0.25;
			if (live && i % 60 == 30) hold = 0.25;
			due = MAX(due, i / FPS + hold);
			double w = t0 + due - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			BOOL drop = (loss && i % 60 >= 40 && i % 60 < 43 && !(heal && i > 1300)) || (once && i >= 700 && i < 880);
			if (!drop) [self.player pushVideo:aus[i % 1260].bytes size:aus[i % 1260].length index:i & 0xffff];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [self.player pushPCM:pcm samples:480];
		}
		dispatch_sync(dispatch_get_main_queue(), ^{
			printf("end: shown %d, delay %.1f, picture %s, hint on screen %d\n", shown, self.player.delay, kPic[qGet(@"picture")].name,
			       !self.hint.hidden);
		});
		exit(0);
	}];
}

- (void)rectest:(NSString *)file out:(NSString *)png {
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	BOOL hdr = [NSProcessInfo.processInfo.arguments containsObject:@"hdr"];
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	[self.player reset];
	[self.player setHEVC:YES hdr:hdr];
	[self.player setChannels:2 rate:48000];
	int total = MIN((int)aus.count, 1300);
	NSArray *args = NSProcessInfo.processInfo.arguments;
	double begin = CACurrentMediaTime();
	if ([args containsObject:@"clip"]) self.player.replayLen = 6;
	if ([args containsObject:@"asks"]) self.player.needKeyframe = ^{ printf("keyframe asked at %.1f s\n", CACurrentMediaTime() - begin); };
	[NSThread detachNewThreadWithBlock:^{
		double t0 = CACurrentMediaTime() + 0.2, due = 0;
		int64_t pos = 0;
		srand(7);
		int16_t pcm[960];
		for (int i = 0; i < total; i++) {
			due = MAX(due, i / FPS + (i % 45 == 0 ? 0.03 + rand() % 70 / 1000.0 : rand() % 4 / 1000.0));
			double w = t0 + due - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			if (i == 90)
				dispatch_async(dispatch_get_main_queue(), ^{
					[self showSound];
					[self toggleRecording:nil];
					if ([args containsObject:@"press"])
						[self.player snapshot:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-press.png"]];
				});
			if ([args containsObject:@"mini"])
				dispatch_async(dispatch_get_main_queue(), ^{
					NSString * (^name)(NSString *) = ^(NSString *x) {
						return [png stringByReplacingOccurrencesOfString:@".png" withString:x];
					};
					if (i == 60) {
						[self miniReport:"before" png:nil];
						[self toggleMini:nil];
					}
					if (i == 130) [self showSound];
					if (i == 150) [self miniReport:"mini" png:name(@"-mini.png")];
					if (i == 200) {
						[self.mini setFrame:NSMakeRect(300, 300, 640, 360) display:YES];
						NSPoint c = NSMakePoint(200, 250);
						[self.mini sendEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
						                                        location:c
						                                   modifierFlags:0
						                                       timestamp:0
						                                    windowNumber:self.mini.windowNumber
						                                         context:nil
						                                     eventNumber:0
						                                      clickCount:2
						                                        pressure:1]];
					}
					if (i == 260) {
						[self miniReport:"after double click" png:name(@"-big.png")];
						[self.win toggleFullScreen:nil];
					}
					if (i == 380) {
						[self miniReport:"full screen" png:nil];
						[self toggleMini:nil];
					}
					if (i == 520) [self miniReport:"mini from full screen" png:nil];
					if (i == 530) {
						[self.mini setFrame:NSMakeRect(300, 300, 288, 162) display:YES];
						[self showSound];
					}
					if (i == 560) [self miniReport:"smallest" png:name(@"-small.png")];
					if (i == 562) [NSApp hide:nil];
					if (i == 590) [NSApp unhideWithoutActivation];
					if (i == 640) {
						[self miniReport:"other app in front" png:nil];
						[self showHome:@"test"];
					}
					if (i == 690) {
						NSUInteger h = [self.win.contentView.subviews indexOfObject:self.home];
						printf("home at %lu of %lu, %s\n", h, self.win.contentView.subviews.count,
						       NSStringFromRect(self.home.frame).UTF8String);
						[self miniReport:"session ended" png:nil];
						self.home.hidden = YES;
					}
				});
			if (i == 300) dispatch_async(dispatch_get_main_queue(), ^{ [self screenshot:nil]; });
			if (i == 180)
				dispatch_async(dispatch_get_main_queue(), ^{
					[self shot:self.win.contentView to:png];
					printf("after start: %s, recording %d\n", self.badgeText.stringValue.UTF8String, self.recording);
				});
			if (i == 500 && [NSProcessInfo.processInfo.arguments containsObject:@"quit"]) { // quitting the app in the middle of a recording
				atomic_store(&gRunning, true);
				atomic_store(&gWant, true);
				dispatch_async(self.ctl, ^{
					while (atomic_load(&gWant)) usleep(10000);
					[self finish:nil];
				});
				[NSApp performSelectorOnMainThread:@selector(terminate:)
				                        withObject:nil
				                     waitUntilDone:NO]; // as from the menu, not from a queue
			}
			if ([args containsObject:@"clip"] && (i == 60 || i == 880 || i == 940))
				dispatch_async(dispatch_get_main_queue(), ^{
					[self saveClip:nil];
					dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC), dispatch_get_main_queue(),
					               ^{ printf("clip at frame %d: %s\n", i, self.badgeText.stringValue.UTF8String); });
				});
			if (i == 330)
				dispatch_async(dispatch_get_main_queue(),
				               ^{ printf("after the screenshot: %s\n", self.badgeText.stringValue.UTF8String); });
			if (i == 900) {
				[self.player reset];
				[self.player setChannels:2 rate:48000];
			}
			BOOL lost = i >= 600 && i < 630;
			if (!lost) [self.player pushVideo:aus[i].bytes size:aus[i].length index:i & 0xffff];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) {
				for (int s = 0; s < 480; s++, pos++) pcm[s * 2] = pcm[s * 2 + 1] = pos % 48000 < 960 ? (pos % 48 < 24 ? 12000 : -12000) : 0;
				if (!lost) [self.player pushPCM:pcm samples:480];
			}
		}
		dispatch_sync(dispatch_get_main_queue(), ^{
			printf("before stop: %s\n", self.badgeText.stringValue.UTF8String);
			[self toggleRecording:nil];
		});
		[self.player waitSaved];
		usleep(300000);
		dispatch_sync(dispatch_get_main_queue(),
		              ^{ printf("after stop: %s, recording %d\n", self.badgeText.stringValue.UTF8String, self.recording); });
		exit(0);
	}];
}

// Frames from a file (HEVC, Annex B, with AUD) with random delays and a 3-second dropout in the middle.
- (void)selftest:(NSString *)file jitter:(double)ms out:(NSString *)png {
	NSData *d = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = d.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < d.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
		}
	LogLine(@"self-test: %lu frames, delays up to %.0f ms", (unsigned long)aus.count, ms);
	BOOL hdr = [NSProcessInfo.processInfo.arguments containsObject:@"hdr"];
	[self.player reset];
	[self.player setHEVC:YES hdr:hdr];
	[self.player setChannels:2 rate:48000];
	[NSThread detachNewThreadWithBlock:^{
		double t0 = CACurrentMediaTime();
		int16_t pcm[960];
		double due = 0;
		int half = (int)aus.count / 2;
		double rate = [NSProcessInfo.processInfo.arguments containsObject:@"fps30"] ? 30 : FPS;
		for (int i = 0; i < (int)aus.count; i++) {
			double nominal = i / rate + (arc4random_uniform(20) == 0 ? ms / 1000 : 0);
			due = MAX(due, nominal);
			if (i == half) LogLine(@"3 s dropout");
			double wait = t0 + due - CACurrentMediaTime();
			if (wait > 0) usleep(wait * 1e6);
			if (i > half && i < half + 180) continue; // packets lost
			[self.player pushVideo:aus[i].bytes size:aus[i].length index:i & 0xffff];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) {
				for (int s = 0; s < 480; s++) pcm[s * 2] = pcm[s * 2 + 1] = 0;
				[self.player pushPCM:pcm samples:480];
			}
			if (i == half - 30)
				dispatch_async(dispatch_get_main_queue(), ^{
					LogLine(@"snapshot before the dropout: %d, screen brightness headroom %.1f", [self.player snapshot:png],
					        self.win.screen.maximumExtendedDynamicRangeColorComponentValue);
				});
		}
		usleep(300000);
		dispatch_async(dispatch_get_main_queue(), ^{
			LogLine(@"snapshot after: %d", [self.player snapshot:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-2.png"]]);
			// the picture must be back in its place after the dropout: one delay behind the end of the clip, give or take half a second
			int shown = [self.player shownNumber], want = (int)aus.count - (int)((self.player.delay - 0.3) * rate);
			printf("%s frame on screen %d, expected about %d\n", abs(shown - want) <= rate / 2 ? "playback ok:" : "FAIL", shown, want);
			fflush(stdout);
			[NSApp terminate:nil];
		});
	}];
}

@end

#endif
