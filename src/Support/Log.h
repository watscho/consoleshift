// The app log: $TMPDIR/consoleshift.log. Never write keys, tokens or account IDs to it.
#import <Foundation/Foundation.h>
#include <chiaki/log.h>
#include <stdatomic.h>
#include <stdio.h>

extern FILE *gLog;                  // stderr if NULL
extern _Atomic uint32_t gAppReason; // refusal code sent by the PS5 itself, picked out of the library's messages

void LogLine(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
void chiakiLog(ChiakiLogLevel level, const char *msg, void *user); // callback for chiaki_log_init
NSString *builtAt(void);                                           // "28 Dec 2026 at 09:15"
NSString *thisBuild(void);                                         // "0.19.0, built 28 Dec 2026 at 09:15"
NSString *forLog(NSString *s); // without addresses on the internet, keys, ids and whole messages of Sony
