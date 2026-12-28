#import "PSN.h"
#import "Log.h"
#import "Web.h"
#import "Router.h"
#include <arpa/inet.h>
#include <net/if.h>
#include <netdb.h>
#include <poll.h>
#include <sys/resource.h>

// Sony's own Remote Play app introduces itself with these to the sign-in page, and so does every other client, chiaki-ng among them. They
// are the same for everybody and open nothing without the user's sign-in.
static NSString *const kID = @"ba495a24-818c-472b-b12d-ff231c1b5745", *const kPass = @"mvaiZkRsAsI1IBkY";
static NSString *const kDesk = @"https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/";
static NSString *const kBack = @"https://remoteplay.dl.playstation.net/remoteplay/redirect";
static NSString *const kMay = @"psn:clientapp referenceDataService:countryConfig.read pushNotification:webSocket.desktop.connect "
                              @"sessionManager:remotePlaySession.system.update";

static NSString *form(NSDictionary<NSString *, NSString *> *what) {
	NSMutableCharacterSet *plain = [NSMutableCharacterSet characterSetWithCharactersInString:@"-._~"];
	[plain addCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"];
	NSMutableArray *all = [NSMutableArray array];
	for (NSString *k in what)
		[all addObject:[NSString stringWithFormat:@"%@=%@", k, [what[k] stringByAddingPercentEncodingWithAllowedCharacters:plain]]];
	return [all componentsJoinedByString:@"&"];
}

NSURL *psnPage(void) {
	char duid[CHIAKI_DUID_STR_SIZE + 1] = {0};
	size_t size = sizeof duid;
	if (chiaki_holepunch_generate_client_device_uid(duid, &size) != CHIAKI_ERR_SUCCESS) return nil;
	NSDictionary *what = @{
		@"service_entity" : @"urn:service-entity:psn",
		@"response_type" : @"code",
		@"client_id" : kID,
		@"redirect_uri" : kBack,
		@"scope" : kMay,
		@"request_locale" : @"en_US",
		@"ui" : @"pr",
		@"service_logo" : @"ps",
		@"layout_type" : @"popup",
		@"smcid" : @"remoteplay",
		@"prompt" : @"always",
		@"PlatformPrivacyWs1" : @"minimal",
		@"duid" : @(duid)
	};
	return [NSURL URLWithString:[NSString stringWithFormat:@"%@authorize?%@", kDesk, form(what)]];
}

NSString *psnCode(NSURL *url) {
	if (![url.absoluteString hasPrefix:kBack]) return nil;
	for (NSURLQueryItem *i in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
		if ([i.name isEqual:@"code"] && i.value.length) return i.value;
	return nil;
}

BOOL psnOwn(NSURL *url) {
	NSString *host = [@"." stringByAppendingString:url.host.lowercaseString ?: @""];
	if (![url.scheme isEqual:@"https"]) return NO;
	for (NSString *end in @[ @".sony.com", @".playstation.com", @".playstation.net", @".sonyentertainmentnetwork.com" ])
		if ([host hasSuffix:end]) return YES;
	return NO;
}

#pragma mark - Signing in

static NSDictionary *askDesk(NSString *where, NSString *body, PsnEnd *end) {
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kDesk stringByAppendingString:where]]];
	NSData *who = [[NSString stringWithFormat:@"%@:%@", kID, kPass] dataUsingEncoding:NSUTF8StringEncoding];
	[r setValue:[@"Basic " stringByAppendingString:[who base64EncodedStringWithOptions:0]] forHTTPHeaderField:@"Authorization"];
	[r setValue:body ? @"application/x-www-form-urlencoded" : @"application/json" forHTTPHeaderField:@"Content-Type"];
	[r setValue:@"Mozilla/5.0" forHTTPHeaderField:@"User-Agent"]; // as every other client here
	if (body) r.HTTPMethod = @"POST", r.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
	long code = 0;
	NSData *d = webAsk(r, 15, &code);
	NSDictionary *j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
	if (code != 200) LogLine(@"PSN sign-in: %@", d ? [NSString stringWithFormat:@"refused with %ld", code] : @"no answer");
	*end = !d ? PSN_OFFLINE : code == 400 || code == 401 ? PSN_SIGNIN : code != 200 ? PSN_REFUSED : PSN_OK;
	if (*end == PSN_OK && ![j isKindOfClass:NSDictionary.class]) *end = PSN_REFUSED;
	return *end == PSN_OK ? j : nil;
}

static NSString *text(NSDictionary *d, NSString *key) { return [d[key] isKindOfClass:NSString.class] ? d[key] : @""; }

static PsnEnd sign(NSString *kind, NSString *key, NSString *value, NSDictionary **out) {
	PsnEnd end;
	NSDictionary *j = askDesk(@"token", form(@{@"grant_type" : kind, key : value, @"scope" : kMay, @"redirect_uri" : kBack}), &end);
	if (end != PSN_OK) return end;
	NSString *token = text(j, @"access_token"), *refresh = text(j, @"refresh_token");
	double seconds = [j[@"expires_in"] respondsToSelector:@selector(doubleValue)] ? [j[@"expires_in"] doubleValue] : 0;
	if (!token.length) return PSN_REFUSED;
	if (!refresh.length && [key isEqual:@"refresh_token"]) refresh = value; // the old one goes on
	*out = @{@"token" : token, @"refresh" : refresh, @"until" : [NSDate dateWithTimeIntervalSinceNow:seconds]};
	return PSN_OK;
}

PsnEnd psnBegin(NSString *code, NSDictionary **out) { return sign(@"authorization_code", @"code", code, out); }

PsnEnd psnRenew(NSDictionary *old, NSDictionary **out) {
	NSString *refresh = text(old, @"refresh");
	return refresh.length ? sign(@"refresh_token", @"refresh_token", refresh, out) : PSN_SIGNIN;
}

PsnEnd psnWho(NSString *token, NSData **account) {
	PsnEnd end;
	NSCharacterSet *safe = NSCharacterSet.URLPathAllowedCharacterSet;
	NSDictionary *j = askDesk([@"token/" stringByAppendingString:[token stringByAddingPercentEncodingWithAllowedCharacters:safe]], nil,
	                          &end);
	if (end != PSN_OK) return end;
	uint64_t n = strtoull([NSString stringWithFormat:@"%@", j[@"user_id"] ?: @""].UTF8String, NULL, 10);
	if (!n) return PSN_REFUSED;
	n = CFSwapInt64HostToLittle(n);
	*account = [NSData dataWithBytes:&n length:8];
	return PSN_OK;
}

#pragma mark - Consoles

static ChiakiLog *quietLog(void) {
	static ChiakiLog log;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ chiaki_log_init(&log, CHIAKI_LOG_INFO | CHIAKI_LOG_WARNING | CHIAKI_LOG_ERROR, chiakiLog, NULL); });
	return &log;
}

PsnEnd psnConsoles(NSString *token, NSArray<NSDictionary *> **list) {
	ChiakiHolepunchDeviceInfo *all = NULL;
	size_t n = 0;
	ChiakiErrorCode e = chiaki_holepunch_list_devices(token.UTF8String, CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS5, &all, &n, quietLog());
	if (e != CHIAKI_ERR_SUCCESS) return e == CHIAKI_ERR_NETWORK ? PSN_OFFLINE : PSN_REFUSED;
	NSMutableArray *found = [NSMutableArray array];
	for (size_t i = 0; i < n; i++) {
		if (!all[i].remoteplay_enabled) continue;
		char name[sizeof all[i].device_name + 1] = {0};
		memcpy(name, all[i].device_name, sizeof all[i].device_name);
		NSString *called = @(name);
		[found addObject:@{
			@"duid" : [NSData dataWithBytes:all[i].device_uid length:sizeof all[i].device_uid],
			@"ps5" : called.length ? called : @"PS5"
		}];
	}
	chiaki_holepunch_free_device_list(&all);
	LogLine(@"PSN knows %zu consoles, %lu of them with Remote Play", n, (unsigned long)found.count);
	*list = found;
	return found.count ? PSN_OK : PSN_NONE;
}

#pragma mark - The way to the PS5

// The library waits for up to half a minute at a time, and in rare cases for good. So it works on a thread of its own, and whoever is tired
// of waiting leaves it there: it cleans up after itself.
@interface Reach : NSObject {
  @public
	ChiakiHolepunchSession _way;
	BOOL _over, _left; // the way is found or not; nobody waits for it any more
	PsnStep _at;
	ChiakiErrorCode _end;
}
@end
@implementation Reach

- (BOOL)go:(PsnStep)step tell:(void (^)(PsnStep))tell {
	@synchronized(self) {
		if (_left) return NO;
		_at = step;
	}
	tell(step);
	return YES;
}

- (void)walk:(NSString *)token to:(NSData *)duid tell:(void (^)(PsnStep))tell done:(dispatch_semaphore_t)done {
	ChiakiHolepunchSession w = chiaki_holepunch_session_init(token.UTF8String, quietLog());
	ChiakiErrorCode e = w ? CHIAKI_ERR_SUCCESS : CHIAKI_ERR_MEMORY;
	@synchronized(self) {
		_way = w;
	}
	if (!e && ![self go:PSN_ASKING tell:tell]) e = CHIAKI_ERR_CANCELED;
	if (!e) e = chiaki_holepunch_session_create(w);
	if (!e) e = holepunch_session_create_offer(w);
	if (!e && ![self go:PSN_WAKING tell:tell]) e = CHIAKI_ERR_CANCELED;
	if (!e) e = chiaki_holepunch_session_start(w, duid.bytes, CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS5);
	if (!e && ![self go:PSN_PUNCHING tell:tell]) e = CHIAKI_ERR_CANCELED;
	if (!e) e = chiaki_holepunch_session_punch_hole(w, CHIAKI_HOLEPUNCH_PORT_TYPE_CTRL);
	BOOL drop;
	@synchronized(self) {
		_end = e;
		_over = YES;
		drop = w && (e || _left);
		if (drop) _way = NULL;
	}
	dispatch_semaphore_signal(done); // before cleaning up: after some failures the library waits there for a lock it holds itself
	if (drop) psnDrop(w);
}

- (void)stop {
	@synchronized(self) {
		if (_way && !_over) chiaki_holepunch_main_thread_cancel(_way, false);
	}
}

- (ChiakiHolepunchSession)take {
	@synchronized(self) {
		_left = YES;
		ChiakiHolepunchSession w = _over ? _way : NULL;
		if (_over) _way = NULL;
		return w;
	}
}

@end

void psnDrop(ChiakiHolepunchSession way) {
	chiaki_holepunch_session_fini(way);
	int s = *chiaki_get_holepunch_sock(way, CHIAKI_HOLEPUNCH_PORT_TYPE_CTRL);
	if (s >= 0) close(s); // only a session would have closed it
	free(way);            // the library leaves this to nobody
}

ChiakiHolepunchSession psnReach(NSString *token, NSData *duid, BOOL (^want)(void), void (^step)(PsnStep), PsnEnd *end) {
	*end = PSN_NONE;
	if (duid.length != 32) return NULL;
	// Behind some networks the way is found by trying hundreds of ports, and an app gets only 256 files and sockets to begin with
	struct rlimit files;
	if (!getrlimit(RLIMIT_NOFILE, &files) && files.rlim_cur < 1000) {
		files.rlim_cur = MIN(1000, files.rlim_max);
		setrlimit(RLIMIT_NOFILE, &files);
	}
	Reach *r = [Reach new];
	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	NSThread *t = [[NSThread alloc] initWithBlock:^{
		@autoreleasepool {
			[r walk:token to:duid tell:step done:done];
		}
	}];
	t.name = @"psn";
	t.stackSize = 4 << 20;
	t.qualityOfService = NSQualityOfServiceUserInitiated;
	[t start];
	while (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10))) {
		if (want()) continue;
		[r stop];
		webStop();
		dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC));
		break;
	}
	ChiakiHolepunchSession way = [r take];
	if (!want()) {
		if (way) dispatch_async(dispatch_get_global_queue(0, 0), ^{ psnDrop(way); });
		*end = PSN_STOPPED;
		return NULL;
	}
	if (way) {
		*end = PSN_OK;
		return way;
	}
	PsnStep at = r->_at;
	ChiakiErrorCode e = r->_end;
	*end = e == CHIAKI_ERR_HOST_DOWN                            ? PSN_ASLEEP
	       : at == PSN_PUNCHING || e == CHIAKI_ERR_HOST_UNREACH ? PSN_NOWAY
	       : e == CHIAKI_ERR_NETWORK || e == CHIAKI_ERR_TIMEOUT ? PSN_OFFLINE
	                                                            : PSN_REFUSED;
	LogLine(@"no way through PSN: %s at step %d", chiaki_error_string(e), at);
	return NULL;
}

#pragma mark - The address of this home

// One answer of a STUN server: 1 with the address in `out`, 0 if this is none
static BOOL stunSays(const uint8_t *b, ssize_t n, const uint8_t *id, char out[INET_ADDRSTRLEN]) {
	if (n < 20 || b[0] != 1 || b[1] != 1 || memcmp(b + 4, id, 16)) return NO;
	for (ssize_t i = 20; i + 12 <= n;) {
		int kind = b[i] << 8 | b[i + 1], size = b[i + 2] << 8 | b[i + 3];
		if ((kind == 0x20 || kind == 1) && size >= 8 && b[i + 5] == 1) {
			uint8_t ip[4];
			for (int k = 0; k < 4; k++) ip[k] = b[i + 8 + k] ^ (kind == 0x20 ? id[k] : 0);
			return inet_ntop(AF_INET, ip, out, INET_ADDRSTRLEN) != NULL;
		}
		i += 4 + ((size + 3) & ~3);
	}
	return NO;
}

NSString *homeAddress(NSString *inside) {
	char card[IF_NAMESIZE] = "", found[INET_ADDRSTRLEN];
	struct in_addr to;
	unsigned n = inet_pton(AF_INET, inside.UTF8String ?: "", &to) == 1 ? cardFor(to, card) : 0;
	int s = socket(AF_INET, SOCK_DGRAM, 0);
	if (s < 0) return nil;
	if (n) setsockopt(s, IPPROTO_IP, IP_BOUND_IF, &n, sizeof n); // or a VPN answers with its own address
	uint8_t ask[20] = {0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42}, b[512];
	arc4random_buf(ask + 8, 12);
	NSString *address = nil;
	for (NSString *one in [stunServers() componentsSeparatedByString:@"\n"]) {
		NSArray<NSString *> *p = [one componentsSeparatedByString:@":"];
		struct addrinfo want = {.ai_family = AF_INET, .ai_socktype = SOCK_DGRAM}, *at = NULL;
		if (p.count != 2 || getaddrinfo(p[0].UTF8String, p[1].UTF8String, &want, &at) || !at) continue;
		for (int turn = 0; turn < 3 && !address; turn++) {
			sendto(s, ask, sizeof ask, 0, at->ai_addr, at->ai_addrlen);
			struct pollfd f = {s, POLLIN};
			if (poll(&f, 1, 700) > 0 && stunSays(b, recv(s, b, sizeof b, 0), ask + 4, found)) address = @(found);
		}
		freeaddrinfo(at);
		if (address) break;
	}
	close(s);
	return address;
}
