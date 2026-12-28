// Shows decoded frames itself, for Ultra Low: each one as soon as the screen can take it. The usual way of macOS
// (AVSampleBufferDisplayLayer) shows a frame at a time that has to be told in advance. Only ordinary pictures: HDR stays with macOS, which
// fits its brightness to the screen.
#import <CoreVideo/CoreVideo.h>
#import <QuartzCore/QuartzCore.h>

typedef struct {
	int number;
	double draw;  // seconds from the decoded frame to the finished picture, without the waiting for its time
	double shown; // when it was on the screen, on the Mac's clock. 0: not yet, or macOS did not say
} Drawn;

@interface Screen : NSObject
@property (readonly) CAMetalLayer *layer;          // hidden until there is something to show; it belongs over the usual picture
@property (nonatomic) CGSize size;                 // the layer's size in pixels; any thread
@property (atomic, readonly) BOOL ready;           // after `prepare`, if this Mac can do it
@property (atomic, readonly) BOOL on;              // its picture is the one that is seen
@property (atomic, readonly) int skipped;          // frames a newer one took the place of
@property (nonatomic, copy) void (^told)(Drawn d); // twice for a frame, when it is drawn and when it is on the screen; any thread
- (CAMetalLayer *)renew;                           // the main thread: another layer in place of this one, see there
- (void)prepare;                                   // makes everything it needs, in the background
- (BOOL)takes:(CVPixelBufferRef)im;                // a kind of picture it can show
- (void)show:(CVPixelBufferRef)im number:(int)n at:(double)due; // a time that has passed: at once. The newest one wins
- (void)hide:(double)after;                                     // seconds; the usual picture is seen again
- (CVPixelBufferRef)copyShown CF_RETURNS_RETAINED;              // the last one drawn, NULL if there is none
#ifdef CONSOLESHIFT_TESTS
- (NSData *)pixels:(CVPixelBufferRef)im; // what it makes of a picture
#endif
@end
