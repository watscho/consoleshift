#import "Gamepad.h"
#import "Air.h"
#import "Cable.h"
#import "Devices.h"
#import <CoreHaptics/CoreHaptics.h>
#import <QuartzCore/QuartzCore.h>
#include <chiaki/orientation.h>

#define PAD_W 1920 // touchpad in PS5 points
#define PAD_H 1080
static const uint8_t FREE[11] = {5}; // a trigger without an effect

static uint32_t le32(const uint8_t *b) { return b[0] | b[1] << 8 | b[2] << 16 | (uint32_t)b[3] << 24; }

TriggerFx triggerFx(uint8_t type, const uint8_t *b, float k) {
	TriggerFx f = {0};
	int zones = b[0] | b[1] << 8, first = -1, last = -1;
	for (int i = 0; i < 10; i++)
		if (zones >> i & 1) {
			if (first < 0) first = i;
			last = i;
		}
	switch (type) {
		case 0x21:
		case 0x26: { // resistance or vibration, each of the ten zones has its own strength
			uint32_t v = le32(b + 2);
			f.mode = type == 0x21 ? 1 : 3;
			f.freq = type == 0x26 ? b[8] / 255.f : 0;
			for (int i = 0; i < 10; i++) f.zone[i] = zones >> i & 1 ? ((v >> 3 * i & 7) + 1) / 8.f * k : 0;
			break;
		}
		case 0x25:
		case 0x22: // weapon trigger and bow: a stop between two points
			if (first < 0) break;
			f.mode = 2;
			f.start = first / 9.f;
			f.end = MAX(last, first + 1) / 9.f;
			f.force = ((b[2] & 7) + 1) / 8.f * k;
			break;
		case 0x23:
		case 0x27: // "galloping" and "machine": an even vibration is the closest
			if (first < 0) break;
			f.mode = 3;
			f.freq = b[3] / 255.f;
			for (int i = first; i <= last; i++) f.zone[i] = (type == 0x23 ? 0.5f : ((b[2] & 7) + 1) / 8.f) * k;
			break;
		case 0x01:
			f.mode = 1;
			for (int i = b[0] * 10 / 256; i < 10; i++) f.zone[i] = b[1] / 255.f * k;
			break;
		case 0x02:
			f.mode = 2;
			f.start = b[0] / 255.f;
			f.end = MAX(b[1] / 255.f, f.start + 0.1f);
			f.force = b[2] / 255.f * k;
			break;
		case 0x06:
			f.mode = 3;
			f.freq = b[0] / 255.f;
			for (int i = b[2] * 10 / 256; i < 10; i++) f.zone[i] = b[1] / 255.f * k;
			break;
	}
	if (f.mode == 2) f.end = MIN(f.end, 1);
	return f;
}

// Seen in GTA VI on 2026-12-26, in a car, on a jet ski, a scooter and a moped. Sitting still: a light resistance (0x21) all the way on both
// triggers. Under way: the gas has it in zone 7 alone, the brake at least in its last three zones or not at all. On foot both are free, and
// so they are on a moped that stands with its engine on. A gun on foot has its own effect (0x25) on the right. Anything else changes
// nothing.
int carSign(const ChiakiTriggerEffectsEvent *e) {
	static const uint8_t LIGHT[6] = {0xff, 0x03};
	int l = e->left[0] | e->left[1] << 8, r = e->right[0] | e->right[1] << 8;
	BOOL lFree = e->type_left == 0x05 || !e->type_left, rFree = e->type_right == 0x05 || !e->type_right;
	if (lFree && rFree) return 0;
	if (e->type_right == 0x25) return 2;
	if (e->type_right != 0x21) return -1;
	if (r == 0x80 && (lFree || (e->type_left == 0x21 && (l & 0x380) == 0x380))) return 1;
	return e->type_left == 0x21 && !memcmp(e->left, LIGHT, 6) && !memcmp(e->right, LIGHT, 6) ? 1 : -1;
}

float hapticLevel(const int16_t *pcm, size_t frames, int side) {
	double sum = 0;
	for (size_t i = 0; i < frames; i++) sum += abs(pcm[i * 2 + side]);
	double v = frames ? sum / frames / 32767 : 0;
	return v < 0.0015 ? 0 : MIN(v * 1.5, 1); // below this it is only noise
}

#ifdef CONSOLESHIFT_TESTS
int gSenses;
#endif

@interface Gamepad ()
@property (atomic) BOOL cable, air, quick; // quick: its Bluetooth is fast enough for the signal, see `heard:`
@end
@implementation Gamepad {
	dispatch_queue_t _q, _fq; // input; vibration and triggers are separate so that their slow calls do not hold up the buttons
	ChiakiControllerState _st, _sent, _keys;
	int _sentN, _keysN; // states sent since the last line in the log, and how many of them had a key pressed or the mouse moving
	double _sentT;
	BOOL _live, _any, _hear;
	uint32_t _extra; // _hear: same as front, but for the input queue
	ChiakiOrientationTracker _tr;
	ChiakiAccelNewZero _zero, _real;
	int _motionLogs;
	double _motionT;
	int _heardN;
	double _heardT;
	int8_t _touch[2];
	CHHapticEngine *_eng[2];
	id<CHHapticPatternPlayer> _play[2];
	BOOL _run[2], _noHaptics;
	float _scale, _trigScale, _acc[2];
	int _accN;
	double _hapT;
	TriggerFx _fx[2];
	GCColor *_light;              // of the light bar, nil until the PS5 sends one
	uint8_t _told[22], _tell[22]; // trigger effects of the last line in the log, and the latest ones
	BOOL _tellLater, _car;
	int _carNext, _carGen; // what the triggers say now, waiting to be sure
	BOOL _tri, _gas, _brake;
	double _triT, _gasT, _brakeT, _inT; // when △ was pressed last, since when gas and brake are held, when the player got in
	double _toldT, _feltT;
	float _felt[2], _most;
	int _feltN;
	Cable *_cable;
	Air *_air;
	id<Direct> _way;     // the one of them in use, nil: everything goes through macOS
	double _signalT;     // when the vibration that came as a signal was not silent last
	uint8_t _raw[2][11]; // trigger effects as they came
	BOOL _in;            // same as _live, but for the queue of the effects
	int _wave, _looks;   // vibration that still waits belongs to an earlier wave: drop it. _looks: the same for `look:`, main thread
}
@synthesize current = _current, cable = _wired, air = _radio;

- (instancetype)init {
	self = [super init];
	_q = dispatch_queue_create("pad", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
	_fq = dispatch_queue_create("pad.fx", DISPATCH_QUEUE_SERIAL);
	_on = _feedback = YES;
	_scale = _trigScale = 1;
	_carNext = -1;
	chiaki_controller_state_set_idle(&_keys);
	[self clear];
	memcpy(_raw[0], FREE, 11);
	memcpy(_raw[1], FREE, 11);
	__weak Gamepad *me = self;
	_cable = [[Cable alloc] initOn:_fq];
	_cable.log = ^(NSString *s) {
		if (me.log) me.log(s);
	};
	_cable.onGone = ^{ dispatch_async(dispatch_get_main_queue(), ^{ [me plugged]; }); };
	_air = [[Air alloc] initOn:_fq say:_cable.say];
	_air.log = _cable.log;
	_air.onGone = _cable.onGone;
	return self;
}
- (void)clear {
	chiaki_controller_state_set_idle(&_st);
	_touch[0] = _touch[1] = -1;
	chiaki_orientation_tracker_init(&_tr);
	chiaki_accel_new_zero_set_inactive(&_zero, false);
	chiaki_accel_new_zero_set_inactive(&_real, true);
}

- (void)start {
	NSNotificationCenter *n = NSNotificationCenter.defaultCenter;
	__weak Gamepad *me = self;
	[n addObserverForName:GCControllerDidConnectNotification
	               object:nil
	                queue:NSOperationQueue.mainQueue
	           usingBlock:^(NSNotification *x) { [me attach:x.object]; }];
	[n addObserverForName:GCControllerDidBecomeCurrentNotification
	               object:nil
	                queue:NSOperationQueue.mainQueue
	           usingBlock:^(NSNotification *x) { [me attach:x.object]; }];
	[n addObserverForName:GCControllerDidDisconnectNotification
	               object:nil
	                queue:NSOperationQueue.mainQueue
	           usingBlock:^(NSNotification *x) { [me detach:x.object]; }];
	for (GCController *c in GCController.controllers)
		if (c.extendedGamepad) {
			[self attach:c];
			break;
		}
}

- (NSString *)name {
	GCController *c = self.current;
	if (!c) return nil;
	NSString *t = self.isDualSense ? @"DualSense" : c.vendorName.length ? c.vendorName : @"Controller";
	float b = c.battery ? c.battery.batteryLevel : 0;
	return b > 0 ? [NSString stringWithFormat:@"%@, %.0f%%", t, b * 100] : t;
}
static BOOL isSense(GCController *c) { return [c.extendedGamepad isKindOfClass:GCDualSenseGamepad.class]; }
- (BOOL)isDualSense {
	return isSense(self.current);
}

- (void)attach:(GCController *)c {
	if (!c.extendedGamepad || c == self.current) return;
#ifdef CONSOLESHIFT_TESTS
	// a real one that is connected would take the place of the made-up one, and vibrate
	if (gInPad != kAudioObjectSystemObject && !c.snapshot && ![c isKindOfClass:NSClassFromString(@"FakePad")]) return;
#endif
	if (self.current) [self letGo:self.current];
	c.handlerQueue = _q;
	__weak Gamepad *me = self;
	for (GCControllerButtonInput *b in c.physicalInputProfile.allButtons)
		if (b.boundToSystemGesture)
			b.preferredSystemGestureState = GCSystemGestureStateDisabled; // the PS and Create buttons belong to the console, not to macOS
	c.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *g, GCControllerElement *e) { [me read]; };
	c.physicalInputProfile.valueDidChangeHandler = ^(GCPhysicalInputProfile *p, GCControllerElement *e) { [me read]; };
	if (c.motion) {
		if (c.motion.sensorsRequireManualActivation) c.motion.sensorsActive = YES;
		c.motion.valueChangedHandler = ^(GCMotion *m) { [me motion:m]; };
	}
	dispatch_sync(_q, ^{
		self->_current = c;
		[self clear];
		self->_motionLogs = self->_heardN = 0;
		self->_heardT = CACurrentMediaTime();
		self.quick = NO;
	});
	dispatch_async(_fq, ^{
		self->_noHaptics = NO;
		[self light]; // the PS5 does not know that the controller was away and sends nothing again
		[self triggers];
	});
	[self plugged];
	if (self.log)
		self.log([NSString stringWithFormat:@"controller: %@ (%@), touchpad %d, motion %d, vibration %d", self.name, c.productCategory,
		                                    [c.extendedGamepad respondsToSelector:@selector(touchpadPrimary)], c.motion != nil,
		                                    c.haptics != nil]);
	if (self.onChange) self.onChange(YES);
}
- (void)letGo:(GCController *)c {
	c.extendedGamepad.valueChangedHandler = nil;
	c.physicalInputProfile.valueDidChangeHandler = nil;
	c.motion.valueChangedHandler = nil;
	if (c.motion.sensorsRequireManualActivation) c.motion.sensorsActive = NO;
	[self quiet:YES];
}
- (void)detach:(GCController *)c {
	if (c != self.current) return;
	[self letGo:c];
	dispatch_sync(_q, ^{
		self->_current = nil;
		[self clear];
		[self push];
	}); // release every button so that the character does not run on alone
	if (self.log) self.log(@"controller disconnected");
	GCController *next = nil;
	for (GCController *x in GCController.controllers)
		if (x != c && x.extendedGamepad) next = x;
	if (next)
		[self attach:next];
	else {
		[self plugged];
		if (self.onChange) self.onChange(NO);
	}
}

// A cable is there as soon as its sound device is. Look again a few times: that, and the news that the battery is charging, take a moment
- (void)plugged {
	[self look:5 as:++_looks];
}
- (void)look:(int)more as:(int)n {
	if (n != _looks) return; // something else was connected meanwhile
	GCController *c = self.current;
	int senses = 0;
	for (GCController *x in GCController.controllers) senses += isSense(x);
#ifdef CONSOLESHIFT_TESTS
	if (gSenses) senses = gSenses;
#endif
	// one can lie there and charge while the user plays with another
	BOOL drains = c.battery && c.battery.batteryState == GCDeviceBatteryStateDischarging;
	BOOL mine = isSense(c) && (senses < 2 || !drains), air = isSense(c) && self.quick && (senses < 2 || drains);
	dispatch_async(_fq, ^{
		[self wire:mine air:air];
		if (self->_cable.on || !more || !self->_in || (!padSound() && (!air || self->_way))) return;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self look:more - 1 as:n]; });
	});
}
// mine: the one on the cable is the player's; air: the one on Bluetooth is. The cable comes first
- (void)wire:(BOOL)mine air:(BOOL)air { // on _fq
	id<Direct> was = _way;
	BOOL want = _in && self.on && self.feedback;
	mine &= want;
	air &= want;
	if (_cable.on && !(mine && _cable.still)) [_cable close];
	BOOL wired = mine && [_cable open];
	if (_air.on && (wired || !(air && _air.still))) [_air close];
	_way = wired ? _cable : air && [_air open] ? _air : nil;
	if (_way == was) return;
	self.cable = wired;
	self.air = _way == _air;
	_wave++;
	memset(_cable.say->rumble, 0, 2);
	if (_way) [self stopMotors:YES]; // while they run, macOS sends messages of its own
	[self light];
	[self triggers];
	if (wired)
		dispatch_async(dispatch_get_main_queue(), ^{
			if (self.onCable) self.onCable();
		});
}

#pragma mark Input

- (void)read { // on _q
	GCExtendedGamepad *g = _current.extendedGamepad;
	if (!g) return;
	uint32_t b = 0;
#define B(el, bit)                                                                                                                         \
	if (el.pressed) b |= CHIAKI_CONTROLLER_BUTTON_##bit
	B(g.buttonA, CROSS);
	B(g.buttonB, MOON);
	B(g.buttonX, BOX);
	B(g.buttonY, PYRAMID);
	B(g.dpad.left, DPAD_LEFT);
	B(g.dpad.right, DPAD_RIGHT);
	B(g.dpad.up, DPAD_UP);
	B(g.dpad.down, DPAD_DOWN);
	B(g.leftShoulder, L1);
	B(g.rightShoulder, R1);
	B(g.leftThumbstickButton, L3);
	B(g.rightThumbstickButton, R3);
	B(g.buttonMenu, OPTIONS);
	B(g.buttonOptions, SHARE);
	B(g.buttonHome, PS);
	if ([g respondsToSelector:@selector(touchpadPrimary)]) { // DualSense and DualShock 4
		GCDualSenseGamepad *d = (GCDualSenseGamepad *)g;
		B(d.touchpadButton, TOUCHPAD);
		GCControllerDirectionPad *t[2] = {d.touchpadPrimary, d.touchpadSecondary};
		for (int i = 0; i < 2; i++) [self touch:i x:t[i].xAxis.value y:t[i].yAxis.value];
	}
#undef B
	_st.buttons = b;
	_st.l2_state = lroundf(g.leftTrigger.value * 255);
	_st.r2_state = lroundf(g.rightTrigger.value * 255);
	// on the PS5 the vertical stick axis grows downwards
	_st.left_x = lroundf(g.leftThumbstick.xAxis.value * 32767);
	_st.left_y = lroundf(-g.leftThumbstick.yAxis.value * 32767);
	_st.right_x = lroundf(g.rightThumbstick.xAxis.value * 32767);
	_st.right_y = lroundf(-g.rightThumbstick.yAxis.value * 32767);
	[self push];
}
- (void)touch:(int)i x:(float)x y:(float)y { // finger lifted: both axes are exactly 0
	if (x == 0 && y == 0) {
		if (_touch[i] >= 0) chiaki_controller_state_stop_touch(&_st, _touch[i]);
		_touch[i] = -1;
		return;
	}
	uint16_t px = lroundf((x + 1) / 2 * (PAD_W - 1)), py = lroundf((1 - y) / 2 * (PAD_H - 1));
	if (_touch[i] < 0)
		_touch[i] = chiaki_controller_state_start_touch(&_st, px, py);
	else
		chiaki_controller_state_set_touch_pos(&_st, _touch[i], px, py);
}
// How often a controller reports shows how fast its Bluetooth is: 67 times a second, or 133 while macOS has its Game Mode on, that is in
// full screen. The signal needs a message every 21 ms. The slow one takes 30 for each, so they would wait in a row, up to 0.3 s
- (void)heard:(double)now { // on _q
	_heardN++;
	if (now - _heardT < 0.5) return;
	double often = _heardN / (now - _heardT);
	_heardN = 0;
	_heardT = now;
	BOOL quick = often > (self.quick ? 90 : 110);
	if (quick == self.quick) return;
	self.quick = quick;
	if (self.log) self.log([NSString stringWithFormat:@"the controller reports %.0f times a second", often]);
	dispatch_async(dispatch_get_main_queue(), ^{ [self plugged]; });
}
- (void)motion:(GCMotion *)m {
	GCRotationRate r = m.rotationRate;
	GCAcceleration a = m.acceleration;
	double now = CACurrentMediaTime(); // axes as in SDL, which chiaki-ng itself uses
	[self heard:now];
	float gx = r.x, gy = r.z, gz = -r.y, ax = -a.x, ay = -a.y, az = -a.z;
	chiaki_accel_new_zero_set_active(&_real, ax, ay, az, true);
	chiaki_orientation_tracker_update(&_tr, gx, gy, gz, ax, ay, az, &_zero, false, (uint32_t)(uint64_t)(now * 1e6));
	chiaki_orientation_tracker_apply_to_controller_state(&_tr, &_st);
	if (_motionLogs < 5 && now - _motionT > 2) {
		_motionT = now;
		_motionLogs++;
		if (self.log)
			self.log(
			    [NSString stringWithFormat:@"motion: acceleration %.2f %.2f %.2f, rotation %.2f %.2f %.2f", a.x, a.y, a.z, r.x, r.y, r.z]);
	}
	[self push];
}
- (void)push { // on _q
	ChiakiControllerState s;
	if (self.on && _hear && _current)
		s = _st;
	else
		chiaki_controller_state_set_idle(&s);
	ChiakiControllerState pad = s;
	chiaki_controller_state_or(&s, &pad, &_keys);
	s.touch_id_next = pad.touch_id_next;
	s.buttons |= _extra;
	[self notice:&s];
	if (!_live || (_any && chiaki_controller_state_equals(&s, &_sent))) return;
	_sent = s;
	_any = YES;
	if (self.send) self.send(&s);
	ChiakiControllerState idle;
	chiaki_controller_state_set_idle(&idle);
	_sentN++;
	if (!chiaki_controller_state_equals(&_keys, &idle)) _keysN++;
	double now = CACurrentMediaTime(); // tells "nothing was sent" from "the PS5 did not listen"; which keys is nobody's business
	if (now - _sentT < 5 || !self.log) return;
	self.log([NSString
	    stringWithFormat:@"input sent: %d, with the keyboard or mouse: %d, controller: %@", _sentN, _keysN, _current ? @"yes" : @"no"]);
	_sentT = now;
	_sentN = _keysN = 0;
}
- (void)setFront:(BOOL)f {
	if (f == _front) return;
	_front = f;
	dispatch_async(_q, ^{
		self->_hear = f;
		if (f && self->_current)
			[self read];
		else
			[self push];
	});
	if (f)
		dispatch_async(_fq, ^{ [self triggers]; });
	else
		[self quiet:NO];
}
- (void)refresh {
	dispatch_async(_q, ^{ [self push]; });
	if (!self.feedback || !self.on)
		[self quiet:NO];
	else
		dispatch_async(_fq, ^{ [self triggers]; });
	[self plugged]; // switched off, the controller belongs to macOS alone
}
- (void)beginSession {
	dispatch_sync(_q, ^{
		self->_live = YES;
		self->_any = NO;
		[self push];
	});
	dispatch_async(_fq, ^{ self->_in = YES; });
	dispatch_async(dispatch_get_main_queue(), ^{ [self plugged]; });
}
- (void)endSession {
	dispatch_sync(_q, ^{ self->_live = NO; });
	[self quiet:NO];
	dispatch_async(_fq, ^{
		self->_in = NO;
		memset(self->_fx, 0, sizeof self->_fx);
		memcpy(self->_raw[0], FREE, 11);
		memcpy(self->_raw[1], FREE, 11);
		self->_light = nil;
		self->_scale = self->_trigScale = 1;
		self->_cable.say->lit = NO;
		self->_cable.say->weaker = 0;
		[self wire:NO air:NO];
		self->_carGen++;
		self->_carNext = -1;
		self->_triT = 0;
		[self setCar:NO];
	});
}
- (void)setKeys:(ChiakiControllerState)k {
	dispatch_async(_q, ^{
		self->_keys = k;
		[self push];
	});
}
- (void)tap:(uint32_t)b {
	dispatch_async(_q, ^{
		self->_extra |= b;
		[self push];
	});
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), _q, ^{
		self->_extra &= ~b;
		[self push];
	});
}

#pragma mark Vibration, triggers, light bar

- (void)event:(ChiakiEvent *)e {
	ChiakiEvent x = *e;
	switch (e->type) {
		case CHIAKI_EVENT_RUMBLE: {
			dispatch_async(_fq, ^{
				[self feel:x.rumble.left / 255.f and:x.rumble.right / 255.f];
				double came = CACurrentMediaTime();
				[self later:0
				         do:^{
					         // next to a signal this is only its copy for simpler controllers, and it would switch the signal off
					         BOOL copy = self->_way == self->_air && self->_signalT > came - 0.25;
					         [self level:copy ? 0 : x.rumble.left / 255.f side:0];
					         [self level:copy ? 0 : x.rumble.right / 255.f side:1];
				         }];
			});
			break;
		}
		case CHIAKI_EVENT_TRIGGER_EFFECTS: {
			dispatch_async(_fq, ^{
				[self tell:x];
				[self drive:carSign(&x.trigger_effects)];
				self->_raw[0][0] = x.trigger_effects.type_left;
				self->_raw[1][0] = x.trigger_effects.type_right;
				memcpy(self->_raw[0] + 1, x.trigger_effects.left, 10);
				memcpy(self->_raw[1] + 1, x.trigger_effects.right, 10);
				self->_fx[0] = triggerFx(x.trigger_effects.type_left, x.trigger_effects.left, self->_trigScale);
				self->_fx[1] = triggerFx(x.trigger_effects.type_right, x.trigger_effects.right, self->_trigScale);
				[self triggers];
			});
			break;
		}
		case CHIAKI_EVENT_HAPTIC_INTENSITY:
		case CHIAKI_EVENT_TRIGGER_INTENSITY: {
			float k = x.intensity == Off ? 0 : x.intensity == Weak ? 0.33f : x.intensity == Medium ? 0.66f : 1;
			dispatch_async(_fq, ^{
				if (x.type == CHIAKI_EVENT_HAPTIC_INTENSITY)
					self->_scale = k;
				else
					self->_trigScale = k;
				float t = self->_trigScale, h = self->_scale; // the numbers are the ones of chiaki-ng
				self->_cable.say->weaker = (t < 0.5f ? 0x90 : t < 1 ? 0x60 : 0) | (h < 0.5f ? 3 : h < 1 ? 2 : 0);
				if (self->_way) [self triggers];
			});
			break;
		}
		case CHIAKI_EVENT_LED_COLOR: {
			dispatch_async(_fq, ^{
				self->_light = [[GCColor alloc] initWithRed:x.led_state[0] / 255.f
				                                      green:x.led_state[1] / 255.f
				                                       blue:x.led_state[2] / 255.f];
				memcpy(self->_cable.say->light, x.led_state, 3);
				self->_cable.say->lit = YES;
				[self light];
			});
			break;
		}
		case CHIAKI_EVENT_MOTION_RESET: {
			dispatch_async(_q, ^{
				chiaki_accel_new_zero_set_active(&self->_zero, self->_real.accel_x, self->_real.accel_y, self->_real.accel_z, false);
				chiaki_orientation_tracker_init(&self->_tr);
				chiaki_orientation_tracker_update(&self->_tr, self->_st.gyro_x, self->_st.gyro_y, self->_st.gyro_z, self->_real.accel_x,
				                                  self->_real.accel_y, self->_real.accel_z, &self->_zero, false,
				                                  (uint32_t)(uint64_t)(CACurrentMediaTime() * 1e6));
				chiaki_orientation_tracker_apply_to_controller_state(&self->_tr, &self->_st);
				[self push];
			});
			break;
		}
		default: break;
	}
}
// What is felt belongs to a frame, so it waits as long as the picture does. `less`: how much of that has gone by already
- (void)later:(double)less do:(dispatch_block_t)b { // on _fq
	double wait = (self.behind ? self.behind() : 0) - less;
	int wave = _wave;
	if (wait <= 0)
		b();
	else
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait * NSEC_PER_SEC), _fq, ^{
			if (wave == self->_wave) b();
		});
}
// PS5 games send vibration as sound: 3000 Hz, two channels, left and right motor. To a DualSense it goes as it is. Through macOS a motor
// only knows how strong it is, so there we take the loudness of every 30 ms.
- (void)haptics:(const uint8_t *)buf size:(size_t)n {
	double now = CACurrentMediaTime();
	int pairs = (int)n / 4;
	if (!pairs) return;
	NSData *d = [NSData dataWithBytes:buf length:pairs * 4];
	dispatch_async(_fq, ^{
		if (self->_way && self->_scale > 0)
			[self->_way feel:d.bytes pairs:pairs came:now delay:MAX(self.behind ? self.behind() : 0, self->_way.least)];
		for (int i = 0; i < 2; i++) {
			float v = hapticLevel(d.bytes, pairs, i);
			self->_acc[i] += v;
			if (v > 0) self->_signalT = now;
		}
		uint8_t *plain = self->_cable.say->rumble;
		if (self->_signalT == now && self->_air.on && (plain[0] || plain[1])) {
			memset(plain, 0, 2);
			[self->_air tell];
		}
		if (++self->_accN < 3) return;
		float l = self->_acc[0] / 3, r = self->_acc[1] / 3;
		self->_acc[0] = self->_acc[1] = self->_accN = 0;
		[self feel:l and:r];
		if (!self->_way) [self later:0.03 do:^{ [self levels:l and:r]; }];
	});
}
- (void)levels:(float)l and:(float)r { // on _fq
	[self level:l side:0];
	[self level:r side:1];
	double t = _hapT = CACurrentMediaTime();
	if (!_run[0] && !_run[1]) return;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), _fq, ^{
		if (self->_hapT != t) return;
		[self level:0 side:0]; // the track stopped
		[self level:0 side:1];
	});
}
// For the log: what the game does with the triggers, to learn how other vehicles and games tell that the player drives
- (void)tell:(ChiakiEvent)x { // on _fq
	_tell[0] = x.trigger_effects.type_left;
	_tell[1] = x.trigger_effects.type_right;
	memcpy(_tell + 2, x.trigger_effects.left, 10);
	memcpy(_tell + 12, x.trigger_effects.right, 10);
	if (!_tellLater) [self tellNow];
}
- (void)tellNow { // on _fq; at most five lines a second, but the last change always gets one
	const uint8_t *b = _tell;
	double now = CACurrentMediaTime(), left = _toldT + 0.2 - now;
	if (!memcmp(b, _told, sizeof _told)) return;
	if (left > 0) {
		_tellLater = YES;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, left * NSEC_PER_SEC), _fq, ^{
			self->_tellLater = NO;
			[self tellNow];
		});
		return;
	}
	memcpy(_told, b, sizeof _told);
	_toldT = now;
	NSMutableString *s = [NSMutableString stringWithFormat:@"triggers: left %02x", b[0]];
	for (int i = 2; i < 12; i++) [s appendFormat:i == 2 ? @" %02x" : @"%02x", b[i]];
	[s appendFormat:@", right %02x", b[1]];
	for (int i = 12; i < 22; i++) [s appendFormat:i == 12 ? @" %02x" : @"%02x", b[i]];
	if (self.log) self.log(s);
}
- (void)notice:(const ChiakiControllerState *)s { // on _q
	BOOL tri = s->buttons & CHIAKI_CONTROLLER_BUTTON_PYRAMID, gas = s->r2_state > 127, brake = s->l2_state > 127;
	BOOL out = tri && !_tri, step = gas != _gas, slow = brake != _brake;
	_tri = tri;
	_gas = gas;
	_brake = brake;
	if (!out && !step && !slow) return;
	double now = CACurrentMediaTime();
	dispatch_async(_fq, ^{
		if (out) self->_triT = now;
		if (step) self->_gasT = gas ? now : 0;
		if (slow) self->_brakeT = brake ? now : 0;
		if ((out || step) && self->_car && !self->_carNext) [self weigh];
	});
}
- (void)drive:(int)sign { // on _fq
	if (sign == _carNext) return;
	_carNext = sign;
	[self weigh];
}
// The triggers are free for a moment now and then, so every answer has to stay for a quarter of a second. Free triggers alone do not mean
// that the player got out, a moped that stands has them too. They do after △, or if two seconds of gas change nothing.
- (void)weigh { // on _fq
	int g = ++_carGen, sign = _carNext;
	double wait = 0.25;
	if (sign < 0 || (sign == 1) == _car) return;
	if (!sign && !(_triT > _inT && CACurrentMediaTime() - _triT < 5)) {
		if (!_gasT) return;
		wait = 2;
	}
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait * NSEC_PER_SEC), _fq, ^{
		if (self->_carGen == g) [self setCar:sign == 1];
	});
}
- (void)setCar:(BOOL)in { // on _fq
	if (_car == in) return;
	_car = in;
	double now = CACurrentMediaTime();
	if (in) _inT = now;
	NSString * (^ago)(double) = ^(double t) { return t ? [NSString stringWithFormat:@"%.1f s", now - t] : @"-"; };
	if (self.log)
		self.log([NSString stringWithFormat:@"%@: △ %@ ago, gas held %@, brake held %@", in ? @"got in" : @"got out", ago(_triT),
		                                    ago(_gasT), ago(_brakeT)]);
	dispatch_async(dispatch_get_main_queue(), ^{
		if (self.onCar) self.onCar(in);
	});
}
- (void)leaveCar {
	dispatch_async(_fq, ^{
		if (!self->_carNext) [self setCar:NO];
	});
}
- (void)feel:(float)l and:(float)r { // on _fq
	double now = CACurrentMediaTime();
	_felt[0] += l;
	_felt[1] += r;
	_most = MAX(_most, MAX(l, r));
	_feltN++;
	if (now - _feltT < 3) return;
	if (_most > 0 && self.log)
		self.log(
		    [NSString stringWithFormat:@"vibration: left %.3f, right %.3f, strongest %.2f", _felt[0] / _feltN, _felt[1] / _feltN, _most]);
	_felt[0] = _felt[1] = _most = _feltN = 0;
	_feltT = now;
}
- (BOOL)may { // the controller is to do what the game says
	return self.feedback && self.on && _front;
}
- (void)level:(float)v side:(int)i { // on _fq, always the left one first
	GCController *c = self.current;
	if (_way) {
		_cable.say->rumble[i] = self.may && _scale > 0 ? lroundf(v * 255) : 0;
		if (i) [_way tell];
		return;
	}
	v = self.may ? MIN(v * _scale, 1) : 0;
	if (v <= 0) {
		if (_run[i]) {
			[_play[i] stopAtTime:0 error:nil];
			_run[i] = NO;
		}
		return;
	}
	if (_noHaptics || !c.haptics) return;
	NSError *e = nil;
	if (!_play[i]) {
		NSString *where = i ? GCHapticsLocalityRightHandle : GCHapticsLocalityLeftHandle;
		if (![c.haptics.supportedLocalities containsObject:where]) where = GCHapticsLocalityDefault;
		CHHapticEngine *g = [c.haptics createEngineWithLocality:where];
		g.playsHapticsOnly = YES;
		__weak Gamepad *me = self;
		g.stoppedHandler = ^(CHHapticEngineStoppedReason r) { [me lost:i]; };
		g.resetHandler = ^{ [me lost:i]; };
		CHHapticEvent *ev = [[CHHapticEvent alloc]
		    initWithEventType:CHHapticEventTypeHapticContinuous
		           parameters:@[ [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:1] ]
		         relativeTime:0
		             duration:GCHapticDurationInfinite];
		CHHapticPattern *p = [[CHHapticPattern alloc] initWithEvents:@[ ev ] parameters:@[] error:&e];
		if (!g || !p || ![g startAndReturnError:&e] || !(_play[i] = [g createPlayerWithPattern:p error:&e])) {
			_noHaptics = YES;
			if (self.log) self.log([NSString stringWithFormat:@"vibration did not start: %@", e]);
			return;
		}
		_eng[i] = g;
	}
	[_play[i] sendParameters:@[ [[CHHapticDynamicParameter alloc] initWithParameterID:CHHapticDynamicParameterIDHapticIntensityControl
		                                                                        value:v
		                                                                 relativeTime:0] ]
	                  atTime:0
	                   error:&e];
	if (!_run[i]) _run[i] = [_play[i] startAtTime:0 error:&e];
}
- (void)lost:(int)i {
	dispatch_async(_fq, ^{
		self->_eng[i] = nil;
		self->_play[i] = nil;
		self->_run[i] = NO;
	});
}
- (void)light { // on _fq
	if (_way)
		[_way tell];
	else if (_light)
		self.current.light.color = _light;
}
- (void)triggers { // on _fq
	BOOL ok = self.may;
	memcpy(_cable.say->left, ok && _trigScale > 0 ? _raw[0] : FREE, 11);
	memcpy(_cable.say->right, ok && _trigScale > 0 ? _raw[1] : FREE, 11);
	_cable.awake = _air.awake = ok;
	if (_way) {
		[_way tell];
		return;
	}
	GCExtendedGamepad *g = self.current.extendedGamepad;
	if (![g isKindOfClass:GCDualSenseGamepad.class]) return;
	GCDualSenseAdaptiveTrigger *t[2] = {((GCDualSenseGamepad *)g).leftTrigger, ((GCDualSenseGamepad *)g).rightTrigger};
	for (int i = 0; i < 2; i++) {
		TriggerFx f = _fx[i];
		GCDualSenseAdaptiveTriggerPositionalResistiveStrengths z;
		GCDualSenseAdaptiveTriggerPositionalAmplitudes am;
		for (int k = 0; k < 10; k++) z.values[k] = am.values[k] = f.zone[k];
		if (!ok || !f.mode)
			[t[i] setModeOff];
		else if (f.mode == 1)
			[t[i] setModeFeedbackWithResistiveStrengths:z];
		else if (f.mode == 2)
			[t[i] setModeWeaponWithStartPosition:f.start endPosition:f.end resistiveStrength:f.force];
		else
			[t[i] setModeVibrationWithAmplitudes:am frequency:f.freq];
	}
}
- (void)stopMotors:(BOOL)forget { // on _fq
	for (int i = 0; i < 2; i++) {
		if (_run[i]) [_play[i] stopAtTime:0 error:nil];
		_run[i] = NO;
		if (!forget) continue;
		[_eng[i] stopWithCompletionHandler:nil];
		_eng[i] = nil;
		_play[i] = nil;
	}
}
- (void)quiet:(BOOL)forget { // release everything; forget: the controller is leaving, its motors are no longer ours
	GCController *c = self.current;
	dispatch_block_t b = ^{
		self->_wave++;
		[self stopMotors:forget];
		Say *s = self->_cable.say;
		memcpy(s->left, FREE, 11);
		memcpy(s->right, FREE, 11);
		memset(s->rumble, 0, 2);
		self->_cable.awake = self->_air.awake = NO;
		if (self->_way) {
			[self->_way tell];
			return;
		}
		GCExtendedGamepad *g = c.extendedGamepad;
		if ([g isKindOfClass:GCDualSenseGamepad.class]) {
			[((GCDualSenseGamepad *)g).leftTrigger setModeOff];
			[((GCDualSenseGamepad *)g).rightTrigger setModeOff];
		}
	};
	if (forget)
		dispatch_sync(_fq, b);
	else
		dispatch_async(_fq, b);
}
#ifdef CONSOLESHIFT_TESTS
- (void)report:(double)now {
	dispatch_async(_q, ^{ [self heard:now]; });
}
- (NSArray<NSNumber *> *)cableState {
	__block NSArray *a;
	dispatch_sync(_fq, ^{ a = self->_cable.state; });
	return a;
}
#endif
@end
