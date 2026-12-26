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
void chiakiLog(ChiakiLogLevel level, const char *msg, void *user) {
	const char *r = strstr(msg, "Application Reason: ");
	if (r) atomic_store(&gAppReason, (uint32_t)strtoul(r + 20, NULL, 0));
	LogLine(@"[%c] %s", chiaki_log_level_char(level), msg);
}
