// Decodes frames, enlarges them to the size they have on screen and makes the edges sharper, on the graphics processor.
// Everything is called on the player's queue.
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

typedef struct {
	int number;
	double decode, draw; // seconds in the decoder and in the enlarging. 0: not known, or nothing was enlarged
} Made;

@interface Sharper : NSObject
- (instancetype)init;                            // nil if this Mac cannot do it
@property (atomic) CGSize target;                // pixels the picture has on screen
@property (nonatomic, copy) void (^ready)(void); // a frame can be taken; any thread
@property (atomic, readonly) BOOL broken;        // the last frame could not be decoded: only a keyframe helps
@property (nonatomic, readonly) double cost;     // milliseconds from the compressed frame to the finished one, on average
// In order, beginning with a keyframe; NO: a new keyframe is needed. The number comes back with the finished frame
- (BOOL)push:(CMSampleBufferRef)sb number:(int)n enlarge:(BOOL)yes;
- (CMSampleBufferRef)take:(Made *)m CF_RETURNS_RETAINED; // finished frames in the same order, NULL if the next one is not ready
- (void)finish;                                          // waits until everything can be taken
- (void)clear;
@end
