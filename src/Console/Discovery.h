// Finding, checking and waking the PS5 on the home network (UDP 9302).
#import <Foundation/Foundation.h>

typedef struct {
	char ip[64];
	int code;
	char app[128];
} Found; // code: 200 on, 620 rest mode; app: what is running, if the PS5 tells

// known: the last address or NULL. sweep: also ask every neighbouring address, slower
BOOL findPS5(const char *known, BOOL sweep, Found *out);
BOOL wakePS5(const char *ip, NSData *registKey);
extern double gWakeWait; // how many seconds to wait for the PS5 to wake up
