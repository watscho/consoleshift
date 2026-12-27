// How evenly frames arrive, how long they wait and how far behind the console they are shown, over the last seconds
#import <Foundation/Foundation.h>

// One frame. Times are in seconds.
typedef struct {
	double at;   // when it arrived
	double gap;  // since the one before
	double slip; // behind its place in the stream
	double wait; // from the arrival until we took it from the queue
	double left; // from then until it is shown, NAN if it is shown at once
	double loss; // share of packets lost on the way at that moment, 0 to 1
	int lost;    // frames missing right before it
	BOOL late;
} Beat;

#define BEATS 1024 // 17 seconds at 60 fps; older ones are overwritten
typedef struct {
	Beat b[BEATS];
	int n, next;
} Beats;

// 95: 95 frames out of 100 are not worse. NAN: too few frames to tell.
typedef struct {
	int frames, lost, late;
	double gap95, gapMax;
	double slip95; // a delay shorter than this shows some frames late
	double wait95;
	double left95, leftMin; // what is left of the delay when a frame is ready
	double shown;           // the real delay from the arrival to the screen, the middle one of all frames
	double need;            // the shortest delay that would have shown 99 frames out of 100 in time
	double loss;            // packets lost on the way, also those the library restored
	double idle;            // since the last frame arrived, NAN before the first one
} Timing;

void addBeat(Beats *s, Beat b);
Timing timingSince(const Beats *s, double from); // of the frames that arrived later; `idle` is left at 0

#define ON_TIME 0.02 // a frame with less than this left counts as late

// What the last eight windows of 5 seconds needed, and the delay Auto makes of it
#define NEEDS 8
typedef struct {
	double need[NEEDS];
	int seen, calm; // calm: windows in a row that needed much less
} Needs;

#define AUTO_LEAST 0.05
#define AUTO_MOST 0.3 // while playing, more than this is worse than rare stutters
void addNeed(Needs *s, double need);
double enoughDelay(const Needs *s);       // two windows may be worse: a single pause says nothing. NAN: too few windows to tell
double autoDelay(Needs *s, double delay); // the delay from now on; ask once after every window
