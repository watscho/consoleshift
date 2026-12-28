#import "Player.h"
#import "Devices.h"
#import "Log.h"
#import "Recorder.h"
#import "Screen.h"
#import "Sharper.h"
#import "Speaker.h"
#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>
#import <CoreMedia/CoreMedia.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>

// Every frame gets its arrival time and is shown `delay` seconds later.
// Wi-Fi hiccups shorter than the buffer are invisible, and the buffer refills itself after a dropout.
// Stream clock: a frame's place comes from its number, not from when it arrived, so a batch of late
// frames falls into the right places. It shifts only when lateness persists, not after a single spike.
typedef struct {
	double pts, min, winStart;
	int shifts;
	BOOL on;
} Clock;

static double clockNext(Clock *c, double arr, double step) {
	if (!c->on) {
		c->on = YES;
		c->pts = arr;
		c->min = 99;
		c->winStart = arr;
		return arr;
	}
	c->pts += step;
	double err = arr - c->pts;
	if (err < -0.35) {
		c->pts = arr;
		c->min = 99;
		c->winStart = arr;
		c->shifts++;
		return arr;
	} // arrived before its place
	c->min = MIN(c->min, err);
	double len = arr - c->winStart;
	if (len >= 1 || (len >= 0.3 && c->min > 0.3)) {
		if (fabs(c->min) > 0.15) {
			c->pts += c->min;
			c->shifts++;
		} else if (fabs(c->min) > 0.015)
			c->pts += c->min * 0.2;
		c->min = 99;
		c->winStart = arr;
	}
	return c->pts;
}

// Sound needs at least 0.1 s or it breaks up. With a shorter delay it stays there, and the picture is shown that much earlier.
// With no delay a frame is drawn as soon as it arrives, whatever its time.
#define SOUND_DELAY 0.1
#define WARMUP 60 // the first frames of a session come in a heap and say nothing about the network

@implementation Player {
	dispatch_queue_t _q;
	AVSampleBufferVideoRenderer *_vr;
	AVSampleBufferAudioRenderer *_ar;
	AVSampleBufferRenderSynchronizer *_sync;
	NSMutableDictionary<NSNumber *, NSData *> *_sets;
	CMVideoFormatDescriptionRef _vfmt;
	CMAudioFormatDescriptionRef _afmt;
	BOOL _hevc, _hdr, _started, _waitKey;
	double _t0, _vpts, _fps, _fpsT;
	Clock _vc, _ac;
	double _due; // when the last frame is shown, on the display clock
	double _fpsGap;
	int _fpsN, _lastIdx, _rate, _channels;
	// statistics for the interval
	NSMutableArray<Chunk *> *_ring, *_ringA;
	size_t _ringBytes;
	double _keyT, _keyAsk, _keyFirst, _trimT;
	int _keyAsks;
	Recorder *_rec;
	BOOL _wantRec;
	double _askT;
	dispatch_group_t _saving;
	double _bytes, _speedT, _speed, _speedN; // real frame rate
	double _statT, _lastArr, _maxGap, _minLead;
	int _frames, _late, _skipped, _lost, _jerks;
	Totals _all;
	// sound
	NSString *_speaker;    // the device the user chose, nil: that of macOS
	NSMutableArray *_next; // sound that was handed over and waits for its turn
	double _soundT;        // when the output failed last
	int _soundBad, _again; // failures in a row; for the tests
	Beats _beats;
	double _settled; // the display clock is right from then on
	// sharper picture
	Sharper *_sharper;
	BOOL _sharpOn, _sharpBad; // frames go through it now; it does not work here
	NSMutableArray *_soon;    // compressed frames waiting for their turn
	dispatch_source_t _soonTick;
	double _sharpAsk;
	// Ultra Low
	Screen *_screen;
	Speaker *_quick;
	BOOL _wantUltra, _ultra;  // chosen, and the same for the player's queue
	BOOL _onScreen, _quickOn; // the last frame, the last sound went that way
}

- (instancetype)init {
	self = [super init];
	_q = dispatch_queue_create("player", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
	_layer = [AVSampleBufferDisplayLayer layer];
	_layer.videoGravity = AVLayerVideoGravityResizeAspect;
	_layer.backgroundColor = NSColor.blackColor.CGColor;
	_layer.preferredDynamicRange = CADynamicRangeHigh; // HDR at full brightness if the screen can do it
	_vr = _layer.sampleBufferRenderer;
	_ar = [AVSampleBufferAudioRenderer new];
	_sync = [AVSampleBufferRenderSynchronizer new];
	[_sync addRenderer:_vr];
	[_sync addRenderer:_ar];
	_sync.delaysRateChangeUntilHasSufficientMediaData = NO;
	_delay = FIRST_DELAY;
	_sets = [NSMutableDictionary new];
	_saving = dispatch_group_create();
	self.recorded = -1;
	_ring = [NSMutableArray new];
	_ringA = [NSMutableArray new];
	_soon = [NSMutableArray new];
	_replayLen = 30;
	_next = [NSMutableArray new];
	_screen = [Screen new];
	_quick = [Speaker new];
	__weak Player *me = self;
	_screen.told = ^(Drawn d) {
		Player *p = me;
		if (p) dispatch_async(p->_q, ^{ [p noteDrawn:d]; });
	};
	[NSNotificationCenter.defaultCenter addObserverForName:AVSampleBufferAudioRendererWasFlushedAutomaticallyNotification
	                                                object:nil
	                                                 queue:nil
	                                            usingBlock:^(NSNotification *n) {
		                                            Player *p = me;
		                                            if (p)
			                                            dispatch_async(p->_q, ^{
				                                            if (n.object == p->_ar && p->_started) [p soundAgain];
			                                            });
	                                            }];
	return self;
}

- (void)record:(BOOL)on {
	dispatch_async(_q, ^{
		self->_wantRec = on;
		self->_askT = 0;
		if (!on)
			[self closeFile];
		else if (!self->_rec)
			[self recordFromScreen];
	});
}
// The picture on screen is `delay` behind, so the start of the recording is already in memory. We take it from the nearest keyframe,
// and make the file start showing at what was on screen when the button was pressed.
- (void)recordFromScreen {
	if (!_ring.count || !_vfmt) return; // nothing in memory: recording starts with the next keyframe
	double seen = _delay < 0.05 || _ultra ? _ring.lastObject->pts : CMTimeGetSeconds(CMTimebaseGetTime(_sync.timebase)) + self.early;
	seen = MIN(MAX(seen, _ring[0]->pts), _ring.lastObject->pts);
	NSUInteger k = 0;
	for (NSUInteger i = 1; i < _ring.count && _ring[i]->pts <= seen; i++)
		if (_ring[i]->key) k = i;
	_rec = [[Recorder alloc] initWithVideo:_vfmt audio:_afmt rate:_rate channels:_channels at:seen];
	if (!_rec) return;
	for (; k < _ring.count; k++) {
		Chunk *c = _ring[k];
		size_t sz = c->d.length;
		CMBlockBufferRef bb = NULL;
		if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, sz, NULL, NULL, 0, sz, kCMBlockBufferAssureMemoryNowFlag, &bb)) continue;
		CMBlockBufferReplaceDataBytes(c->d.bytes, bb, 0, sz);
		[_rec video:bb size:sz format:_vfmt pts:c->pts step:c->step key:c->key];
		CFRelease(bb);
	}
	for (Chunk *c in _ringA) [_rec audio:c->d samples:c->n pts:c->pts];
	self.recorded = _rec.seconds;
}
// The file is also closed on a dropout or a quality change: what follows goes to a new one
- (void)closeFile {
	Recorder *f = _rec;
	_rec = nil;
	self.recorded = -1;
	if (!f) return;
	dispatch_group_enter(_saving);
	[f finish:^(NSString *path, NSError *e) {
		if (self.onSaved) self.onSaved(path, e);
		dispatch_group_leave(self->_saving);
	}];
}
#define KEY_EVERY 10.0 // seconds between keyframes: a file can only start with one, and the PS5 itself sends one only at the beginning
#define RING_MAX 800e6 // memory limit, bytes: two minutes at the highest speed
- (void)clearRing {
	[_ring removeAllObjects];
	[_ringA removeAllObjects];
	_ringBytes = 0;
	_keyAsk = 0;
	_keyAsks = 0;
}
- (void)ringFrame:(NSData *)d key:(BOOL)key at:(double)now {
	if (!self.replay) {
		if (_ring.count) [self clearRing];
		return;
	}
	if (key) {
		if (_keyAsks)
			LogLine(@"keyframe: %.0f KB, asked %d times, arrived %.0f ms after the first request", d.length / 1e3, _keyAsks,
			        (now - _keyFirst) * 1000);
		_keyT = now;
		_keyAsk = 0;
		_keyAsks = 0;
	} else if ((!_ring.count || now - _keyT >= KEY_EVERY) && now - _keyAsk >= 1) {
		_keyAsk = now;
		if (!_keyAsks++) _keyFirst = now;
		if (self.needKeyframe) self.needKeyframe();
	}
	if (!_ring.count && !key) return;
	Chunk *c = [Chunk new];
	c->d = d;
	c->pts = _vpts;
	c->step = 1 / _fps;
	c->key = key;
	[_ring addObject:c];
	_ringBytes += d.length;
	if (now - _trimT < 0.5) return;
	_trimT = now;
	double from = _vpts - _delay - _replayLen;
	NSUInteger cut = 0;
	for (NSUInteger i = 1; i < _ring.count; i++)
		if (_ring[i]->key) {
			if (_ring[i]->pts > from && !(!cut && _ringBytes > RING_MAX)) break;
			cut = i;
		}
	if (!cut && _ringBytes > RING_MAX) {
		[self clearRing];
		return;
	}
	for (NSUInteger i = 0; i < cut; i++) _ringBytes -= _ring[i]->d.length;
	if (cut) [_ring removeObjectsInRange:NSMakeRange(0, cut)];
	NSUInteger old = 0;
	while (old < _ringA.count && _ringA[old]->pts < _ring[0]->pts - 0.1) old++;
	if (old) [_ringA removeObjectsInRange:NSMakeRange(0, old)];
}
// A clip holds the last replayLen seconds before what is on screen now, plus what has arrived but is not shown yet
- (void)saveClip {
	dispatch_async(_q, ^{
		NSUInteger k = 0;
		double from = self->_ring.count ? self->_ring.lastObject->pts - self->_delay - self->_replayLen : 0;
		for (NSUInteger i = 1; i < self->_ring.count; i++)
			if (self->_ring[i]->key) {
				if (self->_ring[i]->pts > from) break;
				k = i;
			}
		NSArray<Chunk *> *v = [self->_ring subarrayWithRange:NSMakeRange(k, self->_ring.count - k)], *a = [self->_ringA copy];
		if (!v.count || !self->_vfmt) {
			if (self.onClip) self.onClip(nil, 0, nil);
			return;
		}
		double sec = v.lastObject->pts - v.firstObject->pts;
		dispatch_group_enter(self->_saving);
		double t0 = CACurrentMediaTime();
		CMVideoFormatDescriptionRef vf = (CMVideoFormatDescriptionRef)CFRetain(self->_vfmt);
		CMAudioFormatDescriptionRef af = self->_afmt ? (CMAudioFormatDescriptionRef)CFRetain(self->_afmt) : NULL;
		int rate = self->_rate, ch = self->_channels;
		dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
			writeClip(v, a, vf, af, rate, ch, ^(NSString *path, NSError *e) {
				LogLine(@"clip: %@, %.1f s, written in %.1f s, %@", path.lastPathComponent, sec, CACurrentMediaTime() - t0,
				        e ?: @"no errors");
				if (self.onClip) self.onClip(path, sec, e ?: path ? e : [NSError errorWithDomain:@"ConsoleShift" code:1 userInfo:nil]);
				dispatch_group_leave(self->_saving);
			});
			CFRelease(vf);
			if (af) CFRelease(af);
		});
	});
}
- (void)waitSaved {
	dispatch_sync(_q, ^{});
	dispatch_group_wait(_saving, dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC));
}
- (void)recordFrame:(CMBlockBufferRef)bb size:(size_t)sz key:(BOOL)key at:(double)now {
	if (!_wantRec) return;
	if (!_rec) { // recording can only start with a keyframe, so ask the console for one
		if (!key) {
			if (now - _askT > 1) {
				_askT = now;
				if (self.needKeyframe) self.needKeyframe();
			}
			return;
		}
		_rec = [[Recorder alloc] initWithVideo:_vfmt audio:_afmt rate:_rate channels:_channels at:_vpts];
		if (!_rec) {
			_wantRec = NO;
			if (self.onSaved) self.onSaved(nil, [NSError errorWithDomain:@"ConsoleShift" code:1 userInfo:nil]);
			return;
		}
	}
	[_rec video:bb size:sz format:_vfmt pts:_vpts step:1 / _fps key:key];
	self.recorded = _rec.seconds;
	if (_rec.failed) {
		_wantRec = NO;
		[self closeFile];
	}
}

- (void)reset {
	dispatch_sync(_q, ^{
		[self closeFile];
		[self clearRing];
		[self stopSharp:NO];
		[self->_screen hide:0];
		[self->_quick stop];
		self->_onScreen = self->_quickOn = NO;
		self->_sharpBad = NO;
		self->_started = NO;
		self->_waitKey = YES;
		self->_lastIdx = -1;
		[self->_sync setRate:0];
		[self->_vr flushWithRemovalOfDisplayedImage:YES completionHandler:nil];
		[self->_ar flush];
		[self->_next removeAllObjects];
		[self->_sets removeAllObjects];
		if (self->_vfmt) {
			CFRelease(self->_vfmt);
			self->_vfmt = NULL;
		}
		self->_statT = 0;
		self->_jerks = self->_frames = self->_lost = self->_late = self->_skipped = 0;
		self->_maxGap = 0;
		self->_all = (Totals){0};
		self->_beats.n = 0;
	});
	self.lastVideo = 0;
}

- (void)setHEVC:(BOOL)hevc hdr:(BOOL)hdr {
	_hevc = hevc;
	_hdr = hdr;
}

// ---- Where the sound goes

- (void)setVolume:(float)v muted:(BOOL)m {
	dispatch_async(_q, ^{
		self->_ar.volume = v;
		self->_ar.muted = m;
	});
	[_quick setVolume:v muted:m];
}
- (NSString *)soundState {
	__block NSString *s;
	dispatch_sync(_q, ^{ s = [NSString stringWithFormat:@"%.2f%@", self->_ar.volume, self->_ar.muted ? @" muted" : @""]; });
	return s;
}

// Once an output has a device of its own, it can't go back to following macOS: nil is an exception there, whatever Apple's header says.
// Making a new output instead stops the picture for 0.1 s. So from then on it gets the device of macOS by its UID, and a new one when that
// changes.
- (void)playOn:(NSString *)uid {
	[_quick playOn:uid];
	dispatch_async(_q, ^{
		NSString *now = self->_ar.audioOutputDeviceUniqueID, *to = uid ?: now ? uidOfDevice(usualDevice(NO)) : nil;
		self->_speaker = [uid copy];
		if (!to || [to isEqual:now]) return;
		self->_soundT = self->_soundBad = 0; // if the last one failed, a new output is made at once
		self->_ar.audioOutputDeviceUniqueID = to;
		if (self->_started) [self syncClock:YES]; // Apple says that the clock may stop for a moment
	});
}
- (void)newSound { // an output that failed stays so, a flush does not help
	AVSampleBufferAudioRenderer *old = _ar;
	_ar = [AVSampleBufferAudioRenderer new];
	_ar.volume = old.volume;
	_ar.muted = old.muted;
	if (_speaker) _ar.audioOutputDeviceUniqueID = _speaker;
	[_sync removeRenderer:old atTime:kCMTimeInvalid completionHandler:nil];
	[_sync addRenderer:_ar];
	[self syncClock:YES];
	[self soundAgain];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.3 * NSEC_PER_SEC), _q, ^{
		if (self->_started && fabs(self.clockOff) > 0.005) [self syncClock:YES]; // the new one can stop the clock a little later
	});
}
// On another device the sound that waited for its turn is gone, up to 3 seconds of it with the longest delay
- (void)soundAgain {
	double t = CMTimeGetSeconds(CMTimebaseGetTime(_sync.timebase));
	[_ar flush];
	_again++;
	for (id x in _next) {
		CMSampleBufferRef sb = (__bridge CMSampleBufferRef)x;
		if (CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb)) > t) [_ar enqueueSampleBuffer:sb];
	}
}
- (void)play:(CMSampleBufferRef)sb at:(double)now {
	if (_ar.status == AVQueuedSampleBufferRenderingStatusFailed && now - _soundT > 1) {
		LogLine(@"sound reset: %@", _ar.error.localizedDescription);
		_soundBad = now - _soundT < 5 ? _soundBad + 1 : 0;
		_soundT = now;
		if (_speaker && _soundBad > 1) {
			_speaker = nil;
			if (self.onNoSound) self.onNoSound();
		}
		[self newSound];
	}
	[_ar enqueueSampleBuffer:sb];
	[_next addObject:(__bridge id)sb];
	double t = CMTimeGetSeconds(CMTimebaseGetTime(_sync.timebase));
	NSUInteger old = 0;
	while (old < _next.count && CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp((__bridge CMSampleBufferRef)_next[old])) < t) old++;
	[_next removeObjectsInRange:NSMakeRange(0, old)];
}
- (NSString *)soundWay {
	__block NSString *s;
	dispatch_sync(_q, ^{
		s = [NSString stringWithFormat:@"%@ %d %d %.1f", self->_ar.audioOutputDeviceUniqueID ?: @"-", (int)self->_next.count, self->_again,
		                               self.clockOff * 1000];
	});
	return s;
}

// ---- The clock

- (double)early {
	return _delay < 0.05 || _ultra ? 0 : MAX(SOUND_DELAY - _delay, 0);
}

// Display clock. While playing, a new time takes effect only if it is set for a moment slightly ahead (atHostTime):
// plain setRate:time:, even after a stop, kept the old delay.
- (void)syncClock:(BOOL)live {
	double d = MAX(_delay, SOUND_DELAY), now = CACurrentMediaTime() - _t0 - d;
	if (live)
		[_sync setRate:1
		          time:CMTimeMakeWithSeconds(now + 0.05, 90000)
		    atHostTime:CMTimeAdd(CMClockGetTime(CMClockGetHostTimeClock()), CMTimeMake(50, 1000))];
	else
		[_sync setRate:1 time:CMTimeMakeWithSeconds(now, 90000)];
}

- (double)clockOff {
	return CACurrentMediaTime() - _t0 - MAX(_delay, SOUND_DELAY) - CMTimeGetSeconds(CMTimebaseGetTime(_sync.timebase));
}

- (void)setDelay:(double)delay {
	BOOL same = MAX(delay, SOUND_DELAY) == MAX(_delay, SOUND_DELAY); // then the clock stays as it is
	_delay = delay;
	dispatch_async(_q, ^{
		if (self->_started && !(self->_ultra && same)) [self syncClock:YES];
		for (int i = 0; i < self->_beats.n; i++) self->_beats.b[i].left = NAN; // they were shown with the old delay
		self->_settled = CACurrentMediaTime() + 0.1;
	});
}

- (void)startAt:(double)now {
	_started = YES;
	_t0 = now;
	_speedT = 0;
	_bytes = 0;
	_speedN = 0;
	_vc = _ac = (Clock){0};
	_due = -1;
	_fps = self.startFps ?: FPS;
	_fpsT = now;
	_fpsN = 0;
	_fpsGap = 0;
	_lastArr = now;
	_minLead = 99;
	[self syncClock:NO];
}

- (void)pushVideo:(const uint8_t *)buf size:(size_t)size index:(int)idx {
	[self pushVideo:buf size:size index:idx at:CACurrentMediaTime()];
}
- (void)pushVideo:(const uint8_t *)buf size:(size_t)size index:(int)idx at:(double)now {
	NSData *d = [NSData dataWithBytes:buf length:size];
	dispatch_async(_q, ^{ [self video:d index:idx at:now]; });
}

- (void)pushPCM:(const int16_t *)buf samples:(size_t)n {
	double now = CACurrentMediaTime();
	NSData *d = [NSData dataWithBytes:buf length:n * _channels * 2];
	dispatch_async(_q, ^{ [self audio:d samples:n at:now]; });
}

- (void)setChannels:(int)ch rate:(int)rate {
	_channels = ch;
	_rate = rate;
	AudioStreamBasicDescription a = {.mSampleRate = rate,
	                                 .mFormatID = kAudioFormatLinearPCM,
	                                 .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
	                                 .mBytesPerPacket = 2 * ch,
	                                 .mFramesPerPacket = 1,
	                                 .mBytesPerFrame = 2 * ch,
	                                 .mChannelsPerFrame = ch,
	                                 .mBitsPerChannel = 16};
	dispatch_async(_q, ^{
		if (self->_afmt) CFRelease(self->_afmt);
		self->_afmt = NULL;
		CMAudioFormatDescriptionCreate(NULL, &a, 0, NULL, 0, NULL, NULL, &self->_afmt);
	});
}

- (void)makeFormat {
	NSArray *order = _hevc ? @[ @32, @33, @34 ] : @[ @7, @8 ];
	const uint8_t *ptr[3];
	size_t len[3];
	int n = 0;
	for (NSNumber *k in order) {
		NSData *s = _sets[k];
		if (!s) return;
		ptr[n] = s.bytes;
		len[n++] = s.length;
	}
	CMVideoFormatDescriptionRef f = NULL;
	OSStatus st = _hevc ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(NULL, n, ptr, len, 4, NULL, &f)
	                    : CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, n, ptr, len, 4, &f);
	if (st) {
		LogLine(@"video format not understood: %d", (int)st);
		return;
	}
	BOOL marked = CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_TransferFunction) != NULL;
	if (_hevc && _hdr && !marked) { // the console did not label the colours: without this HDR would look washed out
		CMVideoFormatDescriptionRef h = NULL;
		NSDictionary *x = @{
			(id)kCMFormatDescriptionExtension_ColorPrimaries : (id)kCMFormatDescriptionColorPrimaries_ITU_R_2020,
			(id)kCMFormatDescriptionExtension_TransferFunction : (id)kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ,
			(id)kCMFormatDescriptionExtension_YCbCrMatrix : (id)kCMFormatDescriptionYCbCrMatrix_ITU_R_2020
		};
		if (!CMVideoFormatDescriptionCreateFromHEVCParameterSets(NULL, n, ptr, len, 4, (__bridge CFDictionaryRef)x, &h)) {
			CFRelease(f);
			f = h;
		}
	}
	if (_vfmt && CMFormatDescriptionEqual(_vfmt, f)) {
		CFRelease(f);
		return;
	}
	if (_vfmt) {
		[self closeFile];
		[self clearRing];
		CFRelease(_vfmt);
	}
	_vfmt = f;
	CMVideoDimensions dim = CMVideoFormatDescriptionGetDimensions(f);
	NSString *tf = (__bridge NSString *)CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_TransferFunction);
	BOOL hdr = [tf isEqual:(id)kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ] ||
	           [tf isEqual:(id)kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG];
	LogLine(@"video %dx%d %@, colour %@%@", dim.width, dim.height, _hevc ? @"HEVC" : @"H.264", tf ?: @"not given",
	        marked ? @"" : @" (label is ours or the default)");
	if (self.onFormat) self.onFormat(dim.width, dim.height, hdr);
}

- (void)video:(NSData *)d index:(int)idx at:(double)now {
	const uint8_t *p = d.bytes;
	size_t n = d.length;
	NSMutableData *out = [NSMutableData dataWithCapacity:n + 16];
	BOOL key = NO, setsChanged = NO;
	size_t i = 0, start = SIZE_MAX;
	// Annex B -> blocks with a length
	while (i <= n) {
		BOOL end = i == n, code = !end && i + 3 <= n && p[i] == 0 && p[i + 1] == 0 && p[i + 2] == 1;
		if (code || end) {
			if (start != SIZE_MAX) {
				size_t e = i;
				while (e > start && p[e - 1] == 0) e--;
				size_t l = e - start;
				if (l > 2) {
					int t = _hevc ? (p[start] >> 1) & 0x3f : p[start] & 0x1f;
					BOOL set = _hevc ? (t >= 32 && t <= 34) : (t == 7 || t == 8);
					BOOL vcl = _hevc ? t < 32 : (t >= 1 && t <= 5);
					if (set) {
						_sets[@(t)] = [NSData dataWithBytes:p + start length:l];
						setsChanged = YES;
					}
					if (vcl) {
						if (_hevc ? (t >= 16 && t <= 21) : t == 5) key = YES;
						uint32_t be = htonl((uint32_t)l);
						[out appendBytes:&be length:4];
						[out appendBytes:p + start length:l];
					}
				}
			}
			if (end) break;
			i += 3;
			start = i;
			continue;
		}
		i++;
	}
	if (setsChanged) [self makeFormat];
	if (!out.length) return;
	self.lastVideo = now;
	if (!_started) [self startAt:now];

	// frame time: by number, gently pulled towards the arrival clock
	double arr = now - _t0;
	int step = _lastIdx < 0 ? 1 : (uint16_t)(idx - _lastIdx);
	if (step < 1 || step > 1000) step = 1;
	_lost += step - 1;
	_all.lost += step - 1;
	_lastIdx = idx;
	_fpsN += step;
	_fpsGap = MAX(_fpsGap, now - _lastArr);
	if (now - _fpsT >= 2) { // the console may send 30 frames too; intervals with pauses are no good for measuring
		double q = _fpsN / (now - _fpsT), f = q < 45 ? 30 : 60;
		if (f != _fps && _fpsGap < 0.15) {
			LogLine(@"rate %.0f fps", f);
			_fps = f;
		}
		_fpsT = now;
		_fpsN = 0;
		_fpsGap = 0;
	}
	_vpts = clockNext(&_vc, arr, step / _fps);
	double due = _vpts - self.early;
	// after a change to a shorter delay the next frames must not be shown before the ones that already wait
	_due = due <= _due && _due - due < 0.1 ? _due + 0.001 : due;
	_bytes += d.length;
	_all.bytes += d.length;
	_speedN++;
	if (now - _speedT >= 2) {
		if (_speedT) {
			_speed = _bytes * 8 / 1e6 / (now - _speedT);
			if (self.onSpeed) self.onSpeed(_speed, _speedN / (now - _speedT));
		}
		_speedT = now;
		_bytes = 0;
		_speedN = 0;
	}
	[self stats:now lost:step - 1];
	if (!_vfmt) return;
	if (_vr.status == AVQueuedSampleBufferRenderingStatusFailed || _vr.requiresFlushToResumeDecoding) {
		LogLine(@"decoder reset: %@", _vr.error.localizedDescription ?: @"-");
		[self stopSharp:NO];
		[_vr flush];
		_waitKey = YES;
	}
	if (_waitKey && !key) {
		_skipped++;
		if (_skipped % 30 == 1 && self.needKeyframe) self.needKeyframe();
		return;
	}
	_waitKey = NO;

	CMBlockBufferRef bb = NULL;
	if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, out.length, NULL, NULL, 0, out.length, kCMBlockBufferAssureMemoryNowFlag, &bb))
		return;
	CMBlockBufferReplaceDataBytes(out.bytes, bb, 0, out.length);
	[self recordFrame:bb size:out.length key:key at:now];
	[self ringFrame:out key:key at:now];
	CMSampleTimingInfo ti = {CMTimeMakeWithSeconds(1 / _fps, 90000), CMTimeMakeWithSeconds(_due, 90000), kCMTimeInvalid};
	size_t sz = out.length;
	CMSampleBufferRef sb = NULL;
	if (!CMSampleBufferCreateReady(NULL, bb, _vfmt, 1, 1, &ti, 1, &sz, &sb)) {
		CFMutableDictionaryRef at = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(CMSampleBufferGetSampleAttachmentsArray(sb, true), 0);
		if (!key) CFDictionarySetValue(at, kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
		if (_delay < 0.05 || _ultra) CFDictionarySetValue(at, kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
		[self show:sb key:key at:now];
		CFRelease(sb);
	}
	CFRelease(bb);
}

// ---- Sharper picture. A finished big frame takes ten times the memory of a small one, so with a long delay the frames wait compressed and
// are drawn just before their time.
#define AHEAD 0.15 // seconds before the frame is due
#define NUMBER CFSTR("local.consoleshift.number")

- (void)setPixels:(CGSize)z {
	_pixels = z;
	_screen.size = z;
	dispatch_async(_q, ^{ self->_sharper.target = z; });
}

- (void)show:(CMSampleBufferRef)sb key:(BOOL)key at:(double)now {
	if (!self.sharp && !_ultra) _sharpBad = NO; // switching it off and on tries again
	BOOL want = (self.sharp || _ultra) && !_sharpBad;
	if (want != _sharpOn) { // the decoder can only change at a keyframe
		if (key)
			want ? [self startSharp] : [self stopSharp:YES];
		else if (now - _sharpAsk > 1) {
			_sharpAsk = now;
			if (self.needKeyframe) self.needKeyframe();
		}
	}
	if (!_sharpOn) {
		[self usual:sb];
		return;
	}
	CMSetAttachment(sb, NUMBER, (__bridge CFNumberRef) @(_all.frames), kCMAttachmentMode_ShouldNotPropagate);
	[_soon addObject:(__bridge id)sb];
	[self feedSharp];
}

- (void)startSharp {
	if (!_sharper) {
		_sharper = [Sharper new];
		_sharper.target = _pixels;
		__weak Player *me = self;
		_sharper.ready = ^{
			Player *p = me;
			if (p) dispatch_async(p->_q, ^{ [p takeSharp]; });
		};
	}
	_sharpBad = !_sharper;
	if (!_sharper) return;
	_sharpOn = YES;
	_soonTick = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _q); // frames become due also while nothing arrives
	dispatch_source_set_timer(_soonTick, DISPATCH_TIME_NOW, 8 * NSEC_PER_MSEC, 2 * NSEC_PER_MSEC);
	__weak Player *me = self;
	dispatch_source_set_event_handler(_soonTick, ^{ [me feedSharp]; });
	dispatch_resume(_soonTick);
	LogLine(@"own decoder: on, sharper %d, ultra low %d", self.sharp, _ultra);
}

- (void)stopSharp:(BOOL)showRest { // the frames that still wait depend on each other, so they go through the same decoder
	if (!_sharpOn) return;
	if (showRest) {
		for (id sb in _soon) [_sharper push:(__bridge CMSampleBufferRef)sb number:0 enlarge:NO];
		[_sharper finish];
		[self takeSharp];
	} else
		[_sharper clear];
	[_soon removeAllObjects];
	dispatch_source_cancel(_soonTick);
	_soonTick = nil;
	_sharpOn = NO;
	LogLine(@"own decoder: off");
}

- (void)feedSharp {
	if (!_sharpOn) return;
	double t = CMTimeGetSeconds(CMTimebaseGetTime(_sync.timebase));
	NSUInteger n = 0;
	BOOL now = _delay < 0.05 || _ultra;
	for (id x in _soon) {
		CMSampleBufferRef sb = (__bridge CMSampleBufferRef)x;
		double left = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb)) - t;
		if (!now && left > AHEAD) break;
		n++;
		NSNumber *number = (__bridge NSNumber *)CMGetAttachment(sb, NUMBER, NULL);
		if ([_sharper push:sb number:number.intValue enlarge:self.sharp && (now || left > 0)])
			continue; // too late to be seen: only the next frames need it
		[self stopSharp:NO];
		_sharpBad = YES; // back to the usual way
		_waitKey = YES;
		if (self.needKeyframe) self.needKeyframe();
		return;
	}
	[_soon removeObjectsInRange:NSMakeRange(0, n)];
}

- (void)takeSharp {
	CMSampleBufferRef sb;
	Made m;
	double now = CACurrentMediaTime();
	if (_sharpOn && _sharper.broken && now - _sharpAsk > 0.5) { // nothing new can be shown until a keyframe
		_sharpAsk = now;
		if (self.needKeyframe) self.needKeyframe();
	}
	while (_sharpOn && (sb = [_sharper take:&m])) {
		Beat *b = beatOf(&_beats, m.number);
		if (b) b->decode = m.decode, b->draw = m.draw;
		[self putOut:sb number:m.number];
		CFRelease(sb);
	}
}

// ---- Ultra Low

- (CALayer *)front {
	return _screen.layer;
}
- (CALayer *)newFront {
	return [_screen renew];
}

- (void)setUltra:(BOOL)on {
	if (on) [_screen prepare];
	_wantUltra = on;
	dispatch_async(_q, ^{ self->_ultra = on; });
}
- (BOOL)ultra {
	return _wantUltra;
}

- (void)putOut:(CMSampleBufferRef)sb number:(int)n { // a decoded frame
	CVPixelBufferRef im = CMSampleBufferGetImageBuffer(sb);
	double pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb));
	BOOL own = _ultra && [_screen takes:im];
	if (own)
		[_screen show:im number:n at:_delay < 0.0005 ? 0 : _t0 + pts + _delay];
	else
		[self usual:sb];
	_onScreen = own;
}

- (void)usual:(CMSampleBufferRef)sb { // the way of macOS. The other picture goes when the first frame here has its time
	[_vr enqueueSampleBuffer:sb];
	if (!_onScreen) return;
	_onScreen = NO;
	double left = CMTimeGetSeconds(CMTimeSubtract(CMSampleBufferGetPresentationTimeStamp(sb), CMTimebaseGetTime(_sync.timebase)));
	[_screen hide:MIN(MAX(left, 0), 3) + 0.03];
}

- (void)noteDrawn:(Drawn)d {
	Beat *b = beatOf(&_beats, d.number);
	if (!b) return;
	b->draw += d.draw; // the sharper picture was drawn before
	if (d.shown) b->shown = d.shown - b->at;
}

- (BOOL)quickSound:(NSData *)d samples:(size_t)n at:(double)pts { // NO: the usual way
	if (_ultra && _channels == 2 && _rate == 48000)
		[_quick start];
	else if (_quick.on)
		[_quick stop];
	BOOL on = _quick.on;
	if (on && !_quickOn) { // what waits there would be heard twice
		[_ar flush];
		[_next removeAllObjects];
	}
	_quickOn = on;
	if (on) [_quick add:d.bytes samples:(int)n place:_t0 + pts delay:_delay];
	return on;
}

#ifdef CONSOLESHIFT_TESTS
- (NSString *)ultraWay {
	__block NSString *s;
	dispatch_sync(_q, ^{
		s = [NSString stringWithFormat:@"picture %d %d sound %d left %d late %.0f", self->_onScreen, self->_screen.on, self->_quickOn,
		                               self->_screen.skipped, self->_quick.late * 1000];
	});
	return s;
}
- (double)wrongColours {
	CVPixelBufferRef pb = [_screen copyShown];
	if (!pb) return -1;
	size_t w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb);
	NSData *ours = [_screen pixels:pb];
	NSMutableData *theirs = [NSMutableData dataWithLength:w * h * 4];
	CIContext *cx = [CIContext contextWithOptions:@{kCIContextWorkingColorSpace : NSNull.null}];
	[cx render:[CIImage imageWithCVPixelBuffer:pb options:@{kCIImageColorSpace : NSNull.null}]
	      toBitmap:theirs.mutableBytes
	      rowBytes:w * 4
	        bounds:CGRectMake(0, 0, w, h)
	        format:kCIFormatBGRA8
	    colorSpace:nil];
	CVPixelBufferRelease(pb);
	const uint8_t *a = ours.bytes, *b = theirs.bytes;
	double sum = 0;
	for (size_t i = 0; i < w * h * 4; i++)
		if (i % 4 != 3) sum += abs(a[i] - b[i]);
	return sum / (w * h * 3);
}
#endif

- (void)audio:(NSData *)d samples:(size_t)n at:(double)now {
	if (!_afmt) return;
	if (!_started) [self startAt:now];
	double apts = clockNext(&_ac, now - _t0, (double)n / _rate);
	[_rec audio:d samples:n pts:apts];
	if (_ring.count) {
		Chunk *c = [Chunk new];
		c->d = d;
		c->pts = apts;
		c->n = n;
		[_ringA addObject:c];
	}
	if ([self quickSound:d samples:n at:apts]) return;
	CMBlockBufferRef bb = NULL;
	if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, d.length, NULL, NULL, 0, d.length, kCMBlockBufferAssureMemoryNowFlag, &bb)) return;
	CMBlockBufferReplaceDataBytes(d.bytes, bb, 0, d.length);
	CMSampleBufferRef sb = NULL;
	if (!CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, bb, _afmt, n, CMTimeMakeWithSeconds(apts, _rate), NULL, &sb)) {
		[self play:sb at:now];
		CFRelease(sb);
	}
	CFRelease(bb);
}

- (void)totals:(void (^)(Totals))done {
	dispatch_async(_q, ^{
		Totals t = self->_all;
		t.began = t.frames ? self->_t0 : 0;
		t.at = CACurrentMediaTime();
		dispatch_async(dispatch_get_main_queue(), ^{ done(t); });
	});
}

- (Timing)since:(double)from now:(double)now {
	Timing t = timingSince(&_beats, from);
	Echoes e = {0};
	if (self.readWay) self.readWay(&e);
	if (e.n) addWay(&t, &_beats, &e, from, now);
	return t;
}

- (void)timing:(double)sec then:(void (^)(Timing))done {
	dispatch_async(_q, ^{
		double now = CACurrentMediaTime();
		Timing t = [self since:now - sec now:now];
		t.idle = self->_all.frames ? now - self->_lastArr : NAN;
		dispatch_async(dispatch_get_main_queue(), ^{ done(t); });
	});
}

static NSString *ms(double sec) { return isnan(sec) ? @"-" : [NSString stringWithFormat:@"%.1f", sec * 1000]; }

- (void)stats:(double)now lost:(int)lost {
	double lead = _due - CMTimeGetSeconds(CMTimebaseGetTime(_sync.timebase)), t = CACurrentMediaTime(), must = 0,
	       spare = _delay < 0.05 || t < _settled ? NAN : lead;
	BOOL late = lead < ON_TIME;
	if (_onScreen) { // what is left is counted from the finished picture, and a frame is late when the next one could be there already
		must = _sharper.cost / 1000 + 0.002;
		double after = t - _t0 - _vpts + must; // since its place in the stream
		lead = MAX(_delay, must) - after;
		spare = _delay > 0.0005 ? _delay - after : NAN;
		late = lead < -1 / _fps;
	}
	if (_all.frames >= WARMUP)
		addBeat(&_beats, (Beat){.at = now,
		                        .gap = now - _lastArr,
		                        .slip = now - _t0 - _vpts,
		                        .wait = t - now,
		                        .left = spare,
		                        .loss = self.packetLoss,
		                        .lost = lost,
		                        .late = late,
		                        .number = _all.frames + 1,
		                        .must = must});
	_frames++;
	_all.frames++;
	if (late) _late++, _all.late++;
	_minLead = MIN(_minLead, lead);
	_maxGap = MAX(_maxGap, now - _lastArr);
	if (now - _lastArr > 0.08) _jerks++;
	_lastArr = now;
	if (!_statT) _statT = now;
	if (now - _statT >= 5) {
		LogLine(@"STAT %.0f fps, %.0f Mbit/s, longest pause %.0f ms, smallest margin %.0f ms, lost %d, late %d, skipped %d, resets %d, "
		        @"sound %d, delay %.2f",
		        _frames / (now - _statT), _speed, _maxGap * 1000, _minLead * 1000, _lost, _late, _skipped, _vc.shifts, _ac.shifts, _delay);
		Timing w = [self since:now - 5 now:t];
		LogLine(@"TIME real delay %@ ms; 95%% of frames: %@ ms after the one before, %@ ms behind the stream, %@ ms in the queue, at least "
		        @"%@ ms to spare; packets lost %.2f%%; needs a delay of %@ ms",
		        ms(w.shown), ms(w.gap95), ms(w.slip95), ms(w.wait95), ms(w.left95), isnan(w.loss) ? 0 : w.loss * 100, ms(w.need));
		if (!isnan(w.way) || w.wayLost)
			LogLine(
			    @"WAY to the router and back %@ ms, at most %@ ms, %d not answered; lost frames %d, on the Mac's side %d; late %d, on the "
			    @"Mac's side %d",
			    ms(w.way), ms(w.wayMax), w.wayLost, w.lostBy.all, w.lostBy.mac, w.lateBy.all, w.lateBy.mac);
		if (self.onNet)
			self.onNet(
			    (NetWin){_frames, _lost, _late, _jerks, _minLead, _maxGap, _delay, now - _t0, w.need, w.lostBy, w.lateBy, w.typical});
		if (_onScreen || _quickOn)
			LogLine(@"ULTRA decoding %@ ms, drawing %@ ms, %d left out, sound %.0f ms behind", ms(w.decode95), ms(w.draw95),
			        _screen.skipped, _quickOn ? _quick.late * 1000 : 100);
		else if (_sharpOn)
			LogLine(@"sharper picture: %.1f ms for a frame, %lu wait", _sharper.cost, _soon.count);
		_statT = now;
		_jerks = _frames = _lost = _late = _skipped = _vc.shifts = _ac.shifts = 0;
		_maxGap = 0;
		_minLead = 99;
	}
}

- (CVPixelBufferRef)copyShown CF_RETURNS_RETAINED {
	CVPixelBufferRef pb = _screen.on ? [_screen copyShown] : NULL;
	return pb ?: [_vr copyDisplayedPixelBuffer];
}

- (CGSize)shownSize {
	CVPixelBufferRef pb = [self copyShown];
	CGSize z = pb ? CGSizeMake(CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb)) : CGSizeZero;
	CVPixelBufferRelease(pb);
	return z;
}

- (int)shownNumber { // test: frame number from the clip count.h265, -1 if there is no picture
	static CIContext *cx;
	static uint8_t px[192 * 4];
	if (!cx) cx = [CIContext contextWithOptions:@{kCIContextWorkingColorSpace : NSNull.null}];
	CVPixelBufferRef pb = [self copyShown];
	if (!pb) return -1;
	double k = 192.0 / CVPixelBufferGetWidth(pb); // it may be enlarged
	CIImage *im = [[CIImage imageWithCVPixelBuffer:pb] imageByApplyingTransform:CGAffineTransformMakeScale(k, k)];
	[cx render:im toBitmap:px rowBytes:sizeof px bounds:CGRectMake(0, 50, 192, 1) format:kCIFormatRGBA8 colorSpace:nil];
	CVPixelBufferRelease(pb);
	int n = 0;
	for (int b = 0; b < 12; b++)
		if (px[(b * 16 + 8) * 4] > 127) n |= 1 << b;
	return n;
}

// The frame on screen right now. HDR is converted to the normal range so that the image looks right everywhere.
- (NSData *)png {
	CVPixelBufferRef pb = [self copyShown];
	if (!pb) return nil;
	static CIContext *cx;
	static CGColorSpaceRef rgb;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cx = [CIContext context];
		rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	});
	NSData *d = [cx PNGRepresentationOfImage:[CIImage imageWithCVPixelBuffer:pb options:@{kCIImageToneMapHDRtoSDR : @YES}]
	                                  format:kCIFormatRGBA8
	                              colorSpace:rgb
	                                 options:@{}];
	CVPixelBufferRelease(pb);
	return d;
}
- (BOOL)snapshot:(NSString *)path {
	return [[self png] writeToFile:path atomically:YES];
}
@end
