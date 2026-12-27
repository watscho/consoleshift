// The way from the Mac to the router. While somebody watches, a small echo request goes to the router every 20 ms and the answers are
// timed: when the picture suffers and this way is fine, the trouble is on the PS5's side.
#import "Timing.h"

@interface Router : NSObject
@property (atomic, readonly) BOOL wifi; // the Mac reaches the router by Wi-Fi and not by cable
- (void)watch:(NSString *)ps5;          // asks the router of the network where this address is, until `stop`
- (void)ask:(NSString *)address;        // the same with a known address, `watch:` ends here
- (void)stop;                           // the answers stay until the next start
- (void)read:(Echoes *)out;             // any thread
@end

// The router for the network card that leads to `ps5`. The usual way out of the Mac may lead through a VPN, so that one is not asked.
BOOL findRouter(const char *ps5, char *out, size_t size, BOOL *wifi);
