// Settings window for the keyboard and mouse: a drawn controller, click a button and press a key
#import "Keys.h"

#define KEYS_FILE @"consoleshiftkeys" // the ending of a file with keys, also in Info.plist
#define OLD_KEYS_FILE @"l3r3keys"     // the same, from when the app was called L3R3

@interface KeysEditor : NSObject
- (instancetype)initWithKeys:(Keys *)k;
- (void)show;
- (void)showKey:(NSString *)action;     // and waits for a key for this button
- (void)open:(NSArray<NSURL *> *)files; // keys someone sent: asks before adding them
- (void)saveTo:(NSURL *)file;           // the chosen profile
- (void)sync;                           // the profile was changed elsewhere
@property (readonly) NSWindow *window;
@end

void fillProfiles(NSMenu *m, Keys *k, id target, SEL pick, BOOL shortcuts); // one item for each profile, ⌘1 to ⌘9 as shortcuts
