#import "Shortcuts.h"
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdatomic.h>

// There is no public call for it. Games that grab the keyboard use this one. If it is gone one day, the shortcuts simply stay on.
static int (*mine)(void), (*set)(int me, int mode), (*get)(int me, int *mode);
enum { ON = 0, OFF = 2 }; // 2 leaves the ones for accessibility alone
static BOOL ready(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		mine = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
		set = dlsym(RTLD_DEFAULT, "CGSSetGlobalHotKeyOperatingMode");
		get = dlsym(RTLD_DEFAULT, "CGSGetGlobalHotKeyOperatingMode");
	});
	return mine && set && get;
}

// If the main thread hung now, not even ⌘Tab would lead out of the game. So another thread watches it and gives the shortcuts back.
#define HANGS 2.0          // s
static dispatch_queue_t q; // the three below are used only there
static BOOL off, hung;
static int gen;
static _Atomic(double) alive;
static void watch(int g) {
	dispatch_async(dispatch_get_main_queue(), ^{ alive = CACurrentMediaTime(); });
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), q, ^{
		if (g != gen) return;
		BOOL h = CACurrentMediaTime() - alive > HANGS;
		if (h != hung) set(mine(), h ? ON : OFF);
		hung = h;
		watch(g);
	});
}

void macShortcuts(BOOL on) {
	if (!ready()) return;
	if (!q) q = dispatch_queue_create("shortcuts", DISPATCH_QUEUE_SERIAL);
	alive = CACurrentMediaTime();
	dispatch_async(q, ^{
		if (on == !off) return;
		off = !on;
		hung = NO;
		gen++;
		set(mine(), on ? ON : OFF);
		if (off) watch(gen);
	});
}

BOOL macShortcutsOn(void) {
	int m = ON;
	if (ready()) get(mine(), &m);
	return m == ON;
}
