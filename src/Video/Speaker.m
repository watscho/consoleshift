#import "Speaker.h"
#import "Devices.h"
#import "Line.h"
#import "Log.h"
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>

#define PIECE 256        // pairs the device asks for at once, 5 ms
#define ROOM_FIRST 0.010 // seconds kept above what the device itself needs, for sound that arrives unevenly
#define ROOM_LEAST 0.004
#define ROOM_MOST 0.12
#define CALM 10 // seconds without trouble before it gets shorter

typedef struct {
	Line line;
	double tick, way;    // seconds in one step of the Mac's clock; from the moment the device names until it is heard
	_Atomic double lead; // how long before it is heard a piece is asked for, its own length included
	_Atomic double last; // when it asked last
	_Atomic float loud;
	float was;
} Out;

@interface Speaker ()
@property (atomic) BOOL on;
@property (atomic) double late;
@end

@implementation Speaker {
	dispatch_queue_t _q; // starting a device takes a while, the player must not wait for that
	Out *_o;
	AudioUnit _unit;
	AudioObjectID _device;
	NSString *_uid;
	BOOL _want;
	_Atomic double _tried;
	// on the thread that adds
	double _room, _seen;
	int _calm;
}

// On the thread of the sound device
static OSStatus give(void *user, AudioUnitRenderActionFlags *f, const AudioTimeStamp *when, UInt32 bus, UInt32 n, AudioBufferList *to) {
	Out *o = user;
	float *out = to->mBuffers[0].mData;
	double now = mach_absolute_time() * o->tick,
	       heard = (when->mFlags & kAudioTimeStampHostTimeValid ? when->mHostTime * o->tick : now) + o->way;
	lineTake(&o->line, out, (int)n, heard);
	float loud = atomic_load(&o->loud), was = o->was;
	if (loud != 1 || was != 1)
		for (UInt32 i = 0; i < n; i++) {
			float k = was + (loud - was) * (i + 1) / n; // a step would click
			out[i * 2] *= k;
			out[i * 2 + 1] *= k;
		}
	o->was = loud;
	atomic_store(&o->lead, heard - now + n / LINE_RATE);
	atomic_store(&o->last, now);
	return 0;
}

- (instancetype)init {
	self = [super init];
	_q = dispatch_queue_create("speaker", DISPATCH_QUEUE_SERIAL);
	_o = calloc(1, sizeof *_o);
	mach_timebase_info_data_t t;
	mach_timebase_info(&t);
	_o->tick = 1e-9 * t.numer / t.denom;
	_o->loud = 1;
	_tried = -9;
	return self;
}
- (void)dealloc {
	[self shut];
	free(_o);
}

- (void)start {
	double now = CACurrentMediaTime();
	if (self.on && now - _o->last < 1) return;
	if (now - _tried < (self.on ? 1 : 5)) return; // it plays but the device asks for nothing: anew
	_tried = now;
	dispatch_async(_q, ^{
		self->_want = YES;
		[self shut];
		[self open];
	});
}
- (void)stop {
	_tried = -9;
	self.on = NO;
	dispatch_async(_q, ^{
		self->_want = NO;
		[self shut];
	});
}
- (void)playOn:(NSString *)uid {
	dispatch_async(_q, ^{
		self->_uid = [uid copy];
		if (!self->_want || soundDevice(uid, NO) == self->_device) return;
		[self shut];
		[self open];
	});
}
- (void)setVolume:(float)v muted:(BOOL)m {
	atomic_store(&_o->loud, m ? 0 : v);
}

- (void)shut {
	self.on = NO;
	if (!_unit) return;
	AudioOutputUnitStop(_unit);
	AudioUnitUninitialize(_unit);
	AudioComponentInstanceDispose(_unit);
	_unit = NULL;
	_device = 0;
	LogLine(@"quick sound: off, %d gaps, moved %d times", _o->line.dry, _o->line.jumps);
}

- (void)open {
	AudioObjectID d = soundDevice(_uid, NO);
	AudioComponentDescription want = {.componentType = kAudioUnitType_Output,
	                                  .componentSubType = kAudioUnitSubType_HALOutput,
	                                  .componentManufacturer = kAudioUnitManufacturer_Apple};
	AudioComponent c = AudioComponentFindNext(NULL, &want);
	OSStatus e = !d || !c ? kAudioHardwareBadDeviceError : AudioComponentInstanceNew(c, &_unit);
	AudioStreamBasicDescription f = {.mSampleRate = LINE_RATE,
	                                 .mFormatID = kAudioFormatLinearPCM,
	                                 .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
	                                 .mBytesPerPacket = 8,
	                                 .mFramesPerPacket = 1,
	                                 .mBytesPerFrame = 8,
	                                 .mChannelsPerFrame = 2,
	                                 .mBitsPerChannel = 32};
	AURenderCallbackStruct call = {give, _o};
	UInt32 piece = PIECE;
	if (!e) e = AudioUnitSetProperty(_unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &d, sizeof d);
	if (!e) e = AudioUnitSetProperty(_unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, sizeof f);
	if (!e) e = AudioUnitSetProperty(_unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &call, sizeof call);
	if (!e) AudioUnitSetProperty(_unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &piece, sizeof piece); // or longer
	if (!e) e = AudioUnitInitialize(_unit);
	_o->way = wayOfDevice(d);
	lineClear(&_o->line);
	_o->was = 0;
	_o->last = CACurrentMediaTime();
	_o->lead = 0;
	if (!e) e = AudioOutputUnitStart(_unit);
	if (e) {
		LogLine(@"quick sound: %@ did not start, %d", kindOfDevice(d), (int)e);
		if (_unit) AudioComponentInstanceDispose(_unit);
		_unit = NULL;
		return;
	}
	_device = d;
	self.on = YES;
	LogLine(@"quick sound: %@, %.1f ms on the way", kindOfDevice(d), _o->way * 1000);
}

- (void)add:(const int16_t *)pcm samples:(int)n place:(double)place delay:(double)delay {
	double lead = _o->lead, now = CACurrentMediaTime();
	if (!self.on || !lead) return;
	Line *l = &_o->line;
	if (!_room) _room = ROOM_FIRST;
	if (now - _seen >= 1) { // once a second: longer at once if there was a gap, shorter bit by bit
		int gaps = atomic_exchange(&l->dry, 0);
		double spare = atomic_exchange(&l->spare, 9);
		_seen = now;
		_calm = gaps ? 0 : _calm + 1;
		if (gaps) _room = MIN(_room + 0.005 * MIN(gaps, 4), ROOM_MOST);
		if (_calm >= CALM && spare > 0.008 && spare < 9) _room = MAX(_room - 0.002, ROOM_LEAST), _calm = CALM / 2;
	}
	double d = MAX(delay, lead + _room);
	self.late = d;
	lineAdd(l, pcm, n, place + d);
}
@end
