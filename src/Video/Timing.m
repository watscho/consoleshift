#import "Timing.h"

void addBeat(Beats *s, Beat b) {
	s->b[s->next] = b;
	s->next = (s->next + 1) % BEATS;
	s->n = MIN(s->n + 1, BEATS);
}

static int order(const void *a, const void *b) {
	double x = *(const double *)a, y = *(const double *)b;
	return x < y ? -1 : x > y;
}
#define ENOUGH 10
static double part(const double *sorted, int n, double share) { return n < ENOUGH ? NAN : sorted[MAX((int)ceil(share * n - 1e-9), 1) - 1]; }

Timing timingSince(const Beats *s, double from) {
	static const size_t D = sizeof(double);
	double gap[BEATS], slip[BEATS], wait[BEATS], need[BEATS], left[BEATS], shown[BEATS], loss = 0;
	int n = 0, m = 0; // m: frames that have a time to be shown at
	Timing t = {0};
	for (int i = 1; i <= s->n; i++) {
		const Beat *b = &s->b[(s->next - i + BEATS) % BEATS];
		if (b->at <= from) break;
		gap[n] = b->gap;
		slip[n] = b->slip;
		need[n] = b->slip + b->wait + ON_TIME;
		wait[n++] = b->wait;
		if (!isnan(b->left)) {
			left[m] = b->left;
			shown[m++] = b->left + b->wait;
		}
		loss += b->loss;
		t.lost += b->lost;
		t.late += b->late;
	}
	t.frames = n;
	qsort(gap, n, D, order);
	qsort(slip, n, D, order);
	qsort(wait, n, D, order);
	qsort(need, n, D, order);
	qsort(left, m, D, order);
	qsort(shown, m, D, order);
	t.gap95 = part(gap, n, 0.95);
	t.gapMax = part(gap, n, 1);
	t.slip95 = part(slip, n, 0.95);
	t.wait95 = part(wait, n, 0.95);
	t.need = part(need, n, 0.99);
	t.left95 = part(left, m, 0.05);
	t.leftMin = part(left, m, 0);
	t.shown = part(shown, m, 0.5);
	t.loss = n < ENOUGH ? NAN : loss / n;
	return t;
}

void addNeed(Needs *s, double need) {
	if (!isnan(need)) s->need[s->seen++ % NEEDS] = need;
}

double enoughDelay(const Needs *s) {
	int n = MIN(s->seen, NEEDS);
	double v[NEEDS];
	if (n < 3) return NAN;
	memcpy(v, s->need, sizeof v);
	qsort(v, n, sizeof *v, order);
	return v[n - 3];
}

// Longer at once, because the picture stutters now. Shorter by one frame after 30 calm seconds: every change of the clock holds the picture
// for about 45 ms, even the smallest, see the `delay` test.
#define CALM 6
double autoDelay(Needs *s, double delay) {
	double enough = enoughDelay(s), frame = 1 / 60.0;
	if (isnan(enough)) return delay;
	s->calm = enough <= delay - 2 * frame ? s->calm + 1 : 0;
	if (enough > delay + 0.001 && delay < AUTO_MOST) return MIN(ceil((enough + frame) * 100) / 100, AUTO_MOST);
	if (s->calm < CALM || s->seen < NEEDS || delay <= AUTO_LEAST) return delay;
	s->calm = 0;
	return MAX(delay - frame, AUTO_LEAST);
}
