#ifdef CONSOLESHIFT_TESTS
#import "Fake.h"
#import "Web.h"
#include <CommonCrypto/CommonDigest.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdatomic.h>
#include <sys/socket.h>

NSString *const kFakeOutside = @"203.0.113.77";
NSString *const kFakeCode = @"v3.made-up-code";
const uint64_t kFakeAccount = 1234567890123456789;

static NSString *const kDesk = @"/auth.api.sonyentertainmentnetwork.com/2.0/oauth/token";
static NSString *const kLine = @"ws.fake.np.communication.playstation.net";
static NSString *const kAsk = @"/web.np.playstation.com/api/sessionManager/v1/remotePlaySessions";
static NSString *const kConsoles = @"/web.np.playstation.com/api/cloudAssistedNavigation/v2/users/me/";

@implementation Fake {
	NSMutableArray<NSString *> *_heard;
	NSString *_token, *_refresh, *_id;
	int _web, _stun, _ps5, _push, _keys, _said; // sockets, then: keys given out, messages the console has sent
	atomic_bool _told;                          // the PS5 knows where the Mac is
}

static int opened(int kind, int *port) {
	int s = socket(AF_INET, kind, 0);
	struct sockaddr_in at = {.sin_len = sizeof at, .sin_family = AF_INET, .sin_addr = {htonl(INADDR_LOOPBACK)}};
	socklen_t n = sizeof at;
	if (s < 0 || bind(s, (void *)&at, n) || getsockname(s, (void *)&at, &n) || (kind == SOCK_STREAM && listen(s, 20))) return -1;
	*port = ntohs(at.sin_port);
	return s;
}

static BOOL full(int s, void *to, size_t n) {
	for (size_t at = 0; at < n;) {
		ssize_t r = recv(s, (char *)to + at, n - at, 0);
		if (r <= 0) return NO;
		at += r;
	}
	return YES;
}

static NSString *base64(const void *b, size_t n) { return [[NSData dataWithBytes:b length:n] base64EncodedStringWithOptions:0]; }

- (BOOL)start {
	int web = 0, stun = 0, ps5 = 0;
	_heard = [NSMutableArray new];
	_push = -1;
	self.consoles = 1;
	_web = opened(SOCK_STREAM, &web);
	_stun = opened(SOCK_DGRAM, &stun);
	_ps5 = opened(SOCK_DGRAM, &ps5);
	if (_web < 0 || _stun < 0 || _ps5 < 0) return NO;
	gWebTo = [NSString stringWithFormat:@"127.0.0.1:%d", web];
	gStunAt = [NSString stringWithFormat:@"127.0.0.1:%d", stun];
	[NSThread detachNewThreadWithBlock:^{
		for (int s; (s = accept(self->_web, NULL, NULL)) >= 0;) {
			setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &(int){1}, sizeof(int));
			[NSThread detachNewThreadWithBlock:^{ [self serve:s]; }];
		}
	}];
	[NSThread detachNewThreadWithBlock:^{ [self tellAddress]; }];
	[NSThread detachNewThreadWithBlock:^{ [self beConsole]; }];
	return YES;
}

- (void)note:(NSString *)what {
	@synchronized(self) {
		[_heard addObject:what];
	}
}

- (NSString *)heard {
	@synchronized(self) {
		NSString *s = [_heard componentsJoinedByString:@" "];
		[_heard removeAllObjects];
		return s;
	}
}

- (void)need:(BOOL)ok what:(NSString *)what {
	if (!ok && !self.wrong) self.wrong = what;
}

- (void)forget {
	@synchronized(self) {
		_token = nil;
	}
}

- (NSData *)duid:(int)i {
	NSMutableData *d = [NSMutableData dataWithLength:32];
	memset(d.mutableBytes, 0xA0 + i, 32);
	return d;
}

static NSString *hex(NSData *d) {
	NSMutableString *s = [NSMutableString string];
	for (NSUInteger i = 0; i < d.length; i++) [s appendFormat:@"%02x", ((const uint8_t *)d.bytes)[i]];
	return s;
}

#pragma mark - The web server

- (void)serve:(int)s {
	NSMutableData *got = [NSMutableData data];
	NSData *stop = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
	NSRange head = {NSNotFound};
	uint8_t b[4096];
	while (head.location == NSNotFound) {
		ssize_t n = recv(s, b, sizeof b, 0);
		if (n <= 0) {
			close(s);
			return;
		}
		[got appendBytes:b length:n];
		head = [got rangeOfData:stop options:0 range:NSMakeRange(0, got.length)];
	}
	NSString *top = [[NSString alloc] initWithData:[got subdataWithRange:NSMakeRange(0, head.location)] encoding:NSUTF8StringEncoding];
	NSArray<NSString *> *lines = [top componentsSeparatedByString:@"\r\n"], *first = [lines[0] componentsSeparatedByString:@" "];
	NSMutableDictionary<NSString *, NSString *> *f = [NSMutableDictionary dictionary];
	for (NSString *l in [lines subarrayWithRange:NSMakeRange(1, lines.count - 1)]) {
		NSRange r = [l rangeOfString:@": "];
		if (r.length) f[[l substringToIndex:r.location].lowercaseString] = [l substringFromIndex:NSMaxRange(r)];
	}
	if ([f[@"upgrade"].lowercaseString isEqual:@"websocket"]) return [self carry:s path:first[1] fields:f];
	NSUInteger from = NSMaxRange(head), size = f[@"content-length"].integerValue;
	while (got.length < from + size) {
		ssize_t n = recv(s, b, sizeof b, 0);
		if (n <= 0) break;
		[got appendBytes:b length:n];
	}
	NSData *body = [got subdataWithRange:NSMakeRange(from, got.length - from)];
	NSString *text = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
	int code = 200;
	void (^then)(void) = nil;
	NSDictionary *a = [self answer:first[0] path:first[1] fields:f body:text code:&code then:&then];
	NSData *d = a ? [NSJSONSerialization dataWithJSONObject:a options:0 error:nil] : [NSData data];
	NSString *line = [NSString
	    stringWithFormat:@"HTTP/1.1 %d Made Up\r\nContent-Type: application/json\r\nContent-Length: %lu\r\nConnection: "
	                     @"close\r\n\r\n",
	                     code, (unsigned long)d.length];
	send(s, line.UTF8String, strlen(line.UTF8String), 0);
	send(s, d.bytes, d.length, 0);
	close(s);
	if (then) then();
}

- (NSDictionary *)answer:(NSString *)how
                    path:(NSString *)path
                  fields:(NSDictionary *)f
                    body:(NSString *)body
                    code:(int *)code
                    then:(void (^*)(void))then {
	NSString *key = f[@"authorization"], *token;
	@synchronized(self) {
		token = _token;
	}
	[self need:!f[@"cookie"] what:@"a cookie"];
	[self need:![f[@"user-agent"] containsString:@"ConsoleShift"] what:@"the name of this app"];
	if ([path hasPrefix:kDesk]) {
		[self need:[key hasPrefix:@"Basic "] what:@"a sign-in without the client"];
		if (self.refuseSign) {
			[self note:@"no-sign-in"];
			*code = self.refuseSign;
			return @{@"error" : @"invalid_grant"};
		}
		if ([how isEqual:@"GET"]) {
			[self note:@"who"];
			[self need:[path isEqual:[NSString stringWithFormat:@"%@/%@", kDesk, token]] what:@"whose key it is, with another key"];
			return @{@"user_id" : @(kFakeAccount).stringValue, @"online_id" : @"Test"};
		}
		BOOL begin = [body containsString:@"grant_type=authorization_code"];
		NSString *with = begin ? [@"code=" stringByAppendingString:kFakeCode]
		                       : [@"refresh_token=" stringByAppendingString:_refresh ?: @"-"];
		[self note:begin ? @"sign-in" : @"renew"];
		if (![[body componentsSeparatedByString:@"&"] containsObject:with]) {
			*code = 400;
			return @{@"error" : @"invalid_grant"};
		}
		@synchronized(self) {
			_keys++;
			_token = [NSString stringWithFormat:@"token-%d", _keys];
			_refresh = [NSString stringWithFormat:@"refresh-%d", _keys]; // the old one is of no use from now on
			return @{@"access_token" : _token, @"refresh_token" : _refresh, @"expires_in" : @3599, @"token_type" : @"bearer"};
		}
	}
	if (!token || ![key isEqual:[@"Bearer " stringByAppendingString:token]]) {
		[self note:@"old-key"];
		*code = 401;
		return @{@"error" : @{@"code" : @2240525, @"message" : @"Expired token"}};
	}
	if ([path hasPrefix:@"/mobile-pushcl.np.communication.playstation.net/np/serveraddr"]) return @{@"fqdn" : kLine};
	if ([path hasPrefix:[kConsoles stringByAppendingString:@"clients?platform=PS5"]]) {
		[self note:@"consoles"];
		NSMutableArray *l = [NSMutableArray array];
		for (int i = 0; i <= self.consoles; i++)
			[l addObject:@{
				@"duid" : hex([self duid:i]),
				@"device" : @{
					@"name" : i < self.consoles ? [NSString stringWithFormat:@"PS5-%d", i + 1] : @"PS5 without Remote Play",
					@"enabledFeatures" : i < self.consoles ? @[ @"cloudGame", @"remotePlay" ] : @[ @"cloudGame" ]
				}
			}];
		return @{@"clients" : l};
	}
	if ([path isEqual:[kConsoles stringByAppendingString:@"commands"]]) {
		[self note:@"call"];
		NSDictionary *what = [self read:body][@"commandDetail"];
		NSDictionary *more = [self read:what[@"parameters"][@"initialParams"]];
		[self need:[what[@"commandType"] isEqual:@"remotePlay"] && [more[@"sessionId"] isEqual:_id] &&
		           [more[@"accountId"] unsignedLongLongValue] == kFakeAccount
		      what:@"a call without its session or account"];
		NSString *which = what[@"duid"];
		if (!self.asleep) *then = ^{ [self join:which]; };
		return @{};
	}
	if (![path hasPrefix:kAsk]) {
		[self need:NO what:[@"another address: " stringByAppendingString:path]];
		*code = 404;
		return nil;
	}
	NSString *rest = [path substringFromIndex:kAsk.length];
	if ([how isEqual:@"POST"] && !rest.length) {
		[self note:@"session"];
		if (self.refuse) {
			_id = nil;
			*code = self.refuse;
			return @{@"error" : @{@"code" : @1}};
		}
		[self need:self.line what:@"a session without the line for messages"];
		_id = NSUUID.UUID.UUIDString.lowercaseString;
		*then = ^{
			[self tell:@"remotePlaySession:created" data:@{}];
			[self tell:@"rps:members:created" data:@{@"members" : @[ @{@"deviceUniqueId" : hex([self duid:-1])} ]}];
		};
		NSDictionary *me = @{@"accountId" : @(kFakeAccount).stringValue, @"platform" : @"REMOTE_PLAY"};
		return @{@"remotePlaySessions" : @[ @{@"sessionId" : _id, @"members" : @[ me ]} ]};
	}
	if ([how isEqual:@"GET"]) return @{@"remotePlaySessions" : @[]};
	// The library signs off also from a session that was refused, and then has no number for it
	[self need:[rest hasPrefix:[NSString stringWithFormat:@"/%@/", _id ?: @""]] what:@"another session"];
	if ([how isEqual:@"DELETE"]) {
		[self note:@"leave"];
		*then = ^{ [self tell:@"rps:members:deleted" data:@{}]; };
		*code = 204;
		return nil;
	}
	*then = [self hear:[self read:body][@"payload"]];
	return @{};
}

- (NSDictionary *)read:(NSString *)json {
	id d = [json isKindOfClass:NSString.class]
	           ? [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]
	           : nil;
	[self need:[d isKindOfClass:NSDictionary.class] what:@"a text that is no JSON"];
	return d;
}

#pragma mark - The PS5 and the messages

// A message for the PS5. What it does then comes back.
- (void (^)(void))hear:(NSString *)message {
	NSString * (^field)(NSString *) = ^NSString *(NSString *pattern) {
		NSRegularExpression *r = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
		NSTextCheckingResult *m = [r firstMatchInString:message options:0 range:NSMakeRange(0, message.length)];
		return m ? [message substringWithRange:[m rangeAtIndex:1]] : nil;
	};
	NSString *action = field(@"\"action\":\"(\\w+)\"");
	int number = field(@"\"reqId\":(\\d+)").intValue;
	[self need:[message hasPrefix:@"ver=1.0, type=text, body={"] && action && number what:@"a message in another form"];
	[self note:action.lowercaseString ?: @"?"];
	if ([action isEqual:@"OFFER"]) {
		[self need:[message containsString:kFakeOutside] what:@"an offer without the outside address"];
		[self need:field(@"\"type\":\"(LOCAL)\"") != nil what:@"an offer without the inside address"];
		return ^{ // a firewall on the Mac lets the PS5's packets in only after one of the Mac's own
			for (int i = 0; i < 50 && !self.early && !self.walled; i++) usleep(10000);
			[self need:self.early || self.walled what:@"an offer before the first packet to the PS5"];
			self->_told = YES;
			[self say:@"RESULT" number:number with:nil];
		};
	}
	if (![action isEqual:@"ACCEPT"]) return nil;
	return ^{
		[self say:@"RESULT" number:number with:nil];
		[self say:@"ACCEPT" number:0 with:nil];
	};
}

- (void)say:(NSString *)action number:(int)n with:(NSString *)request {
	if (!n) n = ++_said;
	NSString *json = [NSString
	    stringWithFormat:@"{\"action\":\"%@\",\"reqId\":%d,\"error\":0,\"connRequest\":%@}", action, n, request ?: @"{}"];
	NSString *payload = [@"ver=1.0, type=text, body=" stringByAppendingString:json];
	[self tell:@"rps:sessionMessage:created" data:@{@"sessionMessage" : @{@"channel" : @"remote_play:1", @"payload" : payload}}];
}

// The call has reached the PS5: it joins, hands over what the pairing needs, and offers its addresses
- (void)join:(NSString *)duid {
	_told = NO;
	self.early = 0;
	uint8_t key[20];
	for (int i = 0; i < 20; i++) key[i] = i * 7 + 1;
	NSString *once = base64(key, 16);
	[self tell:@"rps:members:created" data:@{@"members" : @[ @{@"deviceUniqueId" : duid ?: @"", @"platform" : @"PS5"} ]}];
	[self tell:@"rps:customData1:updated" data:@{@"customData1" : base64(once.UTF8String, once.length)}];
	struct sockaddr_in at;
	socklen_t n = sizeof at;
	getsockname(_ps5, (void *)&at, &n);
	NSString *way = @"{\"type\":\"%@\",\"addr\":\"127.0.0.1\",\"mappedAddr\":\"0.0.0.0\",\"port\":%d,\"mappedPort\":0}";
	// Nobody is at the first address. And the PS5 leaves out the value of localPeerAddr, which is no proper JSON.
	NSString *all = [NSString stringWithFormat:@"%@,%@", [NSString stringWithFormat:way, @"STATIC", 1],
	                                           [NSString stringWithFormat:way, @"LOCAL", ntohs(at.sin_port)]];
	[self say:@"OFFER"
	    number:0
	      with:[NSString stringWithFormat:@"{\"sid\":4711,\"peerSid\":0,\"skey\":\"%@\",\"natType\":2,\"candidate\":[%@],"
	                                      @"\"defaultRouteMacAddr\":\"00:00:00:00:00:00\",\"localPeerAddr\":,\"localHashedId\":\"%@\"}",
	                                      once, all, base64(key, 20)]];
}

// Its end of the way: every question gets an answer, and one comes back. All other packets are the connection itself.
- (void)beConsole {
	uint8_t b[2048];
	for (;;) {
		struct sockaddr_in from;
		socklen_t n = sizeof from;
		ssize_t size = recvfrom(_ps5, b, sizeof b, 0, (void *)&from, &n);
		if (size < 0) return;
		if (self.walled) continue;
		if (size != 88 || (b[0] != 6 && b[0] != 7)) {
			self.packets++;
			continue;
		}
		if (b[0] == 7) continue;
		if (!_told) {
			self.early++;
			if (!self.hasty) continue;
		}
		b[0] = 7;
		sendto(_ps5, b, 88, 0, (void *)&from, n);
		uint8_t ask[88] = {6};
		arc4random_buf(ask + 0x4b, 5);
		sendto(_ps5, ask, 88, 0, (void *)&from, n);
	}
}

- (void)tellAddress {
	uint8_t b[512], a[32] = {1, 1, 0, 12};
	for (;;) {
		struct sockaddr_in from;
		socklen_t n = sizeof from;
		ssize_t size = recvfrom(_stun, b, sizeof b, 0, (void *)&from, &n);
		if (size < 0) return;
		if (size < 20 || b[0] || b[1] != 1) continue;
		memcpy(a + 4, b + 4, 16);
		uint8_t about[] = {0, 0x20, 0, 8, 0, 1};
		memcpy(a + 20, about, 6);
		memcpy(a + 26, &from.sin_port, 2);
		inet_pton(AF_INET, kFakeOutside.UTF8String, a + 28);
		for (int i = 0; i < 6; i++) a[26 + i] ^= b[4 + (i < 2 ? i : i - 2)]; // hidden from routers that rewrite addresses
		sendto(_stun, a, sizeof a, 0, (void *)&from, n);
	}
}

#pragma mark - The line for messages, a WebSocket

- (void)carry:(int)s path:(NSString *)path fields:(NSDictionary<NSString *, NSString *> *)f {
	NSString *token;
	@synchronized(self) {
		token = _token;
	}
	[self need:[path isEqual:[NSString stringWithFormat:@"/%@/np/pushNotification", kLine]] what:@"another line for messages"];
	[self need:[f[@"sec-websocket-protocol"] isEqual:@"np-pushpacket"] what:@"the line without its protocol"];
	if (![f[@"authorization"] isEqual:[@"Bearer " stringByAppendingString:token ?: @"-"]]) {
		[self note:@"old-key"];
		const char *no = "HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
		send(s, no, strlen(no), 0);
		close(s);
		return;
	}
	NSString *key = [f[@"sec-websocket-key"] stringByAppendingString:@"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"];
	uint8_t sum[CC_SHA1_DIGEST_LENGTH];
	CC_SHA1(key.UTF8String, (CC_LONG)strlen(key.UTF8String), sum);
	NSString *yes = [NSString stringWithFormat:@"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
	                                           @"Sec-WebSocket-Accept: %@\r\nSec-WebSocket-Protocol: np-pushpacket\r\n\r\n",
	                                           base64(sum, sizeof sum)];
	@synchronized(self) {
		_push = s;
	}
	self.line = YES;
	send(s, yes.UTF8String, strlen(yes.UTF8String), 0);
	for (uint8_t h[2]; full(s, h, 2);) {
		uint8_t size[2], mask[4] = {0}, d[4096];
		size_t n = h[1] & 127;
		if (n == 126 && full(s, size, 2)) n = size[0] << 8 | size[1];
		if (n > sizeof d || (h[1] & 128 && !full(s, mask, 4)) || !full(s, d, n)) break;
		for (size_t i = 0; i < n; i++) d[i] ^= mask[i & 3];
		if ((h[0] & 15) == 8) break;
		if ((h[0] & 15) != 9) continue;
		self.pings++;
		[self frame:[NSData dataWithBytes:d length:n] kind:10];
	}
	@synchronized(self) {
		if (_push == s) _push = -1, self.line = NO;
		close(s);
	}
}

- (void)frame:(NSData *)d kind:(int)kind {
	uint8_t head[4] = {0x80 | kind, MIN(d.length, 126), d.length >> 8, d.length & 255};
	NSMutableData *all = [NSMutableData dataWithBytes:head length:d.length < 126 ? 2 : 4];
	[all appendData:d];
	@synchronized(self) {
		if (_push >= 0) send(_push, all.bytes, all.length, 0);
	}
}

- (void)tell:(NSString *)type data:(NSDictionary *)data {
	NSDictionary *to = @{@"accountId" : @(kFakeAccount).stringValue, @"onlineId" : @"Test"};
	NSDictionary *all = @{@"dataType" : [@"psn:sessionManager:sys:" stringByAppendingString:type], @"to" : to, @"body" : @{@"data" : data}};
	[self frame:[NSJSONSerialization dataWithJSONObject:all options:0 error:nil] kind:1];
}

@end
#endif
