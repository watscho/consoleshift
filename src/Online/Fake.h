// A made-up PSN with a PS5 behind it, all on this Mac: the answers of Sony's servers, the push messages, the question for the outside
// address and the console's end of the way. For the tests, so that none of them asks a server on the internet or a real console.
#import <Foundation/Foundation.h>

#ifdef CONSOLESHIFT_TESTS
extern NSString *const kFakeOutside; // the address of this home that it tells: one of those that are set aside for examples
extern NSString *const kFakeCode;    // the only one it signs in with
extern const uint64_t kFakeAccount;

@interface Fake : NSObject
- (BOOL)start;                             // from now on everything meant for Sony comes here
- (NSString *)heard;                       // what came since the last call, a word for each
@property (atomic) int refuse, refuseSign; // the code of HTTP for a new session and for a sign-in, 0: all is well
@property (atomic) BOOL asleep, walled;    // the PS5 never comes; it does, but no packet gets through to it
@property (atomic) int consoles;           // how many it knows with Remote Play on, besides one with it off
@property (atomic) int packets;            // what came to the PS5 over the open way
@property (atomic) int early;              // questions that reached the PS5 before it was told where the Mac is
@property (atomic) BOOL hasty;             // it answers them at once, otherwise they are lost on it
@property (atomic) int pings;              // that the line for messages is still there
@property (atomic) BOOL line;              // it is open now
@property (atomic, copy) NSString *wrong;  // the first thing that Sony would not have understood
- (NSData *)duid:(int)i;
- (void)forget; // the keys given out so far are no good any more
@end
#endif
