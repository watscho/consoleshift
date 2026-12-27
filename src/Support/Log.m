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
void chiakiLog(ChiakiLogLevel level, const char *msg, void *user) {
	const char *r = strstr(msg, "Application Reason: ");
	if (r) atomic_store(&gAppReason, (uint32_t)strtoul(r + 20, NULL, 0));
	if (!isDump(msg)) LogLine(@"[%c] %s", chiaki_log_level_char(level), msg);
}
