#import "Cable.h"
#import "Devices.h"
#import "Feel.h"
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>

#define FIRST 2 // the first two channels are the controller's speaker, the next two the left and the right handle

// Message 2 of the DualSense over USB: its number and 47 bytes. What is where: SDL_hidapi_ps5.c in SDL, hid-playstation.c in Linux.
void sayBytes(uint8_t b[48], const Say *s, BOOL all, BOOL old) {
	memset(b, 0, 48);
	b[0] = 2;
	uint8_t *p = b + 1;
	if (s->rumble[0] || s->rumble[1]) { // plain rumble. Without these bits the handles follow the signal
		p[0] = old ? 3 : 2;
		p[38] = old ? 0 : 4;
		p[2] = s->rumble[1] >> old;
		p[3] = s->rumble[0] >> old;
	}
	p[1] = 0x40;
	p[36] = s->weaker;
	if (!all) return;
	p[0] |= 0x0c;
	memcpy(p + 10, s->right, 11);
	memcpy(p + 21, s->left, 11);
	if (!s->lit) return;
	p[1] |= 4;
	memcpy(p + 44, s->light, 3);
}

typedef struct {
	Feel feel;
	UInt32 buffer[2], channel[2]; // where the two handles are in what the device takes
	double rate, late, tick;      // late: from the moment the device names until it is felt; tick: seconds in one step of the Mac's clock
#ifdef CONSOLESHIFT_TESTS
	_Atomic int calls;
	_Atomic float most[8];
	_Atomic double seen; // when the first value on the third channel is felt
#endif
} Motors;

// On the thread of the sound device. macOS adds up what all programs play, so the silence on the other channels disturbs nobody.
static OSStatus play(AudioObjectID d, const AudioTimeStamp *now, const AudioBufferList *in, const AudioTimeStamp *inTime,
                     AudioBufferList *out, const AudioTimeStamp *when, void *user) {
	Motors *m = user;
	for (UInt32 i = 0; i < out->mNumberBuffers; i++) memset(out->mBuffers[i].mData, 0, out->mBuffers[i].mDataByteSize);
	if (m->buffer[1] >= out->mNumberBuffers) return 0;
	AudioBuffer *l = out->mBuffers + m->buffer[0], *r = out->mBuffers + m->buffer[1];
	if (m->channel[0] >= l->mNumberChannels || m->channel[1] >= r->mNumberChannels) return 0; // its format was changed in macOS meanwhile
	int step = l->mNumberChannels, n = l->mDataByteSize / sizeof(float) / step;
	feelTake(&m->feel, (float *)l->mData + m->channel[0], (float *)r->mData + m->channel[1], step, n, when->mHostTime * m->tick + m->late,
	         m->rate);
#ifdef CONSOLESHIFT_TESTS
	for (UInt32 i = 0, c = 0; i < out->mNumberBuffers; i++)
		for (UInt32 w = out->mBuffers[i].mNumberChannels, k = 0; k < w && c < 8; k++, c++)
			for (int j = 0; j < n; j++) {
				float v = fabsf(((float *)out->mBuffers[i].mData)[j * w + k]);
				if (v > m->most[c]) m->most[c] = v;
				if (v > 0 && c == FIRST && !m->seen) m->seen = when->mHostTime * m->tick + m->late + j / m->rate;
			}
	m->calls++;
#endif
	return 0;
}

#ifdef CONSOLESHIFT_TESTS
IOReturn (^gPadHears)(NSData *);
#endif

@implementation Cable {
	Motors *_m; // never freed: a device that was pulled out may ask once more
	Say _say;
	IOHIDDeviceRef _dev;
	AudioObjectID _sound;
	AudioDeviceIOProcID _proc;
	dispatch_queue_t _q;
	dispatch_source_t _timer;
	BOOL _old, _gone;
	double _began, _said;
}

- (instancetype)initOn:(dispatch_queue_t)q {
	self = [super init];
	_q = q;
	_m = calloc(1, sizeof *_m);
	mach_timebase_info_data_t t;
	mach_timebase_info(&t);
	_m->tick = 1e-9 * t.numer / t.denom;
	_say.left[0] = _say.right[0] = 5; // free
	return self;
}
@synthesize on = _on, awake = _awake;
- (double)least {
	return 0.05;
}
- (Say *)say {
	return &_say;
}
- (void)setAwake:(BOOL)a {
	_awake = a;
	atomic_store(&_m->feel.loud, a);
}

- (BOOL)open {
	if (_on) return YES;
	AudioObjectID d = padSound();
	if (!d || ![self findPad] || ![self start:d]) {
		[self drop];
		return NO;
	}
	_on = YES;
	_gone = NO;
	_began = 0;
	[self tell];
	if (_gone) {
		_on = NO;
		[self drop];
		return NO;
	}
	_began = CACurrentMediaTime();
	__weak Cable *me = self;
	_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _q);
	dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), NSEC_PER_SEC / 2, NSEC_PER_SEC / 20);
	dispatch_source_set_event_handler(_timer, ^{ [me again]; });
	dispatch_resume(_timer);
	return YES;
}
// macOS greets a new controller with messages of its own, and may send one later. So the controller hears again and again what it is to do.
// After the greeting without the triggers: an effect that is told twice may begin anew.
- (void)again {
	double now = CACurrentMediaTime();
	BOOL fresh = now - _began < 5;
	if (_awake && !_gone && (fresh || now - _said > 0.9)) [self tell:fresh];
}
- (BOOL)still {
	return _on && !_gone && padSound() == _sound;
}
- (void)close {
	if (!_on) return;
	_on = NO;
	if (self.log)
		self.log(
		    [NSString stringWithFormat:@"vibration: no longer over the cable, %d pieces late, %d moves", _m->feel.late, _m->feel.moved]);
	[self drop];
}
- (void)drop {
	if (_timer) dispatch_source_cancel(_timer);
	_timer = nil;
	if (_proc) {
		AudioDeviceStop(_sound, _proc);
		AudioDeviceDestroyIOProcID(_sound, _proc);
	}
	_proc = NULL;
	if (_dev) {
		IOHIDDeviceClose(_dev, kIOHIDOptionsTypeNone);
		CFRelease(_dev);
	}
	_dev = NULL;
}

// ---- Messages to the controller

- (BOOL)findPad {
#ifdef CONSOLESHIFT_TESTS
	if (gPadHears) return YES;
#endif
	IOHIDManagerRef m = IOHIDManagerCreate(NULL, kIOHIDOptionsTypeNone);
	NSMutableArray *kinds = [NSMutableArray new];
	for (NSNumber *p in @[ @0x0CE6, @0x0DF2 ]) // DualSense and DualSense Edge
		[kinds addObject:@{@kIOHIDVendorIDKey : @0x054C, @kIOHIDProductIDKey : p, @kIOHIDTransportKey : @"USB"}];
	IOHIDManagerSetDeviceMatchingMultiple(m, (__bridge CFArrayRef)kinds);
	NSSet *all = CFBridgingRelease(IOHIDManagerCopyDevices(m));
	CFRelease(m);
	if (all.count != 1) return NO;
	_dev = IOHIDDeviceCreate(NULL, IOHIDDeviceGetService((__bridge IOHIDDeviceRef)all.anyObject)); // the found one belongs to the search
	if (!_dev) return NO;
	// for keyboards and mice macOS asks the user, for controllers it does not. If that ever changes, stay with the old way
	BOOL asks = [(__bridge id)IOHIDDeviceGetProperty(_dev, CFSTR("RequiresTCCAuthorization")) boolValue];
	IOReturn e = asks ? kIOReturnNotPermitted : IOHIDDeviceOpen(_dev, kIOHIDOptionsTypeNone);
	if (e) {
		if (self.log) self.log([NSString stringWithFormat:@"vibration: the controller on the cable takes no messages: %#x", e]);
		return NO;
	}
	uint8_t b[64] = {0x20};
	CFIndex n = sizeof b;
	e = IOHIDDeviceGetReport(_dev, kIOHIDReportTypeFeature, 0x20, b, &n);
	int version = !e && n >= 46 ? b[44] | b[45] << 8 : 0;
	_old = version && version < 0x224;
	if (self.log) self.log([NSString stringWithFormat:@"DualSense on a cable, firmware %x.%02x", version >> 8, version & 255]);
	return YES;
}

- (void)tell {
	if (_on) [self tell:YES];
}
- (void)tell:(BOOL)all {
	uint8_t b[48];
	sayBytes(b, &_say, all, _old);
	_said = CACurrentMediaTime();
	IOReturn e = kIOReturnSuccess;
#ifdef CONSOLESHIFT_TESTS
	if (gPadHears) e = gPadHears([NSData dataWithBytes:b length:sizeof b]);
#endif
	if (_dev) e = IOHIDDeviceSetReport(_dev, kIOHIDReportTypeOutput, b[0], b, sizeof b);
	if (!e || _gone) return;
	_gone = YES;
	if (self.log) self.log([NSString stringWithFormat:@"the controller on the cable does not answer: %#x", e]);
	if (_began && self.onGone) self.onGone();
}

// ---- The signal

static UInt32 number(AudioObjectID d, AudioObjectPropertySelector what) {
	AudioObjectPropertyAddress a = {what, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain};
	UInt32 v = 0, n = sizeof v;
	return AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &v) ? 0 : v;
}

// The microphone of the controller stays off: with it macOS would ask for the permission
static void deaf(AudioObjectID d, AudioDeviceIOProcID p) {
	AudioObjectPropertyAddress a = {kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementMain};
	UInt32 n = 0;
	if (AudioObjectGetPropertyDataSize(d, &a, 0, NULL, &n) || n < sizeof(AudioHardwareIOProcStreamUsage)) return;
	AudioHardwareIOProcStreamUsage *u = calloc(1, n);
	u->mIOProc = p;
	if (!AudioObjectGetPropertyData(d, &a, 0, NULL, &n, u)) {
		for (UInt32 i = 0; i < u->mNumberStreams; i++) u->mStreamIsOn[i] = 0;
		AudioObjectSetPropertyData(d, &a, 0, NULL, n, u);
	}
	free(u);
}

- (BOOL)start:(AudioObjectID)d {
	AudioObjectPropertyAddress a = {kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput,
	                                kAudioObjectPropertyElementMain};
	UInt32 n = 0;
	AudioObjectGetPropertyDataSize(d, &a, 0, NULL, &n);
	NSMutableData *m = [NSMutableData dataWithLength:MAX(n, sizeof(AudioBufferList))];
	AudioBufferList *l = m.mutableBytes;
	if (AudioObjectGetPropertyData(d, &a, 0, NULL, &n, l)) return NO;
	UInt32 all = 0, wide[2] = {0, 1};
	for (UInt32 i = 0; i < l->mNumberBuffers; i++)
		for (UInt32 k = 0; k < l->mBuffers[i].mNumberChannels; k++, all++)
			if (all == FIRST || all == FIRST + 1) {
				_m->buffer[all - FIRST] = i;
				_m->channel[all - FIRST] = k;
				wide[all - FIRST] = l->mBuffers[i].mNumberChannels;
			}
	Float64 rate = 0;
	n = sizeof rate;
	a.mSelector = kAudioDevicePropertyNominalSampleRate;
	AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &rate);
	AudioStreamBasicDescription f = {0};
	AudioObjectID stream = number(d, kAudioDevicePropertyStreams);
	n = sizeof f;
	a = (AudioObjectPropertyAddress){kAudioStreamPropertyVirtualFormat, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
	AudioObjectGetPropertyData(stream, &a, 0, NULL, &n, &f);
	BOOL fits = all >= FIRST + 2 && wide[0] == wide[1] && rate >= 8000 && f.mFormatFlags & kAudioFormatFlagIsFloat &&
	            f.mBitsPerChannel == 32;
	_m->rate = rate;
	_m->late = rate ? (number(d, kAudioDevicePropertyLatency) + number(stream, kAudioStreamPropertyLatency)) / rate : 0;
	feelClear(&_m->feel);
	OSStatus e = fits ? AudioDeviceCreateIOProcID(d, play, _m, &_proc) : kAudioHardwareUnsupportedOperationError;
	if (!e) {
		_sound = d;
		deaf(d, _proc);
		e = AudioDeviceStart(d, _proc);
	}
	if (self.log)
		self.log([NSString
		    stringWithFormat:@"vibration: over the cable %@, %u channels, %.0f Hz, %.1f ms on the way, macOS turns it down by %.0f dB",
		                     e ? [NSString stringWithFormat:@"did not start, %d", (int)e] : @"as sound", all, rate, _m->late * 1000,
		                     -quieter(d, FIRST + 1)]);
	return !e;
}

- (void)feel:(const int16_t *)pcm pairs:(int)n came:(double)at delay:(double)d {
	feelAdd(&_m->feel, pcm, n, at, d);
}

#ifdef CONSOLESHIFT_TESTS
- (NSArray<NSNumber *> *)state {
	NSMutableArray *a = [NSMutableArray new];
	for (int i = 0; i < 4; i++) {
		[a addObject:@(roundf(_m->most[i] * 32768))];
		_m->most[i] = 0;
	}
	[a addObjectsFromArray:@[ @(_m->calls), @(_m->feel.late), @(_m->feel.moved), @(_m->seen) ]];
	_m->seen = 0;
	return a;
}
#endif

- (void)dealloc {
	[self drop];
}
@end
