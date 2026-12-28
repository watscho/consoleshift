#include "Line.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define SLIP 192 // pairs, 4 ms: the sound may be that far from its place before it is moved. Two clocks need minutes for that
#define FADE 128 // moving, beginning and ending take that long, so there is no click

void lineClear(Line *l) {
	memset(l, 0, sizeof *l);
	atomic_store(&l->spare, 9);
}

void lineAdd(Line *l, const int16_t *pcm, int n, double when) {
	uint64_t end = atomic_load_explicit(&l->end, memory_order_relaxed);
	for (int i = 0; i < n; i++)
		for (int c = 0; c < 2; c++) l->s[(end + i) % LINE_HOLD][c] = pcm[i * 2 + c] / 32768.0f;
	double zero = when - end / LINE_RATE, was = atomic_load(&l->zero);
	// single pieces come a little early or late, so the place of the sound follows them slowly. Another delay takes effect at once
	atomic_store(&l->zero, !end || fabs(zero - was) > 0.006 ? zero : was + (zero - was) * 0.05);
	atomic_store_explicit(&l->end, end + n, memory_order_release);
}

static void mix(const Line *l, uint64_t from, float *out, int n, float begin, float end) { // adds, from one loudness to another
	for (int i = 0; i < n; i++) {
		float k = begin + (end - begin) * (i + 1) / n;
		for (int c = 0; c < 2; c++) out[i * 2 + c] += l->s[(from + i) % LINE_HOLD][c] * k;
	}
}

// The sound goes on as it was and gets silent. Where there is none any more its last value takes its place, a sudden zero would click
static void leave(const Line *l, int64_t from, int64_t end, float *out, int n) {
	for (int i = 0; i < n; i++) {
		int64_t at = from + i < end ? from + i : end - 1;
		for (int c = 0; c < 2; c++) out[i * 2 + c] += l->s[at % LINE_HOLD][c] * (1 - (i + 1.0f) / n);
	}
}

void lineTake(Line *l, float *out, int n, double heard) {
	memset(out, 0, n * 2 * sizeof(float));
	int64_t end = atomic_load_explicit(&l->end, memory_order_acquire);
	int64_t place = llround((heard - atomic_load(&l->zero)) * LINE_RATE), at = l->at, fade = n < FADE ? n : FADE;
	int64_t oldest = end - LINE_HOLD / 2; // half of it is left for the thread that adds
	bool fits = place >= 0 && place >= oldest && place + n <= end;
	if (!end) return;
	if (l->on && llabs(place - at) <= SLIP && at + n <= end) { // the usual case
		mix(l, at, out, n, 1, 1);
		at += n;
	} else if (fits) { // begins, or moves to its place
		if (l->on && at >= oldest) leave(l, at, end, out, (int)fade);
		if (l->on) atomic_fetch_add(&l->jumps, 1);
		mix(l, place, out, (int)fade, 0, 1);
		mix(l, place + fade, out + fade * 2, n - (int)fade, 1, 1);
		at = place + n;
		l->on = true;
	} else { // nothing for this moment
		if (l->on) {
			if (at >= oldest) leave(l, at, end, out, (int)fade);
			atomic_fetch_add(&l->dry, 1);
		}
		l->on = false;
		return;
	}
	l->at = at;
	double left = (end - at) / LINE_RATE;
	if (left < atomic_load(&l->spare)) atomic_store(&l->spare, left);
}
