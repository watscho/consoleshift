#import "Timing.h"

void addBeat(Beats *s, Beat b) {
	s->b[s->next] = b;
	s->next = (s->next + 1) % BEATS;
	s->n = MIN(s->n + 1, BEATS);
}

Beat *beatOf(Beats *s, int number) {
	for (int i = 1; number && i <= MIN(s->n, 120); i++) {
		Beat *b = &s->b[(s->next - i + BEATS) % BEATS];
		if (b->number == number) return b;
	}
	return NULL;
}

static int order(const void *a, const void *b) {
	double x = *(const double *)a, y = *(const double *)b;
	return x < y ? -1 : x > y;
}
#define ENOUGH 10
static double part(const double *sorted, int n, double share) { return n < ENOUGH ? NAN : sorted[MAX((int)ceil(share * n - 1e-9), 1) - 1]; }

Timing timingSince(const Beats *s, double from) {
	static const size_t D = sizeof(double);
	double gap[BEATS], slip[BEATS], wait[BEATS], need[BEATS], left[BEATS], shown[BEATS], decode[BEATS], draw[BEATS], loss = 0;
	int n = 0, m = 0, k = 0, x = 0, y = 0; // m: frames that have a time to be shown at; k, x, y: those that were shown, decoded, drawn
	Timing t = {.way = NAN, .wayMax = NAN};
	for (int i = 1; i <= s->n; i++) {
		const Beat *b = &s->b[(s->next - i + BEATS) % BEATS];
		if (b->at <= from) break;
		gap[n] = b->gap;
		slip[n] = b->slip;
		need[n] = b->slip + b->wait + (b->must ?: ON_TIME);
		wait[n++] = b->wait;
		if (!isnan(b->left)) {
			left[m++] = b->left;
			if (!b->shown) shown[k++] = b->left + b->wait;
		}
		if (b->shown) shown[k++] = b->shown;
		if (b->decode) decode[x++] = b->decode;
		if (b->draw) draw[y++] = b->draw;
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
	qsort(shown, k, D, order);
	qsort(decode, x, D, order);
	qsort(draw, y, D, order);
	t.gap95 = part(gap, n, 0.95);
	t.gapMax = part(gap, n, 1);
	t.slip95 = part(slip, n, 0.95);
	t.wait95 = part(wait, n, 0.95);
	t.need = part(need, n, 0.99);
	t.left95 = part(left, m, 0.05);
	t.leftMin = part(left, m, 0);
	t.shown = part(shown, k, 0.5);
	t.typical = part(need, n, 0.5);
	t.decode95 = part(decode, x, 0.95);
	t.draw95 = part(draw, y, 0.95);
	t.loss = n < ENOUGH ? NAN : loss / n;
	return t;
}

void addEcho(Echoes *s, double sent) {
	s->e[s->next] = (Echo){sent, NAN};
	s->next = (s->next + 1) % ECHOES;
	s->n = MIN(s->n + 1, ECHOES);
}

void answered(Echoes *s, int back, double at) {
	if (back < 0 || back >= s->n) return;
	Echo *e = &s->e[(s->next - 1 - back + ECHOES) % ECHOES];
	if (isnan(e->took)) e->took = at - e->sent;
}

#define SLOW 0.025 // a frame that much behind may already be late with the shortest delay
#define GONE 0.3   // without an answer for this long it counts as lost

// The question number i, the oldest is 0: when the way stood still because of it. A single lost one says nothing, some routers skip a few.
static BOOL heldUp(const Echoes *s, int i, double now, double *begin, double *end) {
	double took[3];
	const Echo *e = NULL;
	for (int k = 0; k < 3; k++) {
		int j = i + k - 1;
		const Echo *x = &s->e[(s->next - s->n + MIN(MAX(j, 0), s->n - 1) + ECHOES) % ECHOES];
		took[k] = j < 0 || j >= s->n ? 0 : isnan(x->took) ? now - x->sent : x->took;
		if (k == 1) e = x;
	}
	if (took[1] <= SLOW || (isnan(e->took) && took[0] <= SLOW && took[2] <= SLOW)) return NO;
	*begin = e->sent;
	*end = e->sent + (isnan(e->took) ? SLOW : e->took);
	return YES;
}

// A frame waited for from its time in the stream, or from the frame before it, until it arrived. If the router did not answer for at least
// half of that, both were held up on the way they share, the Mac's. AirDrop holds up the Wi-Fi for 0.08 s twice a second, so just being
// near such a pause proves nothing.
void addWay(Timing *t, const Beats *s, const Echoes *e, double from, double now) {
	double took[ECHOES], begin[ECHOES], end[ECHOES];
	int n = 0, held = 0, old = 0, good = 0;
	for (int i = 0; i < e->n; i++) {
		const Echo *x = &e->e[(e->next - e->n + i + ECHOES) % ECHOES];
		BOOL in = x->sent > from - GONE && x->sent <= now - GONE; // so late that every one is either answered or lost
		if (x->sent <= now - GONE) old++, good += !isnan(x->took);
		if (in && isnan(x->took)) t->wayLost++;
		if (in && !isnan(x->took)) took[n++] = x->took;
		held += heldUp(e, i, now, &begin[held], &end[held]);
	}
	qsort(took, n, sizeof *took, order);
	t->way = part(took, n, 0.5);
	t->wayMax = part(took, n, 1);
	if (old < 50 || good * 3 < old * 2) return; // a router that leaves out many answers says nothing about the frames
	double first = e->e[(e->next - e->n + ECHOES) % ECHOES].sent;
	for (int i = 1; i <= s->n; i++) {
		const Beat *b = &s->b[(s->next - i + BEATS) % BEATS];
		if (b->at <= from) break;
		BOOL late = isnan(b->left) ? b->gap > 0.08 : b->late; // without a delay nothing is late, but a pause shows
		double wait = MAX(b->gap, b->slip), a = b->at - wait, sum = 0;
		if (!(b->lost || late) || a < first) continue;
		for (int k = 0; k < held; k++) {
			double x = MAX(begin[k], a), y = MIN(end[k], b->at);
			if (y > x) sum += y - x, a = y; // they overlap, no moment counts twice
		}
		BOOL mac = sum * 2 >= wait;
		if (b->lost) t->lostBy.all++, t->lostBy.mac += mac;
		if (late && b->wait < wait) t->lateBy.all++, t->lateBy.mac += mac; // or the Mac itself was busy
	}
}

Side sideOf(Blame b) { return !b.all ? SIDE_UNKNOWN : b.mac * 3 <= b.all ? SIDE_PS5 : b.mac * 3 >= b.all * 2 ? SIDE_MAC : SIDE_BOTH; }

Side troubleIn(Timing t) { return sideOf((Blame){t.lostBy.all + t.lateBy.all, t.lostBy.mac + t.lateBy.mac}); }

BOOL pictureLost(double met, double last, double now) { return met && now - (last ?: met) > (last ? 5 : 15); }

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

void addFew(Few *s, double need, double typical) {
	if (isnan(need) || isnan(typical)) return;
	s->need[s->seen % FEWS] = need;
	s->typical[s->seen++ % FEWS] = typical;
}

// When all frames come alike, each is shown as soon as it is ready. Otherwise they wait for the slowest ones, or the picture would jerk.
#define ALIKE 0.004
double ultraDelay(const Few *s, double delay) {
	int n = MIN(s->seen, FEWS);
	double most = 0, spread = 0;
	if (!n) return delay;
	for (int i = 0; i < n; i++) {
		most = MAX(most, s->need[i]);
		spread = MAX(spread, s->need[i] - s->typical[i]);
	}
	double last = s->need[(s->seen - 1) % FEWS], uneven = last - s->typical[(s->seen - 1) % FEWS];
	if (uneven > ALIKE * 1.5 && last > delay + 0.001) return MIN(ceil(last * 1000 + 1) / 1000, ULTRA_MOST); // at once
	if (n < FEWS) return delay;
	double to = spread < ALIKE ? 0 : MIN(ceil(most * 1000 + 1) / 1000, ULTRA_MOST);
	return to < delay - 0.0015 ? MAX(to, delay - 0.005) : delay; // in small steps
}
