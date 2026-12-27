// The Mac's microphone in the PS5's voice chat
#import "AppInternal.h"
#import <AVFoundation/AVFoundation.h>
#include <chiaki/opusencoder.h>
#include <os/lock.h>

// The library's own functions for these two messages write to the connection from any thread and could mix with its heartbeat.
// Its queue is safe. The numbers are from ctrl.c.
enum { MIC_CONNECT = 0x30, MIC_TOGGLE = 0x36 };

static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT; // guards the next lines, and the session while a piece of voice is being sent
static ChiakiOpusEncoder gVoice;                   // exists only while gTold
static BOOL gOpen, gTold, gOn;                     // there is a session / the PS5 knows about the microphone / and listens to it
static atomic_bool gTalk;                          // the microphone is open and the PS5 listens
static atomic_bool gHeard;                         // the voice goes out, otherwise silence
static float gGate;                                // how much of it, from 0 to 1; the microphone's queue

#define LAST_WORD 0.2 // seconds the voice still goes out after the key: fingers are quicker than words
double gIdle = 300;   // seconds without the key until the microphone closes; tests do not wait that long

// The session cannot get past its end while this is held, so its network part is still there
static BOOL hold(void) {
	ChiakiStreamConnection *c = &gSession.stream_connection;
	if (!gOpen) return NO;
	chiaki_mutex_lock(&c->feedback_sender_mutex);
	if (c->feedback_sender_active) return YES;
	chiaki_mutex_unlock(&c->feedback_sender_mutex);
	return NO;
}
static void drop(void) { chiaki_mutex_unlock(&gSession.stream_connection.feedback_sender_mutex); }

void openVoice(void) {
	os_unfair_lock_lock(&gLock);
	gOpen = YES;
	gTold = gOn = NO;
	os_unfair_lock_unlock(&gLock);
}

void closeVoice(void) {
	os_unfair_lock_lock(&gLock);
	if (gTold) chiaki_opus_encoder_fini(&gVoice);
	gOpen = gTold = gOn = NO;
	os_unfair_lock_unlock(&gLock);
}

@implementation App (Mic)

- (void)buildMic {
	self.mic = [Mic new];
	__weak App *me = self;
	self.mic.onVoice = ^(const int16_t *pcm) { [me sendVoice:pcm]; };
	self.mic.onLost = ^{
		dispatch_async(dispatch_get_main_queue(), ^{
			App *a = me;
			if (!a || (!a->_talk && !a->_ajar)) return;
			[a stopMic];
			[a toast:@"The microphone stopped working"];
		});
	};
	[self syncMic];
}

- (BOOL)talking {
	return _talk;
}

- (void)syncMic {
	self.micBtn.image = [NSImage imageWithSystemSymbolName:_talk ? @"mic.fill" : @"mic.slash.fill" accessibilityDescription:@"Microphone"];
	self.micBtn.contentTintColor = _talk ? NSColor.controlAccentColor : nil;
	self.micBtn.toolTip = _talk ? @"The voice chat on the PS5 hears you. Click to turn the microphone off (⌘T)"
	                            : @"Talk in the voice chat on the PS5 with the Mac's microphone (⌘T)";
}

- (void)toggleMic:(id)x {
	if (_talk) {
		[self stopMic];
		[self toast:@"Microphone off"];
	} else if (_ajar) { // it is open for the key already
		_talk = YES;
		_ajar = NO;
		atomic_store(&gHeard, true);
		[self syncMic];
		if (_works) [self toast:@"Microphone on"];
	} else
		[self mayListen:^{ [self startMic]; }];
}

- (void)mayListen:(void (^)(void))then {
	if (![self canCapture]) return;
	AVAuthorizationStatus may = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
#ifdef CONSOLESHIFT_TESTS
	if (self.mic.pretend) may = _micMay;
#endif
	if (may == AVAuthorizationStatusAuthorized)
		then();
	else if (may == AVAuthorizationStatusNotDetermined) {
		[self freeMouse]; // macOS asks in a window of its own
		[AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio
		                         completionHandler:^(BOOL ok) {
			                         LogLine(@"microphone permission: %d", ok);
			                         dispatch_async(dispatch_get_main_queue(), ^{
				                         if (ok)
					                         then();
				                         else
					                         [self toast:@"The microphone is not allowed"];
			                         });
		                         }];
	} else
		[self micRefused:may == AVAuthorizationStatusRestricted];
}

- (void)micRefused:(BOOL)rules {
	[self freeMouse];
	NSAlert *a = [NSAlert new];
	a.messageText = @"The microphone is not allowed";
	a.informativeText = rules ? @"The rules of this Mac don't let apps use the microphone. Its administrator can change that."
	                          : @"Turn on ConsoleShift in System Settings → Privacy & Security → Microphone, then try again.";
	if (!rules) [a addButtonWithTitle:@"Open Settings"];
	[a addButtonWithTitle:rules ? @"OK" : @"Cancel"];
	[a beginSheetModalForWindow:self.mini ?: self.win
	          completionHandler:^(NSModalResponse r) {
		          if (rules || r != NSAlertFirstButtonReturn) return;
		          NSString *u = @"x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Microphone";
		          [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:u]];
	          }];
}

- (void)startMic {
	if (_talk || _ajar || ![self canCapture]) return;
	_talk = YES;
	[self openMic];
}

- (void)openMic {
	double from = CACurrentMediaTime();
	[self syncMic];
	[self.mic start:^(NSString *problem) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!self->_talk && !self->_ajar) return; // switched off meanwhile
			if (problem) {
				[self stopMic];
				[self toast:problem];
				return;
			}
			self->_works = YES;
			atomic_store(&gHeard, self->_talk || self->_press);
			atomic_store(&gTalk, true);
			[self tellMic];
			LogLine(@"microphone on%@, ready after %.2f s", self->_talk ? @"" : @" for a key", CACurrentMediaTime() - from);
			if (self->_talk)
				[self toast:@"Microphone on"];
			else
				[self showRec];
		});
	}];
}

- (void)stopMic {
	if (!_talk && !_ajar) return;
	_talk = _ajar = _works = NO;
	atomic_store(&gTalk, false);
	atomic_store(&gHeard, false);
	[self.mic stop];
	[self tellMic];
	[self syncMic];
	[self showRec];
	LogLine(@"microphone off");
}

// ---- Talking while a key is held

// Opening the microphone takes a moment, and the first word would be lost every time. So only the first press opens it. When the key is let
// go, it stays open and silence goes out instead of the voice, until the game loses the mouse or nobody has talked for a while.
- (void)talkKey:(BOOL)down {
	if (_press == down) return;
	_press = down;
	int n = ++_presses;
	if (_talk) return; // heard anyway
	if (!down) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, LAST_WORD * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
			if (self->_presses == n && !self->_talk) atomic_store(&gHeard, false);
		});
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, gIdle * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
			if (self->_presses == n) [self leaveMic];
		});
	} else if (_ajar)
		atomic_store(&gHeard, _works);
	else
		[self mayListen:^{
			if (!self->_press) return [self toast:@"Click the picture, then hold the key to talk"]; // macOS asked meanwhile
			self->_ajar = YES;
			[self openMic];
		}];
	if (down && _ajar) _toastEnd = 0; // this is what the user wants to see now
	[self showRec];
}

- (void)leaveMic {
	if (_ajar) [self stopMic];
}

- (NSString *)talkSign { // in the corner while the key is held
	return !_press || !_ajar ? nil : _works ? @"Microphone on" : @"Starting the microphone…";
}

- (void)pickTalkKey:(id)x {
	[self editKeys:nil];
	[self.keysEditor showKey:@"mic"];
}

// Tells the PS5 whether to listen. Every session begins with the microphone off. Any thread.
- (void)tellMic {
	os_unfair_lock_lock(&gLock);
	BOOL on = atomic_load(&gTalk);
	if (on != gOn && hold()) {
		if (!gTold) {
			ChiakiAudioHeader h;
			chiaki_audio_header_set(&h, 2, 16, 48000, VOICE);
			chiaki_opus_encoder_init(&gVoice, &gCLog);
			chiaki_opus_encoder_header(&h, &gVoice, &gSession);
			const uint8_t c[2] = {0};
			chiaki_ctrl_send_message(&gSession.ctrl, MIC_CONNECT, c, 2);
			gTold = YES;
		}
		const uint8_t t[4] = {0, 1, !on, 89};
		chiaki_ctrl_send_message(&gSession.ctrl, MIC_TOGGLE, t, 4);
		gOn = on;
		drop();
	}
	os_unfair_lock_unlock(&gLock);
}

- (void)sendVoice:(const int16_t *)pcm {                          // the microphone's queue, a hundred times a second
	int16_t two[VOICE * 2];                                       // the PS5 expects two channels
	float to = atomic_load(&gHeard), step = (to - gGate) / VOICE; // over 10 ms, or it would click
	for (int i = 0; i < VOICE; i++) {
		two[i * 2] = two[i * 2 + 1] = pcm[i] * (gGate += step);
		_voicePeak = MAX(_voicePeak, abs(pcm[i]));
	}
	gGate = to;
	os_unfair_lock_lock(&gLock);
	if (atomic_load(&gTalk) && gTold && hold()) {
		chiaki_opus_encoder_frame(two, &gVoice);
		drop();
		_voiceSent++;
	}
	os_unfair_lock_unlock(&gLock);
	if (++_voiceAll < 1000) return;
	LogLine(@"microphone: sent %d of the last %d pieces, loudest %.0f dB", _voiceSent, _voiceAll, 20 * log10(MAX(_voicePeak, 1) / 32768.0));
	_voiceSent = _voiceAll = _voicePeak = 0;
}

// The connection is gone. A quick reconnect goes on with the talk, but nobody should be heard by surprise an hour later.
- (void)micWithout:(double)seconds {
	if (!_talk && !_ajar) return;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		if (!atomic_load(&gConnected)) [self stopMic];
	});
}

@end
