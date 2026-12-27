#import "Air.h"
#import "Devices.h"
#import "Feel.h"
#import <QuartzCore/QuartzCore.h>

#define STEP ((double)AIR_PAIRS / FEEL_RATE)
#define ROOM 32 // how much the controller keeps, in its own measure: 48 is 20 ms later. The layout: see THIRD_PARTY.md

// The checksum of zip files. The byte in front goes over the air as well, but Bluetooth adds it by itself
static void seal(uint8_t *b, int size) {
	uint32_t c = ~0u;
	for (int i = -1; i < size - 4; i++) {
		c ^= i < 0 ? 0xa2 : b[i];
		for (int k = 0; k < 8; k++) c = c >> 1 ^ (c & 1 ? 0xedb88320 : 0);
	}
	c = ~c;
	for (int i = 0; i < 4; i++) b[size - 4 + i] = c >> 8 * i;
}

void airState(uint8_t b[78], const Say *s, BOOL all, BOOL old, uint8_t n) {
	uint8_t u[48];
	sayBytes(u, s, all, old);
	memset(b, 0, 78);
	b[0] = 0x31;
	b[1] = n << 4;
	b[2] = 0x10;
	memcpy(b + 3, u + 1, 47);
	seal(b, 78);
}

void airSignal(uint8_t b[142], const int8_t pairs[AIR_PAIRS * 2], uint8_t n, uint8_t blocks) {
	memset(b, 0, 142);
	b[0] = 0x32;
	b[1] = n << 4;
	b[2] = 0x91; // how to play it
	b[3] = 4;
	b[4] = 0x66; // the lowest bit would turn the controller's microphone on
	b[5] = b[6] = ROOM;
	b[7] = blocks;
	b[8] = 0xd2; // vibration, two blocks of 64 bytes
	b[9] = 64;
	memcpy(b + 10, pairs, AIR_PAIRS * 2);
	seal(b, 142);
}

#ifdef CONSOLESHIFT_TESTS
IOReturn (^gAirHears)(NSData *);
#endif

// One connection. Sending can take a while, so it has a queue of its own, and whatever is still on its way there keeps this alive
@interface Link : NSObject
@end
@implementation Link {
  @public
	IOHIDDeviceRef dev;
	uint64_t number; // of the device in macOS
	Feel feel;
	BOOL old;
	_Atomic BOOL lost;
	_Atomic int sent;
	// only on the queue
	uint8_t states, signals, blocks;
	int bad, quiet; // messages in a row that did not go out; silent ones in a row
	Say want;       // what the controller is to do, if that still waits
	BOOL waits, all;
	double said;
	long last;
	double zero; // when the first message was due
}
- (IOReturn)put:(uint8_t *)b size:(int)n {
#ifdef CONSOLESHIFT_TESTS
	if (gAirHears) return gAirHears([NSData dataWithBytes:b length:n]);
#endif
	return dev ? IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, b[0], b, n) : kIOReturnNoDevice;
}
- (void)dealloc {
	if (!dev) return;
	IOHIDDeviceClose(dev, kIOHIDOptionsTypeNone);
	CFRelease(dev);
}
@end

@implementation Air {
	dispatch_queue_t _q, _out;
	dispatch_source_t _beat, _timer;
	Say *_say;
	Link *_link;
	double _began, _said;
}
@synthesize on = _on, awake = _awake;

- (instancetype)initOn:(dispatch_queue_t)q say:(Say *)s {
	self = [super init];
	_q = q;
	_say = s;
	_out = dispatch_queue_create("pad.air", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
	return self;
}
- (double)least {
	return AIR_LEAST;
}
- (void)setAwake:(BOOL)a {
	_awake = a;
	if (_link) atomic_store(&_link->feel.loud, a);
}

// The only DualSense that is connected over Bluetooth, NULL if there is none or if there are two
static IOHIDDeviceRef find(uint64_t *number) CF_RETURNS_RETAINED {
	*number = 0;
#ifdef CONSOLESHIFT_TESTS
	if (gInPad != kAudioObjectSystemObject) return NULL;
#endif
	IOHIDManagerRef m = IOHIDManagerCreate(NULL, kIOHIDOptionsTypeNone);
	NSMutableArray *kinds = [NSMutableArray new];
	for (NSNumber *p in @[ @0x0CE6, @0x0DF2 ]) // DualSense and DualSense Edge
		[kinds addObject:@{@kIOHIDVendorIDKey : @0x054C, @kIOHIDProductIDKey : p, @kIOHIDTransportKey : @kIOHIDTransportBluetoothValue}];
	IOHIDManagerSetDeviceMatchingMultiple(m, (__bridge CFArrayRef)kinds);
	NSSet *all = CFBridgingRelease(IOHIDManagerCopyDevices(m));
	CFRelease(m);
	if (all.count != 1) return NULL;
	io_service_t s = IOHIDDeviceGetService((__bridge IOHIDDeviceRef)all.anyObject);
	IORegistryEntryGetRegistryEntryID(s, number);
	return IOHIDDeviceCreate(NULL, s);
}

- (Link *)reach {
	Link *l = [Link new];
#ifdef CONSOLESHIFT_TESTS
	if (gAirHears) return l;
#endif
	l->dev = find(&l->number);
	if (!l->dev) return nil;
	// for keyboards and mice macOS asks the user, for controllers it does not. If that ever changes, stay with the old way
	BOOL asks = [(__bridge id)IOHIDDeviceGetProperty(l->dev, CFSTR("RequiresTCCAuthorization")) boolValue];
	IOReturn e = asks ? kIOReturnNotPermitted : IOHIDDeviceOpen(l->dev, kIOHIDOptionsTypeNone);
	if (e) {
		if (self.log) self.log([NSString stringWithFormat:@"vibration: the controller on Bluetooth takes no messages: %#x", e]);
		return nil;
	}
	uint8_t b[64] = {0x20};
	CFIndex n = sizeof b;
	e = IOHIDDeviceGetReport(l->dev, kIOHIDReportTypeFeature, 0x20, b, &n);
	int version = !e && n >= 46 ? b[44] | b[45] << 8 : 0;
	l->old = version && version < 0x224;
	if (self.log) self.log([NSString stringWithFormat:@"DualSense on Bluetooth, firmware %x.%02x", version >> 8, version & 255]);
	return l;
}

- (BOOL)open {
	if (_on) return YES;
	Link *l = [self reach];
	if (!l) return NO;
	feelClear(&l->feel);
	atomic_store(&l->feel.loud, _awake);
	uint8_t b[78];
	airState(b, _say, YES, l->old, l->states++);
	IOReturn e = [l put:b size:sizeof b];
	if (self.log)
		self.log(e ? [NSString stringWithFormat:@"vibration: over Bluetooth did not start, %#x", e]
		           : @"vibration: over Bluetooth as a signal");
	if (e) return NO;
	_link = l;
	_on = YES;
	_began = _said = CACurrentMediaTime();
	// Every message has its moment. The timer comes in the middle between two, so it may be 10 ms early or late and none is left out
	l->zero = _began;
	l->last = -1;
	l->quiet = 9;
	l->said = _began;
	__weak Air *me = self;
	_beat = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT, _out);
	dispatch_source_set_timer(_beat, dispatch_time(DISPATCH_TIME_NOW, STEP / 2 * NSEC_PER_SEC), STEP * NSEC_PER_SEC, 0);
	dispatch_source_set_event_handler(_beat, ^{ [me beat:l]; });
	dispatch_resume(_beat);
	_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _q);
	dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), NSEC_PER_SEC / 2, NSEC_PER_SEC / 20);
	dispatch_source_set_event_handler(_timer, ^{ [me again]; });
	dispatch_resume(_timer);
	return YES;
}
- (void)again { // for the same reason as over the cable
	double now = CACurrentMediaTime();
	BOOL fresh = now - _began < 5;
	if (_awake && (fresh || now - _said > 0.9)) [self tell:fresh];
}
- (BOOL)still {
	if (!_on || atomic_load(&_link->lost)) return NO;
#ifdef CONSOLESHIFT_TESTS
	if (gAirHears) return YES;
#endif
	uint64_t n;
	IOHIDDeviceRef d = find(&n);
	if (d) CFRelease(d);
	return n && n == _link->number;
}
- (void)close {
	if (!_on) return;
	_on = NO;
	dispatch_source_cancel(_beat);
	dispatch_source_cancel(_timer);
	_beat = _timer = nil;
	if (self.log)
		self.log([NSString stringWithFormat:@"vibration: no longer over Bluetooth, %d messages, %d pieces late, %d moves",
		                                    atomic_load(&_link->sent), _link->feel.late, _link->feel.moved]);
	Link *l = _link;
	_link = nil;
	dispatch_async(_out, ^{ [self say:l]; }); // before macOS sends messages of its own
}

- (void)tell {
	if (_on) [self tell:YES];
}
- (void)tell:(BOOL)all {
	Say s = *_say;
	Link *l = _link;
	_said = CACurrentMediaTime();
	dispatch_async(_out, ^{
		l->want = s;
		l->all |= all;
		if (l->waits) return;
		l->waits = YES;
		double wait = l->said + (l->quiet > 2 ? 0.02 : 0.06) - CACurrentMediaTime();
		if (wait <= 0)
			[self say:l];
		else
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait * NSEC_PER_SEC), self->_out, ^{ [self say:l]; });
	});
}
// A message takes the radio 15 ms, and next to the signal there is little room. So of many only the last one goes out
- (void)say:(Link *)l { // on _out
	if (!l->waits) return;
	uint8_t b[78];
	airState(b, &l->want, l->all, l->old, l->states++);
	l->waits = l->all = NO;
	l->said = CACurrentMediaTime();
	[self went:[l put:b size:sizeof b] on:l];
}
- (void)feel:(const int16_t *)pcm pairs:(int)n came:(double)at delay:(double)d {
	if (_on) feelAdd(&_link->feel, pcm, n, at, d);
}

// The next piece of the signal. In silence nothing is sent, after two silent ones: the last thing the controller hears is to be still
- (void)beat:(Link *)l { // on _out
	long k = (CACurrentMediaTime() - l->zero) / STEP;
	if (k == l->last) return;
	l->last = k;
	float v[AIR_PAIRS * 2];
	int8_t p[AIR_PAIRS * 2];
	feelTake(&l->feel, v, v + 1, 2, AIR_PAIRS, l->zero + (k + 0.5) * STEP + AIR_WAY, FEEL_RATE);
	BOOL any = NO;
	for (int i = 0; i < AIR_PAIRS * 2; i++) any |= p[i] = lroundf(MAX(MIN(v[i], 1), -1) * 127);
	l->quiet = any ? 0 : l->quiet + 1;
	if (l->quiet > 2) return;
	uint8_t b[142];
	airSignal(b, p, l->signals++, l->blocks);
	l->blocks += 2;
	l->sent++;
	[self went:[l put:b size:sizeof b] on:l];
}
// The radio may miss a message, that is no reason to give up
- (void)went:(IOReturn)e on:(Link *)l { // on _out
	l->bad = e ? l->bad + 1 : 0;
	if (atomic_load(&l->lost) || (l->bad < 10 && e != kIOReturnNoDevice && e != kIOReturnNotOpen)) return;
	atomic_store(&l->lost, YES);
	dispatch_async(_q, ^{
		if (self->_link != l) return;
		if (self.log) self.log([NSString stringWithFormat:@"the controller on Bluetooth does not answer: %#x", e]);
		if (self.onGone) self.onGone();
	});
}

- (void)dealloc {
	if (_beat) dispatch_source_cancel(_beat);
	if (_timer) dispatch_source_cancel(_timer);
}
@end
