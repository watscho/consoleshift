// The Mac's microphone for voice chat. macOS takes the noise and the game's own sound from the speakers out of it.
#import <Foundation/Foundation.h>

enum { VOICE = 480 }; // samples in one piece: 10 ms at 48 kHz, one channel

@interface Mic : NSObject
@property (copy) void (^onVoice)(const int16_t *pcm); // VOICE samples; on the microphone's own queue
@property (copy) void (^onLost)(void);                // it stopped working and could not be opened again; same queue
- (void)start:(void (^)(NSString *problem))done;      // nil if it works; same queue. Ask macOS for the permission first
- (void)stop;
- (void)listenWith:(NSString *)ear over:(NSString *)speaker; // UIDs of the devices, also while it is on; nil: those of macOS
#ifdef CONSOLESHIFT_TESTS
@property (copy) NSString *pretend; // no real microphone is opened; not empty: opening it fails with this text
- (void)feed:(const int16_t *)pcm count:(unsigned)n;
- (NSString *)way; // the numbers of its two devices, and how often it was opened
#endif
@end
