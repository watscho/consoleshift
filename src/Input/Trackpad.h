// What the trackpad is set to in macOS. The app only reads it: a tap and a click with two fingers already reach the game as macOS makes
// them.
#import <Foundation/Foundation.h>

NSString *trackpadNow(void);                                 // one line for the settings window
NSString *trackpadWords(BOOL tap, BOOL fingers, int corner); // tap to click; right click with two fingers; in a corner: 1 left, 2 right
void openTrackpad(void);                                     // System Settings → Trackpad
