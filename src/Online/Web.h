#import <Foundation/Foundation.h>

// One question to a server and the whole answer to it. It blocks for up to `seconds`, so never on the main queue. The answer is nil if none
// came, `code` is the one of HTTP then 0.
NSData *webAsk(NSURLRequest *question, double seconds, long *code);

// Ends everything that is being asked now. What is asked later goes on as usual: it belongs to a newer round.
void webStop(void);
int webRound(void);

// Servers that tell the Mac its own address on the internet, a line for each
NSString *stunServers(void);

#ifdef CONSOLESHIFT_TESTS
extern NSString *gWebTo;  // tests send everything meant for Sony there, to a server of their own on this Mac
extern NSString *gStunAt; // and ask this one for the outside address, "127.0.0.1:port"
#endif
