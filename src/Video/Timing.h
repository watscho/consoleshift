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

// Small questions to the router and how long the answers took, see Router.h
typedef struct {
	double sent, took; // NAN: no answer so far
} Echo;

#define ECHO_EVERY 0.02
#define ECHOES 1024 // 20 seconds
typedef struct {
	Echo e[ECHOES];
	int n, next;
} Echoes;

void addEcho(Echoes *s, double sent);
void answered(Echoes *s, int back, double at); // back: 0 is the last question, 1 the one before

// Frames that were lost or late, and how many of them while the router did not answer in time either
typedef struct {
	int all, mac;
} Blame;
typedef enum { SIDE_UNKNOWN, SIDE_PS5, SIDE_MAC, SIDE_BOTH } Side; // which side of the router the trouble is on
Side sideOf(Blame b);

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
	double way, wayMax;     // to the router and back, the middle one and the slowest. NAN: it does not answer, or not enough
	int wayLost;            // questions without an answer
	Blame lostBy, lateBy;   // all 0 if nothing was wrong or the router does not tell
} Timing;

void addBeat(Beats *s, Beat b);
Timing timingSince(const Beats *s, double from); // of the frames that arrived later; `idle` is left at 0, the router at nothing

Side troubleIn(Timing t); // lost and late frames together

// Adds what the router says about the same time
void addWay(Timing *t, const Beats *s, const Echoes *e, double from, double now);

#define ON_TIME 0.02 // a frame with less than this left counts as late

// What the last eight windows of 5 seconds needed, and the delay Auto makes of it
#define NEEDS 8
typedef struct {
	double need[NEEDS];
	int seen, calm; // calm: windows in a row that needed much less
} Needs;

#define AUTO_LEAST 0.05
#define AUTO_MOST 0.3 // while playing, more than this is worse than rare stutters
// No frame for too long, so the app connects again. `met`: when the PS5 let us in, 0 before that. Through PSN that alone can take half a
// minute
BOOL pictureLost(double met, double last, double now);

void addNeed(Needs *s, double need);
double enoughDelay(const Needs *s);       // two windows may be worse: a single pause says nothing. NAN: too few windows to tell
double autoDelay(Needs *s, double delay); // the delay from now on; ask once after every window
