// Finding, checking and waking the PS5 on the home network (UDP 9302).
#import <Foundation/Foundation.h>

typedef struct {
	char ip[64];
	int code;
	char app[128];
	char id[32];
	BOOL other;
} Found; // code: 200 on, 620 rest mode; app: what is running, if the PS5 tells; id: its number; other: only somebody else's PS5 answered

// known: the last address or NULL. mine: the number of the only PS5 to accept, NULL for any. sweep: also ask every neighbouring address,
// slower
BOOL findPS5(const char *known, const char *mine, BOOL sweep, Found *out);
// What an answer is worth: 2 take it, 1 take it if nothing better comes, 0 not ours
int weighAnswer(const char *text, const char *from, const char *known, const char *mine, Found *out);
BOOL wakePS5(const char *ip, NSData *registKey);
extern double gWakeWait; // how many seconds to wait for the PS5 to wake up
