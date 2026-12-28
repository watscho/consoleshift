// Sound on its way to the speakers when it must not wait: the last second of it, and which piece belongs to which moment.
// One thread adds, the thread of the sound device takes, and neither ever waits for the other.
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>

#define LINE_RATE 48000.0
#define LINE_HOLD 48000 // pairs of values, a second

typedef struct {
	float s[LINE_HOLD][2];
	_Atomic uint64_t end; // pairs added so far
	_Atomic double zero;  // when the very first pair would have been heard, on the Mac's clock
	_Atomic double spare; // the least that was left after a piece was taken, in seconds; the reader of it puts 9 there
	_Atomic int dry;      // how often there was nothing left
	_Atomic int jumps;    // how often it moved to another place, because the clocks run apart or the delay was changed
	uint64_t at;          // the next pair; this and the next one belong to the device's thread
	bool on;
} Line;

void lineClear(Line *l);                                       // while nobody takes
void lineAdd(Line *l, const int16_t *pcm, int n, double when); // when: the first pair is to be heard then
// Writes n pairs. heard: when the first of them comes out of the speaker
void lineTake(Line *l, float *out, int n, double heard);
