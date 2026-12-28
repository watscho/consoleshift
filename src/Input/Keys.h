// Playing with a keyboard and mouse: keys become DualSense buttons, mouse or trackpad movement becomes the right stick
#import <AppKit/AppKit.h>
#include <chiaki/session.h>

#define MOUSE_CODE 1000 // mouse codes: 1000 left button, 1001 right, 1002 middle and so on
#define WHEEL_CODE 1032 // scrolling: 1032 up, 1033 down, 1034 left, 1035 right
#define SPEED 1.0       // speed of the mouse and of the trackpad to start with, shown as 100%
#define SLOWEST 0.2
#define FASTEST 10.0
#define MOST 5.0  // the speed while aiming and the one up and down are a part of it, from SLOWEST to this
#define DEAD 0.12 // smallest move to start with; it can be 0 to 1

// A profile is the keys, the mouse and the trackpad settings for one game. It has one or two layouts, for example On Foot and Driving.
// Ready-made profiles come from Games.m; the user can change them and add their own.
@interface Keys : NSObject // main thread only
@property (copy) void (^send)(ChiakiControllerState s);
@property (copy) void (^onLayout)(void);            // the layout key was pressed
@property (copy) void (^onProfiles)(void);          // another profile was chosen, or the list changed
@property (copy) void (^onTalk)(BOOL down);         // the key for the voice chat
@property (nonatomic) BOOL captured;                // NO releases everything that was pressed
@property (nonatomic) double speed, dead;           // mouse speed; the part of the stick's travel that the game ignores
@property (nonatomic) double trackSpeed, trackDead; // the same for the trackpad
@property (nonatomic) double aimSpeed, upSpeed; // for both: how much of the speed is left while L2 aims, and up and down; 1 changes nothing
@property (nonatomic) BOOL invert, quick;       // quick: the stick follows a mouse with many reports a second sooner
@property (nonatomic) BOOL often;               // Ultra Low: the stick follows the mouse 250 times a second, not 125
@property (readonly) BOOL finger;               // the trackpad was moved last, not the mouse

@property (readonly) NSString *profile;             // id of the chosen one
@property (readonly) NSArray<NSString *> *profiles; // ids: ready-made, then the user's own by name
@property (readonly) NSArray<NSString *> *layouts;  // names of the chosen profile's layouts
@property (nonatomic) int layout;                   // number of the active one
@property (readonly) NSString *title;               // "GTA VI · Driving"
@property (readonly) BOOL tellsCar;                 // the game lets us know when the player drives
- (NSString *)nameOf:(NSString *)profile;
- (BOOL)isOwn:(NSString *)profile;
- (void)choose:(NSString *)profile;
- (void)add:(NSString *)name; // a copy of the chosen profile, and chooses it
- (void)rename:(NSString *)name;
- (void)remove;                                              // the chosen one, only the user's own
- (NSData *)file;                                            // the chosen one, for another Mac
- (NSDictionary *)read:(NSData *)d problem:(NSString **)why; // a profile out of such a file, nil if it is not one
- (void)take:(NSDictionary *)read;                           // adds what read: returned as the user's own profile, and chooses it

+ (NSArray<NSString *> *)actions; // ids of everything a key can do
+ (NSString *)titleOf:(NSString *)action;
+ (NSString *)nameOf:(int)code;
+ (NSString *)shortOf:(int)code;                          // a shorter name for the drawing
+ (int)mouse:(NSEvent *)e;                                // code of the mouse button in this event
+ (int)modifier:(NSEvent *)e down:(BOOL *)d;              // code of the Shift, Control, Option or Fn key in this event, -1 if another
- (int)code:(NSString *)action slot:(int)i layout:(int)l; // -1 if empty
- (NSString *)set:(int)code action:(NSString *)action slot:(int)i layout:(int)l; // returns the action that lost this key
- (NSDictionary *)keysOf:(int)l;                                                 // the whole layout, to put it back later
- (void)putKeys:(NSDictionary *)d layout:(int)l;
- (int)talkKey;                                 // the key for the voice chat in all games, -1: none. It may do something else in this one
- (BOOL)stays:(NSString *)action layout:(int)l; // one press holds the button, the next one lets it go
- (void)stay:(BOOL)on action:(NSString *)action layout:(int)l;
- (void)reset:(int)l;        // back to the ready-made keys
- (void)resetAll;            // all games and settings as on the first start, the user's own profiles go. The chosen game stays
- (BOOL)handle:(NSEvent *)e; // YES: the game took the event
- (int)wheel:(NSEvent *)e;   // code of the step this scrolling makes, -1 if none yet
- (void)press:(int)code down:(BOOL)d;
- (void)moveX:(double)dx y:(double)dy finger:(BOOL)f;
- (void)notice:(NSEvent *)e; // which of the two is used now, also outside the game
- (int)reports:(BOOL)finger; // the most that one sent in a second, 2000 at most
@end
