// A DualSense connected over Bluetooth. It is no sound device there, but it takes the PS5's vibration as it is in messages: 32 pairs of
// numbers in a block, two blocks in each. As with the cable, everything else then goes to the controller past macOS too, see Cable.h.
#import "Cable.h"

#define AIR_PAIRS 64 // pairs of numbers in one message, 21.3 ms. With half of that macOS cannot keep up, as people from chiaki-ng measured
#define AIR_WAY 0.05 // seconds from sending until it is felt, measured with a real one: mostly what the controller keeps for itself
#define AIR_LEAST 0.085 // seconds the signal waits at least: that, and a message is full only when its last pair is there

// The same as sayBytes, in the wrapping for Bluetooth. n: counts the messages
void airState(uint8_t b[78], const Say *s, BOOL all, BOOL old, uint8_t n);
// One message with vibration: left, right, left... `blocks` counts the blocks of 32 pairs before this one
void airSignal(uint8_t b[142], const int8_t pairs[AIR_PAIRS * 2], uint8_t n, uint8_t blocks);

@interface Air : NSObject <Direct>                       // everything on the queue it was made for
- (instancetype)initOn:(dispatch_queue_t)q say:(Say *)s; // what the controller is to do is the same as over the cable
@property (nonatomic, copy) void (^log)(NSString *s);
@property (nonatomic, copy) void (^onGone)(void); // it does not take messages any more
#ifdef CONSOLESHIFT_TESTS
extern IOReturn (^gAirHears)(NSData *message); // in place of the controller. Without it a test finds none, a real one is left alone
#endif
@end
