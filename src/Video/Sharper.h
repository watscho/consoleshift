// Decodes frames, enlarges them to the size they have on screen and makes the edges sharper, on the graphics processor.
// Everything is called on the player's queue.
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

@interface Sharper : NSObject
- (instancetype)init;                                 // nil if this Mac cannot do it
@property (atomic) CGSize target;                     // pixels the picture has on screen
@property (nonatomic, copy) void (^ready)(void);      // a frame can be taken; any thread
@property (atomic, readonly) BOOL broken;             // the last frame could not be decoded: only a keyframe helps
@property (nonatomic, readonly) double cost;          // milliseconds from the compressed frame to the finished one, on average
- (BOOL)push:(CMSampleBufferRef)sb enlarge:(BOOL)yes; // in order, beginning with a keyframe; NO: a new keyframe is needed
- (CMSampleBufferRef)take CF_RETURNS_RETAINED;        // finished frames in the same order, NULL if the next one is not ready
- (void)finish;                                       // waits until everything can be taken
- (void)clear;
@end
