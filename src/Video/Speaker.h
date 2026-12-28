// Plays the sound with as little delay as the device allows. The usual way of macOS (AVSampleBufferAudioRenderer) needs 0.1 s.
#import <Foundation/Foundation.h>

@interface Speaker : NSObject
@property (atomic, readonly) BOOL on;     // it plays; until then, and if it cannot, the sound goes the usual way
@property (atomic, readonly) double late; // seconds from a sound's place in the stream until it is heard, 0: nothing was played yet
- (void)start;                            // may be called again and again, it tries once in five seconds
- (void)stop;
- (void)playOn:(NSString *)uid; // nil: wherever macOS sends the sound
- (void)setVolume:(float)v muted:(BOOL)m;
// Pairs of 48 kHz. place: when it would be heard without any delay, on the Mac's clock. It comes later than `delay` if the device needs
// that
- (void)add:(const int16_t *)pcm samples:(int)n place:(double)place delay:(double)delay;
@end
