// Screenshots, recordings and clips: writing the received stream to ~/Movies/ConsoleShift
#import <AVFoundation/AVFoundation.h>

NSString *captureDir(void);                           // ~/Movies/ConsoleShift, created if needed
NSString *captureName(NSString *kind, NSString *ext); // a free file name with the date and time
double freeGB(void);                                  // free disk space, GB

// Writes the picture to the file as it is, without re-encoding: same quality as the PS5 sent, almost no CPU work.
// Sound arrives uncompressed and is encoded to AAC. Everything here is called on the player's queue.
@interface Recorder : NSObject
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) double seconds;
@property (nonatomic, readonly) BOOL failed;
- (instancetype)initWithVideo:(CMVideoFormatDescriptionRef)vf
                        audio:(CMAudioFormatDescriptionRef)af
                         rate:(int)rate
                     channels:(int)ch
                           at:(double)pts; // nil if the file cannot be created
- (void)video:(CMBlockBufferRef)bb size:(size_t)sz format:(CMVideoFormatDescriptionRef)f pts:(double)pts step:(double)step key:(BOOL)key;
- (void)audio:(NSData *)d samples:(size_t)n pts:(double)pts;
- (void)finish:(void (^)(NSString *path, NSError *e))done;
@end

// A piece of the stream kept in memory: a compressed frame or uncompressed sound
@interface Chunk : NSObject {
  @public
	NSData *d;
	double pts, step;
	BOOL key;
	size_t n;
}
@end

// Writes a finished clip in the background and calls done on completion
void writeClip(NSArray<Chunk *> *v, NSArray<Chunk *> *a, CMVideoFormatDescriptionRef vf, CMAudioFormatDescriptionRef af, int rate, int ch,
               void (^done)(NSString *path, NSError *e));
