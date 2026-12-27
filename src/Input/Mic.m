#import "Mic.h"
#import "Devices.h"
#import "Log.h"
#import <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>

#define RATE 48000
#define RING 16384             // samples, a power of two
enum { PART = 4096 };          // the most macOS gives at once
enum { SPEAKER = 0, EAR = 1 }; // the two sides of the audio unit

@implementation Mic {
	dispatch_queue_t _q;
	dispatch_source_t _more, _watch;
	AudioUnit _au;
	NSString *_ear, *_speaker; // what the user chose, nil: the devices of macOS
	AudioObjectID _in, _out;   // what it was opened with
	int _opened;               // for the tests
	BOOL _on;
	int _bad; // checks in a row without sound
	int16_t _ring[RING], _part[PART];
	atomic_uint _put;     // samples written so far, by the audio thread
	unsigned _got, _seen; // samples handed on, and samples written by the last check
}

// ---- The audio thread: no locks, no memory requests

static void put(__unsafe_unretained Mic *m, const int16_t *pcm, unsigned n) {
	unsigned at = atomic_load_explicit(&m->_put, memory_order_relaxed);
	for (unsigned i = 0; i < n; i++) m->_ring[(at + i) % RING] = pcm[i];
	atomic_store_explicit(&m->_put, at + n, memory_order_release);
	dispatch_source_merge_data(m->_more, 1);
}

static OSStatus heard(void *me, AudioUnitRenderActionFlags *f, const AudioTimeStamp *t, UInt32 bus, UInt32 n, AudioBufferList *none) {
	__unsafe_unretained Mic *m = (__bridge Mic *)me;
	if (n > PART) return kAudioUnitErr_TooManyFramesToProcess;
	AudioBufferList b = {1, {{1, n * 2, m->_part}}};
	OSStatus e = AudioUnitRender(m->_au, f, t, bus, n, &b);
	if (!e) put(m, m->_part, n);
	return e;
}

static OSStatus silence(void *me, AudioUnitRenderActionFlags *f, const AudioTimeStamp *t, UInt32 bus, UInt32 n, AudioBufferList *b) {
	for (UInt32 i = 0; i < b->mNumberBuffers; i++) memset(b->mBuffers[i].mData, 0, b->mBuffers[i].mDataByteSize);
	*f |= kAudioUnitRenderAction_OutputIsSilence;
	return noErr;
}

// ---- Everything else runs on _q

- (instancetype)init {
	self = [super init];
	_q = dispatch_queue_create("mic", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
	_more = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD, 0, 0, _q);
	__weak Mic *me = self;
	dispatch_source_set_event_handler(_more, ^{ [me drain]; });
	dispatch_resume(_more);
	return self;
}

- (void)drain {
	unsigned in = atomic_load_explicit(&_put, memory_order_acquire);
	if (!_on) _got = in;
	if (in - _got > RATE / 5) _got = in - VOICE; // more than 0.2 s behind: old words would only add delay
	for (; in - _got >= VOICE; _got += VOICE) {
		int16_t v[VOICE];
		for (unsigned i = 0; i < VOICE; i++) v[i] = _ring[(_got + i) % RING];
		if (self.onVoice) self.onVoice(v);
	}
}

- (NSString *)open {
	_got = _seen = atomic_load(&_put);
	_in = soundDevice(_ear, YES);
	_out = soundDevice(_speaker, NO);
	_opened++;
#ifdef CONSOLESHIFT_TESTS
	if (self.pretend) return self.pretend.length ? self.pretend : nil;
#endif
	if (_in == kAudioObjectUnknown) return @"No microphone is connected";
	// The unit of macOS for calls. It hears what the speakers play and takes that out of the voice, so it has to know where the game plays.
	AudioComponentDescription d = {kAudioUnitType_Output, kAudioUnitSubType_VoiceProcessingIO, kAudioUnitManufacturer_Apple};
	AudioStreamBasicDescription a = {.mSampleRate = RATE,
	                                 .mFormatID = kAudioFormatLinearPCM,
	                                 .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
	                                 .mBytesPerPacket = 2,
	                                 .mFramesPerPacket = 1,
	                                 .mBytesPerFrame = 2,
	                                 .mChannelsPerFrame = 1,
	                                 .mBitsPerChannel = 16};
	AURenderCallbackStruct hear = {heard, (__bridge void *)self}, play = {silence, NULL};
	AUVoiceIOOtherAudioDuckingConfiguration duck = {false, kAUVoiceIOOtherAudioDuckingLevelMin}; // do not turn the game down
	UInt32 yes = 1, most = PART;
	AudioComponent c = AudioComponentFindNext(NULL, &d);
	OSStatus e = c ? AudioComponentInstanceNew(c, &_au) : kAudioUnitErr_NoConnection;
	__block int step = 0;
	OSStatus (^set)(OSStatus, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement, const void *,
	                UInt32) = ^(OSStatus before, AudioUnitPropertyID p, AudioUnitScope s, AudioUnitElement side, const void *v, UInt32 n) {
		if (before) return before;
		step++;
		return AudioUnitSetProperty(self->_au, p, s, side, v, n);
	};
	e = set(e, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, EAR, &yes, sizeof yes);
	e = set(e, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, SPEAKER, &yes, sizeof yes);
	if (_in != usualDevice(YES)) e = set(e, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, EAR, &_in, sizeof _in);
	if (_out != usualDevice(NO)) e = set(e, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, SPEAKER, &_out, sizeof _out);
	e = set(e, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, EAR, &a, sizeof a);
	e = set(e, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, SPEAKER, &a, sizeof a);
	e = set(e, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &most, sizeof most);
	e = set(e, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, EAR, &hear, sizeof hear);
	e = set(e, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, SPEAKER, &play, sizeof play);
	if (!e) AudioUnitSetProperty(_au, kAUVoiceIOProperty_OtherAudioDuckingConfiguration, kAudioUnitScope_Global, 0, &duck, sizeof duck);
	for (int i = 0; !e && i < 3; i++) { // the first try can fail while a headset is still changing its mode
		if (!(e = AudioUnitInitialize(_au))) break;
		if (i < 2) {
			usleep(150000);
			e = noErr;
		}
	}
	if (!e) e = AudioOutputUnitStart(_au);
	if (!e) return nil;
	LogLine(@"microphone: error %d after step %d", (int)e, step);
	[self close];
	return @"The microphone didn't start";
}

- (void)close {
	if (!_au) return;
	AudioOutputUnitStop(_au); // waits for the audio thread
	AudioUnitUninitialize(_au);
	AudioComponentInstanceDispose(_au);
	_au = NULL;
}

- (void)shut {
	_on = NO;
	if (_watch) dispatch_source_cancel(_watch);
	_watch = nil;
	[self close];
}

- (void)start:(void (^)(NSString *))done {
	dispatch_async(_q, ^{
		[self shut];
		NSString *bad = [self open];
		if (!bad) {
			self->_on = YES;
			self->_bad = 0;
			self->_watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self->_q);
			dispatch_source_set_timer(self->_watch, dispatch_time(DISPATCH_TIME_NOW, 1.5 * NSEC_PER_SEC), 1.5 * NSEC_PER_SEC,
			                          NSEC_PER_SEC / 5);
			__weak Mic *me = self;
			dispatch_source_set_event_handler(self->_watch, ^{ [me check]; });
			dispatch_resume(self->_watch);
		}
		done(bad);
	});
}

- (void)stop {
	dispatch_async(_q, ^{ [self shut]; });
}

- (void)listenWith:(NSString *)ear over:(NSString *)speaker {
	dispatch_async(_q, ^{
		self->_ear = [ear copy];
		self->_speaker = [speaker copy];
		if (self->_on && self.moved) [self check];
	});
}

- (BOOL)moved {
	return soundDevice(_ear, YES) != _in || soundDevice(_speaker, NO) != _out;
}

- (void)check { // the microphone was unplugged, or another one or other headphones were chosen
	unsigned n = atomic_load(&_put);
	BOOL moved = self.moved;
	if (n != _seen && !moved) {
		_seen = n;
		_bad = 0;
		return;
	}
	if (++_bad > 4) {
		LogLine(@"microphone: gave up");
		[self shut];
		if (self.onLost) self.onLost();
		return;
	}
	if (!moved && _bad == 1) return; // a short wait is normal at the start
	LogLine(@"microphone: %@, opening it again", moved ? @"another device" : @"no sound");
	[self close];
	[self open];
}

#ifdef CONSOLESHIFT_TESTS
- (void)feed:(const int16_t *)pcm count:(unsigned)n {
	put(self, pcm, n);
}
- (NSString *)way {
	__block NSString *s;
	dispatch_sync(_q, ^{ s = [NSString stringWithFormat:@"%u %u %d", self->_in, self->_out, self->_opened]; });
	return s;
}
#endif

@end
