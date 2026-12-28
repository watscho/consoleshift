// Connecting, watching and reconnecting
#import "AppInternal.h"
#import "PSN.h"
#import "SignIn.h"
#import "Web.h"
#include <chiaki/thread.h>
#include <chiaki/videoreceiver.h>
#include <pthread/qos.h>

ChiakiLog gCLog;
ChiakiSession gSession;
dispatch_semaphore_t gQuit;
ChiakiQuitReason gReason;
atomic_bool gLive, gConnected, gRunning, gWant, gReopen, gNoVideo, gRest, gRestSent, gStopping;
atomic_int gAsked;
int picked(int picture, int fps) { return (picture + 1) * 1000 + fps; }
static ChiakiOpusDecoder gOpus;

// ---- Callbacks of the protocol library, called on its own threads

// Every thread of the library tells its name when it begins. Those that receive the picture, decrypt it and send what the player does go
// before everything else on the Mac, or a busy one makes them wait
void threadBegins(ChiakiThreadName name, void *user) {
	BOOL first = name == CHIAKI_THREAD_NAME_TAKION || name == CHIAKI_THREAD_NAME_FEEDBACK || name == CHIAKI_THREAD_NAME_GKCRYPT;
	if (first) pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
}

static bool onVideo(uint8_t *buf, size_t n, int32_t lost, bool recovered, void *user) {
	ChiakiVideoReceiver *vr = gSession.stream_connection.video_receiver;
	gApp.player.packetLoss = gSession.stream_connection.congestion_control.packet_loss; // the library counts it anew every 0.2 s
	[gApp.player pushVideo:buf size:n index:vr ? (int)vr->frame_index_cur : 0];
	return true;
}
static void onAudioSettings(uint32_t ch, uint32_t rate, void *user) { [gApp.player setChannels:ch rate:rate]; }
static void onAudio(int16_t *buf, size_t n, void *user) { [gApp.player pushPCM:buf samples:n]; }

static void onEvent(ChiakiEvent *e, void *user) {
	switch (e->type) {
		case CHIAKI_EVENT_CONNECTED:
			atomic_store(&gConnected, true);
			LogLine(@"connected");
			[gApp tellMic];
			[gApp say:@"Connected, waiting for the picture…"];
			break;
		case CHIAKI_EVENT_LOGIN_PIN_REQUEST: [gApp askLoginPin:e->login_pin_request.pin_incorrect]; break;
		case CHIAKI_EVENT_QUIT:
			gReason = e->quit.reason;
			if (e->quit.reason_str && strstr(e->quit.reason_str, "failed to initialize video")) atomic_store(&gNoVideo, true);
			LogLine(@"session over: %s (%s)", chiaki_quit_reason_string(e->quit.reason), e->quit.reason_str ?: "-");
			dispatch_semaphore_signal(gQuit);
			break;
		case CHIAKI_EVENT_KEYBOARD_OPEN:
		case CHIAKI_EVENT_KEYBOARD_TEXT_CHANGE:
		case CHIAKI_EVENT_KEYBOARD_REMOTE_CLOSE: [gApp keyboardEvent:e]; break;
		case CHIAKI_EVENT_HOLEPUNCH: // the PS5 has let us in, now the picture needs a way of its own
			LogLine(@"a way for the picture: %@", e->data_holepunch.finished ? @"open" : @"looking for it");
			[gApp say:e->data_holepunch.finished ? @"Connecting to the PS5…" : @"Looking for a direct way for the picture…"];
			break;
		case CHIAKI_EVENT_REGIST: break; // it carries keys and never comes, see oneSession:
		default: [gApp.pad event:e]; break;
	}
}
static void onHaptics(uint8_t *buf, size_t n, void *user) { [gApp.pad haptics:buf size:n]; }

NSString *refusal(uint32_t r, NSString *name) {
	if (r == CHIAKI_RP_APPLICATION_REASON_IN_USE)
		return @"Another device is already connected to the PS5 through Remote Play. Disconnect it and try again.";
	if (r == CHIAKI_RP_APPLICATION_REASON_REGIST_FAILED || r == CHIAKI_RP_APPLICATION_REASON_INVALID_PSN_ID)
		return [NSString stringWithFormat:@"The PS5 no longer recognizes “%@”. Delete it here and add it again with a new code.", name];
	return [NSString stringWithFormat:@"The PS5 refused “%@” (code %x). Most likely another account is active on the console: choose that "
	                                  @"one here, or switch accounts on the PS5.",
	                                  name, r];
}

@implementation App (Session)

- (void)disconnect:(id)x {
	if (!atomic_load(&gRunning) || [self slip:@"Press ⌘L again to go back to the accounts"]) return;
	atomic_store(&gWant, false);
	_quitRest = 0;
	[self say:@"Disconnecting…"];
	self.cancelBtn.hidden = YES;
}

// We connect only on the button. If the link drops while watching, the same account reconnects by itself;
// if the PS5 itself refuses, we go back to the list instead of knocking forever.
- (void)view:(NSDictionary *)acc {
	if (!acc || atomic_load(&gRunning) || ![self readyFor:acc then:^{ [self view:[self find:acc[@"uid"]]]; }]) return;
	atomic_store(&gRunning, true);
	atomic_store(&gWant, true);
	atomic_store(&gRest, false);
	atomic_store(&gRestSent, false);
	_mayWake = YES;
	_wakeFailed = NO;
	_byPSN = wayOf(acc) == WAY_PSN;
	_calls = 0;
	_noUse = nil;
	_newToken = NO;
	_duid = nil; // maybe of another account
	_expect = 0;
	_typeBad = 0;
	_hintMuted = NO;
	_hintOff = 0;
	_tipSeen = NO;
	_carGame = self.keys.layouts.count > 1;
	[self forgetNet];
	[self.pairWin close];
	[self.sign.window close];
	NSDictionary *k = [acc copy];
	NSString *name = k[@"name"];
	self.home.hidden = YES;
	self.watching = name;
	self.win.title = [@"ConsoleShift: " stringByAppendingString:name];
	LogLine(@"watching with an account from the list, %@", wayName(wayOf(k)));
	[self keepLines:YES];
	[self syncPad];
	_activity = [NSProcessInfo.processInfo
	    beginActivityWithOptions:NSActivityUserInitiated | NSActivityIdleDisplaySleepDisabled | NSActivityLatencyCritical
	                      reason:@"Watching PS5"];
	dispatch_async(self.ctl, ^{
		double pause = 2;
		int refused = 0;
		NSString *msg = nil;
		self->_tries = 0;
		while (atomic_load(&gWant)) {
			atomic_store(&gAppReason, 0);
			double shown = [self oneSession:k];
			if (gReason != CHIAKI_QUIT_REASON_NONE && gReason != CHIAKI_QUIT_REASON_SESSION_REQUEST_UNKNOWN &&
			    gReason != CHIAKI_QUIT_REASON_SESSION_REQUEST_RP_IN_USE && gReason != CHIAKI_QUIT_REASON_SESSION_REQUEST_CONNECTION_REFUSED)
				self->_lastEnd = CACurrentMediaTime();
			if (!atomic_load(&gWant)) break;
			if (self->_noUse) {
				msg = self->_noUse;
				break;
			}
			if (wayOf(k) == WAY_PSN && shown > 0 && gReason == CHIAKI_QUIT_REASON_STREAM_CONNECTION_REMOTE_SHUTDOWN) {
				msg = @"The PS5 was turned off or put in rest mode."; // a call through PSN would turn it on again
				break;
			}
			if (atomic_exchange(&gReopen, false)) {
				pause = 2;
				refused = 0;
				[self say:@"Changing quality…"];
				usleep(500000);
				continue;
			}
			if (atomic_exchange(&gNoVideo, false) && !(qGet(@"picture") == PIC_1080 && qGet(@"fps") == 60)) {
				NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
				[u setInteger:PIC_1080 forKey:@"picture"];
				[u setInteger:60 forKey:@"fps"];
				LogLine(@"the console did not start this quality, going back to 1080p");
				refused = 0;
				[self say:@"The PS5 couldn't start this quality, going back to 1080p…"];
				usleep(3000000);
				continue;
			}
			if (shown < 0) {
				msg = [NSString stringWithFormat:@"The key for “%@” can't be read. Delete the account and add it again.", name];
				break;
			}
			uint32_t r = atomic_load(&gAppReason);
			if (shown > 0) refused = 0;
			if (r && r != CHIAKI_RP_APPLICATION_REASON_CRASH &&
			    ++refused >= (self->_wokeAt && CACurrentMediaTime() - self->_wokeAt < 60 ? 15
			                  : r != CHIAKI_RP_APPLICATION_REASON_IN_USE                 ? 2
			                  : [self ours]                                              ? 15
			                                                                             : 5)) {
				msg = refusal(r, name);
				break;
			}
			pause = shown > 20 || refused ? 2 : MIN(pause * 1.5, 10); // after normal watching, reconnect at once
			for (int i = 0; i < pause * 10 && atomic_load(&gWant); i++) usleep(100000);
		}
		[self finish:msg];
	});
}

// End of watching: back to the list
- (void)finish:(NSString *)msg {
	dispatch_sync(dispatch_get_main_queue(), ^{ [self stopRecording]; });
	[self.player reset];
	[self.player waitSaved];
	dispatch_async(dispatch_get_main_queue(), ^{
		atomic_store(&gRunning, false);
		atomic_store(&gWant, false);
		atomic_store(&gRest, false);
		[self keepLines:NO];
		if (self->_activity) [NSProcessInfo.processInfo endActivity:self->_activity];
		self->_activity = nil;
		if (atomic_load(&gStopping)) {
			[NSApp replyToApplicationShouldTerminate:YES];
			return;
		}
		[self stopMic];
		BOOL quit = self->_quitRest > 0, sent = atomic_exchange(&gRestSent, false);
		self->_quitRest = 0;
		if (quit && sent) return [NSApp terminate:nil];
		BOOL blind = wayOf(self.recent.firstObject) == WAY_PSN; // nobody tells when it is asleep
		if (sent && !blind) [self expect:620];
		[self showHome:msg
		                   ?: quit        ? @"Couldn't put the PS5 in rest mode: no connection to it. ConsoleShift is still open."
		                  : sent && blind ? @"The PS5 is going into rest mode."
		                                  : nil];
#ifdef CONSOLESHIFT_TESTS
		if (self->_testShot) {
			[self shot:self.win.contentView to:self->_testShot];
			[NSApp terminate:nil];
		}
#endif
	});
}

// For about 8 s after our own session the PS5 still answers "busy"; that is not someone else's connection
- (BOOL)ours {
	return _lastEnd && CACurrentMediaTime() - _lastEnd < 45;
}

// Wake the PS5 and wait until it answers "on"
- (BOOL)wake:(NSData *)key at:(const char *)ip console:(const char *)mine {
	[self say:@"Turning the PS5 on…"];
	LogLine(@"the console sleeps, waking it");
	double t0 = CACurrentMediaTime(), sent = 0;
	while (atomic_load(&gWant) && CACurrentMediaTime() - t0 < gWakeWait) {
		if (CACurrentMediaTime() - sent > 5) {
			sent = CACurrentMediaTime();
			if (!wakePS5(ip, key)) LogLine(@"wake-up signal not sent");
		}
		usleep(700000);
		Found f = {0};
		if ((_far ? askPS5(ip, mine, &f) : findPS5(ip, mine, NO, &f)) && f.code == 200) {
			_wokeAt = CACurrentMediaTime();
			LogLine(@"the console turned on in %.0f s", _wokeAt - t0);
			return YES;
		}
	}
	if (atomic_load(&gWant)) {
		_wakeFailed = YES;
		LogLine(@"the console did not wake up");
	}
	_mayWake = NO;
	return NO;
}

// The console let this account in, so it is the right one: only now its address and number are worth keeping
- (void)met:(Found)f with:(NSString *)uid {
	NSString *ip = @(f.ip), *number = @(f.id);
	dispatch_async(dispatch_get_main_queue(), ^{
		NSMutableDictionary *a = [self find:uid];
		if (!a || ([ip isEqual:a[@"host"]] && (!number.length || [number isEqual:a[@"console"]]))) return;
		a[@"host"] = ip;
		if (number.length) a[@"console"] = number;
		saveAccounts(self.accounts);
	});
}

// The PS5 on the home network, awake. NO: it is not there now, and the screen says so.
- (BOOL)search:(NSDictionary *)k found:(Found *)f {
	if (!_wakeFailed) [self say:@"Looking for the PS5…"];
	// neighbouring addresses are not asked every time, about once a minute
	if (!findPS5([k[@"host"] UTF8String], [k[@"console"] UTF8String], _tries++ % 6 == 0, f)) {
		if (f->other) LogLine(@"a PS5 answered, but not the one of this account");
		[self say:f->other ? @"This is not the PS5 the account was added on. Turn yours on and I'll connect automatically.\n\n"
		                     @"To play on this one, add the account again."
		                   : @"The PS5 isn't on the network. Turn it on and I'll connect automatically.\n\n"
		                     @"Not at home? Go back and choose Online next to the account."];
		return NO;
	}
	_tries = 0;
	return f->code != 620 || [self rouse:k[@"regist_key"] at:f];
}

// It answered from its rest mode. NO: it stays there, and the screen says why.
- (BOOL)rouse:(NSData *)key at:(Found *)f {
	if (atomic_exchange(&gRest, false)) {
		atomic_store(&gRestSent, true);
		atomic_store(&gWant, false);
		return NO;
	} // already asleep
	if (_mayWake && [self wake:key at:f->ip console:f->id]) return YES;
	[self say:_wakeFailed
	              ? [@"The PS5 didn't turn on. Turn it on yourself and I'll connect automatically.\n\n" stringByAppendingString:kWakeHint]
	              : @"The PS5 is in rest mode. Turn it on and I'll connect automatically."];
	return NO;
}

// One session from the search to the disconnect. Returns how many seconds the picture was on.
- (double)oneSession:(NSDictionary *)k {
	atomic_store(&gReopen, false);
	atomic_store(&gAsked, 0);
	atomic_store(&gConnected, false);
	atomic_store(&gNoVideo, false);
	gReason = CHIAKI_QUIT_REASON_NONE;
	NSData *rk = k[@"regist_key"], *mo = k[@"rp_key"];
	if (rk.length != 16 || mo.length != 16) return -1;
	Route way = wayOf(k);
	_far = way != WAY_LOCAL;
	Found f = {0};
	ChiakiHolepunchSession hole = NULL;
	if (way == WAY_PSN ? !(hole = [self call:k found:&f]) : way == WAY_ADDRESS ? ![self ask:k found:&f] : ![self search:k found:&f])
		return 0;
	_mayWake = _wakeFailed = NO; // wake only after Connect: if the PS5 was put to rest while watching, it must stay asleep
	[self say:atomic_load(&gRest) ? @"Putting the PS5 in rest mode…" : @"Connecting to the PS5…"];
	[self.player reset];

	// Through PSN the message that turns the PS5's keyboard on is also the one that asks for the picture. The library sends it too early
	// for that, and the PS5 ends its stream before anybody has seen it
	ChiakiConnectInfo ci = {.ps5 = true,
	                        .host = f.ip,
	                        .holepunch_session = hole, // with it the library makes keys for this session only, the saved ones stay
	                        .video_profile_auto_downgrade = true,
	                        .packet_loss_max = 0.05,
	                        .enable_idr_on_fec_failure = true,
	                        .enable_dualsense = (self.pad.on && self.pad.isDualSense) || _asDualSense || _carGame,
	                        .enable_keyboard = !hole && [self canType] && _typeBad < 2};
	memcpy(ci.regist_key, rk.bytes, 16);
	memcpy(ci.morning, mo.bytes, 16);
	if (hole) memcpy(ci.psn_account_id, [k[@"account"] bytes], sizeof ci.psn_account_id);
	atomic_store(&gReopen, false); // what was chosen on the way here needs no other connection
	int pic = qGet(@"picture"), fps = qGet(@"fps");
	atomic_store(&gAsked, picked(pic, fps));
	unsigned mbit = kPic[pic].mbit;
	ci.video_profile = (ChiakiConnectVideoProfile){
	    .width = kPic[pic].w, .height = kPic[pic].h, .max_fps = fps, .bitrate = mbit * 1000, .codec = kPic[pic].codec};
	LogLine(@"asking the PS5 for: %@, %d fps, up to %u Mbit/s", qName(@"picture", pic), fps, mbit);
	[self.player setHEVC:YES hdr:kPic[pic].codec == CHIAKI_CODEC_H265_HDR];
	self.player.startFps = fps;
	atomic_store(&gConnected, false);
	gReason = CHIAKI_QUIT_REASON_NONE;
	while (!dispatch_semaphore_wait(gQuit, DISPATCH_TIME_NOW)) {}

	ChiakiErrorCode err = chiaki_session_init(&gSession, &ci, &gCLog);
	if (err != CHIAKI_ERR_SUCCESS) {
		LogLine(@"session not created: %s", chiaki_error_string(err));
		free(hole); // the library has closed it already
		return 0;
	}
	openVoice();
	chiaki_opus_decoder_init(&gOpus, &gCLog);
	chiaki_opus_decoder_set_cb(&gOpus, onAudioSettings, onAudio, NULL);
	ChiakiAudioSink sink;
	chiaki_opus_decoder_get_sink(&gOpus, &sink);
	chiaki_session_set_audio_sink(&gSession, &sink);
	ChiakiAudioSink hs = {.frame_cb = onHaptics};
	chiaki_session_set_haptics_sink(&gSession, &hs);
	chiaki_session_set_event_cb(&gSession, onEvent, NULL);
	chiaki_session_set_video_sample_cb(&gSession, onVideo, NULL);
	double first = 0, met = 0; // when the picture was there, and when the PS5 let us in
	if (chiaki_session_start(&gSession) == CHIAKI_ERR_SUCCESS) {
		atomic_store(&gLive, true);
		[self.pad beginSession];
		BOOL asked = NO;
		double restAt = 0;
		while (dispatch_semaphore_wait(gQuit, dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC))) {
			double now = CACurrentMediaTime(), lv = self.player.lastVideo;
			if (!met && atomic_load(&gConnected)) {
				met = now;
				if (way == WAY_LOCAL) [self met:f with:k[@"uid"]];
				[self.router watch:@(f.ip)];
				uint64_t us = gSession.rtt_us;
				double rtt = us == 1000 ? 0 : us / 1e6; // exactly 1000 is what the library puts there when it could not measure
				dispatch_async(dispatch_get_main_queue(), ^{ self->_rtt = rtt; });
				LogLine(@"packets of up to %u bytes from the PS5 and %u to it, %@", gSession.mtu_in, gSession.mtu_out,
				        rtt ? @"measured" : @"a guess");
			}
			uint64_t live = atomic_load(&gSession.stream_connection.takion.send_buffer.rtt_us); // the PS5 confirms a packet every second
			if (met && live) dispatch_async(dispatch_get_main_queue(), ^{ self->_rtt = live / 1e6; });
			if (!restAt && atomic_load(&gRest) && atomic_load(&gConnected)) { // rest command; the PS5 closes the session itself
				restAt = now;
				ChiakiErrorCode g = chiaki_session_goto_bed(&gSession);
				LogLine(@"rest command: %s", chiaki_error_string(g));
				atomic_store(&gRest, false);
				atomic_store(&gRestSent, g == CHIAKI_ERR_SUCCESS);
				atomic_store(&gWant, false);
			}
			if (restAt && now - restAt < 6) continue;
			if (lv && !first && !restAt) {
				first = now;
				_calls = 0;
				[self say:nil];
				dispatch_async(dispatch_get_main_queue(), ^{
					if (![self tellQuiet]) [self showTip];
					[self find:k[@"uid"]][@"last"] = NSDate.date;
					saveAccounts(self.accounts);
				});
			}
			BOOL lost = pictureLost(met, lv, now);
			if ((lost || !atomic_load(&gWant) || atomic_load(&gReopen)) && !asked) {
				asked = YES;
				if (lost) {
					LogLine(@"no picture, reconnecting");
					if (lv) dispatch_async(dispatch_get_main_queue(), ^{ [self noteLost:YES late:NO need:0 by:(Blame){0}]; });
				}
				if (hole && !atomic_load(&gConnected)) { // or stopping waits until the library is done with looking for a way
					webStop();
					chiaki_holepunch_main_thread_cancel(hole, false);
				}
				chiaki_session_stop(&gSession);
			}
		}
		[self.pad endSession];
		[self.router stop];
		atomic_store(&gLive, false);
		chiaki_session_join(&gSession);
	}
	closeVoice();
	chiaki_session_fini(&gSession);
	free(hole);
	chiaki_opus_decoder_fini(&gOpus);
	double shown = first ? CACurrentMediaTime() - first : 0;
	atomic_store(&gConnected, false);
	atomic_store(&gAsked, 0);
	dispatch_async(dispatch_get_main_queue(), ^{
		[self endTyping:@"the connection ended"];
		[self micWithout:20];
	});
	if (first)
		_typeBad = 0;
	else if (ci.enable_keyboard && gReason >= CHIAKI_QUIT_REASON_CTRL_UNKNOWN && !atomic_load(&gAppReason) && ++_typeBad == 2)
		LogLine(@"no picture twice, connecting without the PS5's keyboard"); // better no typing than no picture
	if (way == WAY_PSN && !first && atomic_load(&gWant) && !atomic_load(&gAppReason)) [self noPicture];
	if (atomic_load(&gWant)) {
		if (atomic_load(&gAppReason) && atomic_load(&gAppReason) != CHIAKI_RP_APPLICATION_REASON_IN_USE)
			[self say:@"The PS5 refused, trying again…"];
		else if (gReason == CHIAKI_QUIT_REASON_SESSION_REQUEST_RP_IN_USE)
			[self say:[self ours] ? @"The PS5 is still closing the last connection. Wait a few seconds…"
			                      : @"The PS5 is busy: still closing the last connection, or another device is connected. Trying again…"];
		else if (gReason == CHIAKI_QUIT_REASON_SESSION_REQUEST_CONNECTION_REFUSED)
			[self say:@"The PS5 won't let us in. Check that Remote Play is turned on."];
		else if (way == WAY_ADDRESS && !met && gReason == CHIAKI_QUIT_REASON_SESSION_REQUEST_UNKNOWN)
			[self sayNoHome];
		else
			[self say:@"Connection lost, reconnecting…"];
	}
	return shown;
}

@end
