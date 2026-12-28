// Decodes and shows the stream with a chosen delay, keeps the last seconds in memory, feeds recordings.
#import "Timing.h"
#import <AVFoundation/AVFoundation.h>

#define FPS 60.0

// How frames arrived over 5 seconds: received, lost, too late to show, visible pauses; smallest margin, longest pause, delay, how long the
// picture has been on, the delay they needed
typedef struct {
	int frames, lost, late, jerks;
	double lead, gap, delay, age, need;
	Blame lostBy, lateBy; // on whose side
	double typical;       // what the middle one of the frames needed
} NetWin;

// Everything counted since the session began. The difference of two gives any interval.
typedef struct {
	double at, bytes, began; // began: when the session did, 0 before its first frame
	int frames, lost, late;
} Totals;

#define FIRST_DELAY 0.15 // seconds, until the user chooses another

@interface Player : NSObject
@property (nonatomic) AVSampleBufferDisplayLayer *layer;
@property (nonatomic, readonly) CALayer *front; // the picture of Ultra Low, hidden without it. It belongs over the other one
- (CALayer *)newFront;                          // another one in its place, for a window it was in before

// ---- The stream coming in, from any thread
- (void)setHEVC:(BOOL)hevc hdr:(BOOL)hdr;
- (void)setChannels:(int)ch rate:(int)rate;
- (void)pushVideo:(const uint8_t *)buf size:(size_t)size index:(int)idx; // one frame in Annex B; index is the PS5's frame number
- (void)pushVideo:(const uint8_t *)buf size:(size_t)size index:(int)idx at:(double)now; // tests: with a made-up arrival time
- (void)pushPCM:(const int16_t *)buf samples:(size_t)n;
@property (atomic) double packetLoss;                   // share of packets lost on the way just now, 0 to 1
- (void)reset;                                          // a new session: forget everything about the old one
@property (nonatomic, copy) void (^needKeyframe)(void); // ask the console for a keyframe
@property (atomic) double lastVideo;                    // when the last frame arrived

// ---- Watching
@property (nonatomic) double delay;    // seconds behind the console; can be changed while playing
@property (nonatomic) double startFps; // expected frame rate until the real one is measured
@property (atomic) BOOL sharp;         // enlarge the picture ourselves, with sharper edges; begins and ends at a keyframe
// Ultra Low: the delay is one of at most 0.05 s, we decode and show the frames ourselves, and the sound goes the shortest way. What cannot
// be done on this Mac or with this picture goes the usual way, also for the moment until the next keyframe
@property (nonatomic) BOOL ultra;    // set it before the delay that goes with it
@property (nonatomic) CGSize pixels; // the size of the picture's place on screen
- (void)setVolume:(float)v muted:(BOOL)m;
- (void)playOn:(NSString *)uid;                      // the UID of a sound device; nil: wherever macOS sends the sound
@property (nonatomic, copy) void (^onNoSound)(void); // that device does not play, so the sound went back to where macOS sends it
- (NSString *)soundState;
@property (nonatomic, copy) void (^onFormat)(int w, int h, BOOL hdr);
@property (nonatomic, copy) void (^onSpeed)(double mbit, double fps);
@property (nonatomic, copy) void (^onNet)(NetWin w);    // every 5 s: how frames arrived
@property (nonatomic, copy) void (^readWay)(Echoes *e); // what the router answered; called on the player's queue
- (void)totals:(void (^)(Totals))done;                  // answers on the main thread
- (void)timing:(double)sec then:(void (^)(Timing))done; // of the last seconds, up to 17; answers on the main thread

// ---- Screenshots, recording, the last seconds
- (NSData *)png; // the frame on screen now, nil if there is none
- (BOOL)snapshot:(NSString *)path;
- (void)record:(BOOL)on;
@property (atomic) double recorded; // seconds in the current file; below zero: recording has not started yet
@property (nonatomic, copy) void (^onSaved)(NSString *path, NSError *e);
@property (atomic) BOOL replay;         // keep the last seconds in memory
@property (nonatomic) double replayLen; // how many
- (void)saveClip;
@property (nonatomic, copy) void (^onClip)(NSString *path, double sec, NSError *e);
- (void)waitSaved; // wait until the files are fully written

- (NSString *)soundWay; // tests: the device, pieces of sound that wait, how often they were handed over again, how wrong the clock is, ms
#ifdef CONSOLESHIFT_TESTS
- (NSString *)ultraWay; // what is quick now, frames left out, how late the sound is, ms
- (double)wrongColours; // how far what Ultra Low draws is from what macOS makes of the same frame, in 1/255, on average. -1: no frame
#endif
- (CGSize)shownSize; // tests: size of the frame on screen in its own pixels
- (int)shownNumber;  // tests: frame number from tests/clips/count.h265, -1 if there is no picture
@end
