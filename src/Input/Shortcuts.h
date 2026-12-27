// Shortcuts of macOS that work without Command, such as Control with an arrow, would take a player to another desktop. NO switches off all
// shortcuts of macOS, for every program. It ends together with this program, however that ends.
#import <Foundation/Foundation.h>

void macShortcuts(BOOL on); // main thread
BOOL macShortcutsOn(void);  // as macOS sees it
