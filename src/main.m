// Entry point: opens the log, starts the protocol library and runs the app
#import "AppInternal.h"
#include <signal.h>
#include <sys/stat.h>

int main(int argc, const char **argv) {
	signal(SIGPIPE, SIG_IGN); // a broken socket must not close the app
	@autoreleasepool {
		BOOL test = getenv("CFFIXED_USER_HOME") || (argc > 1 && !strncmp(argv[1], "--", 2));
		NSString *lp = [NSTemporaryDirectory()
		    stringByAppendingPathComponent:test ? [NSString stringWithFormat:@"consoleshift-test-%d.log", getpid()] : @"consoleshift.log"];
		if (!test)
			for (int i = 1; i >= 0; i--)
				rename((i ? [lp stringByAppendingFormat:@".%d", i] : lp).fileSystemRepresentation,
				       [lp stringByAppendingFormat:@".%d", i + 1].fileSystemRepresentation);
		gLog = fopen(lp.UTF8String, "w");
		if (gLog) chmod(lp.UTF8String, 0600);
		LogLine(@"ConsoleShift %@", thisBuild());
		chiaki_log_init(&gCLog, CHIAKI_LOG_INFO | CHIAKI_LOG_WARNING | CHIAKI_LOG_ERROR, chiakiLog,
		                NULL); // no debug level: keys may show up there
		if (chiaki_lib_init() != CHIAKI_ERR_SUCCESS) return 1;
		chiaki_thread_set_affinity_cb(threadBegins, NULL);
#ifdef CONSOLESHIFT_TESTS
		if ([NSBundle.mainBundle.bundleIdentifier isEqual:@"local.ps5-view"]) { // self-tests change settings
			fprintf(stderr, "The test build must not run with the real app's settings. Use tests/isolated.sh\n");
			return 2;
		}
		int code = selfTestCommand(argc, argv);
		if (code >= 0) return code;
#endif
		// --find [address]: look for the PS5 and print "found address code"; handy when it is not found
		if (argc >= 2 && !strcmp(argv[1], "--find")) {
			Found f = {0};
			BOOL ok = findPS5(argc > 2 ? argv[2] : NULL, NULL, YES, &f);
			printf("%d %s %d\n", ok, f.ip, f.code);
			return 0;
		}
		[NSApplication sharedApplication];
		NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
		gApp = [App new];
		NSApp.delegate = gApp;
		[NSApp run];
	}
	return 0;
}
