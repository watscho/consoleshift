// Turns mouse movement into speed. A mouse tells how far it went, a stick means how fast.
#include <stdbool.h>

#define WINDOW 0.032 // time over which the speed is measured, s
typedef struct {
	double x[64], y[64], t[64];
	int n;
	bool brisk; // enough reports come for the quicker way
} Moves;

void addMove(Moves *m, double now, double x, double y);
// Points per second over the last `window` seconds. quick: over half of it while enough reports come. Both 0: the mouse has stopped.
void speedOf(Moves *m, double now, double window, bool quick, double *x, double *y);

// Turns scrolling into steps. A wheel has notches, but fingers slide.
enum { STEP_UP, STEP_DOWN, STEP_LEFT, STEP_RIGHT };
typedef struct {
	double x, y; // the way since the last step
	double last; // when something came last
	double step; // when the last step was, 0: none since the fingers touched the surface
} Slide;

// x to the left, y up, in points. begins: the fingers have just touched the surface. Returns a step or -1.
int slide(Slide *s, double now, bool begins, double x, double y);
int stepTo(double x, double y); // where it goes mostly, -1 if nowhere
