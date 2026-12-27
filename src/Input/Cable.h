// A DualSense connected to the Mac with a USB cable. There it is a sound device too: two channels for its speaker or headphones, and two
// that move the handles. So the PS5's vibration goes there as it is. Everything else goes to the controller past macOS: with every message
// of its own macOS switches the handles over to plain rumble, and the signal is not felt any more.
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
#import <IOKit/hid/IOHIDLib.h>

typedef struct {
	uint8_t left[11], right[11]; // what the triggers do, as the PS5 sends it: the kind and 10 more bytes
	uint8_t rumble[2];           // the left and the right motor, for games that do not send vibration as sound
	uint8_t weaker;              // what the user has set on the PS5: triggers in the upper half, vibration in the lower one
	uint8_t light[3];
	BOOL lit; // the PS5 has chosen a colour
} Say;
// all: NO leaves the triggers and the light as they are; old: firmware before 2.24
void sayBytes(uint8_t b[48], const Say *s, BOOL all, BOOL old);

@protocol Direct <NSObject> // a way to the controller past macOS: this one or Air
@property (nonatomic, readonly) BOOL on;
@property (nonatomic, readonly) double least; // seconds the signal waits at least: in a shorter time the network leaves holes in it
@property (nonatomic) BOOL awake;             // NO: another program may want the controller now. Nothing is felt and nothing is repeated
- (BOOL)open;                                 // NO: there is no DualSense, or it is not ready yet, or there are two
- (BOOL)still;                                // the same one is there
- (void)close;
- (void)tell;
- (void)feel:(const int16_t *)pcm pairs:(int)n came:(double)at delay:(double)d;
@end

@interface Cable : NSObject <Direct> // everything on the queue it was made for
- (instancetype)initOn:(dispatch_queue_t)q;
@property (nonatomic, copy) void (^log)(NSString *s);
@property (nonatomic, copy) void (^onGone)(void); // it does not take messages any more
@property (nonatomic, readonly) Say *say;         // what the controller is to do. After a change call `tell`
#ifdef CONSOLESHIFT_TESTS
extern IOReturn (^gPadHears)(NSData *message); // in place of the controller
// Since the last time: the strongest value of the four channels and when something was felt first. In all: calls, late pieces, moves
- (NSArray<NSNumber *> *)state;
#endif
@end
