#import "Log.h"
#import <AppKit/AppKit.h>

FILE *gLog;
void LogLine(NSString *fmt, ...) {
	va_list ap;
	va_start(ap, fmt);
	NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
	va_end(ap);
	NSDateFormatter *f = [NSDateFormatter new];
	f.dateFormat = @"HH:mm:ss.SSS";
	f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
	@synchronized(NSApp ?: (id)NSString.class) {
		fprintf(gLog ?: stderr, "%s %s\n", [f stringFromDate:NSDate.date].UTF8String, s.UTF8String);
		fflush(gLog ?: stderr);
	}
}
NSString *builtAt(void) { // the number stays the same from one release to the next, the time does not. bundle.sh writes it down
	NSDate *built = NSBundle.mainBundle.infoDictionary[@"ConsoleShiftBuilt"];
	if (!built) return nil;
	NSDateFormatter *f = [NSDateFormatter new];
	f.locale = [NSLocale localeWithLocaleIdentifier:@"en_GB"];
	f.dateStyle = NSDateFormatterMediumStyle;
	f.timeStyle = NSDateFormatterShortStyle;
	return [f stringFromDate:built];
}
NSString *thisBuild(void) {
	NSString *v = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"], *b = builtAt();
	return b ? [NSString stringWithFormat:@"%@, built %@", v, b] : @"without its bundle";
}
_Atomic uint32_t gAppReason; // refusal code sent by the PS5 itself
// The library prints whole messages byte by byte, also decrypted ones, see chiaki_log_hexdump: a heading, then an offset of 6 characters,
// 16 bytes as "xx " and 16 characters. They were a quarter of the log and tell the user nothing.
static BOOL isDump(const char *m) {
	if (!strcmp(m, "CTRL RECEIVED") || !strncmp(m, "offset 0  1  2  3 ", 18)) return YES; // the first only announces a dump
	if (strlen(m) != 71 || m[6] != ' ') return NO;
	for (int i = 0; i < 16; i++) {
		const char *b = m + 7 + i * 3;
		BOOL byte = isxdigit(b[0]) && isxdigit(b[1]), none = i && b[0] == ' ' && b[1] == ' '; // the last line may be short
		if (b[2] != ' ' || !(byte || none)) return NO;
	}
	return YES;
}
NSString *forLog(NSString *s) {
	static NSArray<NSRegularExpression *> *all;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSMutableArray *l = [NSMutableArray array];
		for (NSString *p in @[
			     @"(?s)(?<=json: ).+",                               // a message of Sony, with keys and the number of the account in it
			     @"(?s)(?<!\\w)'.*'",                                // the library puts there what it could not read
			     @"^.*(?= successfully registered for Remote Play)", // the name of the console often says whose it is
			     // Addresses at home may stay, the ones on the internet say where somebody lives
			     @"(?<![\\d.])(?!(?:10|127|192\\.168|169\\.254|172\\.(?:1[6-9]|2\\d|3[01]))\\.)\\d{1,3}(?:\\.\\d{1,3}){3}(?![\\d.]*\\d)",
			     @"(?<![\\w:])[0-9A-Fa-f]{0,4}(?::[0-9A-Fa-f]{0,4}){2,}(?:\\.\\d+){0,3}", // IPv6, and the number of a network card
			     @"(?<![\\w.])\\d{10,}(?![\\w.])",
			     @"(?=[\\w+/=-]*\\d)[\\w+/=-]{20,}" // sessions, keys and tokens
		     ])
			[l addObject:[NSRegularExpression regularExpressionWithPattern:p options:0 error:nil]];
		all = l;
	});
	for (NSRegularExpression *r in all)
		s = [r stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@"…"];
	return s;
}
void chiakiLog(ChiakiLogLevel level, const char *msg, void *user) {
	const char *r = strstr(msg, "Application Reason: ");
	if (r) atomic_store(&gAppReason, (uint32_t)strtoul(r + 20, NULL, 0));
	if (!isDump(msg)) LogLine(@"[%c] %@", chiaki_log_level_char(level), forLog(@(msg) ?: @"(no text)"));
}
