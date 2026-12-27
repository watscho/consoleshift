// A controller connected to the Mac: buttons, sticks, touchpad and motion go to the PS5, vibration and trigger effects come back
#import <AppKit/AppKit.h>
#import <GameController/GameController.h>
#include <chiaki/session.h>

// Trigger effect in macOS terms. mode: 0 none, 1 resistance by zone, 2 weapon trigger, 3 vibration by zone
typedef struct {
	int mode;
	float start, end, force, freq, zone[10];
} TriggerFx;
TriggerFx triggerFx(uint8_t type, const uint8_t *b, float scale); // type and b[10] exactly as the PS5 sends them
int carSign(const ChiakiTriggerEffectsEvent *e);                  // 1 in a car, 0 both free, 2 a gun, -1 cannot tell. Learned from GTA VI
float hapticLevel(const int16_t *pcm, size_t frames, int side);   // vibration strength 0...1 from the haptics sound track

@interface Gamepad : NSObject
@property (atomic, copy) void (^send)(ChiakiControllerState *s); // state for the PS5, called only between beginSession and endSession
@property (nonatomic, copy) void (^onChange)(BOOL came);         // a controller appeared or went away, main thread
@property (nonatomic, copy) void (^log)(NSString *s);
@property (nonatomic, copy) void (^onCar)(BOOL in); // the triggers say that the player got into a car, or out of it; main thread
@property (atomic, readonly) GCController *current;
@property (nonatomic, readonly) NSString *name; // "DualSense, 80%", nil if there is no controller
@property (nonatomic, readonly) BOOL isDualSense;
@property (atomic) BOOL on, feedback;               // control the PS5; vibration and triggers
@property (nonatomic) BOOL front;                   // the game window listens to the controller now
@property (nonatomic, copy) double (^behind)(void); // seconds from the console to the screen: vibration waits for its frame
@property (atomic, readonly) BOOL cable;            // the PS5's vibration goes to the DualSense as it is, over a USB cable
@property (atomic, readonly) BOOL air;              // the same over Bluetooth, only while that is fast enough: in full screen
@property (nonatomic, copy) void (^onCable)(void);  // from now on; main thread
- (void)plugged;                                    // something was connected to the Mac or taken away, maybe the cable; main thread
- (void)start;
- (void)attach:(GCController *)c;
- (void)detach:(GCController *)c;
- (void)beginSession;
- (void)endSession;
- (void)refresh;                          // after changing on or feedback
- (void)setKeys:(ChiakiControllerState)s; // what is pressed on the keyboard and mouse is added to the controller
- (void)tap:(uint32_t)button;             // short press from the menu
- (void)leaveCar;                         // the user says so with T, and the triggers do not object
- (void)event:(ChiakiEvent *)e;           // vibration, triggers, light bar from the PS5
- (void)haptics:(const uint8_t *)buf size:(size_t)n;
#ifdef CONSOLESHIFT_TESTS
extern int gSenses;                  // as if so many DualSenses were connected, 0: ask macOS
- (NSArray<NSNumber *> *)cableState; // see Cable, after everything sent so far
- (void)report:(double)now;          // as if the controller's motion came, at that time
#endif
@end
