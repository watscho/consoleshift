#import "Feel.h"

#define NOTHING 0x80008000u // an empty place. A real pair is never that: the lowest number is cut off
#define FADE 8              // places, 2.7 ms. A handle that starts or stops at once knocks
#define SLACK 0.005         // seconds the track may be off before it moves: every move is a short gap

static _Atomic uint32_t *place(Feel *f, long k) { return &f->room[k & (FEEL_ROOM - 1)]; }
static uint32_t look(Feel *f, long k) { return atomic_load_explicit(place(f, k), memory_order_relaxed); }
static void put(Feel *f, long k, uint32_t v) { atomic_store_explicit(place(f, k), v, memory_order_relaxed); }

void feelClear(Feel *f) {
	for (long k = 0; k < FEEL_ROOM; k++) put(f, k, NOTHING);
	atomic_store(&f->read, 0);
	f->on = NO;
	f->n = f->from = f->end = f->late = f->moved = 0;
	f->pos = f->gain = 0;
}

// A piece comes every 10 ms without a number or a time, so its place is right behind the one before, even if it is late itself. The track
// moves when a piece comes before its time, when it is later than the delay can hide, or when all pieces for a while are late: then it was
// not the network, the PS5 made a pause. The more they are late, the sooner, and those that wait already move with it.
void feelAdd(Feel *f, const int16_t *pcm, int n, double came, double delay) {
	double begin = came - (double)f->n / FEEL_RATE, off = begin - f->base;
	long now = atomic_load(&f->read) + 2;
	BOOL window = came - f->since > 0.5 || came - f->last > 0.03;
	f->last = came;
	if (!f->on || off < -SLACK || off > MAX(delay - 0.02, 0.02)) {
		f->on = window = YES;
		f->base = begin;
	}
	f->low = window ? begin : MIN(f->low, begin);
	if (window) {
		f->since = came;
		f->from = f->end;
	}
	double late = f->low - f->base;
	if (late > SLACK && late * (came - f->since) > 0.0025) {
		long d = lround(late * FEEL_RATE);
		for (long k = f->end - 1; k >= f->from && k > now; k--) {
			put(f, k + d, look(f, k));
			put(f, k, NOTHING);
		}
		f->base = f->low;
		f->end += d;
		f->from += d;
		f->moved++;
	}
	long k = lround((f->base + delay) * FEEL_RATE) + f->n;
	if (labs(k - f->end) > 1) {
		if (f->end) f->moved++;
		if (k - 1 > now) put(f, k - 1, NOTHING); // the two ends do not fit together: fade out and in again
	} else
		k = f->end;
	if (k <= now) f->late++;
	for (int i = 0; i < n; i++)
		if (k + i > now) put(f, k + i, (uint32_t)(uint16_t)MAX(pcm[i * 2], -32767) << 16 | (uint16_t)MAX(pcm[i * 2 + 1], -32767));
	f->n += n;
	f->end = k + n;
}

// A smooth curve through four neighbours, t from the second to the third
static float curve(const float *s, float t) {
	return s[1] + 0.5f * t * (s[2] - s[0] + t * (2 * s[0] - 5 * s[1] + 4 * s[2] - s[3] + t * (3 * (s[1] - s[2]) + s[3] - s[0])));
}

// On the thread of the sound device: no locks, no memory, no Objective-C
void feelTake(Feel *f, float *l, float *r, int step, int n, double at, double rate) {
	double want = at * FEEL_RATE, off = want - f->pos, per = FEEL_RATE / rate;
	if (fabs(off) < 3)
		per += off * 0.1 / n; // the device's clock is a little uneven: follow it, but not at once
	else {
		for (long k = (long)f->pos - 2, e = (long)want - 2, i = 0; f->pos && k < e && i < FEEL_ROOM; k++, i++) put(f, k, NOTHING);
		f->pos = want;
	}
	double p = f->pos;
	float a[4], b[4], loud = atomic_load_explicit(&f->loud, memory_order_relaxed), slope = per / FADE;
	long last = -1;
	BOOL here = NO;
	for (int i = 0; i < n; i++, p += per) {
		long k = (long)p;
		if (k != last) {
			for (int j = 0; j < 4; j++) {
				uint32_t v = look(f, k - 1 + j);
				a[j] = v == NOTHING ? 0 : (int16_t)(v >> 16) / 32768.f;
				b[j] = v == NOTHING ? 0 : (int16_t)v / 32768.f;
			}
			here = look(f, k) != NOTHING && look(f, k + FADE) != NOTHING;
			for (int j = 1; here && j < FADE; j++) here = look(f, k + j) != NOTHING;
			put(f, k - 2, NOTHING); // or it would come again after 5.4 seconds
			last = k;
		}
		float d = (here ? loud : 0) - f->gain;
		f->gain += MAX(MIN(d, slope), -slope);
		l[i * step] = f->gain * curve(a, p - k);
		r[i * step] = f->gain * curve(b, p - k);
	}
	f->pos = p;
	atomic_store(&f->read, (long)p);
}
