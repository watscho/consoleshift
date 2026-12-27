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
NSString *kindOfDevice(AudioObjectID d); // for the log: a name or a UID could say whose it is
#ifdef CONSOLESHIFT_TESTS
extern AudioObjectID gUsual[2]; // as if this one was chosen in System Settings: for sound, for the voice; 0: ask macOS
#endif
void watchDevices(void (^changed)(void)); // one was connected, taken away or chosen in System Settings; on the main thread
