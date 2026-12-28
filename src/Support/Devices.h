// The Mac's speakers, headphones and microphones
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>

@interface Device : NSObject
@property (copy) NSString *uid, *name; // the UID stays the same when it is connected again
@property AudioObjectID number;        // this one does not
@end

NSArray<Device *> *soundDevices(BOOL in);          // the ones System Settings offers for sound, or for the voice
AudioObjectID usualDevice(BOOL in);                // the one chosen there
AudioObjectID soundDevice(NSString *uid, BOOL in); // this one if it is connected, otherwise the usual one. nil: the usual one
NSString *nameOfDevice(AudioObjectID d);           // for the user
NSString *uidOfDevice(AudioObjectID d);
NSString *kindOfDevice(AudioObjectID d);     // for the log: a name or a UID could say whose it is
double wayOfDevice(AudioObjectID d);         // seconds until the sound handed to it is heard. Bluetooth takes 0.1 to 0.3
BOOL inPad(AudioObjectID d);                 // the speaker and the microphone of a controller on a USB cable
AudioObjectID padSound(void);                // the one that also moves its handles. 0: there is none, or there are two
float quieter(AudioObjectID d, int channel); // by how many decibels macOS turns it down, 0: not at all. Channels count from 1
void turnUp(AudioObjectID d, int channel);   // as loud as it can be
#ifdef CONSOLESHIFT_TESTS
extern AudioObjectID gUsual[2]; // as if this one was chosen in System Settings: for sound, for the voice; 0: ask macOS
extern AudioObjectID gInPad; // as if this one was in a controller, real ones are left alone. kAudioObjectSystemObject: look for a real one
extern float gQuieter;       // as if macOS turned that one down
#endif
void watchDevices(void (^changed)(void)); // one was connected, taken away or chosen in System Settings; on the main thread
