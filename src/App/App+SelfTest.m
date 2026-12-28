#ifdef CONSOLESHIFT_TESTS
// Self-tests without a console, compiled only into the test build (make test)
#import "AppInternal.h"
#import "Air.h"
#import "Cable.h"
#import "Devices.h"
#import "Fake.h"
#import "Feel.h"
#import "Line.h"
#import "Moves.h"
#import "Games.h"
#import "PSN.h"
#import "Shortcuts.h"
#import "SignIn.h"
#import "Trackpad.h"
#import "Web.h"
#import <GameController/GameController.h>
#import <AVFoundation/AVFoundation.h>
#include <arpa/inet.h>
#include <chiaki/gkcrypt.h>
#include <chiaki/packetstats.h>
#include <chiaki/regist.h>
#include <chiaki/takion.h>
#include <chiaki/takionsendbuffer.h>
#include <json-c/json_object.h>
#include <json-c/json_pointer.h>
#include <json-c/json_tokener.h>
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

// A stand-in for a DualSense, macOS makes no snapshots of one. It only remembers what it was told.
@interface FakeTrigger : GCDualSenseAdaptiveTrigger
@property (atomic) int told; // mode as in TriggerFx
@end
@implementation FakeTrigger
- (void)setModeOff {
	self.told = 0;
}
- (void)setModeFeedbackWithResistiveStrengths:(GCDualSenseAdaptiveTriggerPositionalResistiveStrengths)z {
	self.told = 1;
}
- (void)setModeWeaponWithStartPosition:(float)a endPosition:(float)b resistiveStrength:(float)f {
	self.told = 2;
}
- (void)setModeVibrationWithAmplitudes:(GCDualSenseAdaptiveTriggerPositionalAmplitudes)z frequency:(float)f {
	self.told = 3;
}
@end
@interface FakeSense : GCDualSenseGamepad
@property (nonatomic) FakeTrigger *l, *r;
@end
@implementation FakeSense
- (GCDualSenseAdaptiveTrigger *)leftTrigger {
	return self.l;
}
- (GCDualSenseAdaptiveTrigger *)rightTrigger {
	return self.r;
}
@end
@interface FakeLight : NSObject // in place of GCDeviceLight, which only macOS can make
@property (atomic, copy) GCColor *color;
@end
@implementation FakeLight
@end
@interface FakeMotor : NSObject // the motor of one handle: CHHapticEngine and its player in one
@property (atomic) float level;
@property (atomic) double since; // when it got that level
@property (atomic) BOOL on;      // the engine runs
@property (nonatomic) BOOL playsHapticsOnly;
@property (nonatomic, copy) id stoppedHandler, resetHandler;
@end
@implementation FakeMotor {
	float _set;
	BOOL _runs;
}
- (void)now:(float)v {
	if (v != self.level) self.since = CACurrentMediaTime();
	self.level = v;
}
- (BOOL)startAndReturnError:(NSError **)e {
	return self.on = YES;
}
- (void)stopWithCompletionHandler:(id)h {
	self.on = NO;
}
- (id)createPlayerWithPattern:(id)p error:(NSError **)e {
	return self;
}
- (BOOL)sendParameters:(NSArray *)p atTime:(double)t error:(NSError **)e {
	_set = [[p[0] valueForKey:@"value"] floatValue];
	if (_runs) [self now:_set];
	return YES;
}
- (BOOL)startAtTime:(double)t error:(NSError **)e {
	[self now:_set];
	return _runs = YES;
}
- (BOOL)stopAtTime:(double)t error:(NSError **)e {
	[self now:0];
	_runs = NO;
	return YES;
}
@end
@interface FakeMotors : NSObject // in place of GCDeviceHaptics
@property (nonatomic) FakeMotor *left, *right;
@end
@implementation FakeMotors
- (NSSet *)supportedLocalities {
	return [NSSet setWithObjects:GCHapticsLocalityLeftHandle, GCHapticsLocalityRightHandle, nil];
}
- (id)createEngineWithLocality:(NSString *)w {
	return [w isEqual:GCHapticsLocalityLeftHandle] ? self.left : self.right;
}
@end
@interface FakePower : NSObject // in place of GCDeviceBattery
@property (nonatomic) float batteryLevel;
@property (nonatomic) GCDeviceBatteryState batteryState;
@end
@implementation FakePower
@end
@interface FakePad : GCController
@property (nonatomic) FakeSense *sense;
@property (nonatomic) FakeLight *lamp;
@property (nonatomic) FakePower *power;
@property (nonatomic) FakeMotors *motors;
@end
@implementation FakePad
+ (FakePad *)make {
	FakePad *p = [FakePad new];
	p.sense = [FakeSense new];
	p.sense.l = [FakeTrigger new];
	p.sense.r = [FakeTrigger new];
	p.lamp = [FakeLight new];
	return p;
}
- (GCExtendedGamepad *)extendedGamepad {
	return self.sense;
}
- (GCPhysicalInputProfile *)physicalInputProfile {
	return self.sense;
}
- (GCDeviceLight *)light {
	return (id)self.lamp;
}
- (GCMotion *)motion {
	return nil;
}
- (GCDeviceHaptics *)haptics {
	return (id)self.motors;
}
- (GCDeviceBattery *)battery {
	return (id)self.power;
}
@end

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

static BOOL gBad;
static void check(BOOL good, NSString *what) {
	gBad |= !good;
	printf("%s %s\n", good ? "ok  " : "FAIL", what.UTF8String);
}

// What the library tells the PS5 about lost sound packets, 100 a second and counted every 0.2 s, and the whole way through their 16 bits
static void lossTest(void) {
	ChiakiPacketStats s;
	uint64_t got, lost, false1 = 0, all = 0;
	chiaki_packet_stats_init(&s);
	for (int i = 0; i < 90000; i++) { // 15 minutes, nothing is lost
		chiaki_packet_stats_push_seq(&s, (ChiakiSeqNum16)i);
		if (i % 20 != 19) continue;
		chiaki_packet_stats_get(&s, true, &got, &lost);
		false1 += lost;
		all += got;
	}
	check(!false1 && all == 90000, [NSString stringWithFormat:@"15 minutes without a loss: %llu of %llu reported lost", false1, all]);
	uint64_t twice = 0, real = 0;
	for (int i = 90000; i < 180000; i++) { // now every hundredth one comes twice and every fiftieth never
		if (i % 50 != 7) chiaki_packet_stats_push_seq(&s, (ChiakiSeqNum16)i);
		if (i % 100 == 31) chiaki_packet_stats_push_seq(&s, (ChiakiSeqNum16)i), twice++;
		if (i % 20 != 19) continue;
		chiaki_packet_stats_get(&s, true, &got, &lost);
		real += lost;
	}
	check(real > 800 && real <= 1800, [NSString stringWithFormat:@"1800 lost and %llu came twice: %llu reported lost", twice, real]);
	chiaki_packet_stats_fini(&s);
	if (!gBad) printf("losses ok\n");
}

// Answers of a router over the last 20 seconds, each after `took`; NAN: it does not answer
static void fillEchoes(Echoes *e, double took) {
	double now = CACurrentMediaTime();
	*e = (Echoes){0};
	for (int i = 1000; i > 0; i--) {
		addEcho(e, now - i * ECHO_EVERY);
		if (i * ECHO_EVERY > took) answered(e, 0, now - i * ECHO_EVERY + took);
	}
}

// Whose side the trouble is on: 10 made-up seconds, then the real thing with this Mac in place of the router
static void sideTest(void) {
	static Echoes e;
	static Beats b;
	__block double pause = 0;               // the Mac's way stands still that long, twice a second like with AirDrop
	double (^held)(double) = ^(double at) { // when something sent at that moment gets through
		double in = fmod(at, 0.524);
		return in < pause ? at - in + pause : at;
	};
	Timing (^run)(int, double, int) = ^(int skip, double ps5,
	                                    int gone) { // every question unanswered that is a multiple of `skip`; the PS5's
		e = (Echoes){0};                            // frames held up for `ps5` once a second; frames lost once a second
		b = (Beats){0};
		for (int i = 0; i < 550; i++) {
			double at = 100 + i * ECHO_EVERY;
			addEcho(&e, at);
			if (!skip || i % skip) answered(&e, 0, held(at) + .003);
		}
		double was = 101, sent = 0;
		for (int i = 0, lost = 0; i < 600; i++) {
			double due = 101 + i / 60.0, in = fmod(due + .77, 1);
			sent = MAX(sent, in < ps5 ? due - in + ps5 : due);
			if (i % 60 >= 60 - gone) {
				lost++;
				continue;
			}
			double at = held(sent), slip = at - due;
			addBeat(&b,
			        (Beat){.at = at, .gap = at - was, .slip = slip, .wait = .002, .left = .05 - slip, .lost = lost, .late = slip > .03});
			was = at;
			lost = 0;
		}
		Timing t = timingSince(&b, 101);
		addWay(&t, &b, &e, 101, 111);
		return t;
	};
	NSString * (^say)(NSString *, Timing) = ^(NSString *what, Timing t) {
		return [NSString stringWithFormat:@"%@: lost %d, Mac's %d; late %d, Mac's %d; router %.1f, longest %.1f ms, %d lost", what,
		                                  t.lostBy.all, t.lostBy.mac, t.lateBy.all, t.lateBy.mac, t.way * 1000, t.wayMax * 1000, t.wayLost];
	};
	Timing t = run(0, 0, 0);
	check(troubleIn(t) == SIDE_UNKNOWN && fabs(t.way - .003) < 1e-6 && fabs(t.wayMax - .003) < 1e-6 && !t.wayLost,
	      say(@"a calm network", t));
	t = run(0, 0, 6);
	check(t.lostBy.all == 9 && troubleIn(t) == SIDE_PS5, say(@"lost on the PS5's side", t));
	t = run(0, .09, 0);
	check(t.lateBy.all > 20 && troubleIn(t) == SIDE_PS5, say(@"held up on the PS5's side", t));
	pause = .075;
	t = run(0, 0, 0);
	check(t.lateBy.all > 40 && troubleIn(t) == SIDE_MAC && t.wayMax > .06 && t.wayMax < .08, say(@"held up on the Mac's side", t));
	t = run(0, 0, 6);
	check(sideOf(t.lostBy) == SIDE_PS5 && sideOf(t.lateBy) == SIDE_MAC, say(@"lost there and held up here", t));
	pause = .524; // nothing gets through any more
	t = run(0, 0, 0);
	check(t.lateBy.all > 100 && troubleIn(t) == SIDE_MAC, say(@"the Mac's way is always slow", t));
	pause = 0;
	t = run(5, 0, 6);
	check(troubleIn(t) == SIDE_PS5 && t.wayLost > 80, say(@"a router that leaves out every fifth answer", t));
	t = run(2, 0, 6);
	check(troubleIn(t) == SIDE_UNKNOWN && t.wayLost > 200, say(@"every second one: it says nothing", t));
	t = run(1, 0, 6);
	check(troubleIn(t) == SIDE_UNKNOWN && isnan(t.way) && isnan(t.wayMax), say(@"a router that never answers", t));
	for (int i = 0; i < 550; i++) // the way breaks off for 0.2 s right before every loss
		if (fmod(e.e[i].sent - 101 + .1, 1) > .2) e.e[i].took = .003;
	t = timingSince(&b, 101);
	addWay(&t, &b, &e, 101, 111);
	check(troubleIn(t) == SIDE_MAC && t.wayLost > 80, say(@"lost on the Mac's side", t));
	check(sideOf((Blame){3, 1}) == SIDE_PS5 && sideOf((Blame){5, 2}) == SIDE_BOTH && sideOf((Blame){3, 2}) == SIDE_MAC,
	      @"a third and two thirds");

	char way[64];
	BOOL wifi;
	check(!findRouter("127.0.0.1", way, sizeof way, &wifi) && !findRouter("nobody", way, sizeof way, &wifi),
	      @"no router for this Mac itself");
	Router *r = [Router new], *other = [Router new]; // each has to know its own answers
	[r ask:@"127.0.0.1"];
	[other ask:@"127.0.0.1"];
	usleep(2500000);
	[r read:&e];
	b = (Beats){0};
	double now = CACurrentMediaTime();
	t = timingSince(&b, now - 2);
	addWay(&t, &b, &e, now - 2, now);
	check(e.n > 60 && e.n < 140 && !t.wayLost && t.way < .01, say([NSString stringWithFormat:@"%d real questions", e.n], t));
	[r stop];
	usleep(100000);
	[r read:&e];
	int n = e.n;
	usleep(200000);
	[r read:&e];
	check(e.n == n, @"nothing is asked after the end");
	[r watch:@"127.0.0.1"];
	[r read:&e];
	check(!e.n, @"a new session begins with nothing");
	[other stop];
	if (!gBad) printf("side ok\n");
}

// What the library prints byte by byte stays out of the log, everything else gets in: --logtest
static void logTest(void) {
	FILE *was = gLog;
	char *text = NULL;
	size_t size = 0;
	gLog = open_memstream(&text, &size);
	uint8_t buf[300];
	for (int i = 0; i < 300; i++) buf[i] = "Secret 42"[i % 9];
	int sizes[] = {1, 15, 16, 17, 300};
	for (int i = 0; i < 5; i++) chiaki_log_hexdump(&gCLog, CHIAKI_LOG_WARNING, buf, sizes[i]);
	for (int i = 0; i < 256; i++) buf[i] = i;
	chiaki_log_hexdump(&gCLog, CHIAKI_LOG_INFO, buf, 256);
	CHIAKI_LOGI(&gCLog, "CTRL RECEIVED");
	fflush(gLog);
	size_t dumps = size;
	const char *keep[] = {"Ctrl connected", "offset 12 is not a dump", "",
	                      "     0 this line is as long as one of a dump and has to stay in the log",
	                      "0123456789abcdef 0123456789abcdef 0123456789abcdef 0123456789abcdef 012"};
	for (int i = 0; i < 5; i++) CHIAKI_LOGW(&gCLog, "%s", keep[i]);
	CHIAKI_LOGE(&gCLog, "Reported Application Reason: 0x80108b10 (in use)");
	fclose(gLog);
	gLog = was;
	NSString *s = @(text ?: "");
	free(text);
	int kept = 0;
	for (int i = 0; i < 5; i++) kept += [s containsString:[NSString stringWithFormat:@"[W] %s\n", keep[i]]];
	check(!dumps, [NSString stringWithFormat:@"dumps of 1 to 300 bytes leave %zu bytes in the log", dumps]);
	check(kept == 5, [NSString stringWithFormat:@"%d of 5 other lines are in it, also those that look alike", kept]);
	check([s containsString:@"[E] Reported"] && atomic_load(&gAppReason) == 0x80108b10, @"the refusal code is still picked out");
	NSDictionary *told = @{
		// what the internet part of the library says, and what of it may be written down
		@"Sending to 203.0.113.5:9303 from 192.168.1.20" : @"Sending to …:9303 from 192.168.1.20",
		@"at 10.0.0.7, 172.20.1.1, 172.32.1.1 and 127.0.0.1" : @"at 10.0.0.7, 172.20.1.1, … and 127.0.0.1",
		@"version 1.10.1, try 3 of 20" : @"version 1.10.1, try 3 of 20",
		@"Couldn't parse the following json: {\"a\": 1,\n \"b\": 2}" : @"Couldn't parse the following json: …",
		@"sessionId is not a UUIDv4, was 'abc def'." : @"sessionId is not a UUIDv4, was ….",
		@"session 7f1b1c1e-6a0e-4d0c-9a53-0f3f6f6f0b11 is gone" : @"session … is gone",
		@"account 1234567890123456789, code 80108b10" : @"account …, code 80108b10",
		@"card 00:1a:2B:3c:4d:5e, address 2001:db8::7334" : @"card …, address …",
		@"key 0123456789abcdef0123456789abcdef and eyJhbGciOiJI-UzI1_NiJ9.x" : @"key … and ….x",
		@"check_candidates: Waiting for candidate responses timed out" : @"check_candidates: Waiting for candidate responses timed out",
		@"Alex's PS5 successfully registered for Remote Play" : @"… successfully registered for Remote Play"
	};
	for (NSString *t in told)
		check([forLog(t) isEqual:told[t]], [NSString stringWithFormat:@"%@", [forLog(t) stringByReplacingOccurrencesOfString:@"\n"
		                                                                                                          withString:@" "]]);
	if (!gBad) printf("log ok\n");
}

static int filesOpen(void) {
	int n = 0;
	for (int i = 0; i < 1024; i++) n += fcntl(i, F_GETFD) >= 0;
	return n;
}

// Playing over the internet up to the first packet, with a made-up PSN and PS5 on this Mac: --psntest way, --psntest asleep
static void psnTest(BOOL slow) {
	char *text = NULL;
	size_t size = 0;
	FILE *log = open_memstream(&text, &size);
	gLog = log;
	NSString *yes = @"203.0.113.5|home.example.com|my-home.dyndns.org",
	         *no = @"|localhost|1.2.3|300.1.1.1|http://a.example.com|a.example.com:9295|-a.com|a b.com|::1|a..com";
	BOOL good = YES;
	for (NSString *s in [yes componentsSeparatedByString:@"|"]) good &= [homeName([NSString stringWithFormat:@" %@\n", s]) isEqual:s];
	for (NSString *s in [no componentsSeparatedByString:@"|"]) good &= !homeName(s);
	check(good, @"which text can be the address of a home");
	NSURL * (^url)(NSString *) = ^(NSString *s) { return [NSURL URLWithString:s]; };
	NSString *back = @"https://remoteplay.dl.playstation.net/remoteplay/redirect";
	check([psnPage().scheme isEqual:@"https"] && psnOwn(psnPage()) && [psnPage().query containsString:@"duid=0000000"] &&
	          ![psnPage() isEqual:psnPage()],
	      @"Sony's page, for a new device each time");
	check([psnCode(url([back stringByAppendingString:@"?code=v3.AbC&cid=1"])) isEqual:@"v3.AbC"] &&
	          !psnCode(url([back stringByAppendingString:@"?error=access_denied"])) &&
	          !psnCode(url(@"https://example.com/remoteplay/redirect?code=1")) && !psnCode(nil),
	      @"the code comes only from the end of the sign-in");
	check(psnOwn(url(@"https://my.account.sony.com/a")) && psnOwn(url(@"https://sony.com/")) &&
	          !psnOwn(url(@"http://my.account.sony.com/")) && !psnOwn(url(@"https://evilsony.com/")) &&
	          !psnOwn(url(@"https://sony.com.example.com/")) && !psnOwn(nil),
	      @"which pages belong to Sony");

	const char *half = "{\"a\": {\"list\": [1, {\"id\": 18446744073709551615, \"no\": null}], \"t\": \"\\u00e9 }\"}, \"n\": -5,} rest";
	json_tokener *t = json_tokener_new();
	json_object *o = json_tokener_parse_ex(t, half, 20), *x = NULL;
	check(!o, @"half a message is no message yet");
	o = json_tokener_parse_ex(t, half + 20, (int)strlen(half) - 20);
	check(o && !json_pointer_get(o, "/a/list/1/id", &x) && (uint64_t)json_object_get_int64(x) == UINT64_MAX,
	      @"the rest of it, with all 64 bits of a number");
	check(!json_pointer_get(o, "/a/t", &x) && json_object_is_type(x, json_type_string) && !strcmp(json_object_get_string(x), "é }") &&
	          json_pointer_get(o, "/a/list/7", &x) < 0 && !x && json_object_object_get_ex(o, "n", &x) && json_object_get_int(x) == -5,
	      @"texts, numbers and what is not there");
	json_object_put(o);
	json_tokener_free(t);
	check(!json_tokener_parse("nonsense") && !json_tokener_parse(NULL), @"no message at all");

	NSDictionary *key = nil, *next = nil;
	NSData *who = nil;
	NSArray<NSDictionary *> *list = nil;
	long code = 1;
	Fake *f = [Fake new];
	check([f start], @"the made-up PSN is there");
	check(!webAsk([NSURLRequest requestWithURL:url(@"https://example.com/")], 3, &code) && !code, @"nobody but Sony is asked");
	check(psnBegin(@"another", &key) == PSN_SIGNIN && !key, @"a sign-in with a wrong code");
	check(psnBegin(kFakeCode, &key) == PSN_OK && [key[@"token"] length] && [key[@"refresh"] length] &&
	          [key[@"until"] timeIntervalSinceNow] > 3500,
	      @"a sign-in");
	uint8_t id8[8];
	parseAccount(@(kFakeAccount).stringValue, id8);
	check(psnWho(key[@"token"], &who) == PSN_OK && [who isEqual:[NSData dataWithBytes:id8 length:8]], @"whose it is");
	check(psnRenew(key, &next) == PSN_OK && ![next[@"token"] isEqual:key[@"token"]] && ![next[@"refresh"] isEqual:key[@"refresh"]],
	      @"renewed");
	check(psnRenew(key, &key) == PSN_SIGNIN && psnRenew(@{}, &key) == PSN_SIGNIN, @"with the old key it is over");
	f.refuseSign = 503;
	check(psnRenew(next, &key) == PSN_REFUSED, @"a trouble at Sony is not the end of the sign-in");
	f.refuseSign = 0;
	NSString *token = next[@"token"];
	f.consoles = 2;
	check(psnConsoles(token, &list) == PSN_OK && list.count == 2 && [list[1][@"ps5"] isEqual:@"PS5-2"] &&
	          [list[1][@"duid"] isEqual:[f duid:1]],
	      @"the consoles with Remote Play on");
	f.consoles = 0;
	check(psnConsoles(token, &list) == PSN_NONE, @"none of them has it on");
	f.consoles = 1;
	NSString *way = gWebTo;
	gWebTo = @"127.0.0.1:1";
	check(psnRenew(next, &key) == PSN_OFFLINE && psnConsoles(token, &list) == PSN_OFFLINE, @"no connection");
	gWebTo = way;
	check([homeAddress(@"127.0.0.1") isEqual:kFakeOutside], @"the outside address");
	FILE *p = popen("/sbin/route -n get default 2>/dev/null", "r");
	char card[IF_NAMESIZE] = "", line[200];
	while (p && fgets(line, sizeof line, p)) sscanf(line, " interface: %15s", card);
	if (p) pclose(p);
	BOOL vpn = !strncmp(card, "utun", 4) || !strncmp(card, "ppp", 3) || !strncmp(card, "ipsec", 5);
	check(vpnOn() == vpn, [NSString stringWithFormat:@"the way out of this Mac is %s, a VPN: %d", card[0] ? card : "none", vpnOn()]);
	[f heard];

	__block NSMutableString *steps = [NSMutableString string];
	__block double until = INFINITY;
	void (^step)(PsnStep) = ^(PsnStep s) { [steps appendFormat:@"%d", s]; };
	BOOL (^want)(void) = ^BOOL { return CACurrentMediaTime() < until; };
	void (^gone)(NSString *) = ^(NSString *what) { // the session is taken off Sony's list, and the line is closed
		double t0 = CACurrentMediaTime();
		NSMutableString *all = [NSMutableString string];
		while ((f.line || ![all containsString:@"leave"]) && CACurrentMediaTime() - t0 < 8) {
			usleep(50000);
			[all appendFormat:@"%@ ", f.heard];
		}
		check(!f.line && [all containsString:@"leave"],
		      [NSString stringWithFormat:@"%@: signed off after %.1f s", what, CACurrentMediaTime() - t0]);
	};
	int files = filesOpen();
	PsnEnd end = PSN_OK;
	double t0 = 0;
	if (slow) { // waiting for the PS5 in vain takes the library half a minute
		f.asleep = YES;
		t0 = CACurrentMediaTime();
		check(!psnReach(token, [f duid:0], want, step, &end) && end == PSN_ASLEEP && f.pings > 3,
		      [NSString stringWithFormat:@"the PS5 does not come: over after %.0f s, the line was checked %d times",
		                                 CACurrentMediaTime() - t0, f.pings]);
		gone(@"nobody came");
	}
	for (int i = 0; i < 2 && !slow; i++) {
		end = PSN_STOPPED;
		[steps setString:@""];
		f.hasty = i;
		t0 = CACurrentMediaTime();
		ChiakiHolepunchSession w = psnReach(token, [f duid:0], want, step, &end);
		char at[INET6_ADDRSTRLEN] = "";
		if (w) chiaki_get_ps_selected_addr(w, at);
		NSString *heard = f.heard;
		check(w && end == PSN_OK && !strcmp(at, "127.0.0.1") && [steps isEqual:@"012"] &&
		          [heard isEqual:@"session call result offer accept result"],
		      [NSString stringWithFormat:@"the way to the PS5 in %.1f s: %@", CACurrentMediaTime() - t0, heard]);
		if (w) {
			int s = *chiaki_get_holepunch_sock(w, CHIAKI_HOLEPUNCH_PORT_TYPE_CTRL), ttl = 0;
			getsockopt(s, IPPROTO_IP, IP_TTL, &ttl, &(socklen_t){sizeof ttl});
			check(f.early == 1 && ttl == 64, [NSString stringWithFormat:@"the Mac wrote first, %@, later packets reach far: %d",
			                                                            i ? @"and got an answer" : @"unheard", ttl]);
			f.packets = 0;
			send(s, "hello", 5, 0);
			usleep(200000);
			check(f.packets == 1, @"packets go straight to it");
			psnDrop(w);
			gone(@"an unused way");
		}
	}
	if (!slow) {
		f.asleep = YES;
		until = CACurrentMediaTime() + 2;
		t0 = CACurrentMediaTime();
		BOOL none = !psnReach(token, [f duid:0], want, step, &end);
		t0 = CACurrentMediaTime() - t0;
		check(none && end == PSN_STOPPED && t0 < 3.2, [NSString stringWithFormat:@"the user gives up after 2 s: over in %.1f s", t0]);
		gone(@"given up");
		until = INFINITY;
		f.asleep = NO;
		f.refuse = 403;
		check(!psnReach(token, [f duid:0], want, step, &end) && end == PSN_REFUSED, @"PSN refuses the session");
		f.refuse = 0;
		check(!psnReach(@"old", [f duid:0], want, step, &end) && end == PSN_REFUSED, @"the key is not good any more");
		check(!psnReach(token, NSData.data, want, step, &end) && end == PSN_NONE, @"no console was chosen");
		gWebTo = @"127.0.0.1:1";
		check(!psnReach(token, [f duid:0], want, step, &end) && end == PSN_OFFLINE, @"no connection to PSN");
		gWebTo = way;
		[f heard];
		f.walled = YES;
		t0 = CACurrentMediaTime();
		none = !psnReach(token, [f duid:0], want, step, &end);
		check(none && end == PSN_NOWAY,
		      [NSString stringWithFormat:@"no packet gets through: over after %.0f s", CACurrentMediaTime() - t0]);
		gone(@"no way");
	}
	sleep(1);
	int left = filesOpen() - files;
	check(left <= 2, [NSString stringWithFormat:@"%d files and sockets stay open", left]);
	check(!f.wrong, [@"what Sony would not have understood: " stringByAppendingString:f.wrong ?: @"nothing"]);
	fflush(log);
	NSString *all = @(text ?: "");
	gLog = NULL;
	BOOL clean = YES;
	for (NSString *s in @[ token, key[@"token"] ?: token, kFakeCode, @(kFakeAccount).stringValue, kFakeOutside, @"a0a0a0a0", @"PS5-1" ])
		clean &= ![all containsString:s];
	check(clean && all.length > 500,
	      [NSString stringWithFormat:@"%lu letters in the log, no key, number or address among them", (unsigned long)all.length]);
	if (gBad) printf("%s", all.UTF8String);
	if (!gBad) printf("psn ok\n");
}

// Accounts without a window: --acc <id>, --listtest
int selfTestCommand(int argc, const char **argv) {
	if (argc == 2 && !strcmp(argv[1], "--connecttest")) {
		connectTest();
		return 0;
	}
	if (argc == 2 && !strcmp(argv[1], "--losstest")) {
		lossTest();
		return gBad;
	}
	if (argc == 2 && !strcmp(argv[1], "--logtest")) {
		logTest();
		return gBad;
	}
	if (argc == 2 && !strcmp(argv[1], "--sidetest")) {
		sideTest();
		return gBad;
	}
	if (argc == 3 && !strcmp(argv[1], "--psntest")) {
		setvbuf(stdout, NULL, _IOLBF, 0);
		psnTest(!strcmp(argv[2], "asleep"));
		return gBad;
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
	NSArray *args = NSProcessInfo.processInfo.arguments;
	// Somebody may use the Mac meanwhile, and a real click on the picture gives the mouse to the game
	win.ignoresMouseEvents = args.count > 1;
	if (getenv("CONSOLESHIFT_QUIET")) { // an invisible window that never takes the focus: for running a test while somebody uses the Mac
		win.alphaValue = 0;
		NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
		CFRunLoopActivity then = kCFRunLoopBeforeWaiting; // sheets and other windows follow before anything of them is drawn
		CFRunLoopObserverRef o = CFRunLoopObserverCreateWithHandler(NULL, then, true, 0, ^(CFRunLoopObserverRef o, CFRunLoopActivity a) {
			for (NSWindow *w in NSApp.windows)
				if (w.alphaValue && (w.styleMask & NSWindowStyleMaskTitled || w.sheet)) w.alphaValue = 0, w.ignoresMouseEvents = YES;
		});
		CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);
	}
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
	if ([args containsObject:@"--sensetest"]) {
		[self sensetest];
		return YES;
	}
	if ([args containsObject:@"--airtest"]) {
		[self airtest];
		return YES;
	}
	if ([args containsObject:@"--cabletest"]) {
		[self cabletest];
		return YES;
	}
	if ([args containsObject:@"--devicetest"]) {
		self.home.hidden = YES;
		[win makeKeyAndOrderFront:nil];
		[self devicetest];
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
	if ([args containsObject:@"--ultratest"]) {
		self.home.hidden = YES;
		win.level = NSFloatingWindowLevel; // see --sharptest
		[win orderFrontRegardless];
		[self ultratest:args[2] hdr:args[3] out:args[4]];
		return YES;
	}
	if ([args containsObject:@"--endtest"]) {
		[win orderFrontRegardless];
		[self endtest:args[2] out:args.count > 3 ? args[3] : nil];
		return YES;
	}
	if ([args containsObject:@"--onlinetest"]) {
		[win orderFrontRegardless];
		[self onlinetest:[args[2] isEqual:@"psn"] out:args[3]];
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
		win.level = NSFloatingWindowLevel; // see --sharptest
		[win orderFrontRegardless];
		[self delaytest:args[dt + 1] plan:[args[dt + 2] componentsSeparatedByString:@","]];
		return YES;
	}
	if ([args containsObject:@"--pacetest"]) { // --pacetest clip csv [details]
		self.home.hidden = YES;
		win.level = NSFloatingWindowLevel; // see --sharptest
		[win orderFrontRegardless];
		[self pacetest:args[2] out:args[3] details:[args containsObject:@"details"]];
		return YES;
	}
	if ([args containsObject:@"--timingtest"]) {
		self.home.hidden = YES;
		NSApp.activationPolicy = NSApplicationActivationPolicyAccessory; // no window, and it must not take the focus from the other tests
		[self timingtest:args[2]];
		return YES;
	}
	if ([args containsObject:@"--reporttest"]) {
		self.home.hidden = YES;
		NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
		[self reporttest:args[2] out:args[3]];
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
	if ([args containsObject:@"--shortcuttest"]) { // the shortcuts of the whole Mac are off for about three seconds
		NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
		if ([args containsObject:@"die"]) {
			macShortcuts(NO);
			usleep(100000);
			kill(getpid(), macShortcutsOn() ? SIGTERM : SIGKILL);
		}
		[NSThread detachNewThreadWithBlock:^{
			__block BOOL ok = YES;
			void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL on) { // a busy Mac needs a moment
				for (int i = 0; i < 50 && macShortcutsOn() != on; i++) usleep(20000);
				BOOL good = macShortcutsOn() == on;
				ok &= good;
				printf("%s %s\n", good ? "ok  " : "FAIL", n.UTF8String);
			};
			void (^tell)(BOOL) = ^(BOOL on) { dispatch_sync(dispatch_get_main_queue(), ^{ macShortcuts(on); }); };
			want(@"the shortcuts of macOS are on", YES);
			tell(NO);
			want(@"off while the game has the keyboard", NO);
			tell(YES);
			want(@"on with Command, for ⌘Tab", YES);
			tell(NO);
			want(@"off again without it", NO);
			dispatch_async(dispatch_get_main_queue(), ^{ usleep(4500000); });
			usleep(1500000);
			want(@"a short pause of the app changes nothing", NO);
			usleep(1500000);
			want(@"the app hangs: macOS has them back, so ⌘Tab leads out", YES);
			usleep(1500000);
			want(@"it goes on: off again", NO);
			tell(YES);
			want(@"the mouse is free: on", YES);
			NSTask *t = [NSTask new];
			t.executableURL = NSBundle.mainBundle.executableURL;
			t.arguments = @[ @"--shortcuttest", @"die" ];
			t.standardOutput = t.standardError = NSFileHandle.fileHandleWithNullDevice;
			[t launchAndReturnError:nil];
			[t waitUntilExit];
			want(@"a program that is killed leaves them on", YES);
			ok &= t.terminationStatus == SIGKILL; // it had switched them off
			if (ok) printf("shortcuts ok\n");
			fflush(stdout);
			_exit(!ok);
		}];
		return YES;
	}
	if ([args containsObject:@"--mousetest"]) {
		[self mousetest];
		return YES;
	}
	if ([args containsObject:@"--autotest"]) {
		NSApp.activationPolicy = NSApplicationActivationPolicyAccessory; // see --timingtest
		[self autotest:args[2] out:args[3]];
		return YES;
	}
	if ([args containsObject:@"--presettest"]) {
		NSApp.activationPolicy = NSApplicationActivationPolicyAccessory; // see --timingtest
		[self presettest:args[2]];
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
		void (^small)(NSSize, NSString *) = ^(NSSize z, NSString *n) { // the version in the corner, next to the last line of the list
			[win setContentSize:z];
			[win.contentView layoutSubtreeIfNeeded];
			NSView *v = self.homeBuild, *last = self.homeGame.superview;
			NSRect a = [v convertRect:v.bounds toView:self.home], b = [last convertRect:last.bounds toView:self.home];
			BOOL ok = !NSIntersectsRect(a, b) && NSContainsRect(self.home.bounds, a);
			printf("%s the version is in sight and covers nothing, %s: %.0fx%.0f\n", ok ? "ok  " : "FAIL", n.UTF8String,
			       self.home.bounds.size.width, self.home.bounds.size.height);
			[self shot:win.contentView
			        to:[args.lastObject stringByReplacingOccurrencesOfString:@".png" withString:[NSString stringWithFormat:@"-%@.png", n]]];
		};
		NSSize was = win.contentView.bounds.size;
		small(NSMakeSize(640, 360), @"small");
		small(was, @"usual");
		NSString *b = self.homeBuild.stringValue, *form = @"^ConsoleShift \\d+\\.\\d+\\.\\d+, built \\d+ \\w+ 20\\d\\d\\D+\\d\\d:\\d\\d$";
		NSDate *built = NSBundle.mainBundle.infoDictionary[@"ConsoleShiftBuilt"], *made = nil;
		[NSBundle.mainBundle.executableURL getResourceValue:&made forKey:NSURLContentModificationDateKey error:nil];
		BOOL told = [b rangeOfString:form options:NSRegularExpressionSearch].length && [built compare:made] != NSOrderedDescending;
		printf("%s the account list says: %s\n", told ? "ok  " : "FAIL", b.UTF8String);
		NSMenu *mine = NSApp.mainMenu.itemArray.firstObject.submenu;
		[mine performActionForItemAtIndex:0];
		[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]]; // macOS brings the icon a moment later
		NSMutableArray<NSString *> *says = [NSMutableArray array];
		NSMenuItem *i = mine.itemArray.firstObject;
		for (NSWindow *w in NSApp.windows) {
			NSUInteger n = says.count;
			if (w == win || !w.visible) continue;
			eachView(w.contentView, ^(NSView *v) {
				if ([v isKindOfClass:NSTextField.class]) [says addObject:((NSTextField *)v).stringValue];
				if ([v isKindOfClass:NSTextView.class]) [says addObject:((NSTextView *)v).string];
			});
			if (says.count == n) continue;
			[w.contentView layoutSubtreeIfNeeded];
			[self shot:w.contentView to:[args.lastObject stringByReplacingOccurrencesOfString:@".png" withString:@"-about.png"]];
			[w close];
		}
		NSString *all = [says componentsJoinedByString:@" | "];
		BOOL about = [i.title isEqual:@"About ConsoleShift"] && [b hasSuffix:[i.subtitle substringFromIndex:8]];
		for (NSString *s in [[b substringFromIndex:13] componentsSeparatedByString:@", built "]) about = about && [all containsString:s];
		printf("%s the menu says it too (%s), and the window behind it: %s\n", about ? "ok  " : "FAIL", i.subtitle.UTF8String,
		       [all stringByReplacingOccurrencesOfString:@"\n" withString:@" / "].UTF8String);
		st("start");
		BOOL first = self.player.delay == 0.15 && [self.delay.titleOfSelectedItem isEqual:@"0.15 seconds (default)"] &&
		             self.delay.lastItem.hidden;
		printf("%s 0.15 seconds until something else is chosen\n", first ? "ok  " : "FAIL");
		[self.delay.menu performActionForItemAtIndex:3];
		st("list 0.1");
		for (NSMenuItem *x in NSApp.mainMenu.itemArray)
			if ([x.submenu.title isEqual:@"View"]) [self pickDelay:[x.submenu itemWithTitle:@"2 seconds"]];
		st("menu 2");
		[self.delay.menu performActionForItemAtIndex:2];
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
		[self.delay.menu performActionForItemAtIndex:2];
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

// Real delay from a frame's arrival to the screen for each setting, and no frame shown after a later one, also when the delay changes.
// Frames are late roughly as on home Wi-Fi.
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
	int per = 120, total = MIN((int)aus.count, per * (int)plan.count);
	double *sent = calloc(total, sizeof(double)), *seen = calloc(total, sizeof(double)), *counted = calloc(plan.count, sizeof(double));
	__block BOOL ok = YES;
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
			due = MAX(due, i / FPS + (i % 45 == 44 ? 0.03 + rand() % 70 / 1000.0 : rand() % 4 / 1000.0));
			double w = t0 + due - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			if (i && i % per == 0) dispatch_async(dispatch_get_main_queue(), ^{ self.player.delay = plan[i / per].doubleValue; });
			if (i % per == per - 1) [self.player timing:1 then:^(Timing t) { counted[i / per] = t.shown; }];
			[self.player pushVideo:aus[i].bytes size:aus[i].length index:i & 0xffff];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [self.player pushPCM:pcm samples:480];
		}
	}];
	[NSThread detachNewThreadWithBlock:^{
		int top = -1;
		while (CACurrentMediaTime() < t0 + total / FPS + 0.3) {
			@autoreleasepool {
				int n = [self.player shownNumber];
				double t = CACurrentMediaTime();
				if (n >= 0 && n < top) {
					printf("FAIL frame %d shown after %d\n", n, top);
					ok = NO;
				}
				top = MAX(top, n);
				if (n >= 0 && n < total && sent[n] && !seen[n]) seen[n] = t;
			}
			usleep(2000);
		}
		double base = 0;
		for (int k = 0; k < (int)plan.count; k++) {
			double sw = t0 + k * per / FPS, settled = 0, sum = 0, mx = 0, gap = 0, pt = 0, jolt = 0, pj = 0;
			int cnt = 0;
			for (int i = 0; i < total; i++)
				if (seen[i] >= sw + 0.5 && seen[i] < sw + per / FPS) {
					double l = seen[i] - sent[i];
					sum += l;
					mx = MAX(mx, l);
					cnt++;
					if (pt) gap = MAX(gap, seen[i] - pt);
					pt = seen[i];
				}
			for (int i = 0; i < total; i++)
				if (seen[i] >= sw - 0.05 && seen[i] < sw + 0.5) {
					if (pj) jolt = MAX(jolt, seen[i] - pj);
					pj = seen[i];
				}
			double avg = cnt ? sum / cnt : 0, asked = plan[k].doubleValue;
			// where the stream clock starts moves all delays by the same few ms, so each one is compared with the first
			if (!k) base = avg - asked;
			BOOL good = fabs(avg - asked) < 0.04 && (!asked || fabs(avg - asked - base) < 0.02);
			if (asked) good &= cnt >= (per - 0.5 * FPS) * 0.8; // some come later than the delay, and with none a batch shows only its last
			good &= asked ? fabs(counted[k] - asked) < 0.01 : isnan(counted[k]); // what the player says itself, without the screen
			ok &= good;
			for (int i = 0; i < total; i++)
				if (seen[i] >= sw && fabs(seen[i] - sent[i] - avg) < 0.06) {
					settled = seen[i] - sw;
					break;
				}
			printf("%s delay %s: real %.0f ms avg, %.0f max, counted %.0f | shown %d of %d | longest freeze %.0f ms, %.0f at the switch | "
			       "switched in %.0f ms\n",
			       good ? "ok  " : "FAIL", plan[k].UTF8String, avg * 1000, mx * 1000, counted[k] * 1000, cnt, (int)(per - 0.5 * FPS),
			       gap * 1000, jolt * 1000, settled * 1000);
		}
		if (ok) printf("delay ok\n");
		fflush(stdout);
		exit(0);
	}];
}

// The counters of the player. First made-up lines, then frames of a clip with made-up arrival times, so a busy Mac does not change the
// result.
- (void)timingtest:(NSString *)file {
	__block BOOL ok = YES;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL good) {
		ok &= good;
		printf("%s %s\n", good ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	BOOL (^near)(double, double, double) = ^(double ms, double sec, double by) { return (BOOL)(fabs(sec * 1000 - ms) <= by); };
	Beats *s = calloc(1, sizeof *s);
	for (int i = 1; i <= 9; i++) addBeat(s, (Beat){.at = i, .gap = .02, .lost = 1});
	Timing t = timingSince(s, 0);
	want(@"nine frames are too few", t.frames == 9 && t.lost == 9 && isnan(t.gap95) && isnan(t.gapMax) && isnan(t.shown) && isnan(t.loss));
	addBeat(s, (Beat){.at = 10, .gap = .02});
	t = timingSince(s, 0);
	want(@"ten are enough", t.frames == 10 && near(20, t.gap95, .001));
	s->n = 0;
	for (int i = 0; i < 100; i++) { // 1 to 100 ms, not in order
		double v = (i * 37 % 100 + 1) / 1000.0;
		addBeat(s,
		        (Beat){.at = 100 + i, .gap = v, .slip = v * 2, .wait = v * 3, .left = 1 - v * 3, .loss = i % 2 * .1, .late = i % 4 == 0});
	}
	t = timingSince(s, 0);
	want(@"95 of 100 frames",
	     near(95, t.gap95, .001) && near(100, t.gapMax, .001) && near(190, t.slip95, .001) && near(285, t.wait95, .001));
	want(@"99 of 100 frames, and 20 ms to spare", near(515, t.need, .001));
	want(@"the smallest rest of the delay, the real delay, packets, late ones",
	     near(700, t.leftMin, .001) && near(712, t.left95, .001) && near(1000, t.shown, .001) && near(50, t.loss, .001) && t.late == 25);
	t = timingSince(s, 179);
	want(@"only the last seconds", t.frames == 20);
	for (int i = 0; i < 3000; i++) addBeat(s, (Beat){.at = 1000 + i, .gap = .001, .left = i % 2 ? NAN : .05});
	t = timingSince(s, 0);
	want(@"the memory does not grow, the old ones are gone", t.frames == BEATS && near(1, t.gapMax, .001) && near(50, t.shown, .001));
	double t0 = CACurrentMediaTime();
	for (int i = 0; i < 100; i++) t = timingSince(s, 0);
	double cost = (CACurrentMediaTime() - t0) / 100;
	want([NSString stringWithFormat:@"counting all of it takes little: %.2f ms", cost * 1000], cost < .003);
	free(s);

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
	Player *pl = self.player;
	[pl reset];
	[pl setHEVC:YES hdr:NO];
	pl.delay = 0.15;
	Timing (^read)(double) = ^(double sec) {
		__block Timing r;
		dispatch_semaphore_t got = dispatch_semaphore_create(0);
		[pl timing:sec
		      then:^(Timing x) {
			      r = x;
			      dispatch_semaphore_signal(got);
		      }];
		dispatch_semaphore_wait(got, DISPATCH_TIME_FOREVER);
		printf(
		    "     %d frames, lost %d, late %d | gap %.1f, longest %.1f | behind %.1f | queue %.1f | left %.1f, least %.1f | shown %.1f | "
		    "packets %.3f | idle %.1f\n",
		    r.frames, r.lost, r.late, r.gap95 * 1000, r.gapMax * 1000, r.slip95 * 1000, r.wait95 * 1000, r.left95 * 1000, r.leftMin * 1000,
		    r.shown * 1000, r.loss, r.idle);
		return r;
	};
	[NSThread detachNewThreadWithBlock:^{
		__block int n = 0;
		__block double zero = CACurrentMediaTime() + 0.1, was = 0;
		void (^play)(int, double) = ^(int frames, double late) { // every tenth frame comes that much later and holds up the next ones
			for (int i = 0; i < frames; i++, n++) {
				double at = MAX(zero + n / FPS + (n % 10 == 9 ? late : 0), was), w = at + 0.005 - CACurrentMediaTime();
				if (w > 0) usleep(w * 1e6); // it waits 5 ms for its turn
				[pl pushVideo:aus[n % 1260].bytes size:aus[n % 1260].length index:n & 0xffff at:at];
				was = at;
			}
		};
		play(60, 0);
		Timing r = read(10);
		want(@"the first second of a session does not count", !r.frames && isnan(r.gap95));
		play(180, 0);
		r = read(2);
		want(@"an even stream", r.frames > 100 && near(16.7, r.gap95, .5) && near(16.7, r.gapMax, .5) && near(0, r.slip95, .5));
		want(@"the wait in the queue, and the real delay is the chosen one",
		     r.wait95 > .005 && r.wait95 < .1 && near(150, r.shown, 4) && r.left95 < r.shown && !r.lost && r.loss == 0);
		play(180, .04);
		r = read(2);
		want([NSString stringWithFormat:@"a delay of %.1f ms would do: 40, the queue and 20 to spare", r.need * 1000],
		     r.need > .0645 && r.need < .062 + r.wait95 + .02);
		want(@"every tenth frame 40 ms late", near(56.7, r.gap95, .5) && near(40, r.slip95, 1) && near(150, r.shown, 4) && !r.lost);
		want(@"the delay hides it", r.leftMin > .02 ? !r.late : r.late > 0); // on a very busy Mac the queue may take the rest
		pl.delay = 0.05;
		play(60, .04);
		r = read(3);
		want(@"a second after a change the old delay is forgotten, the rest is not", near(50, r.shown, 4) && r.frames > 90);
		play(120, .04);
		r = read(2);
		want(@"a shorter delay: the real one follows, and 40 ms are too much for it", near(50, r.shown, 4) && r.late >= 9);
		pl.packetLoss = .04;
		n += 6;
		play(120, 0);
		want(@"four packets of 100 lost", near(40, read(1.5).loss, .001));
		r = read(3);
		want(@"six frames lost, and the pause they leave", r.lost == 6 && near(7 / FPS * 1000 - 40, r.gapMax, 1)); // the last one came late
		pl.packetLoss = 0;
		pl.delay = 0;
		play(60, 0);
		want(@"without a delay there is no time to be shown at", isnan(read(.8).shown) && near(16.7, read(.8).gap95, .5));
		usleep(1200000);
		r = read(1);
		want(@"nothing arrives", !r.frames && isnan(r.gap95) && isnan(r.loss) && r.idle > 1);
		[pl reset];
		r = read(10);
		want(@"a new session begins with nothing", !r.frames && !r.lost && isnan(r.idle));
		if (ok) printf("timing ok\n");
		fflush(stdout);
		exit(!ok);
	}];
}

// How soon the stick follows the mouse and how much it shakes, for windows of 32, 16 and 8 ms and for the quicker way. The mice and the
// clock are made up, so the numbers are the same on every Mac.
typedef struct {
	double full, stop, shake, zero, turn; // ms until 90% of the speed and until the stick is centred; %, the last one of the whole way
} Follow;

static Follow follow(double rate, double speed, double window, BOOL quick) {
	Follow r = {0};
	srand48(11);
#define TIMES 40
	for (int k = 0; k < TIMES; k++) {
		Moves m = {0};
		// `at`: the mouse reports; `come`: the app gets it, up to 2 ms later
		double at = drand48() / rate, come = at, start = -1, tick = 0, last = 0, full = 0, stop = 0, sum = 0, sq = 0, way = 0;
		int went = 0, n = 0, zero = 0;
		for (int i = 0; i < 1000; tick = start + ++i * .008 + drand48() * .001) { // the app looks every 8 ms, from the first report on
			while (at < 1 && (start < 0 || come <= tick)) {
				int d = (int)((at + 1.0 / rate) * speed) - went; // macOS tells whole points only
				if (d) {
					addMove(&m, come, d, 0);
					if (start < 0) tick = start = come;
					last = come;
				}
				went += d;
				at += 1.0 / rate;
				come = MAX(come, at + drand48() * .002);
			}
			double x, y;
			speedOf(&m, tick, window, quick, &x, &y);
			way += x * .008;
			if (!full && x >= .9 * speed) full = tick - start;
			if (tick > .1 && tick < .95) {
				sum += x;
				sq += x * x;
				zero += !x;
				n++;
			}
			if (tick > last && at >= 1 && !x) {
				if (!stop) stop = tick - last;
			} else if (stop)
				stop = 9; // it moved again after the stop
			if (tick > 1.2) break;
		}
		double mean = sum / n;
		r.full += full * 1000 / TIMES;
		r.stop += stop * 1000 / TIMES;
		r.shake += sqrt(MAX(sq / n - mean * mean, 0)) / mean * 100 / TIMES;
		r.zero += 100.0 * zero / n / TIMES;
		r.turn += fabs(way / went - 1) * 100 / TIMES;
	}
	return r;
}

- (void)mousetest {
	__block BOOL ok = YES;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL good) {
		ok &= good;
		printf("%s %s\n", good ? "ok  " : "FAIL", n.UTF8String);
	};
	printf("mouse  points/s  window | 90%% after  centred after | shake  at the centre  way\n");
	int rates[] = {125, 250, 500, 1000}, speeds[] = {60, 200, 800};
	double usual[3] = {0};
	BOOL slowSame = YES, oldSame = YES, sooner = YES, calm = YES, exact = YES, whole = YES;
	for (int a = 0; a < 4; a++)
		for (int b = 0; b < 3; b++) {
			Follow f[4];
			for (int w = 0; w < 4; w++) {
				f[w] = follow(rates[a] * 1.003, speeds[b], w == 1 ? .016 : w == 2 ? .008 : WINDOW, w == 3);
				printf("%5d %9d %7s | %6.1f ms %12.1f ms | %4.1f%% %14.1f%% %4.1f%%\n", rates[a], speeds[b],
				       (const char *[]){"32", "16", "8", "quicker"}[w], f[w].full, f[w].stop, f[w].shake, f[w].zero, f[w].turn);
			}
			BOOL same = !memcmp(&f[0], &f[3], sizeof *f);
			if (speeds[b] == 60) slowSame &= same;
			if (rates[a] == 125) oldSame &= same;
			if (rates[a] >= 500 && speeds[b] == 800) sooner &= f[3].full < f[0].full - 8 && f[3].stop < f[0].stop - 13;
			if (!a) usual[b] = f[0].shake;
			calm &= !f[3].zero && f[3].shake < usual[b] + 1;
			exact &= f[3].turn < 1.5;
			whole &= f[3].stop < 45;
		}
	want(@"the quicker way leaves slow movements as they are", slowSame);
	want(@"and mice with 125 reports a second", oldSame);
	want(@"from 500 reports on a fast one settles at least 8 ms sooner and stops at least 13 ms sooner", sooner);
	want(@"the stick never drops to the centre, and shakes no more than with an ordinary mouse", calm);
	want(@"the camera turns as far as before", exact);
	want(@"after a stop it does not move again", whole);
	Moves m = {0};
	double x, y, t = 0;
	for (int i = 0; i < 800; i++) addMove(&m, t = i / 8000.0, 0, -.1); // 800 points a second, up
	speedOf(&m, t, WINDOW, NO, &x, &y);
	want([NSString stringWithFormat:@"8000 reports a second: %.0f points/s, %d kept", -y, m.n], !x && fabs(y + 800) < 30 && m.n <= 64);
	speedOf(&m, t + 1, WINDOW, YES, &x, &y);
	want(@"a second later nothing is left", !x && !y && !m.n);
	// one movement: fast, then slow, then a stop and slow again; whole points at 1000 reports a second
	m = (Moves){0};
	int zero = 0, brisk = 0, late = 0;
	double gone = 0;
	for (int i = 1; i < 1500; i++) {
		double v = i < 300 ? 800 : i < 800 ? 150 : i < 900 ? 0 : 150;
		int d = (int)(gone + v / 1000) - (int)gone;
		gone += v / 1000;
		if (d) addMove(&m, i / 1000.0, d, 0);
		if (i % 8) continue;
		speedOf(&m, i / 1000.0, WINDOW, YES, &x, &y);
		if (i > 16 && i < 800) zero += !x;
		if (i > 100 && i < 300) brisk += m.brisk;
		if (i > 900) late += m.brisk;
	}
	want([NSString stringWithFormat:@"from fast to slow the stick never drops to the centre, the quicker way was on %d times", brisk],
	     !zero && brisk > 20);
	want(@"after a stop a slow movement has the whole window again", !late);
	// two fingers: swipes as they were measured on a built-in trackpad, 125 reports a second
	__block double clock = 1;
	__block int last = -1;
	int (^swipe)(Slide *, double, double, double, BOOL) = ^(Slide *s, double x, double y, double sec, BOOL told) {
		int steps = 0, k = MAX(1, (int)round(sec * 125));
		for (int i = 0; i < k; i++, clock += sec / k) {
			int d = slide(s, clock, told && !i, x / k, y / k);
			if (d >= 0) last = d;
			steps += d >= 0;
		}
		return steps;
	};
	double real[][3] = {{27, 96, .045}, {-23, 99, .073}, {11, -121, .098}, {6, 160, .14}, {-27, -239, .15}};
	Slide s = {0};
	BOOL single = YES;
	for (int i = 0; i < 5; i++, clock += .1) single &= swipe(&s, real[i][0], real[i][1], real[i][2], YES) == 1 && last == (real[i][1] < 0);
	want(@"a swipe with two fingers is one step, up or down", single);
	BOOL side = swipe(&s, 120, 14, .1, YES) == 1 && last == STEP_LEFT;
	clock += .1;
	side &= swipe(&s, -120, 14, .1, YES) == 1 && last == STEP_RIGHT;
	want(@"to the sides too", side);
	clock += .1;
	want(@"fingers that only click make none", !swipe(&s, 3, 25, .3, YES));
	clock += 1;
	int slowly = swipe(&s, 0, 600, 2, YES), quickly = swipe(&s, 0, 6000, 1, YES);
	want([NSString stringWithFormat:@"a long slide: %d steps for 600 points in 2 s, %d for 6000 in 1 s", slowly, quickly],
	     slowly >= 7 && slowly <= 9 && quickly >= 4 && quickly <= 6);
	int flicks = 0, notches = 0;
	for (int i = 0; i < 5; i++, clock += .05) flicks += swipe(&s, 0, -110, .09, YES);
	want([NSString stringWithFormat:@"five quick swipes: %d steps", flicks], flicks == 5 && last == STEP_DOWN);
	clock += 1;
	for (int i = 0; i < 3; i++, clock += .3) notches += swipe(&s, 0, 60, .1, NO); // a program that makes a wheel smooth
	want([NSString stringWithFormat:@"three notches of a smoothed wheel: %d steps", notches], notches == 3);
	want(@"a wheel: by its longer side, nothing for nothing", stepTo(0, .1) == STEP_UP && stepTo(0, -40) == STEP_DOWN &&
	                                                              stepTo(3, 1) == STEP_LEFT && stepTo(-3, 1) == STEP_RIGHT &&
	                                                              stepTo(0, 0) == -1);
	if (ok) printf("mouse ok\n");
	fflush(stdout);
	exit(!ok);
}

// Auto delay: the rule on made-up networks, what it changes in the app, and a clip over a network with a pause every second
- (void)autotest:(NSString *)file out:(NSString *)png {
	__block BOOL ok = YES;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL good) {
		ok &= good;
		printf("%s %s\n", good ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	__block Needs s = {0};
	__block int ups = 0, downs = 0;
	double (^run)(double, NSArray<NSNumber *> *, int) = ^(double d, NSArray<NSNumber *> *needs, int windows) { // needs go round, in ms
		ups = downs = 0;
		for (int i = 0; i < windows; i++) {
			double was = d;
			addNeed(&s, needs[i % needs.count].doubleValue / 1000);
			d = autoDelay(&s, d);
			ups += d > was;
			downs += d < was;
			if (d < was && fabs(was - d - 1 / 60.0) > .0001 && d > AUTO_LEAST) downs += 100; // more than a frame at once
		}
		return d;
	};
	BOOL (^is)(double, double) = ^(double ms, double sec) { return (BOOL)(fabs(ms - sec * 1000) < .6); };
	want(@"two windows are too few to tell", is(150, run(.15, @[ @400 ], 2)) && isnan(enoughDelay(&s)));
	want(@"three bad ones: longer at once, by a frame more than they needed", is(230, run(.15, @[ @210 ], 1)));
	s = (Needs){0};
	want(@"what they needed", is(230, run(.15, @[ @210 ], 3)) && ups == 1);
	s = (Needs){0};
	double d = run(.15, @[ @140 ], 8);
	want(@"a delay that fits stays", is(150, d) && !ups && !downs);
	d = run(d, @[ @900, @140, @140, @140, @140, @140, @140, @140, @140, @140 ], 20);
	want(@"a pause now and then changes nothing", is(150, d) && !ups && !downs);
	d = run(d, @[ @900, @140, @140, @140 ], 16);
	want(@"nor do two in 40 seconds", is(150, d) && !ups && !downs);
	s = (Needs){0};
	d = run(.15, @[ @60 ], 7);
	want(@"nothing gets shorter in the first 40 seconds", is(150, d));
	d = run(d, @[ @60 ], 1);
	want(@"then by one frame", is(133.3, d) && downs == 1);
	d = run(d, @[ @60 ], 5);
	want(@"not again for 30 seconds", is(133.3, d));
	d = run(d, @[ @60 ], 200);
	want([NSString stringWithFormat:@"it stops a frame above what is needed: %.0f ms", d * 1000],
	     d > .0766 && d < .0934 && !ups && downs < 5);
	s = (Needs){0};
	d = run(.3, @[ @22 ], 100);
	want(@"with a cable: down to 0.05 in 100 windows, not further", is(50, d) && downs == 15);
	d = run(d, @[ @2000 ], 20);
	want(@"never more than 0.3", is(300, d) && ups == 1);
	s = (Needs){0};
	srand(5);
	d = .15;
	int changes = 0;
	for (int i = 0; i < 720; i++) { // an hour of Wi-Fi that needs 90 to 130 ms
		double was = d;
		addNeed(&s, .09 + rand() % 40 / 1000.0);
		d = autoDelay(&s, d);
		changes += d != was;
	}
	want([NSString stringWithFormat:@"an hour of restless Wi-Fi: %d changes, %.0f ms in the end", changes, d * 1000],
	     changes <= 12 && d > .12 && d < .17);
	addNeed(&s, NAN);
	want(@"a window without frames does not count", !isnan(enoughDelay(&s)));

	// the app
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	__block double age = 5;
	void (^net)(double, int, int, int) = ^(double need, int lost, int late, int times) { // windows as the player reports them
		for (int i = 0; i < times; i++)
			[self net:(NetWin){.frames = 300,
			                   .lost = lost,
			                   .late = late,
			                   .lead = .01,
			                   .gap = .02,
			                   .delay = self.player.delay,
			                   .age = age += 5,
			                   .need = need}];
	};
	NSMenu *view = nil;
	for (NSMenuItem *x in NSApp.mainMenu.itemArray)
		if ([x.submenu.title isEqual:@"View"]) view = x.submenu;
	NSString * (^ticked)(void) = ^{
		NSMutableArray *a = [NSMutableArray new];
		for (NSMenuItem *x in view.itemArray)
			if (x.action == @selector(pickDelay:)) {
				[self validateMenuItem:x];
				if (x.state) [a addObject:x.title];
			}
		return [a componentsJoinedByString:@"+"];
	};
	BOOL (^set)(double, NSString *) = ^(double sec, NSString *name) {
		return (BOOL)(fabs(self.player.delay - sec) < .0006 && [self.delay.titleOfSelectedItem isEqual:name] && [ticked() isEqual:name] &&
		              fabs([u doubleForKey:@"delay"] - sec) < .0006 && [u boolForKey:@"auto"] == [name isEqual:@"Auto"]);
	};
	Timing none = {.gap95 = NAN, .gapMax = NAN, .slip95 = NAN, .wait95 = NAN, .left95 = NAN, .shown = NAN, .loss = NAN, .way = NAN};
	NSString * (^row)(NSString *) = ^(NSString *name) {
		for (NSString *l in [[self details:none fps:0 speed:@"" lost:0 late:0].string componentsSeparatedByString:@"\n"])
			if ([l hasPrefix:[name stringByAppendingString:@"\t"]]) return [l substringFromIndex:name.length + 1];
		return @"";
	};
	self.home.hidden = YES;
	want(@"without Auto at first", ![self autoOn] && self.player.delay == .15 && [ticked() isEqual:@"0.15 seconds (default)"]);
	net(.4, 0, 30, 3);
	want(@"a chosen delay stays on a bad network, a line offers a longer one",
	     self.player.delay == .15 && ![u objectForKey:@"delay"] && !self.hint.hidden && [self.hintYes.title hasPrefix:@"Use 0.3"]);
	net(.03, 0, 0, 30);
	want(@"and on a good one", self.player.delay == .15 && ![u objectForKey:@"delay"]);
	want(@"the details say what is needed", [row(@"Chosen delay") isEqual:@"150 ms"] && [row(@"Needed here") isEqual:@"50 ms or less"]);
	_hintOff = 0;
	[self pickDelay:[view itemWithTitle:@"Auto"]];
	want(@"Auto from the menu begins with the delay there is", set(.15, @"Auto"));
	net(.08, 0, 0, 6);
	want(@"shorter by a frame",
	     set(.1333, @"Auto") && [row(@"Chosen delay") isEqual:@"133 ms, Auto"] && [row(@"Needed here") isEqual:@"80 ms"]);
	[self showHome:nil];
	[self shot:self.win.contentView to:png];
	self.home.hidden = YES;
	net(.19, 0, 30, 3);
	want(@"longer after three bad windows, without a line at the top", set(.21, @"Auto") && self.hint.hidden);
	_kb = _locked = YES;
	[self showTip];
	want(@"no tip about a shorter one", self.hint.hidden);
	_kb = _locked = NO;
	net(.19, 20, 0, 3);
	want(@"lost frames: a lighter picture is offered as before",
	     !self.hint.hidden && [self.hintYes.title hasPrefix:@"Use 720p"] && set(.21, @"Auto"));
	[self forgetNet];
	_hintOff = 0;
	net(.9, 0, 30, 6);
	want(@"0.3 is not enough: now a line offers more",
	     set(.3, @"Auto") && !self.hint.hidden && [self.hintYes.title hasPrefix:@"Use 1 Second"]);
	[self.hintYes performClick:nil];
	want(@"taking it ends Auto", set(1, @"1 second"));
	net(.03, 0, 0, 30);
	want(@"nothing changes it then", set(1, @"1 second"));
	[self.delay.menu performActionForItemAtIndex:0];
	want(@"Auto from the list, from no more than 0.3", set(.3, @"Auto"));
	age = 0;
	net(.03, 0, 0, 1);
	age = 5;
	net(.03, 0, 0, 1);
	want(@"a new session begins to count again", _needs.seen <= 1 && [row(@"Needed here") isEqual:@"–"]);
	DelayScale *scale = self.scales.firstObject;
	[scale.slider sendAction:scale.slider.action to:scale.slider.target]; // touched, but left where it was
	[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.3]];
	want(@"touching the scale ends Auto", set(.3, @"0.3 seconds"));
	[self useDelay:@0.05];

	// a clip, every second a frame comes 120 ms late and holds up the next ones
	NSData *data = [NSData dataWithContentsOfFile:file];
	const uint8_t *p = data.bytes;
	NSMutableArray<NSData *> *aus = [NSMutableArray new];
	size_t last = SIZE_MAX;
	for (size_t i = 0; i + 5 < data.length; i++)
		if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
			if (last != SIZE_MAX) [aus addObject:[data subdataWithRange:NSMakeRange(last, i - last)]];
			last = i;
			i += 4;
		}
	Player *pl = self.player;
	[pl reset];
	[pl setHEVC:YES hdr:NO];
	[self useAuto];
	Totals (^count)(void) = ^{
		__block Totals r;
		dispatch_semaphore_t got = dispatch_semaphore_create(0);
		[pl totals:^(Totals x) {
			r = x;
			dispatch_semaphore_signal(got);
		}];
		dispatch_semaphore_wait(got, DISPATCH_TIME_FOREVER);
		return r;
	};
	[NSThread detachNewThreadWithBlock:^{
		double t0 = CACurrentMediaTime() + .1, due = 0, longer = 0;
		Totals before = {0}, after = {0};
		for (int i = 0; i < 32 * 60; i++) {
			due = MAX(due, i / FPS + (i % 60 == 30 ? .12 : 0));
			double w = t0 + due - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[pl pushVideo:aus[i % 1260].bytes size:aus[i % 1260].length index:i & 0xffff];
			if (!longer && pl.delay > .06) {
				longer = i / FPS;
				before = count();
			}
			if (longer && !after.at && i / FPS > longer + 1) after = count();
		}
		Totals end = count();
		double bad = 100.0 * before.late / MAX(before.frames, 1),
		       good = 100.0 * (end.late - after.late) / MAX(end.frames - after.frames, 1);
		printf("     after %.1f s: 0.05 -> %.2f s, late frames %.1f%% -> %.1f%%\n", longer, pl.delay, bad, good);
		want(@"measured on a clip: longer after three windows", longer > 15 && longer < 26 && pl.delay > .14 && pl.delay < .24);
		want(@"and frames are in time again", bad > 4 && good < bad / 4);
		if (ok) printf("auto ok\n");
		fflush(stdout);
		exit(!ok);
	}];
}

// Speed, Balanced, Quality and Custom: what each one sets, what is kept, and when the picture has to reconnect
- (void)presettest:(NSString *)png {
	__block BOOL ok = YES;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL good) {
		ok &= good;
		printf("%s %s\n", good ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	NSMenu *menu = nil;
	for (NSMenuItem *x in NSApp.mainMenu.itemArray)
		if ([x.submenu.title isEqual:@"Quality"]) menu = x.submenu;
	NSMenuItem * (^row)(NSString *) = ^(NSString *t) { // as the open menu shows it
		for (NSMenuItem *x in menu.itemArray)
			if (x.action == @selector(pickPreset:) && [x.title isEqual:t]) {
				x.enabled = [self validateMenuItem:x];
				return x;
			}
		return (NSMenuItem *)nil;
	};
	NSArray *names = @[ @"Ultra Low Latency", @"Speed", @"Balanced", @"Quality", @"Custom" ];
	BOOL (^is)(NSString *, int, int, BOOL, double, BOOL) = ^(NSString *n, int pic, int fps, BOOL sharp, double delay, BOOL aut) {
		BOOL good = [self.preset.titleOfSelectedItem isEqual:n];
		for (NSString *x in names) good &= (row(x).state != 0) == [x isEqual:n]; // one tick, on the right row
		return (BOOL)(good && qGet(@"picture") == pic && qGet(@"fps") == fps && self.player.sharp == sharp &&
		              [u boolForKey:@"sharp"] == sharp && fabs(self.player.delay - delay) < .001 && [self autoOn] == aut);
	};
	void (^pick)(NSString *) = ^(NSString *n) { [self.preset.menu performActionForItemAtIndex:[self.preset indexOfItemWithTitle:n]]; };
	_polling = YES; // no questions to the network
	_testHDR = 1;
	self.accounts = [@[ [@{@"uid" : @"a", @"name" : @"Main", @"host" : @"192.0.2.7"} mutableCopy] ] mutableCopy];
	[self showHome:nil];
	want(@"a new user has Balanced", is(@"Balanced", PIC_1080, 60, NO, .15, NO));
	want(@"no Custom before anything was changed", !row(@"Custom").enabled);
	pick(@"Speed");
	want(@"Speed", is(@"Speed", PIC_1080, 60, NO, .05, NO));
	pick(@"Quality");
	want(@"Quality on a screen with HDR", is(@"Quality", PIC_HDR, 60, YES, .15, NO));
	_testHDR = -1;
	want(@"it stays Quality on a screen without", is(@"Quality", PIC_HDR, 60, YES, .15, NO));
	pick(@"Quality");
	want(@"and chosen there it has no HDR", is(@"Quality", PIC_1080, 60, YES, .15, NO));
	pick(@"Ultra Low Latency");
	want([@"Ultra Low Latency: " stringByAppendingString:row(@"Ultra Low Latency").subtitle],
	     is(@"Ultra Low Latency", PIC_1080, 60, NO, 0, NO) && self.player.ultra && [self ultraOn] &&
	         [self.delay.titleOfSelectedItem isEqual:@"Ultra Low"]);
	[self keep:.02 auto:NO ultra:YES];
	want(@"it stays that when its delay has changed by itself", is(@"Ultra Low Latency", PIC_1080, 60, NO, .02, NO));
	pick(@"Speed");
	want(@"and Speed ends it", is(@"Speed", PIC_1080, 60, NO, .05, NO) && !self.player.ultra && ![self ultraOn]);
	pick(@"Quality");
	want(@"the ready ones leave no Custom behind", ![u objectForKey:@"custom"] && !row(@"Custom").enabled);
	// somebody who had settings of their own before there were presets
	[u setInteger:2 forKey:@"picture"];
	[u setInteger:30 forKey:@"fps"];
	[u setDouble:.3 forKey:@"delay"];
	[self applyDelay];
	[self showHome:nil];
	want(@"earlier settings are Custom and stay", is(@"Custom", 2, 30, YES, .3, NO));
	want([@"Custom says: " stringByAppendingString:row(@"Custom").subtitle],
	     [row(@"Custom").subtitle isEqual:@"720p, 30 fps, delay 0.3 seconds, Sharper Picture"]);
	pick(@"Balanced");
	want(@"Balanced instead", is(@"Balanced", PIC_1080, 60, NO, .15, NO));
	pick(@"Speed");
	pick(@"Custom");
	want(@"Custom brings all of them back", is(@"Custom", 2, 30, YES, .3, NO));
	pick(@"Speed");
	[self useDelay:@.2];
	want(@"a change by hand makes it Custom", is(@"Custom", PIC_1080, 60, NO, .2, NO));
	[self useDelay:@.05];
	want(@"changed back it is Speed again", is(@"Speed", PIC_1080, 60, NO, .05, NO));
	[self toggleSharp:nil];
	want(@"Sharper Picture counts too", is(@"Custom", PIC_1080, 60, YES, .05, NO));
	[self toggleSharp:nil];
	[self set:@"picture" to:3];
	want(@"and the picture", is(@"Custom", 3, 60, NO, .05, NO));
	[self set:@"picture" to:PIC_1080];
	[self useDelay:@.15];
	[self useAuto];
	want(@"0.15 seconds with Auto is not Balanced", is(@"Custom", PIC_1080, 60, NO, .15, YES));
	pick(@"Ultra Low Latency");
	want(@"Ultra Low switches Auto off", is(@"Ultra Low Latency", PIC_1080, 60, NO, 0, NO));
	pick(@"Custom");
	want(@"and Custom switches it on again", is(@"Custom", PIC_1080, 60, NO, .15, YES) && !self.player.ultra);
	pick(@"Balanced");
	want(@"Balanced switches Auto off", is(@"Balanced", PIC_1080, 60, NO, .15, NO));
	pick(@"Custom");
	want(@"Custom switches it on again", is(@"Custom", PIC_1080, 60, NO, .15, YES));
	// while watching
	BOOL (^again)(void) = ^{ return (BOOL)atomic_exchange(&gReopen, false); };
	[self set:@"picture" to:2];
	[self set:@"fps" to:30];
	want(@"on the first screen nothing reconnects", !again() && ![row(@"Speed").subtitle containsString:@"reconnects"]);
	atomic_store(&gRunning, true);
	for (NSString *n in names) printf("     %s: %s\n", n.UTF8String, row(n).subtitle.UTF8String);
	want(@"while watching the menu warns before the click",
	     [row(@"Speed").subtitle hasSuffix:@", reconnects once"] && ![row(@"Custom").subtitle containsString:@"reconnects"]);
	self.recording = YES;
	want(@"and says what a recording does", [row(@"Quality").subtitle hasSuffix:@", reconnects once, the recording goes on in a new file"]);
	self.recording = NO;
	[self pickPreset:row(@"Speed")];
	want(@"two changes at once ask for one new connection", again() && !again() && is(@"Speed", PIC_1080, 60, NO, .05, NO));
	want(@"from Speed to Balanced no warning", ![row(@"Balanced").subtitle containsString:@"reconnects"]);
	[self pickPreset:row(@"Balanced")];
	want(@"and no new connection", !again() && is(@"Balanced", PIC_1080, 60, NO, .15, NO));
	_testHDR = 1;
	[self pickPreset:row(@"Quality")];
	want(@"to HDR there is one", again() && is(@"Quality", PIC_HDR, 60, YES, .15, NO));
	[self pickPreset:row(@"Quality")];
	want(@"the same again does nothing", !again());
	// through PSN a new connection takes about a minute, so there the user says when
	_byPSN = YES;
	atomic_store(&gAsked, picked(PIC_HDR, 60));
	want(@"through PSN the menu says that it asks", [row(@"Speed").subtitle hasSuffix:@", asks before it reconnects"]);
	[self pickPreset:row(@"Speed")];
	want(@"through PSN the game goes on, with the new delay", !again() && is(@"Speed", PIC_1080, 60, NO, .05, NO));
	want([@"and there is a question: " stringByAppendingString:self.hintTitle.stringValue],
	     !self.hint.hidden && [self.hintTitle.stringValue isEqual:@"1080p, 60 fps needs a new connection"] &&
	         [self.hintYes.title hasPrefix:@"Reconnect Now"]);
	self.home.hidden = YES;
	[self.win.contentView layoutSubtreeIfNeeded];
	[self placeHint];
	[self shot:self.win.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-psn.png"]];
	self.home.hidden = NO;
	[self pickPreset:row(@"Quality")];
	want(@"back to the picture that is there: no question", self.hint.hidden && !again() && is(@"Quality", PIC_HDR, 60, YES, .15, NO));
	[self pickPreset:row(@"Speed")];
	[self dropHint:nil];
	want(@"Later: nothing happens, and hints about the network still come", self.hint.hidden && !again() && !_hintMuted);
	want(@"Balanced has the same picture as Speed, but not the one that is there",
	     [row(@"Balanced").subtitle hasSuffix:@", asks before it reconnects"]);
	[self set:@"picture" to:2];
	want(@"the picture alone asks too", !self.hint.hidden && !again());
	[self takeHint:nil];
	want(@"Reconnect Now does it", self.hint.hidden && again());
	_hintKind = 1;
	_hintPic = 3;
	[self takeHint:nil];
	want(@"a lighter picture from a hint does not ask again", self.hint.hidden && again() && qGet(@"picture") == 3);
	// Ultra Low Latency: its short way begins at once, only the picture has to wait
	[self pickPreset:row(@"Quality")];
	want(@"through PSN Ultra Low Latency says that it asks too",
	     [row(@"Ultra Low Latency").subtitle hasSuffix:@", asks before it reconnects"]);
	[self pickPreset:row(@"Ultra Low Latency")];
	want(@"it begins at once, and the game goes on",
	     !again() && is(@"Ultra Low Latency", PIC_1080, 60, NO, 0, NO) && self.player.ultra && !self.hint.hidden && _hintKind == 5);
	[self keep:.02 auto:NO ultra:YES];
	want(@"the question stays when its delay changes by itself", !again() && !self.hint.hidden);
	[self dropHint:nil];
	want(@"Later: still Ultra Low Latency, with the picture that is there",
	     self.hint.hidden && !again() && is(@"Ultra Low Latency", PIC_1080, 60, NO, .02, NO));
	[self pickPreset:row(@"Ultra Low Latency")];
	[self takeHint:nil];
	want(@"Reconnect Now brings its picture", self.hint.hidden && again() && self.player.ultra);
	atomic_store(&gAsked, picked(PIC_1080, 60));
	[self pickPreset:row(@"Speed")];
	want(@"no question between Ultra Low Latency and Speed, they have the same picture",
	     self.hint.hidden && !again() && !self.player.ultra && ![row(@"Ultra Low Latency").subtitle containsString:@"reconnects"]);
	[self pickPreset:row(@"Ultra Low Latency")];
	want(@"and none back", self.hint.hidden && !again() && self.player.ultra);
	[self set:@"picture" to:2];
	[self dropHint:nil];
	atomic_store(&gAsked, 0);
	[self pickPreset:row(@"Speed")];
	want(@"on the way to the PS5 the new picture is simply taken along", self.hint.hidden && !again());
	_byPSN = NO;
	atomic_store(&gRunning, false);
	// how it looks, also in the smallest window
	[self shot:self.win.contentView to:png];
	[self.win setFrame:NSMakeRect(0, 0, self.win.minSize.width, self.win.minSize.height) display:YES];
	[self.win.contentView layoutSubtreeIfNeeded];
	BOOL fits = YES;
	for (NSView *v in self.quality.arrangedSubviews) fits &= NSWidth(v.frame) >= v.fittingSize.width - 1;
	want(@"the row fits into the smallest window", fits && NSWidth(self.quality.frame) <= 580);
	[self shot:self.win.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-small.png"]];
	_testHDR = 0;
	printf("     this screen: HDR %d\n", [self canHDR]);
	if (ok) printf("presets ok\n");
	fflush(stdout);
	exit(!ok);
}

// How smooth the picture is on the screen, for five kinds of network, two delays, with the sharper picture and without. Every run sends the
// same frames at the same moments, so two builds can be compared. The file gets the times of every frame.
#define CYCLE 60 // frames from one keyframe of the clip to the next
#define PART (3 * CYCLE)
typedef struct {
	int count, sent, uneven;
	double p95, max, lag, back[3];
} Pace;

static BOOL isEven(int step, double gap) { // one to three pictures of a 120 Hz screen, less than two of a 60 Hz one
	return step == 1 && gap >= .006 && gap <= .029;
}

// One part, from frame `from`. The times are in seconds since the start; come < 0: lost on the way, seen 0: never on the screen.
// event: where something happens in every cycle, -1: nowhere.
static Pace paceOf(const double *come, const double *seen, int total, int from, int event) {
	Pace r = {0};
	double gaps[PART], lags[PART];
	int was = from - 1;
	while (was > 0 && !seen[was]) was--;
	for (int i = from; i < from + PART; i++) {
		r.sent += come[i] >= 0;
		if (!seen[i]) continue;
		gaps[r.count] = seen[i] - seen[was];
		lags[r.count] = seen[i] - i / FPS;
		r.uneven += !isEven(i - was, gaps[r.count]);
		r.count++;
		was = i;
	}
	qsort_b(gaps, r.count, sizeof *gaps, ^(const void *a, const void *b) { return *(double *)a < *(double *)b ? -1 : 1; });
	qsort_b(lags, r.count, sizeof *lags, ^(const void *a, const void *b) { return *(double *)a < *(double *)b ? -1 : 1; });
	r.p95 = r.count ? gaps[(r.count - 1) * 95 / 100] : NAN;
	r.max = r.count ? gaps[r.count - 1] : NAN;
	r.lag = r.count ? lags[r.count / 2] : NAN;
	for (int c = 0; c < 3; c++) { // from the last good frame to the first of five even ones
		if (event < 0) continue;
		int e = from + c * CYCLE + event, end = MIN(e + CYCLE, total), good = 0;
		was = e - 1;
		while (was > 0 && !seen[was]) was--;
		double start = 0, again = 0;
		r.back[c] = 0;
		for (int i = e; i < end && good < 5; i++) {
			if (!seen[i]) continue;
			if (!start && i > e + CYCLE / 2) break; // half a second later it has nothing to do with the event
			if (isEven(i - was, seen[i] - seen[was]))
				good += start > 0;
			else {
				if (!start) start = seen[was];
				again = seen[i];
				good = 0;
			}
			was = i;
		}
		if (start) r.back[c] = good == 5 ? again - start : NAN;
	}
	return r;
}

static BOOL paceCounts(void) { // the counting itself, on times with a known answer
	enum { ALL = PART + 2 * CYCLE };
	double come[ALL], seen[ALL];
	for (int i = 0; i < ALL; i++) come[i] = i / FPS, seen[i] = come[i] + .15;
	Pace a = paceOf(come, seen, ALL, CYCLE, 20);
	for (int i = 0; i < 6; i++) seen[2 * CYCLE + 20 + i] = 0;                                             // six frames never come
	for (int i = 0; i < 9; i++) seen[3 * CYCLE + 20 + i] = (3 * CYCLE + 29) / FPS + .15 - (9 - i) * .004; // nine come late, in a hurry
	Pace b = paceOf(come, seen, ALL, CYCLE, 20);
	BOOL ok = a.count == PART && !a.uneven && fabs(a.max - 1 / FPS) < 1e-6 && fabs(a.lag - .15) < 1e-6 && !a.back[0] && !a.back[2];
	ok &= b.count == PART - 6 && !b.back[0] && fabs(b.back[1] - 7 / FPS) < 1e-6 && fabs(b.max - 10 / FPS + .036) < 1e-6;
	ok &= fabs(b.back[2] - 10 / FPS) < 1e-6 && b.uneven == 1 + 10;
	for (int i = 3 * CYCLE + 20; i < ALL; i++) seen[i] = 0;
	seen[3 * CYCLE + 30] = 9; // it never gets even again
	ok &= isnan(paceOf(come, seen, ALL, CYCLE, 20).back[2]);
	printf("%s counting, on made-up times\n", ok ? "ok  " : "FAIL");
	return ok;
}

static BOOL screenOff(void) { // locked or asleep: macOS draws nothing then
	NSDictionary *s = CFBridgingRelease(CGSessionCopyCurrentDictionary());
	return [s[@"CGSSessionScreenIsLocked"] boolValue] || CGDisplayIsAsleep(CGMainDisplayID());
}

- (void)pacetest:(NSString *)file out:(NSString *)csv details:(BOOL)details {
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
	BOOL counts = paceCounts();
	if (screenOff()) {
		printf("FAIL the screen is off or locked, so there is nothing to measure\n");
		fflush(stdout);
		exit(1);
	}
	id awake = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated | NSActivityIdleDisplaySleepDisabled
	                                                        reason:@"pace"];
	enum { STEADY, JITTER, PAUSE80, PAUSE150, LOSS, NETS };
	static const char *const nets[] = {"steady", "jitter", "pause 80 ms", "pause 150 ms", "3 frames lost"};
	static const int eventAt[] = {-1, -1, 20, 20, 42}; // after a loss the next keyframe comes 0.3 s later
	static const struct {
		double delay;
		BOOL sharp, ultra;
	} modes[] = {{.15, NO}, {.15, YES}, {.05, YES}, {.05, NO}, {0, NO, YES}, {.03, NO, YES}};
	const int MODES = 6, REST = 2 * CYCLE, block = REST + NETS * PART, total = MODES * block + CYCLE, loop = 1500;
	double *come = calloc(total, sizeof(double)), *seen = calloc(total, sizeof(double)), *blind = calloc(total, sizeof(double));
	uint32_t dice = 0;
	double due = 0;
	for (int i = 0; i < total; i++) {
		int in = i % block - REST, net = in < 0 ? STEADY : in / PART, at = in < 0 ? 0 : in % CYCLE;
		double t = i / FPS;
		if (in == JITTER * PART) dice = 7; // the same in every mode
		if (net == JITTER) {
			dice = dice * 1103515245 + 12345;
			t += (dice >> 16) % 12 / 1000.0 + ((dice >> 8) % 20 ? 0 : .03);
		}
		if ((net == PAUSE80 || net == PAUSE150) && at >= eventAt[net])
			t = MAX(t, (i - at + eventAt[net]) / FPS + (net == PAUSE80 ? .08 : .15));
		due = MAX(due, t);
		come[i] = net == LOSS && at >= eventAt[net] && at < eventAt[net] + 3 ? -1 : due;
	}
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	[self.player setChannels:2 rate:48000];
	self.player.delay = modes[0].delay;
	self.player.sharp = modes[0].sharp;
	if (details != [NSUserDefaults.standardUserDefaults boolForKey:@"details"]) [self toggleDetails:nil];
	double t0 = CACurrentMediaTime() + 0.5;
	__block int covered = 0; // another window on top, another desktop
	[NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidChangeOcclusionStateNotification
	                                                object:self.win
	                                                 queue:NSOperationQueue.mainQueue
	                                            usingBlock:^(NSNotification *x) {
		                                            if (!(self.win.occlusionState & NSWindowOcclusionStateVisible)) covered++;
	                                            }];
	[NSThread detachNewThreadWithBlock:^{
		int16_t pcm[960] = {0};
		for (int i = 0; i < total; i++) {
			double w = t0 + come[i] - CACurrentMediaTime();
			if (come[i] >= 0 && w > 0) usleep(w * 1e6);
			if (i % block == CYCLE / 2 && i / block < MODES)
				dispatch_async(dispatch_get_main_queue(), ^{
					self.player.ultra = modes[i / block].ultra;
					self.player.delay = modes[i / block].delay;
					self.player.sharp = modes[i / block].sharp;
				});
			if (come[i] < 0) continue;
			[self.player pushVideo:aus[i % loop].bytes size:aus[i % loop].length index:i & 0xffff];
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [self.player pushPCM:pcm samples:480];
		}
	}];
	[NSThread detachNewThreadWithBlock:^{
		BOOL ok = counts;
		int top = -1;
		double looked = 0;
		while (CACurrentMediaTime() < t0 + total / FPS + 0.3) {
			@autoreleasepool {
				int n = [self.player shownNumber], about = (CACurrentMediaTime() - t0) * FPS;
				double t = CACurrentMediaTime() - t0;
				if (about >= 0 && about < total) blind[about] = MAX(blind[about], t - looked);
				looked = t;
				if (n < 0) continue;
				n += lround((about - n) / (double)loop) * loop;  // the clip starts again every 25 seconds
				if (n > about - 90 && n <= about && n < total) { // anything else is not a frame of ours: black, for one
					if (n < top) {
						printf("FAIL frame %d shown after %d\n", n, top);
						ok = NO;
					}
					if (n > top) seen[top = n] = t;
				}
			}
			usleep(2000);
		}
		__block BOOL shown = NO;
		dispatch_sync(dispatch_get_main_queue(), ^{ shown = !self.numbers.hidden; });
		if (screenOff()) printf("FAIL the screen was turned off or locked meanwhile\n");
		if (shown != details) printf("FAIL the details are %s\n", shown ? "shown" : "hidden");
		if (covered) printf("FAIL the window was out of sight, %d times\n", covered);
		ok &= shown == details && !screenOff() && !covered;
		printf("details %s, screen %ld Hz\n", shown ? "shown" : "hidden", (long)self.win.screen.maximumFramesPerSecond);
		printf("delay  sharper  network        shown       between frames, ms     uneven  real delay  blind, ms  even again after, ms\n");
		NSMutableString *raw = [@"frame,delay_ms,sharp,network,sent_ms,arrived_ms,shown_ms\n" mutableCopy];
		NSString * (^ms)(double) = ^(double t) { return t > 0 ? [NSString stringWithFormat:@"%.1f", t * 1000] : @""; };
		for (int m = 0; m < MODES; m++)
			for (int net = 0; net < NETS; net++) {
				int from = m * block + REST + net * PART;
				for (int i = from; i < from + PART; i++)
					[raw appendFormat:@"%d,%.0f,%d,%s,%.1f,%@,%@\n", i, modes[m].delay * 1000, modes[m].sharp, nets[net], i / FPS * 1000,
					                  ms(come[i]), ms(seen[i])];
				Pace r = paceOf(come, seen, total, from, eventAt[net]);
				double dark = 0; // the longest time between two looks at the screen: a busy Mac spoils the numbers
				for (int i = from; i < from + PART; i++) dark = MAX(dark, blind[i]);
				printf("%.2f   %-7s  %-13s  %3d of %3d  95%%: %4.1f  max: %5.1f  %6d  %7.0f ms  %9.1f  ", modes[m].delay,
				       modes[m].ultra   ? "ultra"
				       : modes[m].sharp ? "on"
				                        : "off",
				       nets[net], r.count, r.sent, r.p95 * 1000, r.max * 1000, r.uneven, r.lag * 1000, dark * 1000);
				if (eventAt[net] < 0)
					printf("-");
				else
					printf("%.0f, %.0f, %.0f", r.back[0] * 1000, r.back[1] * 1000, r.back[2] * 1000);
				printf(dark > .025 ? "  (the Mac was busy)\n" : "\n");
			}
		[raw writeToFile:csv atomically:YES encoding:NSUTF8StringEncoding error:nil];
		if (ok) printf("pace ok\n");
		fflush(stdout);
		[NSProcessInfo.processInfo endActivity:awake];
		exit(!ok);
	}];
}

// The connection report: two sessions, lost frames and a stop, then the file. Words that must not get into it are put wherever the app
// keeps names.
- (void)reporttest:(NSString *)file out:(NSString *)csv {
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
	__block BOOL ok = YES;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL good) {
		ok &= good;
		printf("%s %s\n", good ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	NSString *secret = @"SECRET-192.168.1.77";
	NSURL *u = [NSURL fileURLWithPath:csv];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(saveReport:) keyEquivalent:@""];
	self.accounts = [@[ [@{@"uid" : secret, @"name" : secret, @"host" : secret, @"console" : secret} mutableCopy] ] mutableCopy];
	self.watching = secret;
	self.win.title = secret;
	want(@"nothing to save before the first picture", ![self validateMenuItem:item]);
	__block int n = 0;
	void (^play)(int) = ^(int frames) {
		double t0 = CACurrentMediaTime();
		for (int i = 0; i < frames; i++, n++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushVideo:aus[n % 1260].bytes size:aus[n % 1260].length index:n & 0xffff];
		}
	};
	[self.player reset];
	[self.player setHEVC:YES hdr:NO];
	self.player.delay = 0.15;
	self.player.readWay = ^(Echoes *e) { fillEchoes(e, .003); };
	[self keepLines:YES];
	[NSThread detachNewThreadWithBlock:^{
		play(330);
		main(^{ // after the picture has set its own
			self->_format = secret;
			self->_rtt = .0042;
		});
		self.player.packetLoss = .015;
		n += 4;
		usleep(5 / FPS * 1e6);
		play(90);
		usleep(2300000);
		[self.player reset];
		usleep(1200000); // connecting again
		self.player.delay = 0;
		n = 0;
		play(150);
		usleep(100000);
		main(^{
			[self keepLines:NO];
			want(@"now there is something to save", [self validateMenuItem:item]);
			[NSFileManager.defaultManager removeItemAtURL:u error:nil];
			[self reportTo:u];
			want(@"written, and the corner says so", [self.badgeText.stringValue isEqual:@"Connection report saved"]);
		});
		NSString *s = [NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil];
		printf("%s", s.UTF8String);
		NSMutableArray<NSString *> *l = [[s componentsSeparatedByString:@"\n"] mutableCopy];
		want(@"the file ends with a line break", [l.lastObject isEqual:@""]);
		[l removeLastObject];
		NSArray<NSString *> *names = [l[0] componentsSeparatedByString:@","];
		[l removeObjectAtIndex:0];
		NSString * (^at)(NSUInteger, NSString *) = ^(NSUInteger i, NSString *name) {
			NSArray<NSString *> *x = [l[i] componentsSeparatedByString:@","];
			NSUInteger c = [names indexOfObject:name];
			return c < x.count ? x[c] : @"?";
		};
		BOOL plain = YES, wide = YES, grows = YES, sides = YES;
		int lost = 0, stops = 0, starts = 0, steady = 0, one = 0, two = 0;
		double frames = 0, was = 0, longest = 0, loss = 0;
		for (NSUInteger i = 0; i < l.count; i++) {
			// digits and the words, whatever the app knows
			plain &= [l[i]
			             rangeOfString:
			                 @"^1,[12],[0-9]+,(start|steady|paused)(,(-?[0-9]+([.][0-9]+)?)?)+,(ps5|mac|both)?(,([0-9]+([.][0-9]+)?)?){3}$"
			                   options:NSRegularExpressionSearch]
			             .length == l[i].length;
			wide &= [l[i] componentsSeparatedByString:@","].count == names.count;
			double ms = at(i, @"elapsed_ms").doubleValue,
			       sec = (ms - (at(i, @"run").intValue == (i ? at(i - 1, @"run").intValue : 0) ? was : 0)) / 1000;
			grows &= sec > 0;
			was = ms;
			one += at(i, @"run").intValue == 1;
			two += at(i, @"run").intValue == 2;
			lost += at(i, @"lost").intValue;
			sides &= [at(i, @"side") isEqual:at(i, @"lost").intValue ? @"ps5" : @""] || at(i, @"late").intValue;
			frames += at(i, @"rx_fps").doubleValue * sec;
			starts += [at(i, @"phase") isEqual:@"start"];
			steady += [at(i, @"phase") isEqual:@"steady"];
			stops += [at(i, @"phase") isEqual:@"paused"];
			longest = MAX(longest, at(i, @"gap_max_ms").doubleValue);
			loss = MAX(loss, at(i, @"packet_loss_pct").doubleValue);
		}
		want(@"only numbers and the known words", plain && l.count && ![s containsString:@"SECRET"] && ![s containsString:@"192.168"]);
		want(@"as many values as names in every line", wide && names.count == 30);
		want(@"the router and the side of the losses", sides && [at(3, @"router_ms") isEqual:@"3.0"] &&
		                                                   [at(3, @"router_max_ms") isEqual:@"3.0"] &&
		                                                   [at(3, @"router_lost") isEqual:@"0"]);
		want([NSString stringWithFormat:@"a line a second in both sessions: %d and %d", one, two],
		     one >= 8 && one <= 11 && two >= 2 && two <= 3);
		want(@"the time goes on, and from zero in the new session", grows);
		want([NSString stringWithFormat:@"every frame counted once: %.0f of 570, lost %d", frames, lost],
		     fabs(frames - 570) <= 40 && lost == 4);
		want([NSString stringWithFormat:@"start %d, steady %d, paused %d", starts, steady, stops],
		     starts >= 6 && steady >= 1 && stops >= 1);
		want([NSString stringWithFormat:@"the stop is there: %.0f ms", longest], longest > 1000 && longest < 3000);
		want(@"packets, the way there and back, the picture", fabs(loss - 1.5) < .01 && [at(3, @"packet_loss_pct") isEqual:@"0.00"] &&
		                                                          [at(l.count - 1, @"round_trip_ms") isEqual:@"4.2"] &&
		                                                          [at(0, @"height") isEqual:@"1080"] && [at(0, @"hdr") isEqual:@"0"]);
		want(@"the delay it needed, and no Auto",
		     at(3, @"needed_ms").doubleValue > 15 && at(3, @"needed_ms").doubleValue < 150 && [at(3, @"auto") isEqual:@"0"]);
		want(@"the delays", [at(3, @"delay_ms") isEqual:@"150"] && fabs(at(3, @"real_delay_ms").doubleValue - 150) < 15 &&
		                        [at(l.count - 1, @"delay_ms") isEqual:@"0"] && [at(l.count - 1, @"real_delay_ms") isEqual:@""]);
		main(^{
			for (int i = 1; i <= 4000; i++) {
				self->_lineWas = (Totals){.began = 5, .at = 5 + i};
				[self addLine:(Totals){.began = 5, .at = 6 + i} timing:(Timing){0}];
			}
			[self reportTo:u];
		});
		s = [NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil];
		l = [[s componentsSeparatedByString:@"\n"] mutableCopy];
		want(@"no more than the last hour", l.count == 3602 && [l[3600] containsString:@",4001000,"]);
		// The window for saving is only opened and cancelled here: it belongs to macOS, knows the real folders of the user and does not
		// take orders from a test
		main(^{
			[self.win orderFront:nil];
			[NSApp sendAction:item.action to:self from:item];
		});
		__block NSSavePanel *panel = nil;
		for (int i = 0; i < 100 && !panel; i++) {
			usleep(100000);
			main(^{ panel = [self.win.attachedSheet isKindOfClass:NSSavePanel.class] ? (id)self.win.attachedSheet : nil; });
		}
		main(^{
			want(@"the menu opens a window for saving", panel && [panel.nameFieldStringValue hasPrefix:@"ConsoleShift connection"]);
			if (panel) [self.win endSheet:panel returnCode:NSModalResponseCancel];
		});
		usleep(500000);
		main(^{
			want(@"cancelled: no message, no other window", !self.win.attachedSheet);
			[self reportTo:[NSURL fileURLWithPath:@"/System/no.csv"]];
			want(@"a place that cannot be written: a window says why", self.win.attachedSheet != nil);
		});
		if (ok) printf("report ok\n");
		fflush(stdout);
		exit(!ok);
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

// Tests run side by side, and when another one comes to the front, the mouse is freed, as it should be. Some checks must not see that
- (void)alone:(BOOL)on {
	NSNotificationCenter *c = NSNotificationCenter.defaultCenter;
	self.win.delegate = on ? nil : self;
	[c removeObserver:self name:NSApplicationDidResignActiveNotification object:nil]; // NSApp has added its delegate there
	if (!on)
		[c addObserver:self selector:@selector(applicationDidResignActive:) name:NSApplicationDidResignActiveNotification object:NSApp];
}

// Keyboard and mouse without a console: we build the events ourselves and never touch the user's cursor
- (void)keytest:(NSString *)file out:(NSString *)png {
	_noLock = YES;
	Keys *k = self.keys;
	__block ChiakiControllerState st;
	chiaki_controller_state_set_idle(&st);
	__block BOOL bad = NO;
	__block BOOL clash = NO; // L2 and R2 at once
	__block int shots = 0;   // presses of R2, the shortest one and the shortest pause between two
	__block double turned = 0, hold = 9, gap = 9;
	k.send = ^(ChiakiControllerState x) {
		double now = CACurrentMediaTime();
		clash |= x.l2_state && x.r2_state;
		if (x.r2_state && !st.r2_state) {
			if (shots++) gap = MIN(gap, now - turned);
			turned = now;
		} else if (!x.r2_state && st.r2_state) {
			hold = MIN(hold, now - turned);
			turned = now;
		}
		st = x;
	};
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		if (!ok) bad = YES;
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	void (^spin)(double) = ^(double t) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:t]]; };
	void (^clicks)(int, double) = ^(int times, double each) { // as long down as up
		shots = 0;
		hold = gap = 9;
		for (int i = 0; i < times * 2; i++) {
			[k press:1000 down:!(i % 2)];
			spin(each);
		}
	};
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
	clicks(1, .01);
	[k press:1000 down:YES];
	spin(.15);
	want(@"tap, then press again at once: two presses, the second one stays", shots == 2 && st.r2_state == 255);
	[k press:1000 down:NO];
	spin(.06);
	for (NSNumber *ms in @[ @10, @25, @50 ]) {
		clicks(3, ms.doubleValue / 1000);
		spin(.3);
		want([NSString
		         stringWithFormat:@"three clicks of %@ ms: %d shots, shortest %.0f ms, pause %.0f ms", ms, shots, hold * 1000, gap * 1000],
		     shots == 3 && !st.r2_state && hold > 0.045 && gap > 0.03);
	}
	clicks(1, .06);
	[k press:1000 down:YES];
	want(@"a second click at the usual pace goes through at once", shots == 2 && st.r2_state == 255);
	[k press:1000 down:NO];
	spin(.1);
	clicks(30, .01);
	int during = shots;
	spin(.3);
	want([NSString stringWithFormat:@"a storm of clicks: %d shots, %d of them after it", shots, shots - during],
	     shots - during <= 2 && !st.r2_state);
	clicks(8, .01);
	[k press:1000 down:YES];
	spin(.3);
	want(@"a storm of clicks with the last one held: stays pressed", st.r2_state == 255);
	clicks(2, .01);
	k.captured = NO;
	during = shots;
	spin(.15);
	want(@"mouse freed in the middle of a double click: nothing follows", shots == during && !st.r2_state);
	k.captured = YES;
	[k handle:key(13, YES, 0, NO)];
	BOOL own = ![k handle:flag(55, NSEventModifierFlagCommand)], menu = ![k handle:key(40, YES, NSEventModifierFlagCommand, NO)];
	menu &= ![k handle:key(40, NO, NSEventModifierFlagCommand, NO)];
	[k handle:flag(55, 0)];
	want(@"⌘ goes to the menu, and whoever runs keeps running", own && menu && st.left_y == -32767 && !st.buttons);
	spin(.06);
	[k handle:flag(55, NSEventModifierFlagCommand)];
	[k handle:key(13, NO, NSEventModifierFlagCommand, NO)];
	want(@"a key let go with ⌘ down is let go", !st.left_y);
	[k handle:flag(55, 0)];
	BOOL (^slips)(void) = ^{ // R is held in the game when a thumb comes down on Command: is there a ⌘R in it?
		[k handle:key(15, YES, 0, NO)];
		[k handle:flag(55, NSEventModifierFlagCommand)];
		BOOL app = ![k handle:key(15, YES, NSEventModifierFlagCommand, YES)];
		[k handle:key(15, NO, NSEventModifierFlagCommand, NO)];
		return app;
	};
	BOOL slip1 = slips(), fresh = ![k handle:key(15, YES, NSEventModifierFlagCommand, NO)],
	     goes = ![k handle:key(15, YES, NSEventModifierFlagCommand, YES)];
	[k handle:key(15, NO, NSEventModifierFlagCommand, NO)];
	[k handle:flag(55, 0)];
	want(@"a key held in the game makes no shortcut with ⌘, a key pressed after it does", !slip1 && fresh && goes && !slips());
	[k handle:flag(55, 0)];
	[k handle:key(13, YES, 0, NO)];
	[k handle:flag(55, NSEventModifierFlagCommand)];
	[k handle:flag(56, NSEventModifierFlagCommand | NSEventModifierFlagShift | 0x2)];
	want(@"⌘ and Shift, as for a screenshot of macOS: everything is released", !st.left_y && !st.buttons);
	[k handle:flag(56, NSEventModifierFlagCommand)];
	[k handle:flag(55, 0)];
	k.captured = YES;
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
	NSMutableString *withN = [NSMutableString new]; // docs/controls.md offers N for talking, and that key gives way to those of the game
	for (NSString *p in k.profiles) {
		[k choose:p];
		for (int l = 0; l < (int)k.layouts.count; l++)
			for (NSString *a in Keys.actions)
				for (int n = 0; n < 2; n++)
					if ([[Keys nameOf:[k code:a slot:n layout:l]] isEqual:@"N"]) [withN appendFormat:@" %@", k.title];
	}
	want([@"N is free in every ready-made profile" stringByAppendingString:withN], !withN.length);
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
	NSMutableSet *ids = [NSMutableSet new], *called = [NSMutableSet new];
	BOOL sorted = YES;
	for (int i = 0; i < GAME_COUNT; i++) {
		[ids addObject:@(GAMES[i].id)];
		[called addObject:@(GAMES[i].name)];
		sorted &= i <= GAME_TOP || [@(GAMES[i - 1].name) localizedStandardCompare:@(GAMES[i].name)] == NSOrderedAscending;
	}
	want(@"every game is there once, the others are sorted by name",
	     (int)ids.count == GAME_COUNT && (int)called.count == GAME_COUNT && sorted);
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
	want(@"renamed, listed after the first games and before the others",
	     [[k nameOf:k.profiles[GAME_TOP]] isEqual:@"Night City"] && [self.homeGame.titleOfSelectedItem isEqual:@"Night City"] &&
	         [self.gameMenu itemAtIndex:GAME_TOP].separatorItem && [self.gameMenu itemAtIndex:GAME_TOP + 2].separatorItem);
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
	spin(.08);
	want(@"mouse stopped: the stick is centred", !st.right_x && !st.right_y);
	BOOL byMouse = !k.finger;
	CGEventRef te = CGEventCreateCopy(ce);
	CGEventSetIntegerValueField(te, kCGMouseEventSubtype, NSEventSubtypeTouch); // the mark a real trackpad puts on its events
	NSEvent *tv = [NSEvent eventWithCGEvent:te];
	CFRelease(te);
	CFRelease(ce);
	NSMenuItem *quicker = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(mouseFaster:) keyEquivalent:@""];
	k.speed = k.trackSpeed = 1;
	k.trackDead = DEAD;
	[k handle:tv];
	spin(.01);
	double atOne = st.right_x;
	spin(.08);
	k.trackSpeed = 2;
	[k handle:tv];
	spin(.01);
	double atTwo = st.right_x;
	spin(.08);
	[k handle:mv];
	spin(.01);
	double mouseStill = st.right_x;
	spin(.08);
	want([NSString
	         stringWithFormat:@"the trackpad has its own speed: stick %.0f, at 200%% %.0f, the mouse still %.0f", atOne, atTwo, mouseStill],
	     byMouse && atOne > 0 && atTwo > atOne * 1.4 && fabs(mouseStill - atOne) < 2);
	[k handle:tv];
	[self validateMenuItem:quicker];
	BOOL named = [quicker.title isEqual:@"Trackpad Faster"];
	[self mouseFaster:nil];
	BOOL track = fabs(k.trackSpeed - 2.3) < .001 && k.speed == 1;
	[k handle:mv];
	[self validateMenuItem:quicker];
	named &= [quicker.title isEqual:@"Mouse Faster"];
	[self mouseFaster:nil];
	want(@"⌘= changes the one that was moved last, and the menu says which",
	     named && track && k.speed == 1.15 && fabs(k.trackSpeed - 2.3) < .001);
	spin(.08);
	k.speed = k.trackSpeed = 10;
	[k moveX:40 y:0 finger:NO];
	[k moveX:40 y:0 finger:YES];
	spin(.01);
	int both = st.right_x;
	spin(.08);
	[k moveX:40 y:0 finger:NO]; // both at one moment: on a busy Mac one of them was forgotten before the other
	[k moveX:-40 y:0 finger:YES];
	spin(.01);
	want([NSString stringWithFormat:@"both at once: %d, against each other %d", both, st.right_x], both == 32767 && !st.right_x);
	spin(.08);
	k.trackSpeed = 1;
	__block BOOL touch = NO;
	double (^run)(double) = ^(double speed) { // the median: on a busy Mac single moments come late
		NSMutableArray *seen = [NSMutableArray new];
		double t0 = CACurrentMediaTime();
		for (int i = 0; i < 60; i++) {
			[k moveX:speed / 120 y:0 finger:touch];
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
	[k moveX:0 y:20 finger:NO];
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
	touch = YES;
	k.trackDead = .5;
	double finger = run(20);
	touch = NO;
	double mouse20 = run(20);
	k.trackDead = DEAD;
	want([NSString stringWithFormat:@"smallest move of the trackpad: stick at 20 points/s %.2f, with the mouse %.2f", finger, mouse20],
	     finger > .49 && finger < .56 && mouse20 > .11 && mouse20 < .2);
	double sides = run(480);
	[k press:1001 down:YES];
	k.aimSpeed = .5;
	double aimed = run(480);
	k.layout = 1;
	double driving = run(480); // the left button is L1 there, and L2 is the brake
	[k press:1001 down:NO];
	[k press:1 down:YES];
	double braking = run(480);
	[k press:1 down:NO];
	k.layout = 0;
	want([NSString stringWithFormat:@"half the speed while aiming: stick %.2f, aiming %.2f, in a car %.2f, braking there %.2f", sides,
	                                aimed, driving, braking],
	     aimed < sides - .08 && aimed > .2 && fabs(driving - sides) < .05 && fabs(braking - sides) < .05);
	k.aimSpeed = 99;
	k.upSpeed = 0;
	BOOL ends = k.aimSpeed == 5 && k.upSpeed == .2;
	k.aimSpeed = 1;
	k.upSpeed = 2;
	[k moveX:10 y:10 finger:NO];
	spin(.01);
	double slope = (double)st.right_y / st.right_x;
	spin(.08);
	k.upSpeed = 1;
	want([NSString stringWithFormat:@"twice the speed up and down: 10 to the side and 10 down go %.2f times as far down", slope],
	     ends && fabs(slope - 2) < .01);
	// scrolling
	NSEvent * (^roll)(double, double, BOOL, int, NSUInteger, NSWindow *) = ^(double x, double y, BOOL fine, int phase, NSUInteger fl,
	                                                                         NSWindow *w) {
		CGEventRef c = CGEventCreateScrollWheelEvent(NULL, fine ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine, 2, (int)y, (int)x);
		if (!fine && fabs(y) < 1) CGEventSetDoubleValueField(c, kCGScrollWheelEventFixedPtDeltaAxis1, y);
		CGEventSetIntegerValueField(c, phase < 0 ? kCGScrollWheelEventMomentumPhase : kCGScrollWheelEventScrollPhase, abs(phase));
		CGEventSetIntegerValueField(c, 137, fl == 1); // natural scrolling
		CGEventSetFlags(c, fl == 1 ? 0 : fl);
		CGEventSetIntegerValueField(c, 51, w.windowNumber);
		NSEvent *e = [NSEvent eventWithCGEvent:c];
		CFRelease(c);
		return e;
	};
	NSEvent *up = roll(0, 1, NO, 0, 0, nil), *down = roll(0, -1, NO, 0, 0, nil);
	int sent = shots;
	BOOL taken = [k handle:up];
	spin(.06);
	want(@"a wheel without a key does nothing, as before", taken && shots == sent && !st.buttons);
	[k add:@"Wheel"];
	[k set:WHEEL_CODE action:@"r2" slot:0 layout:0];
	[k set:WHEEL_CODE + 1 action:@"l2" slot:0 layout:0];
	void (^rest)(void) = ^{
		spin(.1);
		shots = 0;
		hold = gap = 9;
		clash = NO;
	};
	rest();
	[k handle:up];
	BOOL pressed = st.r2_state == 255;
	spin(.09);
	want([NSString stringWithFormat:@"a notch of the wheel is one press of %.0f ms", hold * 1000],
	     pressed && shots == 1 && !st.r2_state && hold > .045 && hold < .08);
	int each = 0;
	for (NSEvent *e in @[
		     roll(0, 12, NO, 0, 0, nil), roll(0, .1, NO, 0, 0, nil), roll(0, 1, NO, 0, NSEventModifierFlagShift, nil),
		     roll(0, -1, NO, 0, 1, nil)
	     ]) {
		rest();
		[k handle:e];
		spin(.09);
		each += shots == 1;
	}
	want([NSString stringWithFormat:@"so is a quick one, a slow one, one with Shift, and one with natural scrolling: %d of 4", each],
	     each == 4);
	rest();
	for (int i = 0; i < 5; i++) {
		[k handle:up];
		spin(.03);
	}
	spin(.4);
	want([NSString
	         stringWithFormat:@"five quick notches are %d presses, the shortest %.0f ms, pause %.0f ms", shots, hold * 1000, gap * 1000],
	     shots == 5 && hold > .045 && gap > .03);
	rest();
	for (int i = 0; i < 4; i++) [k handle:up];
	[k handle:down];
	int before2 = shots;
	spin(.12);
	BOOL back = st.l2_state == 255 || shots == before2;
	spin(.4);
	want(@"turned back: what waits is dropped, and never both ways at once", back && shots == before2 && !clash && !st.l2_state);
	rest();
	for (int i = 0; i < 12; i++) [k handle:roll(2, 10, YES, i ? 2 : 1, 0, nil)];
	[k handle:roll(0, 0, YES, 4, 0, nil)];
	for (int i = 0; i < 20; i++) [k handle:roll(0, 40, YES, -2, 0, nil)];
	spin(.3);
	want([NSString stringWithFormat:@"a swipe with two fingers is one press, what rolls on after it is none: %d", shots], shots == 1);
	rest();
	[k handle:flag(55, NSEventModifierFlagCommand)];
	[k handle:roll(0, 1, NO, 0, NSEventModifierFlagCommand, nil)];
	[k handle:flag(55, 0)];
	spin(.06);
	want(@"nothing with ⌘", !shots);
	want(@"the wheel to the sides",
	     [k wheel:roll(1, 0, NO, 0, 0, nil)] == WHEEL_CODE + 2 && [k wheel:roll(-1, 0, NO, 0, 0, nil)] == WHEEL_CODE + 3);
	[k choose:@"minecraft"];
	[k handle:up];
	BOOL left1 = st.buttons == CHIAKI_CONTROLLER_BUTTON_L1;
	spin(.2);
	[k handle:down];
	want(@"Minecraft: the wheel goes along the hotbar", left1 && st.buttons == CHIAKI_CONTROLLER_BUTTON_R1);
	spin(.1);
	// one press holds
	for (NSString *p in k.profiles)
		if ([[k nameOf:p] isEqual:@"Wheel"]) [k choose:p];
	[k reset:0];
	[k stay:YES action:@"l2" layout:0];
	[k stay:YES action:@"layout" layout:0];
	void (^aim)(void) = ^{
		[k press:1001 down:YES];
		spin(.06);
		[k press:1001 down:NO];
		spin(.06);
	};
	aim();
	BOOL holds = st.l2_state == 255;
	[k handle:flag(55, NSEventModifierFlagCommand)];
	[k handle:flag(55, 0)];
	holds &= st.l2_state == 255;
	aim();
	want(@"one press holds L2, ⌘ does not let it go, the next press does", holds && !st.l2_state && ![k stays:@"layout" layout:0]);
	aim();
	k.captured = NO;
	BOOL free = !st.l2_state;
	k.captured = YES;
	free &= !st.l2_state;
	aim();
	k.layout = 1;
	k.layout = 0;
	want(@"a freed mouse and another layout let it go", free && !st.l2_state);
	next = [Keys new];
	BOOL saved2 = [next stays:@"l2" layout:0] && ![next stays:@"l2" layout:1] && ![next stays:@"r2" layout:0];
	[k reset:0];
	want(@"saved with the profile, reset with the keys", saved2 && ![k stays:@"l2" layout:0] && ![[Keys new] stays:@"l2" layout:0]);
	// Fn, and the side buttons of a mouse
	[k handle:key(115, YES, NSEventModifierFlagFunction, NO)];
	BOOL home = !st.buttons;
	[k handle:key(115, NO, NSEventModifierFlagFunction, NO)];
	[k set:63 action:@"o" slot:0 layout:0];
	[k set:1003 action:@"tr" slot:0 layout:0];
	[k handle:flag(63, NSEventModifierFlagFunction)];
	BOOL fn = st.buttons == CHIAKI_CONTROLLER_BUTTON_MOON;
	[k handle:key(115, YES, NSEventModifierFlagFunction, NO)];
	fn &= st.buttons == (CHIAKI_CONTROLLER_BUTTON_MOON | CHIAKI_CONTROLLER_BUTTON_DPAD_LEFT);
	spin(.06);
	[k handle:flag(63, 0)];
	[k handle:key(123, NO, 0, NO)];
	want(@"Fn is a key like the others, and the arrows stay arrows with it", home && fn && !st.buttons);
	NSEvent * (^side)(BOOL, NSWindow *) = ^(BOOL d, NSWindow *w) { // the fourth button, a thumb's
		CGEventRef c = CGEventCreateMouseEvent(NULL, d ? kCGEventOtherMouseDown : kCGEventOtherMouseUp, CGPointZero, 3);
		CGEventSetIntegerValueField(c, 51, w.windowNumber);
		NSEvent *e = [NSEvent eventWithCGEvent:c];
		CFRelease(c);
		return e;
	};
	[k handle:side(YES, nil)];
	BOOL thumb = st.buttons == CHIAKI_CONTROLLER_BUTTON_PYRAMID;
	spin(.06);
	[k handle:side(NO, nil)];
	want([@"a side button of a mouse: " stringByAppendingString:[Keys nameOf:1003]], thumb && !st.buttons);
	[k remove];
	k.speed = k.trackSpeed = 1;
	k.captured = NO;
	NSDictionary *mine2 = [ud dictionaryForKey:@"profiles"]; // up to version 0.13.0 there was one speed for both
	[ud setObject:@{@"gta5" : @{@"speed" : @3, @"dead" : @.3}, @"gta6" : @{@"invert" : @YES}} forKey:@"profiles"];
	next = [Keys new];
	BOOL kept1 = next.speed == 3 && next.trackSpeed == 3 && next.dead == .3 && next.trackDead == .3;
	next.speed = 1;
	next = [Keys new];
	kept1 &= next.speed == 1 && next.trackSpeed == 3 && next.trackDead == .3;
	[next choose:@"gta6"];
	want(@"a speed set before goes to both, then each has its own; untouched ones are at 100%",
	     kept1 && next.speed == 1 && next.trackSpeed == 1 && next.dead == DEAD && next.trackDead == DEAD && next.aimSpeed == 1 &&
	         next.upSpeed == 1 && ![next stays:@"l2" layout:0]);
	[ud setObject:mine2 forKey:@"profiles"];
	[ud setObject:@"gta5" forKey:@"profile"];
	// 3. settings window: the drawn controller
	[self editKeys:nil];
	KeysEditor *ed = self.keysEditor;
	ed.window.ignoresMouseEvents = YES; // see selfTestBeforeHome
	NSButton *qk = [ed valueForKey:@"_quick"], *iv = [ed valueForKey:@"_inv"];
	NSGridView *grid = (NSGridView *)qk.superview;
	id (^cell)(int, int) = ^(int row, int col) {
		return [grid cellAtColumnIndex:col rowIndex:row].contentView;
	}; // 0 the mouse, 1 the trackpad
	NSSlider *sp = cell(0, 2), *sm = cell(0, 5), *tsp = cell(1, 2), *tsm = cell(1, 5);
	NSTextField *spT = cell(0, 3), *smT = cell(0, 6), *tspT = cell(1, 3), *tsmT = cell(1, 6);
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
	drag(tsp, log(3));
	drag(tsm, .4);
	want([NSString stringWithFormat:@"the trackpad has its own sliders: %@ and %@", tspT.stringValue, tsmT.stringValue],
	     k.trackSpeed == 3 && k.trackDead == .4 && k.speed == 10 && k.dead == 1 && [tspT.stringValue isEqual:@"300%"] &&
	         [tsmT.stringValue isEqual:@"40%"] && [spT.stringValue isEqual:@"1000%"]);
	drag(tsp, log(1.04));
	drag(sp, log(.96));
	want(@"next to 100% a slider stops at 100%", k.speed == 1 && k.trackSpeed == 1);
	k.dead = k.trackDead = DEAD;
	NSColor * (^color)(int) = ^(int row) { return [(NSTextField *)cell(row, 0) textColor]; };
	[k notice:tv];
	[ed sync];
	BOOL blue = [color(1) isEqual:NSColor.controlAccentColor] && [color(0) isEqual:NSColor.labelColor];
	[k notice:mv];
	[ed sync];
	want(@"the one that was moved last is blue",
	     blue && [color(0) isEqual:NSColor.controlAccentColor] && [color(1) isEqual:NSColor.labelColor]);
	NSTextField *mac = [ed valueForKey:@"_mac"];
	BOOL fits = YES;
	double widest = 0;
	for (int n = 0; n < 8; n++) { // everything macOS can be set to
		mac.stringValue = trackpadWords(n & 1, n & 2, n < 4 ? 0 : n < 6 ? 1 : 2);
		[ed.window.contentView layoutSubtreeIfNeeded];
		widest = MAX(widest, mac.fittingSize.width);
		for (NSView *v in [grid.subviews arrayByAddingObjectsFromArray:mac.superview.subviews])
			fits &= NSWidth(v.frame) >= v.fittingSize.width - 1 && NSMinX([v convertRect:v.bounds toView:nil]) >= 10 &&
			        NSMaxX([v convertRect:v.bounds toView:nil]) <= NSWidth(ed.window.contentView.frame) - 10;
	}
	want([NSString stringWithFormat:@"both rows of settings fit, %.0f of %.0f points, the longest words of macOS %.0f", NSWidth(grid.frame),
	                                NSWidth(ed.window.contentView.frame), widest],
	     fits);
	[ed sync];
	printf("     %s\n", mac.stringValue.UTF8String);
	BOOL off = !k.quick && qk.state == NSControlStateValueOff;
	[qk performClick:nil];
	BOOL kept = k.quick && !k.invert && iv.state == NSControlStateValueOff;
	next = [Keys new];
	kept &= next.quick;
	[next choose:@"gta6"];
	want(@"Quicker mouse: off until it is ticked, saved with the profile, the others keep theirs", off && kept && !next.quick);
	[k choose:@"gta5"];
	[qk performClick:nil];
	want(@"and off again", !k.quick);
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
	for (int q = 0; q < 2; q++) [k set:-1 action:@"mic" slot:q layout:0]; // the only one that is not a part of the ready-made keys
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
	want([@"set all keys: " stringByAppendingString:asks()], waits(@"lu") && [asks() hasPrefix:@"1 of 25."] && [keep() isEqual:@"Keep W"]);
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
	for (int i = 0; i < 25; i++) tap(200 + i);
	int filled = 0;
	for (NSString *a in Keys.actions) filled += [k code:a slot:0 layout:0] >= 200 && [k code:a slot:0 layout:0] < 225;
	want([NSString stringWithFormat:@"%@, %d with a new key", note(), filled],
	     filled == 25 && [note() isEqual:@"All done. 25 buttons changed"]);
	push(@"undo:");
	push(@"start:");
	for (int i = 0; i < 25; i++) push(@"skip:");
	want(note(), [note() isEqual:@"All done. Nothing changed"] && [[k keysOf:0] isEqual:start]);
	for (NSString *p in k.profiles)
		if ([[k nameOf:p] isEqual:@"No Mouse"]) [k choose:p];
	push(@"start:");
	want([@"without a mouse the right stick is asked too: " stringByAppendingString:asks()], [asks() hasPrefix:@"1 of 28."]);
	push(@"stop:");
	// talking: no key until the user chooses one, then the same one in a car
	BOOL unset = YES;
	for (NSString *p in k.profiles) {
		if ([k isOwn:p]) continue;
		[k choose:p];
		for (int l = 0; l < (int)k.layouts.count; l++) unset &= [k code:@"mic" slot:0 layout:l] < 0 && [k code:@"mic" slot:1 layout:l] < 0;
		if (k.layouts.count == 1) unset &= [[[ed valueForKey:@"_pad"] valueForKey:@"alone"] boolValue];
	}
	want(@"no ready-made keys open the microphone", unset);
	[k choose:@"gta5"];
	[k reset:0];
	[k reset:1];
	[ed showKey:@"mic"];
	want(@"the menu leads to its button", waits(@"mic"));
	tap(45);
	want(note(), [note() isEqual:@"N is now Talk in Voice Chat, also in other games. You are heard while it is down"]);
	BOOL (^talkIs)(int, int) = ^(int l, int c) {
		return (BOOL)([k code:@"mic" slot:0 layout:l] == c && [k code:@"mic" slot:1 layout:l] < 0);
	};
	NSMenuItem *way = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(pickTalkKey:) keyEquivalent:@""];
	BOOL (^says)(NSString *) = ^(NSString *t) {
		[self validateMenuItem:way];
		return [way.subtitle isEqual:t];
	};
	want(@"the same key in a car", talkIs(0, 45) && talkIs(1, 45));
	[k set:4 action:@"mic" slot:0 layout:0];
	want(@"unless it does something else there", talkIs(0, 4) && talkIs(1, -1) && [k code:@"dr" slot:0 layout:1] == 4);
	[k set:45 action:@"mic" slot:0 layout:0];
	[k choose:@"rdr2"];
	want(@"the same key in another game, and after a restart", talkIs(0, 45) && [Keys new].talkKey == 45 && says(@"Now it is N"));
	NSString *whose = [k set:45 action:@"sq" slot:1 layout:0];
	[k putKeys:[k keysOf:0] layout:0]; // as Undo does
	want(@"one game needs it for something else: the menu says so",
	     [whose isEqual:@"mic"] && talkIs(0, -1) && k.talkKey == 45 && says(@"N does something else in this game"));
	[k set:-1 action:@"sq" slot:1 layout:0];
	BOOL back45 = talkIs(0, 45);
	[k reset:0];
	want(@"no longer: it talks again, and the ready-made keys leave it alone", back45 && talkIs(0, 45));
	[k choose:@"gta5"];
	__block int turns = 0;
	__block BOOL talks = NO;
	k.onTalk = ^(BOOL d) {
		talks = d;
		turns++;
	};
	k.layout = 0;
	k.captured = YES;
	[k press:45 down:YES];
	BOOL here = talks;
	k.layout = 1;
	BOOL there = talks;
	[k press:45 down:NO];
	spin(.1);
	want(@"heard while it is down, also when the player gets into a car", here && there && !talks && turns == 2);
	[k stay:YES action:@"mic" layout:1];
	[k press:45 down:YES];
	[k press:45 down:NO];
	spin(.1);
	here = talks;
	k.layout = 0;
	there = talks;
	[k press:45 down:YES];
	[k press:45 down:NO];
	spin(.1);
	want(@"or one press turns it on and one off, in both layouts", here && there && !talks && turns == 4);
	[k press:45 down:YES];
	[k set:4 action:@"mic" slot:0 layout:0];
	[k press:45 down:NO];
	k.layout = 1;
	k.captured = NO;
	want(@"the mouse is free: nobody is heard", !talks);
	[k set:45 action:@"mic" slot:0 layout:0];
	[k set:32 action:@"lu" slot:1 layout:0]; // so that there is something to save
	NSString *odds = nil, *mineOnly = [[NSString alloc] initWithData:[k file] encoding:NSUTF8StringEncoding];
	NSString *inside1 = [[NSUserDefaults.standardUserDefaults dictionaryForKey:@"profiles"] description];
	want(@"no file and no profile has it", [mineOnly containsString:@"\"lu\""] && [inside1 containsString:@"lu"] &&
	                                           ![mineOnly containsString:@"mic"] && ![inside1 containsString:@"mic"]);
	NSData *trick = [@"{\"consoleshift-keys\": 1, \"game\": \"gta5\", \"name\": \"Trick\", \"stay\": [[\"mic\", \"l2\"], [\"mic\"]], "
	                 @"\"layouts\": [{\"lu\": [13], \"mic\": [13, 1]}, {\"r2\": [13], \"mic\": [13, 0]}]}"
	    dataUsingEncoding:NSUTF8StringEncoding];
	[k stay:NO action:@"mic" layout:0];
	[k take:[k read:trick problem:&odds]];
	k.captured = YES;
	turns = 0;
	for (int l = 0; l < 2; l++) {
		k.layout = l;
		for (int c = 0; c < 14; c++) {
			[k press:c down:YES];
			spin(.01);
			[k press:c down:NO];
		}
		spin(.1);
	}
	want(@"somebody else's file does not open the microphone", [[k nameOf:k.profile] isEqual:@"Trick"] && !turns &&
	                                                               [k stays:@"l2" layout:0] && ![k stays:@"mic" layout:0] &&
	                                                               talkIs(0, 45) && talkIs(1, 45));
	k.captured = NO;
	[k set:-1 action:@"mic" slot:0 layout:1];
	want(@"no key in one layout is no key anywhere",
	     talkIs(0, -1) && talkIs(1, -1) && k.talkKey < 0 && says(@"For playing with keyboard and mouse. No key is chosen yet"));
	[k remove];
	[k reset:0];
	[ud setObject:@[ @"x", @99999 ] forKey:@"talk"];
	BOOL sane = [Keys new].talkKey < 0;
	[ud setObject:@"N" forKey:@"talk"];
	want(@"damaged settings: no key", sane && [Keys new].talkKey < 0);
	[ud removeObjectForKey:@"talk"];
	k.onTalk = nil;
	k.layout = 0;
	// the settings for both, press once, scrolling, Fn and Caps Lock
	[k choose:@"gta5"];
	NSSlider *asl = cell(2, 2), *usl = cell(2, 5);
	double centre = (asl.doubleValue - asl.minValue) / (asl.maxValue - asl.minValue);
	drag(asl, log(.5));
	drag(usl, 9);
	NSString *aT = [(NSTextField *)cell(2, 3) stringValue], *uT = [(NSTextField *)cell(2, 6) stringValue];
	want([NSString stringWithFormat:@"while aiming %@, up and down %@, 100%% is in the middle", aT, uT],
	     fabs(centre - .5) < .01 && k.aimSpeed == .5 && k.upSpeed == 5 && k.speed == 1 && k.trackSpeed == 1 && [aT isEqual:@"50%"] &&
	         [uT isEqual:@"500%"] && [Keys new].aimSpeed == .5);
	drag(asl, log(1.04));
	drag(usl, log(.96));
	want(@"next to 100% they stop there too", k.aimSpeed == 1 && k.upSpeed == 1);
	NSButton *tick = [ed valueForKey:@"_stay"];
	NSView *line = tick.superview;
	NSString *longest = @"";
	double wide = 0;
	BOOL seen = YES;
	for (NSString *a in Keys.actions) {
		[cap(a) performClick:nil];
		[ed.window.contentView layoutSubtreeIfNeeded];
		seen &= tick.hidden == [a isEqual:@"layout"];
		if (line.fittingSize.width > wide) {
			wide = line.fittingSize.width;
			longest = note();
		}
	}
	want([NSString stringWithFormat:@"the line for one button fits, %.0f of %.0f points: %@", wide, NSWidth(pad.frame), longest],
	     seen && wide > 700 && wide <= NSWidth(pad.frame));
	mouse(NSEventTypeLeftMouseDown, 200, 50);
	[tick performClick:nil];
	want([NSString stringWithFormat:@"press once to hold, while the button still waits: %@", cap(@"l2").toolTip],
	     [k stays:@"l2" layout:0] && ![k stays:@"l2" layout:1] && [cap(@"l2").title isEqual:@"Press…"] && flagOf(cap(@"l2"), @"stays") &&
	         !flagOf(cap(@"r2"), @"stays"));
	[self shot:ed.window.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-hold.png"]];
	[tick performClick:nil];
	want(@"and off", ![k stays:@"l2" layout:0] && tick.state == NSControlStateValueOff);
	mouse(NSEventTypeLeftMouseDown, 787, 251);
	NSEvent *up2 = roll(0, 1, NO, 0, 0, ed.window), *down2 = roll(0, -1, NO, 0, 0, ed.window);
	for (int i = 0; i < 4; i++) ate = give(up2);
	BOOL shines = flagOf(cap(@"o"), @"lit");
	spin(.35);
	want([NSString stringWithFormat:@"scrolling is an answer too (\"%@\"), then it lights up", cap(@"o").title],
	     ate && [k code:@"o" slot:0 layout:0] == WHEEL_CODE && [cap(@"o").title hasPrefix:@"Scroll ↑"] && shines &&
	         !flagOf(cap(@"o"), @"lit"));
	mouse(NSEventTypeLeftMouseDown, 470, 300);
	want(@"a click past the buttons ends it, Set All Keys is there again", ![[ed valueForKey:@"_start"] isHidden] && slot(0).hidden);
	spin(.1);
	push(@"start:");
	for (int i = 0; i < 5; i++) give(down2);
	want(@"in a row one movement answers one button", [k code:@"lu" slot:0 layout:0] == WHEEL_CODE + 1 && waits(@"ll"));
	for (int i = 0; i < 40; i++) give(roll(1, 10, YES, i ? 2 : 1, 0, ed.window));
	want(@"so does a swipe with two fingers", [k code:@"ll" slot:0 layout:0] == WHEEL_CODE && waits(@"ld"));
	NSEvent * (^mod)(int, NSUInteger) = ^(int c, NSUInteger fl) {
		return [NSEvent keyEventWithType:NSEventTypeFlagsChanged
		                        location:NSZeroPoint
		                   modifierFlags:fl
		                       timestamp:0
		                    windowNumber:ed.window.windowNumber
		                         context:nil
		                      characters:@""
		     charactersIgnoringModifiers:@""
		                       isARepeat:NO
		                         keyCode:c];
	};
	give(mod(57, NSEventModifierFlagCapsLock));
	want(asks(), [asks() hasPrefix:@"Caps Lock can't"] && waits(@"ld"));
	give(mod(55, NSEventModifierFlagCommand));
	give(mod(56, NSEventModifierFlagCommand | NSEventModifierFlagShift | 0x2));
	give(mod(56, NSEventModifierFlagCommand));
	give(mod(55, 0));
	want(@"⇧⌘ is a shortcut, not a key", waits(@"ld"));
	push(@"stop:");
	push(@"undo:");
	mouse(NSEventTypeLeftMouseDown, 787, 251);
	give(mod(63, NSEventModifierFlagFunction));
	BOOL still = waits(@"o");
	tap(96);
	give(mod(63, 0));
	want(@"Fn with F5 is F5", still && [k code:@"o" slot:0 layout:0] == 96);
	mouse(NSEventTypeLeftMouseDown, 787, 251);
	give(mod(63, NSEventModifierFlagFunction));
	give(mod(63, 0));
	want(@"Fn alone is Fn", [k code:@"o" slot:0 layout:0] == 63 && [cap(@"o").title hasPrefix:@"Fn"]);
	mouse(NSEventTypeLeftMouseDown, 787, 251);
	give(side(YES, ed.window));
	want(@"and a side button is taken too", [k code:@"o" slot:0 layout:0] == 1003 && [cap(@"o").title hasPrefix:@"Mouse 4"]);
	give(side(NO, ed.window));
	[k reset:0];
	// keys as a file
	[k choose:@"gta6"];
	[k set:32 action:@"lu" slot:0 layout:0];
	[k set:-1 action:@"ld" slot:0 layout:1];
	k.speed = 1.7;
	k.trackSpeed = 2.4;
	k.quick = YES;
	k.aimSpeed = .6;
	k.upSpeed = 1.5;
	[k stay:YES action:@"l2" layout:0];
	[k stay:YES action:@"o" layout:1];
	NSData *file1 = [k file];
	NSDictionary *inside = [NSJSONSerialization JSONObjectWithData:file1 options:0 error:nil], *foot = [k keysOf:0], *drive = [k keysOf:1];
	want([@"the file holds only: "
	         stringByAppendingString:[[inside.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "]],
	     [[NSSet setWithArray:inside.allKeys] isEqual:[NSSet setWithArray:@[
		                                          @"consoleshift-keys", @"name", @"game", @"layouts", @"speed", @"dead", @"invert",
		                                          @"quick", @"trackspeed", @"trackdead", @"aimspeed", @"upspeed", @"stay"
	                                          ]]]);
	k.speed = k.trackSpeed = k.aimSpeed = k.upSpeed = 1;
	k.quick = NO;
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
	         k.speed == 1.7 && k.trackSpeed == 2.4 && k.quick && k.aimSpeed == .6 && k.upSpeed == 1.5 && [k stays:@"l2" layout:0] &&
	         ![k stays:@"l2" layout:1] && [k stays:@"o" layout:1] && ![k stays:@"o" layout:0]);
	NSString *added = k.profile;
	[k choose:@"gta6"];
	want(@"the ready-made profile is untouched",
	     [k code:@"lu" slot:0 layout:0] == 13 && k.speed == 1 && !k.quick && k.aimSpeed == 1 && ![k stays:@"l2" layout:0]);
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
	                     @"\"aimspeed\": -1, \"upspeed\": \"x\", \"stay\": [[\"fly\", 3, \"layout\", \"l2\"], 7], "
	                     @"\"extra\": {}, \"layouts\": [{\"lu\": [13, 13, 14], \"ld\": [13, 99999], \"ll\": [-7, 500], \"fly\": [3]}]}",
	                     lng];
	got = [k read:[odd dataUsingEncoding:NSUTF8StringEncoding] problem:&why];
	if (got) [k take:got];
	want([NSString stringWithFormat:@"odd values are tamed: speed %.1f, smallest move %.2f, name of %lu", k.speed, k.dead,
	                                [k nameOf:k.profile].length],
	     got && k.speed == 10 && k.dead == 0 && k.trackSpeed == 10 && k.trackDead == 0 && // a file without them takes after the mouse
	         [k nameOf:k.profile].length <= 60 && [[k nameOf:k.profile] hasPrefix:@"Long name"] && [k code:@"lu" slot:0 layout:0] == 13 &&
	         [k code:@"lu" slot:1 layout:0] == -1 && [k code:@"ld" slot:0 layout:0] == -1 && [k code:@"ll" slot:0 layout:0] == -1 &&
	         [k code:@"r2" slot:0 layout:1] == 13);
	want(@"and so are the newer ones",
	     k.aimSpeed == .2 && k.upSpeed == 1 && [k stays:@"l2" layout:0] && ![k stays:@"layout" layout:0] && ![k stays:@"l2" layout:1]);
	[k remove];
	NSMutableDictionary *old13 = [inside mutableCopy]; // from version 0.13
	[old13 removeObjectsForKeys:@[ @"aimspeed", @"upspeed", @"stay" ]];
	got = [k read:[NSJSONSerialization dataWithJSONObject:old13 options:0 error:nil] problem:&why];
	if (got) [k take:got];
	BOOL plain = got && same(foot, 0) && k.speed == 1.7 && k.aimSpeed == 1 && k.upSpeed == 1 && ![k stays:@"l2" layout:0];
	NSString *first13 = k.profile;
	[k take:[[Keys new] read:[NSJSONSerialization dataWithJSONObject:old13 options:0 error:nil] problem:&why]];
	want(@"a file of version 0.13 works as it did, and twice is one profile", plain && [k.profile isEqual:first13]);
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
	__block NSString *yes = @"Add";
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
			if ([x.title isEqual:first ? (b.count > 1 ? yes : x.title) : @"Cancel"]) {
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
	double right = -1e9; // how far the row above the drawing goes, from the right edge
	for (NSString *p in k.profiles) {
		[k choose:p];
		for (int l = 0; l < (int)k.layouts.count; l++) {
			k.layout = l;
			[ed sync];
			if (overlaps().length) [tight appendFormat:@"%@: %@", k.title, overlaps()];
			NSView *seg = [ed valueForKey:@"_seg"], *all = ed.window.contentView;
			[all layoutSubtreeIfNeeded];
			right = MAX(right, NSMaxX([seg convertRect:seg.bounds toView:all]) - NSMaxX(all.bounds));
		}
	}
	want([@"every ready-made profile fits the picture " stringByAppendingString:tight], !tight.length);
	[self.win.contentView layoutSubtreeIfNeeded];
	NSView *row = self.homeGame.superview, *card = row.superview;
	double over = NSMaxX([row convertRect:row.bounds toView:card]) - NSMaxX(card.bounds);
	want([NSString
	         stringWithFormat:@"the longest names fit: %.0f points left in the settings window, %.0f on the first screen, list %.0f wide",
	                          -right, -over, NSWidth(self.homeGame.frame)],
	     right <= -12 && over <= 0 && NSWidth(self.homeGame.frame) >= self.homeGame.fittingSize.width - 1);
	[k choose:@"nomouse"];
	[ed sync];
	want(@"no switch where there is one layout", [[ed valueForKey:@"_seg"] isHidden] && cap(@"layout").hidden);
	// experiments in many places, then everything as on the first start
	id late = [ud objectForKey:@"delay"];
	NSDictionary * (^whole)(Keys *) = ^(Keys *x) { // all ready-made profiles, as they would go into files, and the key for talking
		NSMutableDictionary *d = [NSMutableDictionary new];
		for (int i = 0; i < GAME_COUNT; i++) {
			[x choose:@(GAMES[i].id)];
			d[x.profile] = x.file;
		}
		[x choose:@"gta5"];
		d[@"talk"] = @[ @(x.talkKey), @([x stays:@"mic" layout:0]) ];
		return d;
	};
	BOOL (^inStore)(NSString *) = ^(NSString *n) {
		return (BOOL)([ud persistentDomainForName:NSBundle.mainBundle.bundleIdentifier][n] != nil);
	};
	[k choose:@"nomouse"];
	[k set:40 action:@"cross" slot:0 layout:0];
	k.invert = k.quick = YES;
	[k choose:@"gta5"];
	[k set:45 action:@"mic" slot:0 layout:0];
	for (NSString *a in @[ @"mic", @"l2" ]) [k stay:YES action:a layout:0];
	k.speed = 3;
	k.trackDead = .5;
	k.aimSpeed = k.upSpeed = .5;
	[k add:@"Trial"];
	[k set:41 action:@"r2" slot:1 layout:1];
	for (NSString *n in @[ @"carkeys", @"typing" ]) [ud setBool:NO forKey:n];
	[ud setDouble:2 forKey:@"mouseSpeed"];
	[ud setDouble:.33 forKey:@"delay"];
	NSDictionary *tried = [ud dictionaryForKey:@"profiles"];
	void (^press)(void) = ^{
		for (NSView *v in ((NSView *)[ed valueForKey:@"_mac"]).superview.subviews)
			if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title isEqual:@"Reset Everything…"]) [(NSButton *)v performClick:nil];
	};
	yes = @"Reset Everything";
	press();
	NSString *warned = sheet(NO);
	want([@"it asks first: " stringByAppendingString:warned],
	     [warned containsString:@"all games?"] && [warned containsString:@"“Trial” will be deleted"]);
	want(@"Cancel: everything stays", [tried isEqual:[ud dictionaryForKey:@"profiles"]] && k.speed == 3 && k.talkKey == 45 &&
	                                      [[k nameOf:k.profile] isEqual:@"Trial"] && ![ud boolForKey:@"carkeys"]);
	press();
	sheet(YES);
	want([NSString stringWithFormat:@"%@, still %@", note(), k.title],
	     [note() hasPrefix:@"All games"] && [k.profile isEqual:@"gta5"] && (int)k.profiles.count == GAME_COUNT);
	BOOL gone = ![ud dictionaryForKey:@"profiles"].count && [ud boolForKey:@"carkeys"] && [self canType];
	for (NSString *n in @[ @"talk", @"talkstays", @"mouseSpeed", @"carkeys", @"typing" ]) gone &= !inStore(n);
	want(@"nothing of it is saved any more, and the delay is not touched", gone && [ud doubleForKey:@"delay"] == .33);
	want(@"all games are as in an app that starts for the first time", [whole(k) isEqual:whole([Keys new])] && k.talkKey == -1);
	[ud setObject:late forKey:@"delay"];
	[k choose:@"gta6"];
	[ed.window close];
	self.keysEditor = nil;
	k.speed = k.trackSpeed = SPEED;
	[k notice:tv];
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
	void (^command)(NSString *, int, BOOL) = ^(NSString *n, int c, BOOL rep) {
		[NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown
		                                        location:NSZeroPoint
		                                   modifierFlags:NSEventModifierFlagCommand
		                                       timestamp:0
		                                    windowNumber:self.win.windowNumber
		                                         context:nil
		                                      characters:n
		                     charactersIgnoringModifiers:n
		                                       isARepeat:rep
		                                         keyCode:c]
		         atStart:NO];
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
				if (i == 174) command(@"-", 27, NO);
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
				if (i == 340) {
					[self alone:YES];
					[self grabMouse];
					atomic_store(&gRunning, true); // as if a session was on
					atomic_store(&gWant, true);
					command(@"q", 12, NO);
				}
				if (i == 345) command(@"q", 12, YES);
				if (i == 370) {
					want([NSString
					         stringWithFormat:@"⌘Q in a game only asks the first time, however long it is held (\"%@\", mouse in game %d, "
					                          @"in front %d)",
					                          self.badgeText.stringValue, self->_locked, NSApp.active],
					     [self.badgeText.stringValue isEqual:@"Press ⌘Q again to quit"] && self->_locked && !atomic_load(&gStopping));
					command(@"l", 37, NO);
				}
				if (i == 400) {
					want(@"so does ⌘L", [self.badgeText.stringValue hasPrefix:@"Press ⌘L again"] && atomic_load(&gWant));
					command(@"l", 37, NO);
				}
				if (i == 430) {
					want(@"the second time it is done", !atomic_load(&gWant));
					atomic_store(&gRunning, false);
					[self alone:NO];
				}
				if (i == 545) want(@"the tip is there for a few seconds", !self.hint.hidden);
				if (i == 635) want(@"and goes by itself, the delay stays", self.hint.hidden && fabs(self.player.delay - 1) < .001);
				if (i == 640) {
					[self showHome:nil];
					now("back to accounts");
					want(@"with two accounts the first screen tells which one to choose", !self.homeNote.hidden);
					[self shot:self.win.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-home.png"]];
					printf("keys done\n");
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
	// a DualSense goes away and comes back in the middle of a game
	FakePad *one = [FakePad make], *two = [FakePad make];
	BOOL (^has)(FakePad *, int, int, float) = ^(FakePad *x, int l, int r, float blue) { // blue below zero: the light was left alone
		usleep(50000);
		printf("     triggers %d %d, light %s\n", x.sense.l.told, x.sense.r.told, x.lamp.color.description.UTF8String ?: "-");
		return (BOOL)(x.sense.l.told == l && x.sense.r.told == r && (blue < 0 ? !x.lamp.color : fabsf(x.lamp.color.blue - blue) < .01));
	};
	ChiakiEvent aim = fx(0x21, 0x3ff, 0x25, 0x24), led = {.type = CHIAKI_EVENT_LED_COLOR, .led_state = {0, 0, 128}};
	void (^change)(BOOL) = pad.onChange;
	pad.onChange = nil; // or the app says whether its window is in front, and that sets the triggers anew
	pad.front = YES;
	[pad beginSession];
	[pad attach:one];
	want(@"a DualSense before the game set anything", pad.isDualSense && has(one, 0, 0, -1));
	[pad event:&aim];
	[pad event:&led];
	want(@"it gets the triggers and the light", has(one, 1, 2, .5));
	[pad detach:one];
	want(@"it leaves with free triggers", has(one, 0, 0, .5));
	[pad attach:two];
	want(@"it comes back: the same triggers and light at once", has(two, 1, 2, .5));
	[pad detach:two];
	pad.feedback = NO;
	[pad attach:one];
	want(@"back with vibration and triggers switched off: free triggers", has(one, 0, 0, .5));
	pad.feedback = YES;
	[pad detach:one];
	[pad endSession];
	two.lamp.color = nil;
	[pad attach:two];
	want(@"after the session nothing is left of the game", has(two, 0, 0, -1));
	[pad detach:two];
	pad.onChange = change;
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
				if (i == 520) {
					[pad detach:c];
					atomic_store(&gLive, true); // as in a session that began without a DualSense
					[pad attach:one];
					atomic_store(&gLive, false);
					want([@"a DualSense in the middle of a session: " stringByAppendingString:self.badgeText.stringValue],
					     [self.badgeText.stringValue hasSuffix:@"reconnect to feel the triggers"]);
				}
				if (i == 540) {
					[self shot:self.win.contentView to:name(@"-late.png")];
					[pad detach:one];
					[pad attach:c];
				}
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
static int gHeard, gFirst; // samples, and the first loud one of them, -1 if there is none
static double gTone[2], gLoud[2];
extern double gIdle; // App+Mic.m
static void onWhistle(int16_t *pcm, size_t n, void *user) {
	static int16_t all[2][48000];
	if (!n) {
		gHeard = 0;
		gFirst = -1;
		return;
	}
	for (size_t i = 0; i < n && gHeard < 48000; i++, gHeard++) {
		for (int c = 0; c < 2; c++) all[c][gHeard] = pcm[i * 2 + c];
		if (gFirst < 0 && abs(pcm[i * 2]) > 2000) gFirst = gHeard;
	}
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
		// a key that is held: from the key itself to what the PS5 hears
		NSString * (^sign)(void) = ^{ return self.badge.hidden ? @"" : self.badgeText.stringValue; };
		main(^{
			[self toggleMic:nil];
			orders();
			receive(&wrong);
			self->_noLock = self->_kb = YES;
			[self alone:YES];
			[self grabMouse];
			[self.keys set:45 action:@"mic" slot:0 layout:0];
			self->_toastEnd = 0;
			[self showRec];
			want(@"a key for talking is chosen, but nobody is heard before it is pressed",
			     self->_locked && !sign().length && !orders().length);
			[self.keys press:45 down:YES];
			want(@"the key is down: the app says that it takes a moment", [sign() isEqual:@"Starting the microphone…"]);
		});
		usleep(200000);
		main(^{ want(@"then the PS5 is told to listen", [sign() isEqual:@"Microphone on"] && [orders() isEqual:@"36:00010059"]); });
		whistle(700, 0.5);
		main(^{
			n = receive(&wrong);
			printf("     %d packets, tone %.0f Hz, loudness %.0f, the first word after %.0f ms\n", n, gTone[0], gLoud[0], gFirst / 48.0);
			want(@"while it is down the voice goes out", n >= 48 && fabs(gTone[0] - 700) < 8 && gLoud[0] > 5000);
			[self.keys press:45 down:NO];
			want(@"the key is up: the sign is gone", !sign().length);
		});
		whistle(700, 0.1);
		main(^{
			receive(&wrong);
			want(@"the end of the last word still goes out", gFirst >= 0);
		});
		usleep(200000);
		whistle(700, 0.05); // the last 10 ms of the voice get quieter
		receive(&wrong);
		whistle(700, 0.5);
		main(^{
			n = receive(&wrong);
			want([NSString stringWithFormat:@"then only silence, %d packets, loudest sample at %d", n, gFirst],
			     n >= 48 && gFirst < 0 && gLoud[0] < 5 && !orders().length);
			[self.keys press:45 down:YES];
			want(@"the next press opens nothing", [sign() isEqual:@"Microphone on"]);
		});
		whistle(700, 0.5);
		main(^{
			n = receive(&wrong);
			want([NSString stringWithFormat:@"and the first word is there from %.0f ms on", gFirst / 48.0],
			     gFirst >= 0 && gFirst < 960 && gLoud[0] > 5000 && !orders().length);
			[self toast:@"Something else"];
			[self.keys press:45 down:NO];
			want(@"a message of the app is not lost", [sign() isEqual:@"Something else"]);
		});
		usleep(60000); // the shortest pause between two presses
		main(^{ [self.keys press:45 down:YES]; });
		usleep(60000);
		main(^{
			want(@"but the key comes first", [sign() isEqual:@"Microphone on"]);
			[self freeMouse];
			want(@"the mouse is free: closed at once, although the key is down", [orders() isEqual:@"36:00010159"] && !sign().length);
		});
		whistle(700, 0.2);
		main(^{
			want(@"and nothing goes out", !receive(&wrong));
			[self grabMouse];
			[self.keys press:45 down:YES];
		});
		usleep(200000);
		main(^{
			orders();
			[self toggleMic:nil];
			[self.keys press:45 down:NO];
			want(@"⌘T while the key is down: on for good, without opening it again", self.talking && !orders().length);
		});
		usleep(300000);
		whistle(700, 0.4);
		main(^{
			receive(&wrong);
			want(@"and heard without the key", gLoud[0] > 5000);
			[self.keys press:45 down:YES];
			[self.keys press:45 down:NO];
		});
		usleep(300000);
		main(^{
			[self freeMouse];
			want(@"then neither the key nor the free mouse ends it", self.talking && !orders().length);
			[self toggleMic:nil];
			orders();
			gIdle = 0.5;
			[self grabMouse];
			[self.keys press:45 down:YES];
		});
		usleep(200000);
		main(^{ [self.keys press:45 down:NO]; });
		usleep(700000);
		main(^{
			want(@"nobody talks for a while: it closes", [orders() isEqual:@"36:00010059 36:00010159"]);
			self.mic.pretend = @"No microphone is connected";
			[self.keys press:45 down:YES];
		});
		usleep(200000);
		main(^{
			want(@"no microphone: the app says so", [sign() isEqual:@"No microphone is connected"] && !orders().length);
			self.mic.pretend = @"";
			[self.keys press:45 down:NO];
			self->_micMay = AVAuthorizationStatusDenied;
		});
		usleep(60000);
		main(^{ [self.keys press:45 down:YES]; });
		usleep(60000);
		main(^{
			want(@"not allowed: the mouse is free and the app says where to change it", !self->_locked && self.win.attachedSheet);
			if (self.win.attachedSheet) [self.win endSheet:self.win.attachedSheet returnCode:NSAlertSecondButtonReturn];
			self->_micMay = AVAuthorizationStatusAuthorized;
			self->_kb = NO;
			[self alone:NO];
			[self toggleMic:nil];
		});
		usleep(500000);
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

// Another speaker in the middle of the sound, and another microphone. The devices exist only inside this program, and only silence is
// played.
static AudioObjectID fakeOf(NSString *uid, NSString *name, NSArray<NSString *> *parts) {
	NSMutableDictionary *d =
	    [@{@kAudioAggregateDeviceUIDKey : uid,
		   @kAudioAggregateDeviceNameKey : name,
		   @kAudioAggregateDeviceIsPrivateKey : @1} mutableCopy];
	if (parts.count) {
		NSMutableArray *l = [NSMutableArray new];
		for (NSString *p in parts) [l addObject:@{@kAudioSubDeviceUIDKey : p}];
		d[@kAudioAggregateDeviceSubDeviceListKey] = l;
		d[@kAudioAggregateDeviceMainSubDeviceKey] = parts[0];
	}
	AudioObjectID a = 0;
	return AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)d, &a) ? 0 : a;
}
static AudioObjectID fake(NSString *uid, NSString *name, NSString *over) { return fakeOf(uid, name, over ? @[ over ] : @[]); }

- (void)devicetest {
	NSString *speaker = [NSString stringWithFormat:@"local.consoleshift.speaker.%d", getpid()],
	         *dumb = [speaker stringByAppendingString:@".dumb"], *ear = [NSString stringWithFormat:@"local.consoleshift.ear.%d", getpid()],
	         *usual = nil;
	for (Device *d in soundDevices(NO))
		if (d.number == usualDevice(NO)) usual = d.uid;
	self.mic.pretend = @"";
	_micMay = AVAuthorizationStatusAuthorized;
	self.player.delay = 1.5;
	[self setVolume:0 muted:YES];
	[self.player reset];
	[self.player setChannels:2 rate:48000];
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	NSArray<NSString *> * (^way)(void) = ^{ // which device, how much waits, how often anew, how far off
		NSArray *a = [self.player.soundWay componentsSeparatedByString:@" "];
		NSUInteger n = a.count - 3; // the name macOS has for a device can have spaces too
		return [@[ [[a subarrayWithRange:NSMakeRange(0, n)] componentsJoinedByString:@" "] ]
		    arrayByAddingObjectsFromArray:[a subarrayWithRange:NSMakeRange(n, 3)]];
	};
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s | %s, microphone %s, \"%s\"\n", ok ? "ok  " : "FAIL", n.UTF8String,
		       [self.player.soundWay stringByReplacingOccurrencesOfString:speaker withString:@"test"].UTF8String, self.mic.way.UTF8String,
		       self.badge.hidden ? "" : self.badgeText.stringValue.UTF8String);
		fflush(stdout);
	};
	__block double off = 0; // the most that the clock was wrong
	void (^look)(double) = ^(double sec) {
		off = 0;
		for (double end = CACurrentMediaTime() + sec; CACurrentMediaTime() < end; usleep(5000)) {
			double o = way()[3].doubleValue;
			if (fabs(o) > fabs(off)) off = o;
		}
	};
	NSMenuItem * (^row)(NSMenu *, NSString *) = ^(NSMenu *m, NSString *t) { return [m itemWithTitle:t]; };
	void (^pick)(NSMenu *, NSString *) = ^(NSMenu *m, NSString *t) {
		NSInteger i = [m indexOfItemWithTitle:t];
		if (i < 0) return (void)printf("FAIL no \"%s\" in the menu\n", t.UTF8String);
		[m performActionForItemAtIndex:i];
	};
	[NSThread detachNewThreadWithBlock:^{ // silence, ten milliseconds at a time
		static const int16_t none[960];
		double t0 = CACurrentMediaTime();
		for (int i = 0;; i++) {
			double w = t0 + i * 0.01 - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[self.player pushPCM:none samples:480];
			self.player.lastVideo = CACurrentMediaTime();
		}
	}];
	[NSThread detachNewThreadWithBlock:^{
		__block AudioObjectID a = 0, b = 0, c = 0;
		NSMenu *out = self.speakerMenu, *in = self.earMenu;
		usleep(1700000);
		look(0.3);
		main(^{
			want(@"at first the sound goes where macOS sends it", [way()[0] isEqual:@"-"] && way()[1].intValue > 140 && fabs(off) < 4);
			want(@"the menu says where that is", row(out, @"System Setting").state && row(out, @"System Setting").subtitle.length &&
			                                         out.numberOfItems > 2 && row(in, @"System Setting").state);
			a = fake(speaker, @"Test Headphones", usual);
		});
		if (!usual || !a) {
			printf("FAIL this Mac has no sound output to test with\n");
			exit(0);
		}
		usleep(500000);
		main(^{
			want(@"headphones are connected: they are in the menu, nothing else changes",
			     row(out, @"Test Headphones") && !row(out, @"Test Headphones").state && !row(in, @"Test Headphones") &&
			         [way()[0] isEqual:@"-"]);
			pick(out, @"Test Headphones");
		});
		look(1);
		main(^{
			want([NSString stringWithFormat:@"chosen: the sound goes there, the clock was wrong by %.1f ms at most", off],
			     [way()[0] isEqual:speaker] && way()[2].intValue >= 1 && way()[1].intValue > 140 && fabs(off) < 5 &&
			         row(out, @"Test Headphones").state && !row(out, @"System Setting").state);
			AudioHardwareDestroyAggregateDevice(a);
		});
		look(1);
		main(^{
			NSMenuItem *i = row(out, @"Test Headphones");
			want([NSString stringWithFormat:@"taken away: back to the one of macOS, %.1f ms", off],
			     [way()[0] isEqual:usual] && way()[1].intValue > 140 && fabs(off) < 5 && [self.badgeText.stringValue hasPrefix:@"Sound: "]);
			want([@"the choice stays: " stringByAppendingString:i.subtitle ?: @"-"],
			     i.state && !i.action && [i.subtitle hasPrefix:@"Not connected"]);
			a = fake(speaker, @"Test Headphones", usual);
		});
		look(1);
		main(^{
			want(@"connected again: the sound goes there by itself",
			     [way()[0] isEqual:speaker] && fabs(off) < 5 && [self.badgeText.stringValue isEqual:@"Sound: Test Headphones"]);
			[self setVolume:0.4 muted:NO];
			[self setVolume:0 muted:YES];
			[self.player playOn:@"nobody"]; // as if the headphones could not play
		});
		look(4);
		double stood = off;
		look(0.5);
		main(^{
			want([NSString stringWithFormat:@"they fail: back to the one of macOS, %.1f ms, then %.1f ms", stood, off],
			     [way()[0] isEqual:@"-"] && fabs(off) < 5 && way()[1].intValue > 140 && [self.player.soundState isEqual:@"0.00 muted"] &&
			         [row(out, @"Test Headphones").subtitle hasPrefix:@"Doesn't play"]);
			b = fake(dumb, @"Other Headphones", usual);
		});
		look(1);
		main(^{
			want(@"the next change of devices gives them another chance", [way()[0] isEqual:speaker] && fabs(off) < 5);
			AudioHardwareDestroyAggregateDevice(b);
			pick(out, @"System Setting");
			want(@"System Setting", [way()[0] isEqual:usual] && row(out, @"System Setting").state &&
			                            ![NSUserDefaults.standardUserDefaults objectForKey:@"output"]);
			gUsual[0] = a;
			[self devicesChanged];
			want(@"other speakers are chosen in System Settings: the sound follows", [way()[0] isEqual:speaker]);
			gUsual[0] = 0;
			[self devicesChanged];
			want(@"and back", [way()[0] isEqual:usual]);
			gInPad = gUsual[0] = a;
			[self devicesChanged];
			want([@"macOS moves the sound into a controller: the game plays on, "
			         stringByAppendingString:row(out, @"System Setting").subtitle],
			     [way()[0] isEqual:usual] && [row(out, @"System Setting").subtitle hasSuffix:@", not the controller"]);
			pick(out, @"Test Headphones");
			want(@"the user chooses the controller: the sound goes there", [way()[0] isEqual:speaker]);
			pick(out, @"System Setting");
			gInPad = gUsual[0] = 0;
			[self devicesChanged];
			want(@"without the controller", [way()[0] isEqual:usual]);
			// the microphone, and the speakers whose sound is taken out of the voice
			c = fake(ear, @"Test Microphone", nil);
			[self toggleMic:nil];
		});
		usleep(500000);
		__block int opened;
		main(^{
			NSArray<NSString *> *w = [self.mic.way componentsSeparatedByString:@" "];
			opened = w[2].intValue;
			want(@"the microphone of macOS", self.talking && w[0].intValue == usualDevice(YES) && w[1].intValue == usualDevice(NO));
			pick(in, @"Test Microphone");
			w = [self.mic.way componentsSeparatedByString:@" "];
			want(@"another one is opened at once", w[0].intValue == c && w[1].intValue == usualDevice(NO) && w[2].intValue == opened + 1);
			pick(out, @"Test Headphones");
			w = [self.mic.way componentsSeparatedByString:@" "];
			want(@"it listens to the speakers the game plays on", w[0].intValue == c && w[1].intValue == a && w[2].intValue == opened + 2);
			AudioHardwareDestroyAggregateDevice(c);
			AudioHardwareDestroyAggregateDevice(a);
		});
		usleep(700000);
		main(^{
			NSArray<NSString *> *w = [self.mic.way componentsSeparatedByString:@" "];
			want(@"both are gone: back to those of macOS", self.talking && w[0].intValue == usualDevice(YES) &&
			                                                   w[1].intValue == usualDevice(NO) &&
			                                                   [self.badgeText.stringValue containsString:@"Microphone: "]);
			printf("devices done\n");
			exit(0);
		});
	}];
}

// The PS5 taps the left handle ten times a second for ten seconds, and the signal comes over a network. How many of the taps are felt
// within 5 ms of their moment. Everything is calculated, no time passes.
typedef struct {
	double pause, late, delay; // the PS5 waits before it sends the piece; the network holds it up; the delay of the picture
} Way;
static int tapsBy(int block, double rate, double ahead, Way (^way)(int i)) { // the device asks for so many pairs, so much ahead
	Feel *f = calloc(1, sizeof *f);
	feelClear(f);
	f->loud = 1;
	static float l[512], r[512];
	static double due[100];
	BOOL felt[100] = {0}, up = NO;
	double sent = 1000.123, came = 0, dev = sent;
	int hit = 0;
	for (int i = 0; i < 1040; i++) { // a little longer, the last ones are still on their way
		Way w = way(i);
		sent += 0.01 + w.pause;
		came = MAX(came + 0.00005, sent + w.late);
		for (; dev < came; dev += block / rate) {
			feelTake(f, l, r, 1, block, dev + ahead, rate);
			for (int k = 0; k < block; k++) {
				BOOL now = l[k] > 0.3;
				double t = dev + ahead + k / rate;
				for (int n = 0; now && !up && n < 100 && n * 10 < i; n++)
					if (!felt[n] && fabs(t - due[n]) < 0.005) hit += felt[n] = YES;
				up = now;
			}
		}
		int16_t p[60] = {0};
		if (i % 10 == 0 && i < 1000) {
			due[i / 10] = sent + w.delay + 8.5 / 3000;
			for (int k = 8; k < 13; k++) p[k * 2] = 20000 * (3 - abs(k - 10)) / 3;
		}
		feelAdd(f, p, 30, came, w.delay);
	}
	free(f);
	return hit;
}
static int taps(Way (^way)(int i)) { return tapsBy(512, 48000, 0.012, way); }

// As if the game window was in front all the time: no other window takes the controller away
- (void)keepPad {
	for (NSNotificationName n in @[ NSApplicationDidBecomeActiveNotification, NSApplicationDidResignActiveNotification ])
		[NSNotificationCenter.defaultCenter removeObserver:self name:n object:nil];
	self.pad.onChange = nil;
	self.pad.front = YES;
}

// The vibration of a DualSense on a cable. The controller is made up: its sound device exists only inside this program and plays far too
// quietly to be heard, and a block takes its messages.
- (void)cabletest {
	[self keepPad];
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	// 1. the message, byte by byte
	Say say = {.left = {0x21, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10}, .right = {0x25, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20}, .light = {1, 2, 3}};
	uint8_t b[48];
	sayBytes(b, &say, YES, NO);
	want(@"message: the triggers as the PS5 sent them, the handles follow the sound",
	     b[0] == 2 && b[1] == 0x0c && b[2] == 0x40 && !memcmp(b + 11, say.right, 11) && !memcmp(b + 22, say.left, 11) && !b[39]);
	say.lit = YES;
	say.weaker = 0x62;
	sayBytes(b, &say, YES, NO);
	want(@"message: light and strength", b[2] == 0x44 && b[37] == 0x62 && b[45] == 1 && b[46] == 2 && b[47] == 3);
	say.rumble[0] = 200;
	say.rumble[1] = 100;
	sayBytes(b, &say, NO, NO);
	want(@"message: plain rumble, the triggers and the light stay as they are",
	     b[1] == 2 && b[2] == 0x40 && b[39] == 4 && b[3] == 100 && b[4] == 200 && !b[11] && !b[22] && !b[47]);
	sayBytes(b, &say, NO, YES);
	want(@"message: plain rumble for old firmware", b[1] == 3 && !b[39] && b[3] == 50 && b[4] == 100);

	// 2. the signal on its way
	int n = taps(^(int i) { return (Way){0, 0.002, 0.05}; });
	want([NSString stringWithFormat:@"even network, delay 0.05: %d of 100 taps in time", n], n == 100);
	n = taps(^(int i) { return (Way){0, i * 7919 % 13 * 0.0015, 0.05}; });
	want([NSString stringWithFormat:@"pieces up to 18 ms late, delay 0.05: %d", n], n == 100);
	n = taps(^(int i) { return (Way){0, i % 52 > 43 ? (52 - i % 52) * 0.01 : 0.002, 0.15}; });
	want([NSString stringWithFormat:@"the pauses of AirDrop, delay 0.15: %d", n], n == 100);
	n = taps(^(int i) { return (Way){i % 100 == 55 ? 0.06 : 0, 0.002, 0.15}; });
	want([NSString stringWithFormat:@"the PS5 pauses for 60 ms every second: %d", n], n == 100);
	n = taps(^(int i) { return (Way){0, 0.002, i < 300 ? 0.05 : i < 600 ? 0.3 : 0.1}; });
	want([NSString stringWithFormat:@"the delay changes twice: %d", n], n >= 95);

	// 3. the whole way
	NSString *own = uidOfDevice(usualDevice(NO)), *uid = [NSString stringWithFormat:@"local.consoleshift.speaker.%d.pad", getpid()];
	for (Device *d in soundDevices(NO))
		if ([kindOfDevice(d.number) isEqual:@"built-in"]) own = d.uid;
	if (!own) {
		printf("FAIL this Mac has no sound output to test with\n");
		exit(0);
	}
	Gamepad *pad = self.pad;
	FakePad *one = [FakePad make];
	one.motors = [FakeMotors new];
	one.motors.left = [FakeMotor new];
	one.motors.right = [FakeMotor new];
	one.power = [FakePower new];
	one.power.batteryState = GCDeviceBatteryStateCharging;
	gSenses = 1;
	self.home.hidden = YES;
	self.player.delay = 0.1;
	self.player.lastVideo = CACurrentMediaTime();
	NSMutableArray<NSData *> *told = [NSMutableArray new];
	__block IOReturn answer = 0;
	gPadHears = ^IOReturn(NSData *d) {
		@synchronized(told) {
			[told addObject:d];
		}
		return answer;
	};
	int (^count)(void) = ^{
		@synchronized(told) {
			return (int)told.count;
		}
	};
	int (^at)(int) = ^(int i) { // one byte of the last message
		@synchronized(told) {
			return told.count ? ((const uint8_t *)told.lastObject.bytes)[i] : -1;
		}
	};
	BOOL (^soon)(BOOL (^)(void)) = ^(BOOL (^ok)(void)) {
		for (int i = 0; i < 600; i++, usleep(5000))
			if (ok()) return YES;
		return NO;
	};
	void (^main)(void (^)(void)) = ^(void (^x)(void)) { dispatch_sync(dispatch_get_main_queue(), x); };
	void (^plug)(int) = ^(int parts) {
		main(^{
			answer = 0;
			gInPad = fakeOf(uid, @"Test Controller", parts == 2 ? @[ own, own ] : @[ own ]);
		});
	};
	void (^pull)(void) = ^{
		main(^{
			answer = kIOReturnNoDevice;
			AudioHardwareDestroyAggregateDevice(gInPad);
			gInPad = 0;
		});
	};
	__block _Atomic int l = 0, r = 0; // what the PS5 sends to the two handles, below zero: nothing
	__block _Atomic double first = 0; // when it began
	[NSThread detachNewThreadWithBlock:^{
		int was = 0;
		for (double t = CACurrentMediaTime();; t += 0.01) {
			double w = t - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			int left = l, right = r;
			int16_t pcm[60];
			for (int i = 0; i < 30; i++) pcm[i * 2] = left, pcm[i * 2 + 1] = right;
			if (left > 0 && was <= 0) first = t; // its place in the even track, this thread may be a little late
			was = left;
			if (left >= 0) [pad haptics:(void *)pcm size:sizeof pcm];
		}
	}];
	[NSThread detachNewThreadWithBlock:^{
		main(^{ [pad attach:one]; });
		plug(2);
		usleep(400000);
		want(@"before a game the controller on the cable is left to macOS", !pad.cable && !count());
		[pad beginSession];
		want(@"a game begins: the cable is used", soon(^{ return pad.cable; }));
		want(@"free triggers, no plain rumble, no light yet", at(0) == 2 && at(1) == 0x0c && at(2) == 0x40 && at(11) == 5 && at(22) == 5);
		one.sense.l.told = one.sense.r.told = -1;
		ChiakiEvent aim = {.type = CHIAKI_EVENT_TRIGGER_EFFECTS}, led = {.type = CHIAKI_EVENT_LED_COLOR, .led_state = {0, 0, 128}};
		aim.trigger_effects.type_left = 0x21;
		aim.trigger_effects.type_right = 0x25;
		memcpy(aim.trigger_effects.left, (uint8_t[]){0xff, 3, 1, 2, 3, 4, 0, 0, 0, 9}, 10);
		memcpy(aim.trigger_effects.right, (uint8_t[]){0x24, 0, 7, 0, 0, 0, 0, 0, 0, 8}, 10);
		[pad event:&aim];
		[pad event:&led];
		BOOL (^set)(void) = ^{
			return (BOOL)(at(22) == 0x21 && at(23) == 0xff && at(32) == 9 && at(11) == 0x25 && at(12) == 0x24 && at(21) == 8 &&
			              at(47) == 128);
		};
		want(@"triggers and light go over the cable and not through macOS", soon(set) && one.sense.l.told == -1 && !one.lamp.color);
		l = 40;
		r = 20;
		usleep(700000);
		double behind = pad.cableState[7].doubleValue - first;
		usleep(300000);
		NSArray<NSNumber *> *s = pad.cableState;
		want([NSString
		         stringWithFormat:@"the signal: channels %@ %@ %@ %@, asked %@ times, late pieces %@", s[0], s[1], s[2], s[3], s[4], s[5]],
		     !s[0].intValue && !s[1].intValue && s[2].intValue == 40 && s[3].intValue == 20 && s[4].intValue > 20 && !s[5].intValue);
		want([NSString stringWithFormat:@"felt together with the picture: %.1f ms after it came, the delay is 100", behind * 1000],
		     fabs(behind - 0.1) < 0.004);
		int was = count();
		usleep(1700000);
		want(@"the controller hears again and again what it is to do", count() > was && set());

		// what is set on the PS5
		ChiakiEvent hand = {.type = CHIAKI_EVENT_HAPTIC_INTENSITY, .intensity = Weak},
		            trig = {.type = CHIAKI_EVENT_TRIGGER_INTENSITY, .intensity = Medium};
		[pad event:&hand];
		[pad event:&trig];
		want(@"weaker, as set on the PS5", soon(^{ return (BOOL)(at(37) == 0x63); }));
		hand.intensity = trig.intensity = Off;
		[pad event:&hand];
		[pad event:&trig];
		usleep(300000);
		[pad cableState];
		usleep(200000);
		want(@"switched off on the PS5: silence and free triggers", !pad.cableState[2].intValue && at(11) == 5 && at(22) == 5);
		hand.intensity = trig.intensity = Strong;
		[pad event:&hand];
		[pad event:&trig];
		want(@"on again", soon(^{ return (BOOL)(set() && !at(37) && pad.cableState[2].intValue == 40); }));

		// another window
		main(^{ pad.front = NO; });
		usleep(300000);
		[pad cableState];
		was = count();
		usleep(1700000);
		want(@"another window is in front: nothing is felt, nothing is said", !pad.cableState[2].intValue && count() == was && at(22) == 5);
		main(^{ pad.front = YES; });
		want(@"in front again", soon(^{ return (BOOL)(set() && pad.cableState[2].intValue == 40); }));

		// a PS4 game
		l = -1;
		usleep(200000);
		ChiakiEvent rumble = {.type = CHIAKI_EVENT_RUMBLE, .rumble = {.left = 200, .right = 100}};
		double t = CACurrentMediaTime();
		[pad event:&rumble];
		BOOL came = soon(^{ return (BOOL)(at(1) & 2 && at(39) == 4 && at(3) == 100 && at(4) == 200); });
		double took = CACurrentMediaTime() - t;
		want([NSString stringWithFormat:@"plain rumble, %.0f ms after it came", took * 1000], came && took > 0.095 && took < 0.15);
		was = count();
		usleep(1700000);
		want(@"it goes on, the controller would stop by itself", count() > was && at(1) & 2);
		rumble.rumble.left = rumble.rumble.right = 0;
		[pad event:&rumble];
		want(@"and ends", soon(^{ return (BOOL) !(at(1) & 2); }));

		// the cable is pulled out
		pull();
		want(@"pulled out in the middle of a game: triggers and light through macOS again", soon(^{
			     return (BOOL)(!pad.cable && one.sense.l.told == 1 && one.sense.r.told == 2 && fabs(one.lamp.color.blue - .5) < .01);
		     }));
		was = count();
		l = 16384; // nothing plays it now, so it may be strong
		r = 0;
		FakeMotor *m = one.motors.left;
		came = soon(^{ return (BOOL)(m.level > 0.5); });
		behind = m.since - first;
		want([NSString stringWithFormat:@"the motors get its strength: %.2f, %.0f ms after it came", m.level, behind * 1000],
		     came && !one.motors.right.level && fabs(behind - 0.09) < 0.02);
		l = -1;
		want(@"the PS5 stops sending: the motors stop", soon(^{ return (BOOL)!m.level; }));
		want(@"nothing goes to a cable that is not there", count() == was);

		// plugged in again
		l = 40;
		r = 20;
		usleep(100000);
		[pad cableState];
		plug(2);
		want(@"plugged in again: the same triggers and light", soon(^{ return (BOOL)(pad.cable && set()); }) && !m.on);
		want(@"the signal goes on", soon(^{ return (BOOL)(pad.cableState[2].intValue == 40); }));
		main(^{
			want([@"the user is told: " stringByAppendingString:self.badgeText.stringValue],
			     !self.badge.hidden && [self.badgeText.stringValue isEqual:@"Vibration over the cable"] && self.hint.hidden &&
			         [[self feelText] isEqual:@"Over the cable, as the PS5 sends it"]);
		});

		// turned down in macOS
		pull();
		soon(^{ return (BOOL)!pad.cable; });
		main(^{
			want([@"without a cable the menu says: " stringByAppendingString:[self feelText] ?: @"-"],
			     [[self feelText] isEqual:@"Finer in full screen or with a USB cable"]);
			gQuieter = -30;
		});
		plug(2);
		soon(^{ return pad.cable; });
		usleep(200000);
		main(^{
			want([NSString stringWithFormat:@"macOS turns the controller down: \"%@ %@\" [%@] [%@]", self.hintTitle.stringValue,
			                                self.hintText.stringValue, self.hintYes.title, self.hintNo.title],
			     !self.hint.hidden && [self.hintYes.title isEqual:@"Turn Up"] && [[self feelText] hasSuffix:@"is low"]);
			[self.hintYes performClick:nil];
			want(@"one click turns it up", !gQuieter && self.hint.hidden && [self.badgeText.stringValue isEqual:@"Vibration turned up"]);
			gQuieter = -30;
			[self tellQuiet];
			[self.hintNo performClick:nil];
			want(@"the user keeps it: never asked again, other hints still come",
			     gQuieter == -30 && self.hint.hidden && ![self tellQuiet] && !self->_hintMuted);
			gQuieter = 0;
		});

		// two controllers
		main(^{
			gSenses = 2;
			one.power.batteryState = GCDeviceBatteryStateDischarging;
			[pad plugged];
		});
		want(@"another DualSense only charges on the cable: not used", soon(^{ return (BOOL)!pad.cable; }));
		main(^{ one.power.batteryState = GCDeviceBatteryStateCharging; });
		want(@"the player's one is on the cable: used", soon(^{ return pad.cable; }));

		// switched off
		main(^{
			pad.feedback = NO;
			[pad refresh];
		});
		want(@"vibration switched off: the cable is free", soon(^{ return (BOOL)!pad.cable; }) && at(22) == 5);
		main(^{
			pad.feedback = YES;
			[pad refresh];
		});
		want(@"switched on", soon(^{ return (BOOL)(pad.cable && set()); }));

		// the end
		[pad endSession];
		want(@"the game ends: free triggers, the cable is free",
		     soon(^{ return (BOOL)!pad.cable; }) && at(11) == 5 && at(22) == 5 && !(at(1) & 2));
		was = count();
		usleep(1700000);
		want(@"nothing is said after it", count() == was);
		pull();
		plug(1);
		[pad beginSession];
		usleep(700000);
		want(@"a device without channels for the handles: the old way", !pad.cable && count() == was);
		[pad endSession];
		pull();
		printf("cable done\n");
		exit(0);
	}];
}

// The vibration of a DualSense over Bluetooth. The controller is made up, a block takes its messages.
- (void)airtest {
	[self keepPad];
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	// 1. the messages, byte by byte. The checksums were calculated with Python's zlib
	Say say = {.left = {0x21, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10}, .right = {0x25, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20}, .light = {1, 2, 3}};
	say.lit = YES;
	say.weaker = 0x62;
	uint8_t u[48], b[142];
	sayBytes(u, &say, YES, NO);
	airState(b, &say, YES, NO, 5);
	want(@"message: the same as over the cable, in another wrapping",
	     b[0] == 0x31 && b[1] == 0x50 && b[2] == 0x10 && !memcmp(b + 3, u + 1, 47));
	want(@"message: its checksum", !memcmp(b + 74, (uint8_t[]){0x1d, 0x71, 0x97, 0x90}, 4));
	int8_t some[AIR_PAIRS * 2];
	for (int i = 0; i < AIR_PAIRS * 2; i++) some[i] = i * 7 + 3;
	airSignal(b, some, 21, 42);
	want(@"signal: two blocks, the microphone stays off",
	     !memcmp(b, (uint8_t[]){0x32, 0x50, 0x91, 4, 0x66, 32, 32, 42, 0xd2, 64}, 10) && !memcmp(b + 10, some, sizeof some) && !(b[4] & 1));
	want(@"signal: its checksum", !memcmp(b + 138, (uint8_t[]){0x9a, 0xb0, 0xba, 0x5d}, 4));

	// 2. the signal on its way
	int (^over)(Way (^)(int)) = ^(Way (^w)(int)) { return tapsBy(AIR_PAIRS, FEEL_RATE, AIR_WAY, w); };
	int n = over(^(int i) { return (Way){0, 0.002, AIR_LEAST}; });
	want([NSString stringWithFormat:@"even network, the shortest delay: %d of 100 taps in time", n], n == 100);
	n = over(^(int i) { return (Way){0, i * 7919 % 13 * 0.0015, 0.1}; });
	want([NSString stringWithFormat:@"pieces up to 18 ms late, delay 0.1: %d", n], n == 100);
	n = over(^(int i) { return (Way){0, i % 52 > 43 ? (52 - i % 52) * 0.01 : 0.002, 0.2}; });
	want([NSString stringWithFormat:@"the pauses of AirDrop, delay 0.2: %d", n], n == 100);
	n = over(^(int i) { return (Way){0, 0.002, i < 300 ? 0.09 : i < 600 ? 0.3 : 0.12}; });
	want([NSString stringWithFormat:@"the delay changes twice: %d", n], n >= 95);

	// 3. the whole way
	Gamepad *pad = self.pad;
	FakePad *one = [FakePad make];
	one.motors = [FakeMotors new];
	one.motors.left = [FakeMotor new];
	one.motors.right = [FakeMotor new];
	one.power = [FakePower new];
	one.power.batteryState = GCDeviceBatteryStateDischarging;
	gSenses = 1;
	self.home.hidden = YES;
	self.player.delay = 0.1;
	self.player.lastVideo = CACurrentMediaTime();
	NSMutableArray<NSData *> *told = [NSMutableArray new], *felt = [NSMutableArray new];
	NSMutableArray<NSNumber *> *when = [NSMutableArray new];
	__block _Atomic IOReturn answer = 0;
	__block _Atomic double shook = 0; // when plain rumble came first
	IOReturn (^hears)(NSData *) = ^IOReturn(NSData *d) {
		@synchronized(told) {
			const uint8_t *b = d.bytes;
			BOOL signal = *b == 0x32;
			if (!signal && b[5] && !shook) shook = CACurrentMediaTime();
			[signal ? felt : told addObject:d];
			if (signal) [when addObject:@(CACurrentMediaTime())];
		}
		return answer;
	};
	int (^count)(NSArray *) = ^(NSArray *a) {
		@synchronized(told) {
			return (int)a.count;
		}
	};
	int (^at)(int) = ^(int i) { // one byte of the last message, in the places of the one for the cable
		@synchronized(told) {
			return told.count ? ((const uint8_t *)told.lastObject.bytes)[i + 2] : -1;
		}
	};
	int (^strong)(int) = ^(int side) { // the last number in the last piece of the signal
		@synchronized(told) {
			return felt.count ? ((const int8_t *)felt.lastObject.bytes)[136 + side] : 0;
		}
	};
	BOOL (^soon)(BOOL (^)(void)) = ^(BOOL (^ok)(void)) {
		for (int i = 0; i < 600; i++, usleep(5000))
			if (ok()) return YES;
		return NO;
	};
	void (^main)(void (^)(void)) = ^(void (^x)(void)) { dispatch_sync(dispatch_get_main_queue(), x); };
	__block _Atomic int l = -1, r = 0; // what the PS5 sends to the two handles, below zero: nothing
	__block _Atomic double first = 0;  // when it began
	[NSThread detachNewThreadWithBlock:^{
		int was = 0;
		for (double t = CACurrentMediaTime();; t += 0.01) {
			double w = t - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			int left = l, right = r;
			int16_t pcm[60];
			for (int i = 0; i < 30; i++) pcm[i * 2] = left, pcm[i * 2 + 1] = right;
			if (left > 0 && was <= 0) first = t;
			was = left;
			if (left >= 0) [pad haptics:(void *)pcm size:sizeof pcm];
		}
	}];
	__block double clock = CACurrentMediaTime() + 1;
	void (^often)(int) = ^(int n) { // a second in which the controller reports so many times
		for (int i = 0; i < n; i++) [pad report:clock += 1. / n];
	};
	[NSThread detachNewThreadWithBlock:^{
		main(^{ [pad attach:one]; });
		often(133);
		[pad beginSession];
		usleep(300000);
		want(@"no controller on Bluetooth that takes messages: everything goes through macOS", !pad.air && !pad.cable);
		[pad endSession];
		gAirHears = hears;
		main(^{ [pad plugged]; });
		usleep(300000);
		want(@"before a game the controller is left to macOS", !pad.air && !count(told));
		often(67);
		[pad beginSession];
		usleep(300000);
		want(@"a window, Bluetooth is slow: everything goes through macOS", !pad.air && !count(told) && one.sense.l.told != -1);
		main(^{
			want([@"the menu says: " stringByAppendingString:[self feelText] ?: @"-"],
			     [[self feelText] isEqual:@"Finer in full screen or with a USB cable"]);
		});
		often(133);
		want(@"full screen, Bluetooth is quick: the signal goes over it", soon(^{ return pad.air; }) && !pad.cable);
		want(@"free triggers, no plain rumble, no light yet", at(1) == 0x0c && at(2) == 0x40 && at(11) == 5 && at(22) == 5);
		one.sense.l.told = one.sense.r.told = -1;
		one.lamp.color = nil;
		ChiakiEvent aim = {.type = CHIAKI_EVENT_TRIGGER_EFFECTS}, led = {.type = CHIAKI_EVENT_LED_COLOR, .led_state = {0, 0, 128}};
		aim.trigger_effects.type_left = 0x21;
		aim.trigger_effects.type_right = 0x25;
		memcpy(aim.trigger_effects.left, (uint8_t[]){0xff, 3, 1, 2, 3, 4, 0, 0, 0, 9}, 10);
		memcpy(aim.trigger_effects.right, (uint8_t[]){0x24, 0, 7, 0, 0, 0, 0, 0, 0, 8}, 10);
		[pad event:&aim];
		[pad event:&led];
		BOOL (^set)(void) = ^{
			return (BOOL)(at(22) == 0x21 && at(23) == 0xff && at(32) == 9 && at(11) == 0x25 && at(12) == 0x24 && at(21) == 8 &&
			              at(47) == 128);
		};
		want(@"triggers and light do not go through macOS", soon(set) && one.sense.l.told == -1 && !one.lamp.color);
		main(^{
			want([@"the menu says: " stringByAppendingString:[self feelText] ?: @"-"],
			     [[self feelText] isEqual:@"Over Bluetooth, as the PS5 sends it"]);
		});
		want(@"nothing is sent while the PS5 sends nothing", !count(felt));

		l = 16384;
		r = 8192;
		usleep(1000000);
		want([NSString stringWithFormat:@"the signal: %d in the left handle, %d in the right one", strong(0), strong(1)],
		     strong(0) == 64 && strong(1) == 32);
		@synchronized(told) {
			// the first pair that is not silent, and when it is felt: that long after the message, plus its place in it
			const int8_t *p = (const int8_t *)felt[0].bytes + 10;
			int k = 0;
			while (k < AIR_PAIRS && p[k * 2] < 32) k++;
			double behind = when[0].doubleValue + AIR_WAY + (double)k / FEEL_RATE - first;
			want([NSString stringWithFormat:@"felt together with the picture: %.1f ms after it came, the delay is 100", behind * 1000],
			     fabs(behind - 0.1) < 0.012);
			BOOL even = YES;
			for (int i = 1; i < felt.count; i++) {
				const uint8_t *a = felt[i - 1].bytes, *c = felt[i].bytes;
				even &= c[1] >> 4 == ((a[1] >> 4) + 1) % 16 && c[7] == (uint8_t)(a[7] + 2);
			}
			double pace = (when.lastObject.doubleValue - when[0].doubleValue) / (when.count - 1);
			want([NSString stringWithFormat:@"%d messages, one every %.2f ms, numbered without a gap", (int)felt.count, pace * 1000],
			     even && fabs(pace - 0.021333) < 0.0004);
		}
		want(@"not through macOS as well", !one.motors.left.level && !one.motors.right.level);
		int was = count(told);
		usleep(1700000);
		want(@"the controller hears again and again what it is to do", count(told) > was && set());

		// a game that changes something with every frame
		was = count(told);
		int beats = count(felt);
		double since = CACurrentMediaTime();
		for (int i = 0; i < 60; i++, usleep(16000)) {
			led.led_state[2] = i;
			[pad event:&led];
		}
		led.led_state[2] = 128;
		[pad event:&led];
		usleep(100000);
		int said = count(told) - was, went = count(felt) - beats;
		double until = CACurrentMediaTime(), gap = 0;
		@synchronized(told) {
			for (NSUInteger i = beats + 1; i < when.count; i++) gap = MAX(gap, when[i].doubleValue - when[i - 1].doubleValue);
		}
		printf("     the longest pause between two messages: %.0f ms\n", gap * 1000);
		// a busy Mac can stop the whole test for a second, so not by the clock: for every message there is time for three with the signal
		want([NSString stringWithFormat:@"61 changes in %.1f s: %d messages, the last one counts, the signal goes on: %d", until - since,
		                                said, went],
		     said > 5 && said < went * (double)AIR_PAIRS / FEEL_RATE / 0.06 + 3 && set() && went > 45);

		// games that send both
		ChiakiEvent rumble = {.type = CHIAKI_EVENT_RUMBLE, .rumble = {.left = 200, .right = 100}};
		int before = count(told), plain = 0;
		[pad event:&rumble];
		usleep(300000);
		@synchronized(told) {
			for (int i = before; i < (int)told.count; i++) plain += (((const uint8_t *)told[i].bytes)[3] & 2) != 0;
		}
		BOOL on = soon(^{ return (BOOL)(strong(0) == 64); }); // not at once: with all tests running the signal may have a gap just now
		want([NSString stringWithFormat:@"plain rumble next to the signal is left out: in %d messages, the signal %d", plain, strong(0)],
		     !plain && on);
		l = r = 0;
		usleep(300000);
		was = count(felt);
		want([NSString stringWithFormat:@"silence: the last message is %d %d", strong(0), strong(1)], !strong(0) && !strong(1));
		usleep(300000);
		want(@"and then none", count(felt) == was);
		l = -1;
		double t = CACurrentMediaTime();
		shook = 0;
		[pad event:&rumble];
		BOOL came = soon(^{ return (BOOL)(at(1) & 2 && at(39) == 4 && at(3) == 100 && at(4) == 200); });
		double saw = CACurrentMediaTime() - t, took = shook - t;
		printf("     seen by the test after %.0f ms\n", saw * 1000);
		want([NSString stringWithFormat:@"plain rumble without a signal, %.0f ms after it came", took * 1000],
		     came && took > 0.095 && took < 0.15);
		l = 16384;
		want(@"the signal comes back: the plain rumble gives way", soon(^{ return (BOOL)(!(at(1) & 2) && strong(0) == 64); }));

		// what is set on the PS5
		ChiakiEvent hand = {.type = CHIAKI_EVENT_HAPTIC_INTENSITY, .intensity = Weak};
		[pad event:&hand];
		want(@"weaker, as set on the PS5", soon(^{ return (BOOL)(at(37) == 3); }));
		hand.intensity = Off;
		[pad event:&hand];
		usleep(400000);
		was = count(felt);
		usleep(300000);
		want(@"switched off on the PS5: silence", count(felt) == was && !strong(0));
		hand.intensity = Strong;
		[pad event:&hand];
		want(@"on again", soon(^{ return (BOOL)(strong(0) == 64 && !at(37)); }));

		// another window
		main(^{ pad.front = NO; });
		usleep(300000);
		was = count(told) + count(felt);
		usleep(1700000);
		want(@"another window is in front: nothing is felt, nothing is said",
		     count(told) + count(felt) == was && !strong(0) && at(22) == 5);
		main(^{ pad.front = YES; });
		want(@"in front again", soon(^{ return (BOOL)(set() && strong(0) == 64); }));

		// a bad moment on the radio, and a controller that is gone
		answer = kIOReturnTimeout;
		usleep(100000);
		answer = 0;
		usleep(300000);
		want(@"a few messages are lost: nothing changes", pad.air && strong(0) == 64);
		gAirHears = nil;
		want(@"the controller takes no messages any more: triggers, light and motors through macOS", soon(^{
			     return (BOOL)(!pad.air && one.sense.l.told == 1 && one.sense.r.told == 2 && fabs(one.lamp.color.blue - .5) < .01 &&
			                   one.motors.left.level > 0.5);
		     }));
		gAirHears = hears;
		want(@"it does again: found without a new connection", soon(^{ return (BOOL)(pad.air && set() && strong(0) == 64); }));
		want(@"and the motors of macOS stop", soon(^{ return (BOOL)(!one.motors.left.level && !one.motors.left.on); }));

		// out of full screen and back
		often(67);
		want(@"back in a window: through macOS again", soon(^{ return (BOOL)(!pad.air && one.motors.left.level > 0.5); }));
		often(100);
		usleep(100000);
		want(@"a little quicker is not enough", !pad.air);
		often(133);
		want(@"full screen again", soon(^{ return (BOOL)(pad.air && set() && strong(0) == 64 && !one.motors.left.level); }));
		often(100);
		usleep(100000);
		want(@"a few reports are lost: it stays", pad.air);

		// two controllers
		main(^{
			gSenses = 2;
			one.power.batteryState = GCDeviceBatteryStateCharging;
			[pad plugged];
		});
		want(@"two controllers, the player's one is charging: not sure which it is, so not used", soon(^{ return (BOOL)!pad.air; }));
		main(^{
			one.power.batteryState = GCDeviceBatteryStateDischarging;
			[pad plugged];
		});
		want(@"it is not on a cable: used", soon(^{ return pad.air; }));

		// switched off
		main(^{
			pad.feedback = NO;
			[pad refresh];
		});
		want(@"vibration switched off: the controller is free",
		     soon(^{ return (BOOL)!pad.air; }) && soon(^{ return (BOOL)(at(22) == 5); }));
		main(^{
			pad.feedback = YES;
			[pad refresh];
		});
		want(@"switched on", soon(^{ return (BOOL)(pad.air && set()); }));

		// the cable
		l = 40; // from here on a sound device plays it
		r = 20;
		NSString *own = uidOfDevice(usualDevice(NO)), *uid = [NSString stringWithFormat:@"local.consoleshift.speaker.%d.air", getpid()];
		for (Device *d in soundDevices(NO))
			if ([kindOfDevice(d.number) isEqual:@"built-in"]) own = d.uid;
		if (!own) {
			printf("FAIL this Mac has no sound output to test with\n");
			exit(0);
		}
		__block int wired = 0;
		usleep(200000);
		main(^{
			gSenses = 1;
			gPadHears = ^IOReturn(NSData *d) {
				wired++;
				return 0;
			};
			gInPad = fakeOf(uid, @"Test Controller", @[ own, own ]);
		});
		want(@"a cable is plugged in: it takes over", soon(^{ return (BOOL)(pad.cable && !pad.air && wired); }));
		usleep(100000);
		was = count(told) + count(felt);
		usleep(1200000);
		want(@"nothing goes over Bluetooth meanwhile", count(told) + count(felt) == was && pad.cableState[2].intValue == 40);
		main(^{
			AudioHardwareDestroyAggregateDevice(gInPad);
			gInPad = 0;
			gPadHears = nil;
		});
		want(@"pulled out: over Bluetooth again", soon(^{ return (BOOL)(pad.air && !pad.cable && set()); }));
		l = 16384;
		want(@"and the signal goes on", soon(^{ return (BOOL)(strong(0) == 64); }));

		// the end
		[pad endSession];
		want(@"the game ends: free triggers, the controller is free",
		     soon(^{ return (BOOL)!pad.air; }) && soon(^{ return (BOOL)(at(11) == 5 && at(22) == 5 && !(at(1) & 2)); }));
		usleep(100000);
		was = count(told) + count(felt);
		usleep(1500000);
		want(@"nothing is said after it", count(told) + count(felt) == was);
		printf("air done\n");
		exit(0);
	}];
}

// Started by hand, with a real DualSense on a USB cable or over Bluetooth and without a PS5. The controller's own motion sensor tells
// whether the handles move, so it should lie on a table. Over Bluetooth the window fills the screen meanwhile.
- (void)sensetest {
	Gamepad *pad = self.pad;
	gInPad = kAudioObjectSystemObject;
	[self keepPad];
	GCController.shouldMonitorBackgroundEvents = YES;
	pad.log = ^(NSString *s) { printf("     %s\n", s.UTF8String); };
	for (GCController *c in GCController.controllers) [pad attach:c]; // until now real ones were left alone
	self.player.delay = 0.1;
	__block _Atomic int l = 0, r = 0; // how strong the tone is in the two handles
	__block _Atomic double first = 0; // when it began
	[NSThread detachNewThreadWithBlock:^{
		int was = 0;
		for (double t = CACurrentMediaTime();; t += 0.01) {
			double w = t - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			int left = l, right = r;
			int16_t pcm[60];
			for (int i = 0; i < 30; i++) pcm[i * 2] = left * sin(i * M_PI / 15), pcm[i * 2 + 1] = right * sin(i * M_PI / 15); // 100 Hz
			if (left + right && !was) first = CACurrentMediaTime();
			was = left + right;
			[pad haptics:(void *)pcm size:sizeof pcm];
		}
	}];
	// How much the controller trembles, in g: from one reading to the next. `over`: when it went over that for the first time
	double (^shake)(double, double, double *) = ^(double sec, double over, double *when) {
		double sum = 0, end = CACurrentMediaTime() + sec;
		int n = 0;
		for (GCAcceleration a = pad.current.motion.acceleration, b; CACurrentMediaTime() < end; a = b, n++) {
			usleep(4000);
			b = pad.current.motion.acceleration;
			double d = pow(a.x - b.x, 2) + pow(a.y - b.y, 2) + pow(a.z - b.z, 2);
			if (when && !*when && sqrt(d) > over) *when = CACurrentMediaTime();
			sum += d;
		}
		return sqrt(sum / n);
	};
	void (^end)(NSString *) = ^(NSString *s) {
		printf("%s\n", s.UTF8String);
		[pad endSession];
		usleep(300000);
		exit(0);
	};
	[NSThread detachNewThreadWithBlock:^{
		for (int i = 0; i < 100 && !pad.isDualSense; i++) usleep(50000);
		if (!pad.isDualSense) end(@"FAIL no DualSense is connected");
		if (!padSound()) // over Bluetooth: it is quick enough only in full screen
			dispatch_sync(dispatch_get_main_queue(), ^{
				self.home.hidden = YES;
				[self.win makeKeyAndOrderFront:nil];
				[NSApp activateIgnoringOtherApps:YES];
				[self.win toggleFullScreen:nil];
			});
		[pad beginSession];
		for (int i = 0; i < 160 && !pad.cable && !(pad.air && !padSound()); i++) usleep(50000);
		if (!pad.cable && !pad.air) end(@"FAIL the signal is not used, the lines above tell why");
		AudioObjectID d = padSound();
		if (pad.cable)
			printf("%s, macOS turns it down by %.0f dB\n", nameOfDevice(d).UTF8String, -quieter(d, 3));
		else
			printf("over Bluetooth\n");
		usleep(700000);
		double rest = shake(1, 0, NULL), least = MAX(rest * 3, 0.01);
		__block BOOL ok = YES;
		void (^want)(NSString *, double) = ^(NSString *n, double g) {
			printf("%s %s: %.3f g\n", g > least ? "ok  " : "FAIL", n.UTF8String, g);
			fflush(stdout);
			ok &= g > least;
		};
		printf("     at rest: %.3f g, felt from %.3f g\n", rest, least);
		double when = 0;
		l = 16000;
		shake(0.6, least, &when);
		want([NSString stringWithFormat:@"left handle, %.0f ms after the signal came, the delay is 100", when ? (when - first) * 1000 : 0],
		     shake(0.5, 0, NULL));
		l = 0;
		r = 16000;
		usleep(400000);
		want(@"right handle", shake(0.5, 0, NULL));
		r = 0;
		usleep(400000);
		printf("     silence: %.3f g\n", shake(0.5, 0, NULL));
		ChiakiEvent e = {.type = CHIAKI_EVENT_RUMBLE, .rumble = {.left = 160, .right = 160}};
		[pad event:&e];
		usleep(400000);
		want(@"plain rumble, as in PS4 games", shake(0.5, 0, NULL));
		e.rumble.left = e.rumble.right = 0;
		[pad event:&e];
		l = r = 16000;
		usleep(600000);
		want(@"both handles, straight after it", shake(0.5, 0, NULL));
		int holes = 0;
		for (int i = 0; i < 30; i++) holes += shake(0.06, 0, NULL) < least;
		printf("%s a steady tone for 1.8 s: %d of 30 pieces are still\n", holes ? "FAIL" : "ok  ", holes);
		ok &= !holes;
		usleep(2000000); // from here on the controller hears from us only once a second
		pad.current.light.color = [[GCColor alloc] initWithRed:0 green:1 blue:0];
		usleep(60000);
		printf("     macOS has just set the light: %.3f g\n", shake(0.15, 0, NULL));
		usleep(1200000);
		want(@"and a moment later", shake(0.5, 0, NULL));
		l = r = 0;
		GCDualSenseGamepad *g = (GCDualSenseGamepad *)pad.current.extendedGamepad;
		void (^modes)(const char *) = ^(const char *s) {
			usleep(300000);
			printf("     %s: L2 mode %ld, R2 mode %ld\n", s, (long)g.leftTrigger.mode, (long)g.rightTrigger.mode);
		};
		modes("free triggers");
		e = (ChiakiEvent){.type = CHIAKI_EVENT_TRIGGER_EFFECTS};
		e.trigger_effects.type_left = 0x21;
		e.trigger_effects.type_right = 0x25;
		memcpy(e.trigger_effects.left, (uint8_t[]){0xfc, 3, 0xff, 0xff, 0xff, 0x3f}, 6); // resistance from the third of ten zones
		memcpy(e.trigger_effects.right, (uint8_t[]){0x24, 0, 7}, 3);                     // a shot between the third and the sixth
		[pad event:&e];
		modes("for five seconds L2 is stiff and R2 clicks like a gun");
		usleep(5000000);
		end(ok ? @"dualsense ok" : @"dualsense done");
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
		self.player.packetLoss = .02;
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
			[self toast:@""];
			self.badge.hidden = YES;
			self->_rtt = .0031;
			[self.win setContentSize:NSMakeSize(1280, 720)];
			[self toggleDetails:nil];
		});
		NSString * (^row)(NSString *) = ^(NSString *name) { // one value of the details
			for (NSString *l in [self.numbersText.stringValue componentsSeparatedByString:@"\n"])
				if ([l hasPrefix:[name stringByAppendingString:@"\t"]]) return [l substringFromIndex:name.length + 1];
			return @"no such row";
		};
		void (^rows)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
			printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
			if (!ok) printf("%s\n", self.numbersText.stringValue.UTF8String);
		};
		NSString * (^shotName)(NSString *) = ^(NSString *x) { return [png stringByReplacingOccurrencesOfString:@".png" withString:x]; };
		BOOL (^about)(NSString *, double, double) = ^(NSString *n, double v, double by) {
			return (BOOL)(fabs(row(n).doubleValue - v) <= by);
		};
		play(200, 0);
		main(^{
			rows(@"the details: picture and frames", [row(@"Picture") isEqual:@"1920×1080"] && about(@"Frames", 60, 6) &&
			                                             [row(@"Frames") hasSuffix:@" fps"] && [row(@"Lost, late") hasPrefix:@"0, "]);
			rows(@"network", [row(@"Speed") hasSuffix:@" Mbit/s"] && about(@"Between frames", 17, 12) &&
			                     [row(@"Lost packets") isEqual:@"2.0%"] && [row(@"Round trip") isEqual:@"3.1 ms"] &&
			                     [row(@"Jitter") hasSuffix:@" ms"]);
			// the pauses between the parts of this test put the stream behind a little; the exact numbers are checked in --timingtest
			rows(@"buffer", [row(@"Chosen delay") isEqual:@"1000 ms"] && about(@"Real delay", 950, 60) && about(@"To spare", 920, 90) &&
			                    [row(@"In the queue") hasSuffix:@" ms"] && [row(@"Needed here") isEqual:@"–"]);
			rows(@"what macOS decodes itself has no times", [row(@"Decode, draw") isEqual:@"macOS does it"]);
			rows(@"nothing is orange", !orange(@"fps") && !orange(@"Mbit/s"));
			rows(@"no router, no side", [row(@"Mac to router") isEqual:@"–"] && [row(@"Trouble") isEqual:@"–"] && !orange(@"–"));
			[self shot:self.win.contentView to:shotName(@"-details.png")];
			NSPoint c = [self.numbers convertPoint:NSMakePoint(5, 5) toView:self.win.contentView.superview];
			rows(@"a click goes to the picture there too", ![[self.win.contentView hitTest:c] isDescendantOf:self.numbers]);
			NSRect f = self.win.frame;
			[self.win setFrame:NSMakeRect(0, 0, self.win.minSize.width, self.win.minSize.height) display:YES];
			[self toast:@"Living Room · GTA VI · On Foot · ⌘K frees the mouse"];
			[self shot:self.win.contentView to:shotName(@"-details-small.png")];
			rows([NSString stringWithFormat:@"%@ fits into the smallest window, next to the longest message",
			                                NSStringFromSize(self.numbers.frame.size)],
			     NSMaxX(self.numbers.frame) < NSMinX(self.badge.frame) && NSMinY(self.numbers.frame) >= 0);
			self.badge.hidden = YES;
			[self.win setFrame:f display:YES];
			[self toggleNumbers:nil];
		});
		rest(.3);
		main(^{ want(@"⌘I goes from the details to the short line", read()[0].doubleValue > 0 && !_numbersWide.active); });
		main(^{ [self toggleDetails:nil]; });
		rest(.3);
		main(^{
			rows(@"and back", ![row(@"Real delay") hasPrefix:@"no such"]);
			self.player.readWay = ^(Echoes *e) { fillEchoes(e, .003); };
		});
		play(60, 3);
		rest(1.7);
		main(^{
			rows(@"a stop is told after a second, with its length", [row(@"Frames") isEqual:@"paused"] && orange(@"paused") &&
			                                                            [row(@"Between frames") containsString:@"longest 1."] &&
			                                                            [row(@"Between frames") hasSuffix:@" s"]);
			rows(@"three lost frames, in orange", [row(@"Lost, late") hasPrefix:@"3, "] && orange(@"3, "));
			rows(@"the router answers well: it is the PS5's side", [row(@"Mac to router") isEqual:@"3.0 ms, longest 3.0 ms"] &&
			                                                           [row(@"Trouble") isEqual:@"on the PS5's side"] &&
			                                                           orange(@"on the PS5"));
			[self shot:self.win.contentView to:shotName(@"-paused.png")];
			self.player.readWay = ^(Echoes *e) { fillEchoes(e, .2); };
		});
		rest(1.1);
		main(^{
			rows(@"it answers late: it is the Mac's side",
			     [row(@"Mac to router") isEqual:@"200 ms, longest 200 ms"] && [row(@"Trouble") isEqual:@"on the Mac's side"]);
			self.player.delay = 0;
		});
		play(90, 0);
		main(^{
			rows(@"without a delay there is a dash",
			     [row(@"Chosen delay") isEqual:@"none"] && [row(@"Real delay") isEqual:@"–"] && [row(@"To spare") isEqual:@"–"]);
			[self toggleDetails:nil];
		});
		rest(.3);
		main(^{ want(@"the details are closed: the short line is back", read()[0].doubleValue > 0); });
		main(^{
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
	static int asked = 0, woken = 0;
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
			if (!strncmp(b, "WAKEUP", 6)) woken++;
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
			NSString *r = [NSString stringWithFormat:@"HTTP/1.1 %d %@\nhost-id:AABBCCDDEEFF\nhost-type:PS5\nhost-name:Test\n%@", console,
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
		for (int i = 0; i < 4 && !_iconOpen; i++) { // macOS closes it when a window of another test takes the focus
			CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ [self.icon.button performClick:nil]; });
			CFRunLoopWakeUp(CFRunLoopGetMain());
			usleep(700000);
		}
		check(@"the menu is open on screen", _iconOpen);
		console = 620;
		wait(@"the open menu changes by itself", @"[PS5 is in rest mode] / ", 8);
		usleep(500000);
		main(^{ [self.icon.menu cancelTracking]; });
		usleep(300000);
		check(@"the menu is closed", !_iconOpen);
		// somebody else's PS5. Another address cannot be made up on this Mac, so those answers are only weighed.
		const char *home = "192.168.1.5", *away = "192.168.1.9", *mine = "AABBCCDDEEFF", *no = "HTTP/1.1 200 Ok\nhost-type:PS5\n";
		const char *yes = "HTTP/1.1 620 Server Standby\r\nhost-id:aabbccddeeff\r\nhost-type:PS5\r\n";
		Found f = {0};
		check(@"the number is not known yet: the last address goes first, another one only if it is silent",
		      weighAnswer(yes, home, home, NULL, &f) == 2 && weighAnswer(yes, away, home, NULL, &f) == 1 &&
		          weighAnswer(yes, away, "", NULL, &f) == 2);
		check(@"our PS5 with a new address", weighAnswer(yes, away, home, mine, &f) == 2 && !strcmp(f.ip, away) && f.code == 620 &&
		                                         !strcmp(f.id, "aabbccddeeff") && !f.other);
		f = (Found){0};
		check(@"another PS5, also at our address", !weighAnswer(yes, away, home, "001122334455", &f) &&
		                                               !weighAnswer(yes, home, home, "001122334455", &f) && f.other && !f.ip[0]);
		check(@"an answer without a number counts only from the last address",
		      weighAnswer(no, home, home, mine, &f) == 2 && !weighAnswer(no, away, home, mine, &f));
		f = (Found){0};
		check(@"found by its number", findPS5("127.0.0.1", mine, NO, &f) && !strcmp(f.id, mine) && !strcmp(f.ip, "127.0.0.1"));
		main(^{ [self find:@"Main"][@"host"] = @"127.0.0.2"; });
		[self met:f with:@"Main"];
		usleep(200000);
		__block NSDictionary *kept;
		main(^{ kept = [[self find:@"Main"] copy]; });
		BOOL disk = NO; // the file keeps whole seconds of a date, so the records are not simply equal
		for (NSDictionary *a in loadAccounts())
			disk = disk || ([a[@"uid"] isEqual:@"Main"] && [a[@"host"] isEqual:@"127.0.0.1"] && [a[@"console"] isEqual:@(mine)]);
		check(@"a PS5 that let us in is remembered, on disk too",
		      [kept[@"host"] isEqual:@"127.0.0.1"] && [kept[@"console"] isEqual:@(mine)] && disk);
		main(^{
			[self find:@"Main"][@"console"] = @"001122334455";
			kept = [[self find:@"Main"] copy];
			[self menuWillOpen:self.icon.menu];
		});
		wait(@"another PS5 at the same address is not ours", @"[PS5 not found: it is off or on another network] / ", 25);
		main(^{ [self menuDidClose:self.icon.menu]; });
		int signals = woken;
		choose(@"Connect as Main");
		wait(@"connecting says why", @"This is not the PS5 the account was added on", 6);
		main(^{ [self shot:self.win.contentView to:[png stringByReplacingOccurrencesOfString:@".png" withString:@"-other.png"]]; });
		usleep(3000000);
		__block BOOL same;
		main(^{ same = [[self find:@"Main"] isEqual:kept]; });
		check(@"it gets no wake-up signal with our key, and the account stays as it was", woken == signals && same);
		main(^{ [self.win performClose:nil]; });
		wait(@"disconnected", @"Connect as Main", 15);
		main(^{
			[self find:@"Main"][@"console"] = @(mine);
			[self menuWillOpen:self.icon.menu];
		});
		wait(@"ours again", @"[PS5 is in rest mode] / ", 8);
		main(^{ [self menuDidClose:self.icon.menu]; });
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

// Ultra Low: the rule for its delay, the queue of its sound, and a clip. It is switched on and off while playing, frames get lost and come
// unevenly. The number drawn in every frame of the clip shows whether the right one is on the screen.
- (void)ultratest:(NSString *)file hdr:(NSString *)hdr out:(NSString *)png {
	NSArray<NSData *> * (^cut)(NSString *) = ^(NSString *path) {
		NSData *d = [NSData dataWithContentsOfFile:path];
		const uint8_t *p = d.bytes;
		NSMutableArray<NSData *> *a = [NSMutableArray new];
		size_t last = SIZE_MAX;
		for (size_t i = 0; i + 5 < d.length; i++)
			if (!p[i] && !p[i + 1] && !p[i + 2] && p[i + 3] == 1 && ((p[i + 4] >> 1) & 0x3f) == 35) {
				if (last != SIZE_MAX) [a addObject:[d subdataWithRange:NSMakeRange(last, i - last)]];
				last = i;
				i += 4;
			}
		return a;
	};
	__block BOOL bad = NO;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		bad |= !ok;
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	// 1. the rule
	__block Few f = {0};
	double (^run)(double, double, double, int) = ^(double d, double need, double typical, int windows) { // in ms
		for (int i = 0; i < windows; i++) {
			addFew(&f, need / 1000, typical / 1000);
			d = ultraDelay(&f, d);
		}
		return d;
	};
	BOOL (^is)(double, double) = ^(double ms, double sec) { return (BOOL)(fabs(sec * 1000 - ms) < 1.1); };
	want(@"frames that all come alike are shown at once", is(0, run(0, 10, 7.5, 20)));
	double d = run(0, 22, 8, 1);
	want(@"uneven ones wait for the slowest, after one window", is(23, d));
	d = run(d, 21, 8, 20);
	want(@"and it stays while they need about as much", is(23, d));
	d = run(d, 300, 10, 1);
	want(@"never more than 50 ms", is(50, d));
	d = run(d, 12, 5, 2);
	want(@"two good windows are not enough to get shorter", is(50, d));
	d = run(d, 12, 5, 1);
	want(@"then by 5 ms at a time", is(45, d));
	d = run(d, 12, 5, 20);
	want(@"down to what they need", is(13, d));
	d = run(d, 9, 7, 20);
	want(@"and to nothing", is(0, d));
	addFew(&f, NAN, NAN);
	want(@"a window without frames changes nothing", is(0, ultraDelay(&f, d)));

	// 2. the sound: a tone in pieces of 10 ms, taken by a device whose clock is not quite ours
	Line *l = calloc(1, sizeof *l);
	void (^tone)(NSString *, double, double, double, double, int, int, int) = ^(NSString *name, double drift, double uneven, double hole,
	                                                                            double later, int dryMost, int jumpsLeast, int jumpsMost) {
		lineClear(l);
		srand(3);
		float was = 0, step = 0, quiet = 0;
		int k = 0;
		for (int c = 0; c * 256 / LINE_RATE < 120; c++) {
			double now = c * 256 / LINE_RATE * (1 + drift);
			for (;; k++) {
				double comes = k * 0.01 + rand() % 100 / 100.0 * uneven;
				if (k * 0.01 > 50 && k * 0.01 < 50 + hole) comes = 50 + hole;
				if (comes > now) break;
				int16_t pcm[960];
				for (int i = 0; i < 480; i++) pcm[i * 2] = pcm[i * 2 + 1] = 16000 * sin(2 * M_PI * 440 * (k * 480 + i) / LINE_RATE);
				lineAdd(l, pcm, 480, k * 0.01 + 0.03 + (now > 60 ? later : 0));
			}
			float out[512];
			lineTake(l, out, 256, now + 0.008);
			float most = 0;
			for (int i = 0; i < 256; i++) {
				step = MAX(step, fabsf(out[i * 2] - was));
				most = MAX(most, fabsf(was = out[i * 2]));
			}
			if (now > 0.1 && most < 0.1) quiet += 256 / LINE_RATE;
		}
		int dry = l->dry, jumps = l->jumps;
		want([NSString stringWithFormat:@"sound, %@: %d gaps, moved %d times, silent for %.2f s, no click", name, dry, jumps, quiet],
		     dry <= dryMost && jumps >= jumpsLeast && jumps <= jumpsMost && quiet < hole + 0.05 && step < 0.05);
	};
	tone(@"even", 0, 0, 0, 0, 0, 0, 0);
	tone(@"a clock that is slow by 100 ppm", 1e-4, 0, 0, 0, 0, 1, 5);
	tone(@"a clock that is quick by 100 ppm", -1e-4, 0, 0, 0, 0, 1, 5);
	tone(@"uneven by 5 ms", 0, .005, 0, 0, 0, 0, 2);
	tone(@"a hole of 0.2 s", 0, 0, .2, 0, 1, 0, 1);
	tone(@"the delay gets longer by 20 ms", 0, 0, 0, .02, 0, 1, 2);
	free(l);

	// 3. the way to the PS5 and back, by the packets it confirms. Nothing is sent
	static ChiakiTakionSendBuffer kept;
	chiaki_takion_send_buffer_init(&kept, NULL, 16);
	double slowest = 0;
	for (int i = 1; i < 8; i++) {
		double begin = CACurrentMediaTime();
		chiaki_takion_send_buffer_push(&kept, i, malloc(8), 8);
		usleep(i == 6 ? 60000 : 5000); // the PS5 confirms the sixth together with the seventh: that says nothing about the way
		if (i != 6) chiaki_takion_send_buffer_ack(&kept, i, NULL, NULL), slowest = MAX(slowest, CACurrentMediaTime() - begin);
	}
	double back = atomic_load(&kept.rtt_us) / 1000.0;
	chiaki_takion_send_buffer_fini(&kept);
	want([NSString stringWithFormat:@"the round trip while playing: %.1f ms, the slowest took %.1f", back, slowest * 1000],
	     back >= 5 && back < slowest * 1000 + 1);

	// 4. from a key and a mouse to the library
	__block double sent = 0;
	__block BOOL moved = NO;
	self.pad.send = ^(ChiakiControllerState *x) {
		sent = CACurrentMediaTime();
		moved = x->right_x != 0;
	};
	[self.pad beginSession];

	// 5. a clip
	NSArray<NSData *> *aus = cut(file), *deep = cut(hdr);
	Player *pl = self.player;
	[self setVolume:0 muted:YES]; // only silence is played
	[pl reset];
	[pl setHEVC:YES hdr:NO];
	[pl setChannels:2 rate:48000];
	__block int drop = 0, asked = 0;
	__block double uneven = 0;
	__block BOOL stop = NO;
	pl.needKeyframe = ^{ asked++; };
	const int loop = 1260;
	double zero = CACurrentMediaTime() + 0.2;
	[NSThread detachNewThreadWithBlock:^{
		int16_t pcm[960] = {0};
		uint32_t dice = 7;
		double due = 0;
		for (int i = 0;; i++) {
			if (stop) break;
			dice = dice * 1103515245 + 12345;
			due = MAX(due, i / FPS + (dice >> 16) % 100 / 100.0 * uneven);
			double w = zero + due - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			for (int k = 0; k < (i % 3 ? 2 : 1); k++) [pl pushPCM:pcm samples:480];
			if (drop > 0 && (drop < 7 || i % 60 == 38)) { // the next keyframe comes a quarter of a second later
				drop--;
				continue;
			}
			[pl pushVideo:aus[i % loop].bytes size:aus[i % loop].length index:i & 0xffff];
		}
	}];
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	NSString * (^way)(void) = ^{ return pl.ultraWay; };
	AudioObjectID out = usualDevice(NO);
	if (!out) printf("     this Mac has no sound output: that part is not tested\n");
	__block BOOL says = NO; // macOS tells when a picture was on the screen. It never does for an invisible window
	void (^look)(NSString *, double, BOOL, int) = ^(NSString *name, double sec, BOOL quick,
	                                                int freeze) { // watch the screen for some seconds
		int was = -1, wrong = 0, back = 0, seen = 0;
		double begin = CACurrentMediaTime(), change = begin, end = begin + sec, pause = 0, behind = 0;
		while (CACurrentMediaTime() < end) {
			@autoreleasepool {
				double now = CACurrentMediaTime();
				int n = [pl shownNumber];
				if (n >= 0 && n != was) {
					int about = (now - zero) * FPS, late = ((about - n) % loop + loop) % loop;
					pause = MAX(pause, now - change);
					change = now;
					back += was >= 0 && ((n - was) % loop + loop) % loop > loop / 2;
					was = n;
					seen++;
					behind += late / FPS;
					wrong += late > 24;
				}
			}
			usleep(2000);
		}
		pause = MAX(pause, CACurrentMediaTime() - change);
		NSString *w = way();
		BOOL right = [w hasPrefix:quick ? @"picture 1 1" : @"picture 0 0"] && (!out || quick != [w containsString:@"sound 0"]);
		__block Timing t;
		dispatch_semaphore_t got = dispatch_semaphore_create(0);
		[pl timing:MIN(sec, 5)
		      then:^(Timing x) {
			      t = x;
			      dispatch_semaphore_signal(got);
		      }];
		dispatch_semaphore_wait(got, DISPATCH_TIME_FOREVER);
		BOOL ok = right && wrong <= 1 && !back && pause * 1000 < freeze && seen > (sec - freeze / 1000.0) * 60 * 0.8;
		bad |= !ok;
		printf(
		    "%s %s | %s | %d frames in %.1f s, %d out of place, %d backwards, longest pause %.0f ms | drawn %.0f ms behind, on the screen "
		    "%.1f, decoding %.1f, drawing %.1f, needs %.1f, usually %.1f, late %d, delay %.0f\n",
		    ok ? "ok  " : "FAIL", name.UTF8String, w.UTF8String, seen, sec, wrong, back, pause * 1000, behind / MAX(seen, 1) * 1000,
		    t.shown * 1000, t.decode95 * 1000, t.draw95 * 1000, t.need * 1000, t.typical * 1000, t.late, pl.delay * 1000);
		fflush(stdout);
		if (quick && says && isnan(t.shown)) want(@"macOS does not say any more when a picture is on the screen", NO);
		if (quick && !isnan(t.shown)) says = YES;
	};
	[NSThread detachNewThreadWithBlock:^{
		usleep(1500000);
		look(@"the usual way", 1.5, NO, 90);
		main(^{ [self useUltra]; });
		usleep(1300000); // it begins at a keyframe, and the sound's device needs a moment
		look(@"Ultra Low", 3, YES, 90);
		if (!says) printf("     macOS does not say when a picture is on the screen: that part is not tested\n");
		main(^{ [self miniReport:"ultra" png:png]; });
		double wrong = [pl wrongColours];
		want([NSString stringWithFormat:@"the colours are those of macOS, %.2f of 255 off", wrong], wrong >= 0 && wrong < 1.5);
		usleep(1000000); // comparing them was a lot of work for the graphics processor
		asked = 0;
		drop = 7;
		look(@"seven frames lost", 1.6, YES, 520);
		want(@"a keyframe was asked for", asked > 0);
		main(^{ [self.win setContentSize:NSMakeSize(1000, 562)]; });
		look(@"another window size", 1, YES, 120);
		NSUInteger (^place)(void) = ^{
			__block NSUInteger n;
			main(^{ n = [self.front.layer.superlayer.sublayers indexOfObject:pl.front]; });
			return n;
		};
		NSUInteger before = place();
		for (int i = 0; i < 2; i++) {
			main(^{ [self toggleMini:nil]; });
			usleep(400000);
			look(@"the mini window", 1, YES, 120);
			main(^{ [self toggleMini:nil]; });
			usleep(400000);
			look(@"back in the big one", 1, YES, 120);
		}
		want(@"the picture is still under the buttons", before != NSNotFound && place() == before);

		__block NSMutableArray<NSNumber *> *keys = [NSMutableArray new], *mouse = [NSMutableArray new];
		main(^{ self.keys.captured = YES; });
		for (int i = 0; i < 30; i++) {
			__block double t0 = 0;
			sent = 0;
			main(^{
				t0 = CACurrentMediaTime();
				[self.keys press:13 down:!(i % 2)];
			});
			usleep(100000); // quicker ones of the same key are held back, so that a game notices each
			[keys addObject:@(sent ? sent - t0 : 9)];
		}
		for (int i = 0; i < 20; i++) {
			__block double t0 = 0, first = 0;
			moved = NO;
			main(^{ t0 = CACurrentMediaTime(); });
			for (int k = 0; k < 10; k++) {
				main(^{ [self.keys moveX:12 y:0 finger:NO]; });
				usleep(1000);
				if (moved && !first) first = sent;
			}
			usleep(80000); // the stick goes back
			[mouse addObject:@(first ? first - t0 : 9)];
		}
		main(^{ self.keys.captured = NO; });
		[keys sortUsingSelector:@selector(compare:)];
		[mouse sortUsingSelector:@selector(compare:)];
		want([NSString stringWithFormat:@"from a key to the library: %.2f ms, at most %.1f", keys[15].doubleValue * 1000,
		                                keys[29].doubleValue * 1000],
		     keys[15].doubleValue < .003);
		want([NSString
		         stringWithFormat:@"from the mouse: %.1f ms, at most %.1f", mouse[10].doubleValue * 1000, mouse[19].doubleValue * 1000],
		     mouse[10].doubleValue < .012);

		uneven = .03;
		usleep(12e6);
		look(@"frames come up to 30 ms late, and the delay follows", 3, YES, 120);
		double longer = pl.delay;
		want([NSString stringWithFormat:@"it is %.0f ms now", longer * 1000], longer > .015 && longer <= .05);
		uneven = 0;
		main(^{ [self useDelay:@.15]; });
		usleep(1300000);
		look(@"switched off", 1.5, NO, 90);
		main(^{ [self useUltra]; });
		usleep(1300000);
		look(@"and on again", 1.5, YES, 90);
		stop = YES;
		usleep(100000);
		// HDR stays with macOS
		[pl reset];
		[pl setHEVC:YES hdr:YES];
		double t0 = CACurrentMediaTime();
		for (int i = 0; i < 120; i++) {
			double w = t0 + i / FPS - CACurrentMediaTime();
			if (w > 0) usleep(w * 1e6);
			[pl pushVideo:deep[i % deep.count].bytes size:deep[i % deep.count].length index:i];
		}
		CGSize z = pl.shownSize;
		want([NSString stringWithFormat:@"HDR goes the usual way: %@, %.0fx%.0f", way(), z.width, z.height],
		     [way() hasPrefix:@"picture 0 0"] && z.width > 0);
		main(^{ [pl reset]; });
		printf(bad ? "\n" : "ultra ok\n");
		fflush(stdout);
		exit(bad);
	}];
}

// Rest mode at the end of playing, with a session that is only pretended: no PS5 is contacted. The app can quit just once, so there are
// three runs: "rest" also looks at everything before that, "on" and "mac" only at their own way out.
- (void)endtest:(NSString *)way out:(NSString *)png {
	_noLock = YES;
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[u setBool:YES forKey:@"iconTold"];
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	static atomic_int told; // rest commands that went out
	void (^play)(BOOL) = ^(BOOL hears) {
		main(^{
			[self.win orderFrontRegardless];
			self.home.hidden = YES;
			self->_expect = 0;
			atomic_store(&told, 0);
			atomic_store(&gRest, false);
			atomic_store(&gRestSent, false);
			atomic_store(&gRunning, true);
			atomic_store(&gWant, true);
			atomic_store(&gConnected, true);
		});
		dispatch_async(self.ctl, ^{
			for (BOOL go = YES; go; usleep(20000)) { // as in oneSession:
				go = atomic_load(&gWant);
				if (!atomic_exchange(&gRest, false)) continue;
				atomic_store(&gRestSent, hears);
				atomic_store(&gWant, false);
				if (hears) told++;
				usleep(300000);
				break;
			}
			atomic_store(&gConnected, false);
			[self finish:nil];
		});
	};
	void (^over)(void) = ^{
		for (int i = 0; i < 100 && atomic_load(&gRunning); i++) usleep(50000);
		usleep(200000);
	};
	BOOL (^asks)(void) = ^{
		__block BOOL yes = NO;
		usleep(500000);
		main(^{ yes = self->_endAsk && self.win.attachedSheet == self->_endAsk.window; });
		return yes;
	};
	void (^answer)(NSModalResponse, BOOL) = ^(NSModalResponse r, BOOL always) {
		main(^{
			self->_endAsk.suppressionButton.state = always;
			if (self.win.attachedSheet) [self.win endSheet:self.win.attachedSheet returnCode:r];
		});
		usleep(500000);
	};
	void (^quit)(void) = ^{ soon(^{ [NSApp terminate:nil]; }); };
	void (^shut)(void) = ^{ soon(^{ [self.win performClose:nil]; }); };
	BOOL (^open)(void) = ^{
		__block BOOL yes;
		main(^{ yes = self.win.visible; });
		return yes;
	};
	[NSNotificationCenter.defaultCenter
	    addObserverForName:NSApplicationWillTerminateNotification
	                object:nil
	                 queue:nil
	            usingBlock:^(NSNotification *n) {
		            BOOL rest = ![way isEqual:@"on"];
		            want(@"the connection is over before the app quits", !atomic_load(&gRunning) && !atomic_load(&gConnected));
		            want(rest ? @"the PS5 was put in rest mode" : @"the PS5 was left on", told == rest);
		            printf("quit done\n");
		            fflush(stdout);
	            }];
	[NSThread detachNewThreadWithBlock:^{
		if ([way isEqual:@"mac"]) { // the user logs out
			main(^{ [u setInteger:END_REST forKey:@"atEnd"]; });
			play(YES);
			soon(^{
				NSAppleEventDescriptor *e = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
				                                                                     eventID:kAEQuitApplication
				                                                            targetDescriptor:NSAppleEventDescriptor.currentProcessDescriptor
				                                                                    returnID:kAutoGenerateReturnID
				                                                               transactionID:kAnyTransactionID];
				[e setAttributeDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:kAELogOut] forKeyword:kAEQuitReason];
				want(@"the reason is understood", macLeaves(e));
				[e sendEventWithOptions:NSAppleEventSendNoReply timeout:5 error:nil];
			});
			return;
		}
		if ([way isEqual:@"on"]) {
			play(YES);
			quit();
			want(@"quitting asks about rest mode", asks());
			answer(NSAlertFirstButtonReturn, NO);
			return;
		}
		__block NSMenu *ways;
		main(^{
			[self startIcon];
			for (NSMenuItem *i in [NSApp.mainMenu itemAtIndex:0].submenu.itemArray)
				if ([i.title isEqual:@"When You Finish Playing"]) ways = i.submenu;
		});
		NSString * (^ticked)(void) = ^{
			NSMutableArray *l = [NSMutableArray new];
			main(^{
				for (NSMenuItem *i in ways.itemArray) {
					[self validateMenuItem:i];
					if (i.state) [l addObject:i.title];
				}
			});
			return [l componentsJoinedByString:@", "];
		};
		void (^pick)(int) = ^(int n) { main(^{ [self pickEnd:ways.itemArray[n]]; }); };
		main(^{
			want(@"with no connection the app quits at once", [self applicationShouldTerminate:NSApp] == NSTerminateNow);
			for (NSNumber *why in @[ @(kAELogOut), @(kAEReallyLogOut), @(kAERestart), @(kAEShutDown), @(kAEQuitAll), @0 ]) {
				NSAppleEventDescriptor *e = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
				                                                                     eventID:kAEQuitApplication
				                                                            targetDescriptor:nil
				                                                                    returnID:kAutoGenerateReturnID
				                                                               transactionID:kAnyTransactionID];
				if (why.intValue)
					[e setAttributeDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:why.unsignedIntValue]
					               forKeyword:kAEQuitReason];
				BOOL mac = why.unsignedIntValue != kAEQuitAll && why.intValue;
				want(mac ? @"the Mac wants the app to quit" : @"the user wants it to quit", macLeaves(e) == mac);
			}
			want(@"and with no event at all", !macLeaves(nil));
		});
		want([@"in the menu at the start: " stringByAppendingString:ticked()], [ticked() isEqual:@"Ask About Rest Mode"]);

		play(YES);
		quit();
		want(@"quitting while connected asks about rest mode", asks());
		main(^{ [self shot:self->_endAsk.window.contentView to:png]; });
		quit();
		want(@"asked once, also when Command-Q is pressed again", asks());
		answer(NSAlertThirdButtonReturn, YES);
		want(@"Cancel: the game goes on, and nothing is remembered", gRunning && gWant && !gRest && !told && [ticked() hasPrefix:@"Ask"]);
		shut();
		want(@"closing the window asks too", asks() && open());
		answer(NSAlertFirstButtonReturn, NO);
		over();
		want(@"Leave It On: the window is closed, the PS5 stays on", !open() && !gRunning && !told && !self->_expect);

		play(YES);
		shut();
		want(@"and asks again the next time", asks());
		answer(NSAlertSecondButtonReturn, NO);
		over();
		want(@"Rest Mode: the window is closed, the PS5 goes to rest", !open() && !gRunning && told == 1 && self->_expect == 620);

		play(YES);
		atomic_store(&gConnected, false);
		shut();
		want(@"while still connecting there is no question", !asks());
		over();
		want(@"the window just closes", !open() && !gRunning && !told);

		play(NO);
		quit();
		want(@"quitting, but the PS5 will not hear the command", asks());
		answer(NSAlertSecondButtonReturn, YES);
		over();
		main(^{
			want([@"the app stays and says: " stringByAppendingString:self.homeMsg.stringValue],
			     !self.home.hidden && !self.homeMsg.hidden && [self.homeMsg.stringValue hasPrefix:@"Couldn't put the PS5 in rest mode"]);
		});
		want([@"Do this every time: " stringByAppendingString:ticked()], [ticked() isEqual:@"Put the PS5 in Rest Mode"]);

		play(YES);
		shut();
		want(@"now it happens without a question", !asks());
		over();
		want(@"the window is closed, the PS5 goes to rest", !open() && told == 1);
		pick(END_ON);
		play(YES);
		shut();
		want([ticked() stringByAppendingString:@": no question either"], !asks() && [ticked() isEqual:@"Leave the PS5 On"]);
		over();
		want(@"the window is closed, the PS5 stays on", !open() && !told);

		pick(END_ASK);
		play(YES);
		quit();
		want(@"asked again after choosing it in the menu", asks());
		answer(NSAlertSecondButtonReturn, NO);
	}];
}

static void eachView(NSView *v, void (^see)(NSView *)) {
	if (v) see(v);
	for (NSView *x in v.subviews) eachView(x, see);
}

// All with stand-ins on this Mac. --onlinetest list: Local and Online in the list, the address of the home, connecting there, signing in to
// PSN. --onlinetest psn: connecting through PSN, the end of a sign-in, quitting
- (void)onlinetest:(BOOL)through out:(NSString *)png {
	_noLock = YES;
	static int console = 200;   // the PS5 at the home address, 0: it does not answer
	static atomic_int sessions; // it was asked for
	int udp = socket(AF_INET, SOCK_DGRAM, 0), tcp = socket(AF_INET, SOCK_STREAM, 0);
	struct sockaddr_in at = {.sin_len = sizeof at, .sin_family = AF_INET, .sin_port = htons(9302), .sin_addr = {htonl(INADDR_LOOPBACK)}};
	BOOL there = through || !bind(udp, (void *)&at, sizeof at);
	at.sin_port = htons(9295);
	setsockopt(tcp, SOL_SOCKET, SO_REUSEADDR, &(int){1}, sizeof(int));
	there = there && (through || (!bind(tcp, (void *)&at, sizeof at) && !listen(tcp, 5)));
	Fake *f = [Fake new];
	if (!there || ![f start]) {
		printf("FAIL the stand-ins could not start\n");
		exit(1);
	}
	gVpn = 0;                             // whatever this Mac has
	[NSThread detachNewThreadWithBlock:^{ // tells its status
		char b[512];
		for (;;) {
			struct sockaddr_in from;
			socklen_t n = sizeof from;
			ssize_t size = recvfrom(udp, b, sizeof b, 0, (void *)&from, &n);
			if (size < 4 || !console || memcmp(b, "SRCH", 4)) continue;
			NSString *r = [NSString stringWithFormat:@"HTTP/1.1 %d %@\nhost-id:AABBCCDDEEFF\nhost-type:PS5\nhost-name:Test\n%@", console,
			                                         console == 200 ? @"Ok" : @"Server Standby",
			                                         console == 200 ? @"running-app-name:Test Game\n" : @""];
			sendto(udp, r.UTF8String, strlen(r.UTF8String), 0, (void *)&from, n);
		}
	}];
	[NSThread detachNewThreadWithBlock:^{ // and says that somebody else is connected
		const char *no = "HTTP/1.1 403 Forbidden\r\nRP-Application-Reason: 80108b10\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";
		for (int s; (s = accept(tcp, NULL, NULL)) >= 0; close(s)) {
			char b[2048] = {0};
			recv(s, b, sizeof b - 1, 0);
			if (strstr(b, "/sess/init")) sessions++;
			send(s, no, strlen(no), 0);
		}
	}];
	static char *text; // the stream writes to these two as long as the app runs
	static size_t size;
	FILE *log_ = gLog = open_memstream(&text, &size);
	NSMutableData *key = [[@"1234abcd" dataUsingEncoding:NSASCIIStringEncoding] mutableCopy];
	key.length = 16;
	NSMutableDictionary * (^acc)(NSString *, uint64_t, double) = ^(NSString *n, uint64_t number, double ago) {
		uint8_t id8[8];
		parseAccount(@(number).stringValue, id8);
		return [@{
			@"uid" : n,
			@"name" : n,
			@"host" : @"127.0.0.2", // where nobody is
			@"account" : [NSData dataWithBytes:id8 length:8],
			@"regist_key" : key,
			@"rp_key" : [NSMutableData dataWithLength:16],
			@"last" : [NSDate dateWithTimeIntervalSinceNow:-ago]
		} mutableCopy];
	};
	self.accounts = [@[ acc(@"Main", kFakeAccount, 60), acc(@"Second", 2222222222222222222, 900) ] mutableCopy];
	if (through) {
		NSDictionary *k = nil;
		psnBegin(kFakeCode, &k);
		NSMutableDictionary *a = self.accounts[0], *p = [k mutableCopy];
		p[@"duid"] = [f duid:0];
		p[@"ps5"] = @"PS5-1";
		a[@"psn"] = p;
		setWay(a, WAY_PSN);
	}
	saveAccounts(self.accounts);
	[self showHome:nil];

	__block BOOL bad = NO;
	void (^want)(NSString *, BOOL) = ^(NSString *n, BOOL ok) {
		bad |= !ok;
		printf("%s %s\n", ok ? "ok  " : "FAIL", n.UTF8String);
		fflush(stdout);
	};
	void (^main)(void (^)(void)) = ^(void (^b)(void)) { dispatch_sync(dispatch_get_main_queue(), b); };
	double (^wait)(double, BOOL (^)(void)) = ^(double most, BOOL (^is)(void)) { // how long it took, or a negative number
		double t0 = CACurrentMediaTime();
		for (;;) {
			__block BOOL yes;
			main(^{ yes = is(); });
			double t = CACurrentMediaTime() - t0;
			if (yes || t > most) return yes ? t : -t;
			usleep(30000);
		}
	};
	void (^expect)(NSString *, double, BOOL (^)(void)) = ^(NSString *n, double most, BOOL (^is)(void)) {
		double t = wait(most, is);
		__block NSString *now;
		main(^{
			now = [NSString stringWithFormat:@"%@ | %@ | %@", self.statusText.stringValue,
			                                 self.homeMsg.hidden ? @"-" : self.homeMsg.stringValue,
			                                 self.status.hidden ? @"-" : self.status.stringValue];
		});
		want(t >= 0 ? [NSString stringWithFormat:@"%@, %.1f s", n, t] : [NSString stringWithFormat:@"%@ | %@", n, now], t >= 0);
	};
	// These are for the main thread only
	NSPopUpButton * (^menu)(NSString *) = ^(NSString *uid) {
		__block NSPopUpButton *b;
		eachView(self.rows, ^(NSView *v) {
			if ([v isKindOfClass:NSPopUpButton.class] && [v.identifier isEqual:uid]) b = (NSPopUpButton *)v;
		});
		return b;
	};
	NSButton * (^button)(NSWindow *, NSString *) = ^(NSWindow *w, NSString *title) {
		__block NSButton *b;
		eachView(w.contentView, ^(NSView *v) {
			if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title isEqual:title]) b = (NSButton *)v;
		});
		return b;
	};
	void (^file)(NSView *, NSString *) = ^(NSView *v, NSString *n) {
		[self shot:v to:[png stringByReplacingOccurrencesOfString:@".png" withString:[n stringByAppendingString:@".png"]]];
	};
	// These are for this one
	void (^pick)(NSString *, NSString *) = ^(NSString *uid, NSString *title) {
		main(^{
			NSPopUpButton *b = menu(uid);
			[b selectItemWithTitle:title];
			[b sendAction:b.action to:b.target];
		});
		usleep(300000);
	};
	void (^press)(NSString *) = ^(NSString *title) {
		main(^{ [button(self.win.attachedSheet, title) performClick:nil]; });
		usleep(400000);
	};
	void (^type)(NSString *) = ^(NSString *s) {
		main(^{
			self.farField.stringValue = s;
			[NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:self.farField];
		});
	};
	NSString * (^is)(NSString *) = ^(NSString *uid) {
		__block NSString *s;
		main(^{ s = menu(uid).titleOfSelectedItem; });
		return s;
	};
	NSDictionary * (^disk)(NSString *) = ^NSDictionary *(NSString *uid) {
		for (NSDictionary *a in loadAccounts())
			if ([a[@"uid"] isEqual:uid]) return a;
		return nil;
	};
	void (^connect)(NSString *) = ^(NSString *uid) { main(^{ [self view:[self find:uid]]; }); };
	void (^leave)(NSString *, double) = ^(NSString *n, double most) {
		main(^{ [self disconnect:nil]; });
		expect(n, most, ^{ return (BOOL)(!self.home.hidden && !atomic_load(&gRunning)); });
	};
	void (^page)(NSString *) = ^(NSString *code) { // a sign-in page whose user is through at once
		NSString *end = @"https://remoteplay.dl.playstation.net/remoteplay/redirect?cid=1&code=";
		main(^{
			[self.sign.web loadHTMLString:[NSString stringWithFormat:@"<body>made up<script>location.href='%@%@'</script>", end, code]
			                      baseURL:[NSURL URLWithString:@"https://my.account.sony.com/"]];
		});
	};
	void (^log)(void) = ^{ // at the end of both parts
		want([@"what Sony would not have understood: " stringByAppendingString:f.wrong ?: @"nothing"], !f.wrong);
		fflush(log_);
		NSString *all = @(text ?: "");
		BOOL clean = YES;
		for (NSString *s in @[ @"token-", @"refresh-", kFakeCode, @(kFakeAccount).stringValue, kFakeOutside, @"a0a0a0a0", @"PS5-1" ])
			clean &= ![all containsString:s];
		want([NSString stringWithFormat:@"%lu letters in the log, no key, number or address among them", (unsigned long)all.length],
		     clean && all.length > 500);
		if (bad) printf("%s", all.UTF8String);
	};
	NSString *path = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
	    stringByAppendingPathComponent:@"local.ps5-view/accounts.plist"];
	if (!through)
		[NSThread detachNewThreadWithBlock:^{
			__block NSString *titles;
			main(^{ titles = [[menu(@"Main").itemArray valueForKey:@"title"] componentsJoinedByString:@" / "]; });
			want([@"the choice: " stringByAppendingString:titles],
			     [titles isEqual:@"Local / Online: PSN / Online: Home Address /  / Home Address… / Sign In to PSN…"] &&
			         [is(@"Main") isEqual:@"Local"] && [is(@"Second") isEqual:@"Local"]);

			// The address of the home
			pick(@"Main", @"Online: Home Address");
			__block BOOL ok;
			main(^{ ok = self.win.attachedSheet && !button(self.win.attachedSheet, @"Save").enabled; });
			want(@"without an address the app asks for it first", ok && [is(@"Main") isEqual:@"Local"]);
			type(@"not an address");
			main(^{ ok = !button(self.win.attachedSheet, @"Save").enabled; });
			want(@"not every text is one", ok);
			main(^{ [self.farFind performClick:nil]; });
			expect(@"Find fills in the outside address", 5, ^{
				return (BOOL)([self.farField.stringValue isEqual:kFakeOutside] && button(self.win.attachedSheet, @"Save").enabled);
			});
			main(^{ file(self.win.attachedSheet.contentView, @"-home"); });
			press(@"Cancel");
			want(@"Cancel changes nothing", [is(@"Main") isEqual:@"Local"] && !disk(@"Main")[@"home"]);
			pick(@"Main", @"Home Address…");
			type(@" 127.0.0.1 ");
			press(@"Save");
			NSDictionary *d = disk(@"Main");
			want(@"Save: the account is Online, on disk too",
			     [is(@"Main") isEqual:@"Online: Home Address"] && wayOf(d) == WAY_ADDRESS && [d[@"home"] isEqual:@"127.0.0.1"]);
			void (^status)(NSString *) = ^(NSString *s) {
				expect(s, 12, ^{
					[self poll];
					return [self.statusText.stringValue isEqual:s];
				});
			};
			self->_pollHidden = YES; // another window may cover this one, and then the app would ask only every 30 s
			status(@"PS5 is on: Test Game");
			console = 0;
			status(@"The PS5 doesn't answer at your home address");
			console = 620;
			status(@"PS5 is in rest mode");
			self->_pollHidden = NO;
			main(^{ ok = !self.powerBtn.hidden && [self->_seenAt isEqual:@"127.0.0.1"]; });
			want(@"it can be turned on from here", ok);
			console = 200;
			connect(@"Main");
			expect(@"Connect: the session is asked for at the home address", 8, ^{ return (BOOL)(sessions > 0 && self->_far); });
			leave(@"disconnected", 8);
			want(@"the address on the home network stays as it was", [disk(@"Main")[@"host"] isEqual:@"127.0.0.2"]);
			console = 0;
			sessions = 0;
			connect(@"Main");
			expect(@"without an answer about the status the app connects anyway", 10, ^{ return (BOOL)(sessions > 0); });
			leave(@"disconnected", 8);

			// Signing in to PSN
			[f heard];
			pick(@"Second", @"Online: PSN");
			main(^{ ok = self.sign.window.visible && !self.win.attachedSheet; });
			want(@"without a sign-in its window opens", ok && [is(@"Second") isEqual:@"Local"]);
			main(^{
				[self.sign.web loadHTMLString:@"<a id=a href='https://example.com/help'>made up</a>"
				                      baseURL:[NSURL URLWithString:@"https://my.account.sony.com/"]];
			});
			usleep(1500000);
			void (^run)(NSString *) = ^(NSString *js) {
				main(^{ [self.sign.web evaluateJavaScript:js completionHandler:nil]; });
				usleep(700000);
			};
			run(@"document.getElementById('a').click()");
			__block NSString *host;
			main(^{ host = self.sign.web.URL.host; });
			want([NSString stringWithFormat:@"a link to another site opens in the browser, the page stays: %@, %@", gOpened, host],
			     [gOpened.absoluteString isEqual:@"https://example.com/help"] && [host isEqual:@"my.account.sony.com"]);
			gOpened = nil;
			run(@"location.href = 'https://example.com/'");
			main(^{ host = self.sign.web.URL.host; });
			want(@"the page itself cannot lead away from Sony", !gOpened && [host isEqual:@"my.account.sony.com"]);
			want(@"nothing was asked so far", !f.heard.length);
			page(kFakeCode);
			expect(@"the sign-in of another account is refused", 6,
			       ^{ return [self.sign.text.stringValue hasPrefix:@"This was another PSN account"]; });
			main(^{ file(self.sign.window.contentView, @"-signin"); });
			NSString *heard = f.heard;
			want([@"PSN was asked: " stringByAppendingString:heard], [heard isEqual:@"sign-in who consoles"]);
			page(@"v3.wrong");
			expect(@"a code that PSN does not take", 6, ^{ return [self.sign.text.stringValue hasPrefix:@"PSN didn't accept"]; });
			main(^{ [self.sign.window performClose:nil]; });
			usleep(300000);
			main(^{ ok = !self.sign; });
			want(@"closed: nothing has changed", ok && [is(@"Second") isEqual:@"Local"] && !disk(@"Second")[@"psn"]);
			pick(@"Main", @"Online: PSN");
			page(kFakeCode);
			expect(@"signed in", 6, ^{ return (BOOL)(!self.sign && [self.homeMsg.stringValue hasPrefix:@"Signed in. PSN sees “PS5-1”"]); });
			d = disk(@"Main");
			want(@"the account is Online through PSN, on disk too", [is(@"Main") isEqual:@"Online: PSN"] && wayOf(d) == WAY_PSN &&
			                                                            [d[@"psn"][@"refresh"] length] &&
			                                                            [d[@"psn"][@"duid"] isEqual:[f duid:0]]);
			int mode = [[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil][NSFilePosixPermissions] intValue];
			want([NSString stringWithFormat:@"only this user can read the file: %o", mode], mode == 0600);
			main(^{
				ok = [self.statusText.stringValue hasPrefix:@"Online through PSN"] && self.powerBtn.hidden && !self->_state;
				[self.win setContentSize:NSMakeSize(1000, 700)];
				[self.win.contentView layoutSubtreeIfNeeded];
				file(self.win.contentView, @"");
			});
			want(@"its status is not asked: that would turn it on", ok && ![f.heard containsString:@"call"]);
			main(^{
				[self startIcon];
				[self menuNeedsUpdate:self.icon.menu];
				NSMutableArray *l = [NSMutableArray array];
				for (NSMenuItem *i in self.icon.menu.itemArray)
					if ([i.title hasPrefix:@"Connect"]) [l addObject:[NSString stringWithFormat:@"%@ (%@)", i.title, i.subtitle ?: @"-"]];
				host = [l componentsJoinedByString:@", "];
			});
			want([@"in the menu bar: " stringByAppendingString:host],
			     [host isEqual:@"Connect as Main (Online: PSN), Connect as Second (-)"]);
			log();
			printf("online done\n");
			fflush(stdout);
			exit(bad);
		}];
	else
		[NSThread detachNewThreadWithBlock:^{
			__block BOOL ok;
			NSString *whole = @"session call result offer accept result";
			void (^arrive)(NSString *, NSString *) = ^(NSString *n, NSString *with) {
				expect(n, 25, ^{ return (BOOL)(f.packets > 0); });
				NSString *s = f.heard;
				want([@"PSN was asked: " stringByAppendingString:s], [s isEqual:with]);
			};
			void (^off)(void) = ^{
				leave(@"disconnected", 12);
				expect(@"signed off at PSN", 8, ^{ return (BOOL)(!f.line); });
				NSString *s = f.heard;
				want([@"and left: " stringByAppendingString:s], [s isEqual:@"leave"]);
				f.packets = 0;
			};
			gCallWait = 0;
			[f heard];
			f.packets = 0;
			connect(@"Main");
			arrive(@"Connect: the PS5 gets the first packets", [@"consoles " stringByAppendingString:whole]);
			main(^{ ok = atomic_load(&gLive) && [self canType] && !gSession.connect_info.enable_keyboard; });
			want(@"typing is on, but the PS5 is not told: through PSN that would cost the picture", ok);
			want(@"however long the way takes, the picture gets 15 s from when the PS5 lets us in, and a pause in it 5",
			     !pictureLost(0, 0, 60) && !pictureLost(60, 0, 60.1) && !pictureLost(60, 0, 74) && pictureLost(60, 0, 76) &&
			         !pictureLost(60, 90, 94) && pictureLost(60, 90, 96));
			off();
			gCallWait = 5;
			double over = self->_lastEnd;
			connect(@"Main");
			expect(@"right after a session the PS5 is not called yet", 3,
			       ^{ return [self.status.stringValue hasPrefix:@"The PS5 is still closing"]; });
			NSString *early = f.heard;
			expect(@"then it is", 10, ^{ return (BOOL)(f.packets > 0); });
			want([NSString stringWithFormat:@"%.1f s after it", CACurrentMediaTime() - over],
			     over && !early.length && CACurrentMediaTime() - over >= 5);
			[f heard];
			off();
			gCallWait = 0;
			[f forget];
			connect(@"Main");
			arrive(@"with a key that is not good any more", [@"old-key renew consoles " stringByAppendingString:whole]);
			off();
			f.consoles = 2;
			connect(@"Main");
			arrive(@"with two PS5 the known one is called", [@"consoles " stringByAppendingString:whole]);
			off();
			main(^{
				NSMutableDictionary *p = [[self find:@"Main"][@"psn"] mutableCopy];
				p[@"duid"] = nil;
				[self find:@"Main"][@"psn"] = p;
			});
			connect(@"Main");
			expect(@"with two and none known the user is asked", 5, ^{ return (BOOL)(button(self.win.attachedSheet, @"Choose") != nil); });
			main(^{
				eachView(self.win.attachedSheet.contentView, ^(NSView *v) {
					if ([v isKindOfClass:NSPopUpButton.class]) [(NSPopUpButton *)v selectItemAtIndex:1];
				});
			});
			press(@"Choose");
			arrive(@"the chosen one", [@"consoles " stringByAppendingString:whole]);
			want(@"it is remembered",
			     [disk(@"Main")[@"psn"][@"duid"] isEqual:[f duid:1]] && [disk(@"Main")[@"psn"][@"ps5"] isEqual:@"PS5-2"]);
			f.consoles = 1;
			__block NSString *plain;
			main(^{
				self->_calls = 5; // it is there and says nothing more, for the fifth time
				[self noPicture];
				plain = self->_noUse;
				self->_noUse = nil;
				gVpn = 1;
			});
			NSString *seen = @"PSN finds the PS5, but the picture doesn't get through from this network. ";
			want(@"what to try without a VPN: another network",
			     [plain hasPrefix:[seen stringByAppendingString:@"Try another network"]] && ![plain containsString:@"VPN"]);
			expect(@"after the last try the list says why: the VPN", 12, ^{
				return (BOOL)(!self.home.hidden && [self.homeMsg.stringValue hasPrefix:[seen stringByAppendingString:@"A VPN is on"]]);
			});
			expect(@"signed off at PSN", 8, ^{ return (BOOL)(!f.line); });
			[f heard];
			f.packets = 0;
			f.walled = YES;
			connect(@"Main");
			expect(@"it says so while it looks for a way too", 8, ^{
				return (BOOL)([self.status.stringValue hasPrefix:@"Looking for a direct way"] &&
				              [self.status.stringValue containsString:@"A VPN is on"]);
			});
			main(^{ file(self.win.contentView, @"-vpn"); });
			leave(@"disconnected", 12);
			expect(@"signed off at PSN", 8, ^{ return (BOOL)(!f.line); });
			[f heard];
			f.walled = NO;
			gVpn = 0;
			f.asleep = YES;
			connect(@"Main");
			expect(@"a PS5 that does not come", 8, ^{ return [self.status.stringValue hasPrefix:@"Calling the PS5 through PSN"]; });
			main(^{ file(self.win.contentView, @"-calling"); });
			[f heard];
			off();
			f.asleep = NO;

			// The end of a sign-in
			[f forget];
			f.refuseSign = 400;
			connect(@"Main");
			expect(@"the sign-in is over: back to the list, which says so", 10,
			       ^{ return (BOOL)(!self.home.hidden && [self.homeMsg.stringValue hasPrefix:@"The PSN sign-in for “Main” is over"]); });
			f.refuseSign = 0;
			[f heard];
			connect(@"Main");
			main(^{
				ok = self.sign.window.visible && !atomic_load(&gRunning);
				gOpened = nil;
				[self.sign useBrowser:nil];
				ok = ok && [gOpened.host isEqual:@"auth.api.sonyentertainmentnetwork.com"];
				file(self.sign.window.contentView, @"-browser");
				self.sign.pasted.stringValue = @"https://my.account.sony.com/";
				[self.sign paste:nil];
				ok = ok && [self.sign.text.stringValue hasPrefix:@"This isn't the address"];
				self.sign.pasted.stringValue = [NSString
				    stringWithFormat:@" https://remoteplay.dl.playstation.net/remoteplay/redirect?code=%@&cid=2\n", kFakeCode];
				[self.sign paste:nil];
			});
			want(@"Connect asks for a new one, this time in the user's own browser", ok);
			arrive(@"and then goes on connecting", [@"sign-in who consoles consoles " stringByAppendingString:whole]);
			off();
			pick(@"Main", @"Sign Out of PSN");
			NSData *raw = [NSData dataWithContentsOfFile:path];
			want(@"signed out: no key is left on the Mac",
			     [is(@"Main") isEqual:@"Local"] && !disk(@"Main")[@"psn"] &&
			         ![[[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding] containsString:@"token"]);

			// Quitting while connected. The app ends by itself here, so the last lines are written on the way out
			pick(@"Main", @"Online: PSN");
			page(kFakeCode);
			expect(@"signed in once more", 6, ^{ return (BOOL)(!self.sign && wayOf([self find:@"Main"]) == WAY_PSN); });
			[f heard];
			f.packets = 0;
			connect(@"Main");
			arrive(@"connected once more", [@"consoles " stringByAppendingString:whole]);
			log();
			atexit_b(^{
				NSString *s = f.heard;
				want([@"quitting signs off at PSN too: " stringByAppendingString:s], [s isEqual:@"leave"]);
				printf("online done\n");
			});
			main(^{ soon(^{ [NSApp terminate:nil]; }); });
			sleep(15);
			want(@"the app has not quit", NO);
			exit(1);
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
- (void)hintSides:(NSString *)png { // what the line says for every side and every kind of trouble
	void (^want)(NSString *, NSString *, Blame, BOOL, BOOL) = ^(NSString *title, NSString *text, Blame by, BOOL lost, BOOL wifi) {
		[self.router setValue:@(wifi) forKey:@"wifi"];
		[self forgetNet];
		_hintOff = 0;
		for (int i = 0; i < 3; i++) [self noteLost:lost late:!lost need:.2 by:by];
		check(!self.hint.hidden && [self.hintTitle.stringValue isEqual:title] && [self.hintText.stringValue isEqual:text],
		      [NSString stringWithFormat:@"%@ | %@ | %@", self.hintTitle.stringValue, self.hintText.stringValue, self.hintYes.title]);
	};
	Blame none = {0, 0}, ps5 = {9, 1}, mac = {9, 8}, both = {9, 4};
	self.player.delay = .15;
	want(@"Frames are arriving late", @"", none, NO, YES);
	want(@"Frames are arriving late", @"", both, NO, YES);
	want(@"Frames are held up on the PS5's side", @"A cable to the PS5 helps most.", ps5, NO, YES);
	want(@"Frames are held up on the Mac's side", @"Check the Mac's cable.", mac, NO, NO);
	want(@"Frames are held up on the Mac's side", @"Turning AirDrop off or a cable to the Mac helps.", mac, NO, YES);
	[self shot:self.win.contentView to:png];
	want(@"The network is losing frames", @"The picture will reconnect.", none, YES, YES);
	want(@"The network is losing frames on the PS5's side", @"The picture will reconnect. A cable to the PS5 helps most.", ps5, YES, YES);
	want(@"The network is losing frames on the Mac's side", @"The picture will reconnect. Turning AirDrop off or a cable to the Mac helps.",
	     mac, YES, YES); // the longest one
	NSString * (^name)(NSString *) = ^(NSString *x) { return [png stringByReplacingOccurrencesOfString:@".png" withString:x]; };
	[self shot:self.win.contentView to:name(@"-long.png")];
	[self.win setFrame:NSMakeRect(0, 0, self.win.minSize.width, self.win.minSize.height) display:YES];
	[self.win.contentView layoutSubtreeIfNeeded];
	[self shot:self.win.contentView to:name(@"-small.png")];
	double wide = NSWidth(self.hintTitle.frame), full = self.hintTitle.intrinsicContentSize.width;
	check(wide >= full - 1 && NSMaxX(self.hint.frame) <= NSWidth(self.win.contentView.frame) && !self.hintYes.hidden,
	      [NSString stringWithFormat:@"in the smallest window the title is whole, %.0f of %.0f", wide, full]);
	[NSUserDefaults.standardUserDefaults setInteger:PICS - 1 forKey:@"picture"]; // nothing lighter is left
	want(@"The network is too weak right now", @"A cable to the PS5 helps most.", none, YES, YES);
	want(@"The network is too weak on the PS5's side", @"A cable to the PS5 helps most.", ps5, YES, YES);
	want(@"The network is too weak on the Mac's side", @"Check the Mac's cable.", mac, YES, NO);
	if (!gBad) printf("sides ok\n");
	fflush(stdout);
	exit(gBad);
}

- (void)hinttest:(NSString *)file net:(NSString *)net press:(NSString *)press out:(NSString *)png {
	if ([net isEqual:@"sides"]) {
		[self hintSides:png];
		return;
	}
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
	BOOL here = [net isEqual:@"late"]; // the router answers well when frames get lost, and late when they come late
	self.player.readWay = ^(Echoes *e) { fillEchoes(e, here ? .2 : .003); };
	double begin = CACurrentMediaTime();
	__block BOOL was = NO;
	__block int shown = 0;
	__block double at = 0;
	BOOL loss = [@[ @"loss", @"heal", @"weak" ] containsObject:net], late = [net isEqual:@"late"], live = [net isEqual:@"live"],
	     once = [net isEqual:@"once"], heal = [net isEqual:@"heal"];
	if ([NSProcessInfo.processInfo.arguments containsObject:@"mini"]) [self toggleMini:nil];
	[NSTimer
	    scheduledTimerWithTimeInterval:0.1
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
				                             if (![self.hintTitle.stringValue hasSuffix:here ? @"on the Mac's side" : @"on the PS5's side"])
					                             printf("FAIL the wrong side\n");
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
			BOOL seen = self.win.occlusionState & NSWindowOcclusionStateVisible; // macOS draws no frames in a covered window
			printf("%s frame on screen %d, expected about %d%s\n", abs(shown - want) <= rate / 2 ? "playback ok:" : "FAIL", shown, want,
			       seen ? "" : ", the window is covered");
			fflush(stdout);
			[NSApp terminate:nil];
		});
	}];
}

@end

#endif
