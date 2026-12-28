// The calls of curl that chiaki-ng's internet part makes, made with macOS's own network code. The declarations come with Apple's tools, the
// library itself is not linked. Only Sony's servers are ever asked, without cookies, stored passwords, a cache or jumps to other addresses.
#import "Web.h"
#include <curl/curl.h>
#include <fcntl.h>
#include <stdatomic.h>

#ifdef CONSOLESHIFT_TESTS
NSString *gWebTo, *gStunAt;
#endif
static atomic_int gRound;

void webStop(void) { gRound++; }
int webRound(void) { return gRound; }

// A short list of ones known for years: the long public one the library would load has broken servers in it, and one more place would learn
// that somebody is about to play.
NSString *stunServers(void) {
#ifdef CONSOLESHIFT_TESTS
	// The library asks up to four and then goes on with its own list, which is on the internet
	if (gStunAt)
		return [@"" stringByPaddingToLength:6 * (gStunAt.length + 1) withString:[gStunAt stringByAppendingString:@"\n"] startingAtIndex:0];
#endif
	return @"stun.cloudflare.com:3478\nstun.l.google.com:19302\nstun1.l.google.com:19302\nstun.moonlight-stream.org:3478\n";
}

static NSData *known(NSString *url) {
	if (![url hasPrefix:@"https://raw.githubusercontent.com/pradt2/always-online-stun/"]) return nil;
	return [([url hasSuffix:@"valid_hosts.txt"] ? stunServers() : @"\n") dataUsingEncoding:NSUTF8StringEncoding];
}

// Where to really ask: nil if this is no server of Sony
static NSURL *allowed(NSURL *url) {
	NSString *host = url.host.lowercaseString;
	BOOL safe = [url.scheme isEqual:@"https"] || [url.scheme isEqual:@"wss"], sony = NO;
	for (NSString *end in @[ @".playstation.net", @".playstation.com", @".sonyentertainmentnetwork.com" ])
		if ([host hasSuffix:end]) sony = YES;
	if (!safe || !sony) return nil;
#ifdef CONSOLESHIFT_TESTS
	if (gWebTo) {
		NSString *rest = [url.absoluteString substringFromIndex:url.scheme.length + 3];
		return [NSURL URLWithString:[NSString stringWithFormat:@"%@://%@/%@", [url.scheme isEqual:@"wss"] ? @"ws" : @"http", gWebTo, rest]];
	}
#endif
	return url;
}

static NSURLSessionConfiguration *quiet(void) {
	NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
	c.HTTPCookieStorage = nil;
	c.HTTPShouldSetCookies = NO;
	c.URLCache = nil;
	c.URLCredentialStorage = nil;
	c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
	// The name the library gives itself in most of its questions. Without one macOS would add the name and version of this app.
	c.HTTPAdditionalHeaders = @{@"User-Agent" : @"RpNetHttpUtilImpl", @"Accept" : @"*/*"};
	return c;
}

#pragma mark - A question and its answer

@interface Stay : NSObject <NSURLSessionTaskDelegate>
@end
@implementation Stay
// A token must not follow a jump to another address
- (void)URLSession:(NSURLSession *)s
                          task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)r
                    newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))go {
	go(nil);
}
@end

static NSData *ask(NSURLRequest *question, double seconds, long *code, NSInteger *wrong, BOOL (^stop)(void)) {
	static NSURLSession *all;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ all = [NSURLSession sessionWithConfiguration:quiet() delegate:[Stay new] delegateQueue:nil]; });
	*code = 0;
	*wrong = 0;
	NSURL *to = allowed(question.URL);
	if (!to) {
		*wrong = NSURLErrorUnsupportedURL;
		return nil;
	}
	NSMutableURLRequest *r = [question mutableCopy];
	r.URL = to;
	r.timeoutInterval = seconds;
	__block NSData *answer;
	__block NSHTTPURLResponse *response;
	__block NSError *error;
	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	NSURLSessionDataTask *task = [all dataTaskWithRequest:r
	                                    completionHandler:^(NSData *d, NSURLResponse *a, NSError *e) {
		                                    answer = d;
		                                    response = (NSHTTPURLResponse *)a;
		                                    error = e;
		                                    dispatch_semaphore_signal(done);
	                                    }];
	[task resume];
	double end = CFAbsoluteTimeGetCurrent() + seconds;
	while (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10))) {
		BOOL enough = stop();
		if (!enough && CFAbsoluteTimeGetCurrent() < end) continue;
		*wrong = enough ? NSURLErrorCancelled : NSURLErrorTimedOut;
		[task cancel];
		return nil; // what the task still says goes to variables of its own
	}
	*wrong = error.code;
	if (error) return nil;
	*code = response.statusCode;
	return answer ?: [NSData data];
}

NSData *webAsk(NSURLRequest *question, double seconds, long *code) {
	NSInteger wrong;
	int round = gRound;
	return ask(question, seconds, code, &wrong, ^BOOL { return gRound != round; });
}

#pragma mark - curl

@interface Frame : NSObject {
  @public
	NSData *_data;
	int _kind;
	size_t _taken;
}
@end
@implementation Frame
@end

@interface Web : NSObject <NSURLSessionWebSocketDelegate> {
  @public
	NSString *_url, *_method;
	struct curl_slist *_headers;
	const char *_body;
	long _limit, _patience, _code;
	BOOL _strict, _socket;
	curl_write_callback _write;
	void *_writeTo;
	curl_xferinfo_callback _progress;
	void *_progressFor;
	int _round;
	// A WebSocket: what came waits in `_frames`, and `_bell` can be read while something does
	NSURLSession *_line;
	NSURLSessionWebSocketTask *_task;
	NSMutableArray<Frame *> *_frames;
	struct curl_ws_frame _about;
	int _bell[2];
	BOOL _open, _over;
	NSInteger _wrong;
	dispatch_semaphore_t _news;
}
@end

@implementation Web

- (NSMutableURLRequest *)request {
	NSURL *url = _url ? [NSURL URLWithString:_url] : nil;
	if (!url) return nil;
	NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
	for (struct curl_slist *h = _headers; h; h = h->next) {
		NSString *line = @(h->data);
		NSUInteger at = [line rangeOfString:@":"].location;
		if (at == NSNotFound) continue;
		NSString *name = [line substringToIndex:at];
		// macOS writes these itself
		if ([@[ @"host", @"connection", @"content-length" ] containsObject:name.lowercaseString]) continue;
		[r setValue:[[line substringFromIndex:at + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
		    forHTTPHeaderField:name];
	}
	if (_body) r.HTTPBody = [NSData dataWithBytes:_body length:strlen(_body)];
	r.HTTPMethod = _method ?: _body ? @"POST" : @"GET";
	return r;
}

// The session is taken off Sony's list also when the user has just given up
- (BOOL)enough {
	if (gRound != _round && ![_method isEqual:@"DELETE"]) return YES;
	return _progress && _progress(_progressFor, 0, 0, 0, 0);
}

- (CURLcode)why:(NSInteger)error {
	switch (error) {
		case NSURLErrorCancelled: return CURLE_ABORTED_BY_CALLBACK;
		case NSURLErrorTimedOut: return CURLE_OPERATION_TIMEDOUT;
		case NSURLErrorCannotFindHost:
		case NSURLErrorDNSLookupFailed: return CURLE_COULDNT_RESOLVE_HOST;
		case NSURLErrorSecureConnectionFailed: return CURLE_SSL_CONNECT_ERROR;
		case NSURLErrorServerCertificateHasBadDate:
		case NSURLErrorServerCertificateUntrusted:
		case NSURLErrorServerCertificateHasUnknownRoot:
		case NSURLErrorServerCertificateNotYetValid: return CURLE_PEER_FAILED_VERIFICATION;
		case NSURLErrorUnsupportedURL: return CURLE_UNSUPPORTED_PROTOCOL;
		default: return CURLE_COULDNT_CONNECT;
	}
}

- (CURLcode)perform {
	NSMutableURLRequest *r = [self request];
	if (!r) return CURLE_URL_MALFORMAT;
	if (_socket) return [self dial:r];
	NSInteger wrong = 0;
	NSData *answer = known(_url);
	_code = 200;
	double limit = [_method isEqual:@"DELETE"] ? 3 : _limit ?: 30;
	if (!answer) answer = ask(r, limit, &_code, &wrong, ^BOOL { return [self enough]; });
	if (!answer) return [self why:wrong];
	if (_strict && _code >= 400) return CURLE_HTTP_RETURNED_ERROR;
	if (_write && answer.length && _write((char *)answer.bytes, 1, answer.length, _writeTo) != answer.length) return CURLE_WRITE_ERROR;
	return CURLE_OK;
}

#pragma mark WebSocket

- (CURLcode)dial:(NSMutableURLRequest *)r {
	r.URL = allowed(r.URL);
	if (!r.URL) return CURLE_UNSUPPORTED_PROTOCOL;
	if (pipe(_bell)) {
		_bell[0] = _bell[1] = -1;
		return CURLE_OUT_OF_MEMORY;
	}
	for (int i = 0; i < 2; i++) fcntl(_bell[i], F_SETFL, O_NONBLOCK), fcntl(_bell[i], F_SETFD, FD_CLOEXEC);
	_frames = [NSMutableArray array];
	_news = dispatch_semaphore_create(0);
	NSURLSessionConfiguration *c = quiet();
	r.timeoutInterval = c.timeoutIntervalForRequest =
	    24 * 3600; // silence is no trouble here: the library's pings tell whether the line is alive
	_line = [NSURLSession sessionWithConfiguration:c delegate:self delegateQueue:nil];
	_task = [_line webSocketTaskWithRequest:r];
	[_task resume];
	double end = CFAbsoluteTimeGetCurrent() + (_patience ?: 30);
	while (dispatch_semaphore_wait(_news, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10))) {
		if ([self enough]) return CURLE_ABORTED_BY_CALLBACK;
		if (CFAbsoluteTimeGetCurrent() > end) return CURLE_OPERATION_TIMEDOUT;
	}
	@synchronized(self) {
		if (_open) return CURLE_OK;
	}
	// The answer to a refused handshake is an ordinary one
	NSHTTPURLResponse *answer = (NSHTTPURLResponse *)_task.response;
	_code = [answer isKindOfClass:NSHTTPURLResponse.class] ? answer.statusCode : 0;
	return _code >= 400 ? CURLE_HTTP_RETURNED_ERROR : [self why:_wrong];
}

- (void)URLSession:(NSURLSession *)s webSocketTask:(NSURLSessionWebSocketTask *)task didOpenWithProtocol:(NSString *)protocol {
	@synchronized(self) {
		_open = YES;
	}
	[self listen];
	dispatch_semaphore_signal(_news);
}

- (void)URLSession:(NSURLSession *)s
       webSocketTask:(NSURLSessionWebSocketTask *)task
    didCloseWithCode:(NSURLSessionWebSocketCloseCode)code
              reason:(NSData *)reason {
	[self came:nil kind:CURLWS_CLOSE];
}

- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)e {
	@synchronized(self) {
		_wrong = e.code;
		_over = YES;
	}
	[self ring];
	dispatch_semaphore_signal(_news);
}

- (void)URLSession:(NSURLSession *)s
                          task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)r
                    newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))go {
	go(nil);
}

- (void)listen {
	__weak Web *me = self;
	[_task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *m, NSError *e) {
		if (e || !m) return; // the end of the connection is told apart from this
		BOOL text = m.type == NSURLSessionWebSocketMessageTypeString;
		[me came:text ? [m.string dataUsingEncoding:NSUTF8StringEncoding] : m.data kind:text ? CURLWS_TEXT : CURLWS_BINARY];
		[me listen];
	}];
}

- (void)came:(NSData *)data kind:(int)kind {
	Frame *f = [Frame new];
	f->_data = data ?: [NSData data];
	f->_kind = kind;
	@synchronized(self) {
		[_frames addObject:f];
	}
	[self ring];
}

- (void)ring {
	@synchronized(self) {
		if (_bell[1] >= 0) write(_bell[1], "", 1);
	}
}

- (CURLcode)send:(int)kind {
	// macOS answers a server's ping by itself, so the library only ever sends its own
	if (kind != CURLWS_PING) return CURLE_OK;
	__weak Web *me = self;
	[_task sendPingWithPongReceiveHandler:^(NSError *e) {
		if (!e) [me came:nil kind:CURLWS_PONG];
	}];
	return CURLE_OK;
}

- (CURLcode)take:(void *)to most:(size_t)most got:(size_t *)got about:(const struct curl_ws_frame **)about {
	*got = 0;
	@synchronized(self) {
		Frame *f = _frames.firstObject;
		char byte;
		if (!f) {
			while (!_over && _bell[0] >= 0 && read(_bell[0], &byte, 1) == 1);
			return _over ? CURLE_RECV_ERROR : CURLE_AGAIN;
		}
		size_t left = f->_data.length - f->_taken, n = MIN(most, left);
		if (n) memcpy(to, (const char *)f->_data.bytes + f->_taken, n);
		_about = (struct curl_ws_frame){.flags = f->_kind, .offset = (curl_off_t)f->_taken, .bytesleft = (curl_off_t)(left - n)};
		f->_taken += n;
		if (n == left) [_frames removeObjectAtIndex:0];
		*got = n;
		*about = &_about;
	}
	return CURLE_OK;
}

- (void)close {
	@synchronized(self) {
		if (_open && !_over)
			[_task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
		else
			[_task cancel];
		[_line finishTasksAndInvalidate];
		for (int i = 0; i < 2; i++) {
			if (_bell[i] >= 0) close(_bell[i]);
			_bell[i] = -1;
		}
	}
}

@end

CURL *curl_easy_init(void) {
	Web *w = [Web new];
	w->_bell[0] = w->_bell[1] = -1;
	w->_round = gRound;
	return (void *)CFBridgingRetain(w);
}

void curl_easy_cleanup(CURL *curl) {
	if (!curl) return;
	@autoreleasepool {
		Web *w = CFBridgingRelease(curl);
		if (w->_task) [w close];
	}
}

#undef curl_easy_setopt
CURLcode curl_easy_setopt(CURL *curl, CURLoption option, ...) {
	Web *w = (__bridge Web *)curl;
	va_list list;
	va_start(list, option);
	CURLcode answer = CURLE_OK;
	const char *text;
	switch (option) {
		case CURLOPT_URL:
		case CURLOPT_CUSTOMREQUEST:
			text = va_arg(list, const char *);
			if (option == CURLOPT_URL)
				w->_url = text ? @(text) : nil;
			else
				w->_method = text ? @(text) : nil;
			break;
		case CURLOPT_HTTPHEADER: w->_headers = va_arg(list, struct curl_slist *); break;
		case CURLOPT_POSTFIELDS: w->_body = va_arg(list, const char *); break;
		case CURLOPT_TIMEOUT: w->_limit = va_arg(list, long); break;
		case CURLOPT_CONNECTTIMEOUT: w->_patience = va_arg(list, long); break;
		case CURLOPT_FAILONERROR: w->_strict = va_arg(list, long) != 0; break;
		case CURLOPT_CONNECT_ONLY: w->_socket = va_arg(list, long) == 2; break;
		case CURLOPT_WRITEFUNCTION: w->_write = va_arg(list, curl_write_callback); break;
		case CURLOPT_WRITEDATA: w->_writeTo = va_arg(list, void *); break;
		case CURLOPT_XFERINFOFUNCTION: w->_progress = va_arg(list, curl_xferinfo_callback); break;
		case CURLOPT_XFERINFODATA: w->_progressFor = va_arg(list, void *); break;
		case CURLOPT_SHARE: {
			// Everything asked for one session belongs to the round in which it began
			int *round = va_arg(list, int *);
			if (round) w->_round = *round;
			break;
		}
		case CURLOPT_NOPROGRESS:
		case CURLOPT_CERTINFO:
		case CURLOPT_SSL_OPTIONS:
		case CURLOPT_SSL_VERIFYPEER:
		case CURLOPT_SSL_VERIFYHOST: break; // macOS always checks the certificate
		default: answer = CURLE_UNKNOWN_OPTION;
	}
	va_end(list);
	return answer;
}

CURLcode curl_easy_perform(CURL *curl) {
	@autoreleasepool {
		return [(__bridge Web *)curl perform];
	}
}

#undef curl_easy_getinfo
CURLcode curl_easy_getinfo(CURL *curl, CURLINFO info, ...) {
	Web *w = (__bridge Web *)curl;
	va_list list;
	va_start(list, info);
	void *to = va_arg(list, void *);
	va_end(list);
	switch (info) {
		case CURLINFO_RESPONSE_CODE: *(long *)to = w->_code; return CURLE_OK;
		case CURLINFO_ACTIVESOCKET: *(curl_socket_t *)to = w->_bell[0]; return w->_bell[0] >= 0 ? CURLE_OK : CURLE_UNKNOWN_OPTION;
		default: return CURLE_UNKNOWN_OPTION;
	}
}

const char *curl_easy_strerror(CURLcode code) {
	switch (code) {
		case CURLE_OK: return "no error";
		case CURLE_COULDNT_RESOLVE_HOST: return "no such server";
		case CURLE_COULDNT_CONNECT: return "no connection";
		case CURLE_OPERATION_TIMEDOUT: return "no answer in time";
		case CURLE_ABORTED_BY_CALLBACK: return "stopped";
		case CURLE_HTTP_RETURNED_ERROR: return "refused by the server";
		case CURLE_PEER_FAILED_VERIFICATION: return "the certificate is not trusted";
		case CURLE_SSL_CONNECT_ERROR: return "no secure connection";
		case CURLE_RECV_ERROR: return "the connection has ended";
		case CURLE_UNSUPPORTED_PROTOCOL: return "not a server of Sony";
		default: return "failed";
	}
}

struct curl_slist *curl_slist_append(struct curl_slist *list, const char *text) {
	struct curl_slist *one = calloc(1, sizeof(*one)), *last = list;
	if (!one || !(one->data = strdup(text))) {
		free(one);
		return NULL;
	}
	while (last && last->next) last = last->next;
	if (last) last->next = one;
	return list ?: one;
}

void curl_slist_free_all(struct curl_slist *list) {
	for (struct curl_slist *next; list; list = next) {
		next = list->next;
		free(list->data);
		free(list);
	}
}

CURLSH *curl_share_init(void) {
	int *round = malloc(sizeof(*round));
	if (round) *round = gRound;
	return round;
}

CURLSHcode curl_share_cleanup(CURLSH *share) {
	free(share);
	return CURLSHE_OK;
}

curl_version_info_data *curl_version_info(CURLversion age) {
	static curl_version_info_data about = {.version = "macOS", .ssl_version = "macOS"};
	return &about;
}

CURLcode curl_ws_send(CURL *curl, const void *data, size_t length, size_t *sent, curl_off_t whole, unsigned int kind) {
	*sent = length;
	return [(__bridge Web *)curl send:(int)kind];
}

CURLcode curl_ws_recv(CURL *curl, void *to, size_t most, size_t *got, const struct curl_ws_frame **about) {
	@autoreleasepool {
		return [(__bridge Web *)curl take:to most:most got:got about:about];
	}
}
