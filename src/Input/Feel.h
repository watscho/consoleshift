// Vibration the way the PS5 sends it, as sound: 3000 pairs of numbers a second, for the left and the right handle. Here they wait for their
// moment, and a sound device takes them at its own pace.
#import <Foundation/Foundation.h>
#include <stdatomic.h>

#define FEEL_RATE 3000
#define FEEL_ROOM 16384 // places for 5.4 seconds, the longest delay is 3. A power of two

typedef struct {
	_Atomic uint32_t
	    room[FEEL_ROOM]; // place k is for the moment k / FEEL_RATE of the Mac's clock. A pair in one piece: nobody ever sees half
	_Atomic long read;   // the place the device has come to
	_Atomic float loud;  // 0 to 1

	// Only for the one who adds
	BOOL on;
	double base;             // when the first pair would have come if nothing was ever late
	double low, since, last; // the same for the pieces since then; when the last one came
	long n, from, end;       // pairs so far; the places of those pieces, and the one after the last
	int late, moved;         // for the log: pieces that came too late, and how often the rest had to move

	// Only for the one who takes
	double pos;
	float gain;
} Feel;

void feelClear(Feel *f);                                                     // while nobody takes
void feelAdd(Feel *f, const int16_t *pcm, int n, double came, double delay); // n pairs, to be felt `delay` seconds after they came
void feelTake(Feel *f, float *l, float *r, int step, int n, double at,
              double rate); // n values each, `step` apart; the first is felt at `at`
