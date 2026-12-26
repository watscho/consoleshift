// The Mac's microphone in the PS5's voice chat
#import "AppInternal.h"
#import <AVFoundation/AVFoundation.h>
#include <chiaki/opusencoder.h>
#include <os/lock.h>

// The library's own functions for these two messages write to the connection from any thread and could mix with its heartbeat.
// Its queue is safe. The numbers are from ctrl.c.
enum { MIC_CONNECT = 0x30, MIC_TOGGLE = 0x36 };

static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT; // guards the next three, and the session while a piece of voice is being sent
static ChiakiOpusEncoder gVoice;                   // exists only while gTold
static BOOL gOpen, gTold;                          // there is a session / the PS5 knows about the microphone
static atomic_bool gTalk;                          // the voice goes out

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
	gTold = NO;
	os_unfair_lock_unlock(&gLock);
}

void closeVoice(void) {
	os_unfair_lock_lock(&gLock);
	if (gTold) chiaki_opus_encoder_fini(&gVoice);
	gOpen = gTold = NO;
	os_unfair_lock_unlock(&gLock);
}

@implementation App (Mic)

- (void)buildMic {
	self.mic = [Mic new];
	__weak App *me = self;
	self.mic.onVoice = ^(const int16_t *pcm) { [me sendVoice:pcm]; };
	self.mic.onLost = ^{
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!me.talking) return;
			[me stopMic];
			[me toast:@"The microphone stopped working"];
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
		return;
	}
	if (![self canCapture]) return;
	AVAuthorizationStatus may = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
#ifdef CONSOLESHIFT_TESTS
	if (self.mic.pretend) may = _micMay;
#endif
	if (may == AVAuthorizationStatusAuthorized)
		[self startMic];
	else if (may == AVAuthorizationStatusNotDetermined) {
		[self freeMouse]; // macOS asks in a window of its own
		[AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio
		                         completionHandler:^(BOOL ok) {
			                         LogLine(@"microphone permission: %d", ok);
			                         dispatch_async(dispatch_get_main_queue(), ^{
				                         if (ok)
					                         [self startMic];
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
	if (_talk || ![self canCapture]) return;
	_talk = YES;
	[self syncMic];
	[self.mic start:^(NSString *problem) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!self->_talk) return; // switched off meanwhile
			if (problem) {
				[self stopMic];
				[self toast:problem];
				return;
			}
			atomic_store(&gTalk, true);
			[self tellMic];
			LogLine(@"microphone on");
			[self toast:@"Microphone on"];
		});
	}];
}

- (void)stopMic {
	if (!_talk) return;
	_talk = NO;
	atomic_store(&gTalk, false);
	[self.mic stop];
	[self tellMic];
	[self syncMic];
	LogLine(@"microphone off");
}

// Tells the PS5 whether to listen. Every session begins with the microphone off. Any thread.
- (void)tellMic {
	os_unfair_lock_lock(&gLock);
	BOOL on = atomic_load(&gTalk);
	if ((on || gTold) && hold()) {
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
		drop();
	}
	os_unfair_lock_unlock(&gLock);
}

- (void)sendVoice:(const int16_t *)pcm { // the microphone's queue, a hundred times a second
	int16_t two[VOICE * 2];              // the PS5 expects two channels
	for (int i = 0; i < VOICE; i++) {
		two[i * 2] = two[i * 2 + 1] = pcm[i];
		_voicePeak = MAX(_voicePeak, abs(pcm[i]));
	}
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
	if (!_talk) return;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		if (self->_talk && !atomic_load(&gConnected)) [self stopMic];
	});
}

@end
